import AlbertCore
import SwiftData
import SwiftUI

/// Two weigh-in photos side by side, earlier on the left, with each one's
/// weight and date and the difference between them. It states the difference
/// and the time between; it does not say why.
struct CompareView: View {
    private let preselect: WeightEntry?

    @Query(sort: \WeightEntry.takenAt) private var entries: [WeightEntry]
    @State private var firstID: UUID?
    @State private var secondID: UUID?
    @State private var loaded = false
    private var photos = PhotoStore.shared

    init(preselect: WeightEntry? = nil) {
        self.preselect = preselect
    }

    /// Weigh-ins that have a photo, oldest first.
    private var candidates: [WeightEntry] {
        entries.filter { photos.has($0.id) }
    }

    /// The chosen pair, always ordered earlier then later.
    private var pair: (before: WeightEntry, after: WeightEntry)? {
        guard let a = candidates.first(where: { $0.id == firstID }),
              let b = candidates.first(where: { $0.id == secondID }), a.id != b.id else { return nil }
        return a.takenAt <= b.takenAt ? (a, b) : (b, a)
    }

    var body: some View {
        ScrollView {
            if candidates.count < 2 {
                ContentUnavailableView {
                    Label("Two photos needed", systemImage: "rectangle.split.2x1")
                } description: {
                    Text("Add a photo to at least two weigh-ins, then compare them here.")
                }
                .padding(.top, 60)
            } else if let pair {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 10) {
                        column("Before", pair.before, selection: $firstID, other: pair.after)
                        column("After", pair.after, selection: $secondID, other: pair.before)
                    }
                    difference(pair.before, pair.after)
                }
                .padding(16)
            }
        }
        .background(Theme.canvas)
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let list = candidates
        guard list.count >= 2 else { return }
        if let preselect, list.contains(where: { $0.id == preselect.id }) {
            // Pair the chosen weigh-in with the photo furthest from it in time.
            let far = preselect.id == list.first?.id ? list.last : list.first
            firstID = far?.id
            secondID = preselect.id
        } else {
            firstID = list.first?.id
            secondID = list.last?.id
        }
    }

    private func column(_ title: String, _ entry: WeightEntry,
                        selection: Binding<UUID?>, other: WeightEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).eyebrow()
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay {
                    if let image = photos.thumbnail(entry.id, maxPixel: 900) {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityLabel("\(title) photo")
            Text("\(entry.value.plain) \(entry.unit)")
                .font(Theme.display(.title2, weight: .bold)).monospacedDigit()
            Text(entry.takenAt.formatted(date: .abbreviated, time: .omitted))
                .font(.subheadline).foregroundStyle(.secondary)
            Menu {
                ForEach(candidates.reversed()) { candidate in
                    Button {
                        // The pair is ordered by date, so set whichever slot this column shows.
                        if selection.wrappedValue == entry.id {
                            selection.wrappedValue = candidate.id
                        } else if firstID == entry.id {
                            firstID = candidate.id
                        } else {
                            secondID = candidate.id
                        }
                    } label: {
                        Text("\(candidate.value.plain) \(candidate.unit) · \(candidate.takenAt.formatted(date: .abbreviated, time: .omitted))")
                    }
                    .disabled(candidate.id == other.id || candidate.id == entry.id)
                }
            } label: {
                Label("Change", systemImage: "chevron.up.chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .foregroundStyle(Theme.accent)
                    .background(Theme.well, in: Capsule())
            }
            .accessibilityLabel("Change \(title.lowercased()) photo")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func difference(_ before: WeightEntry, _ after: WeightEntry) -> some View {
        let unit = after.unit
        let start = Trend.convert(NSDecimalNumber(decimal: before.value).doubleValue, from: before.unit, to: unit)
        let end = NSDecimalNumber(decimal: after.value).doubleValue
        let delta = end - start
        let zone = TimeZone.current
        let days = LocalDay(after.takenAt, in: zone).days(since: LocalDay(before.takenAt, in: zone))
        let amount = abs(delta).formatted(.number.precision(.fractionLength(0...1)))
        let headline = abs(delta) < 0.05 ? "Same weight"
            : "\(delta < 0 ? "Down" : "Up") \(amount) \(unit)"
        let span = days == 0 ? "the same day" : (days == 1 ? "1 day apart" : "\(days) days apart")

        return VStack(alignment: .leading, spacing: 6) {
            Text("Between these weigh-ins").eyebrow()
            Text(headline).font(Theme.display(.title, weight: .bold))
            Text("Weighed \(span).").font(.subheadline).foregroundStyle(.secondary)
        }
        .albertCard()
        .accessibilityElement(children: .combine)
    }
}
