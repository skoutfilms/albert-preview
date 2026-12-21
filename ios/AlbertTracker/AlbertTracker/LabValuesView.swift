import AlbertCore
import SwiftData
import SwiftUI

// Lab values & readings as an overview: one tile per test, grouped by
// family, each with its latest confirmed value, date, source and tags. A tile
// opens every value of that test, each with its own source. Values are shown
// exactly as recorded: ALBERT copies no ranges or flags and never says
// whether a value is high or low, so no colour here means anything about a
// number. Body-composition values live on their own screen.

extension LabGroup {
    /// Names the family; never a verdict.
    var color: Color {
        switch self {
        case .hormones, .bloodCount, .vitals: Theme.popPurple
        case .thyroid, .lipids, .kidneyLiver: Theme.popBlue
        case .metabolic, .vitamins, .bodyComposition: Theme.popGold
        }
    }
    var icon: String {
        switch self {
        case .hormones: "testtube.2"
        case .thyroid: "circle.hexagongrid"
        case .metabolic: "chart.bar"
        case .lipids: "drop"
        case .bloodCount: "drop.circle"
        case .vitamins: "sun.max"
        case .kidneyLiver: "cross.vial"
        case .bodyComposition: "figure.arms.open"
        case .vitals: "heart.text.square"
        }
    }
}

extension LabEntry {
    init(_ v: LabValue, titles: [UUID: String]) {
        let source: BodySource = v.sourceAttachmentID.map { .document(title: titles[$0] ?? "A removed file") }
            ?? .hand(device: v.provider)
        self.init(id: v.id.uuidString, markerID: v.markerID, value: v.value, comparator: v.comparator,
                  unit: v.unit, date: v.collectedAt, source: source)
    }
}

struct LabValuesView: View {
    @Query private var values: [LabValue]
    @Query private var attachments: [RecordAttachment]
    @State private var adding = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var entries: [LabEntry] {
        let titles = Dictionary(attachments.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        return values.map { LabEntry($0, titles: titles) }
    }

    var body: some View {
        let all = entries
        let sections = LabOverview.sections(all, excluding: [.bodyComposition])
        let hasBody = all.contains { LabCatalog.marker($0.markerID)?.group == .bodyComposition }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Each test's latest value as printed or entered, with where it came from. ALBERT copies no ranges or flags and doesn't say whether a value is high or low.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                if sections.isEmpty { empty }

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: section.group.icon)
                                .font(.footnote.weight(.semibold)).foregroundStyle(section.group.color)
                                .frame(width: 26, height: 26)
                                .background(section.group.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .accessibilityHidden(true)
                            Text(section.group.title).font(.headline)
                            Spacer()
                            Text(section.tiles.count == 1 ? "1 test" : "\(section.tiles.count) tests")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 4)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        grid(section.tiles, all: all)
                    }
                }

                if hasBody {
                    NavigationLink { BodyCompositionView() } label: {
                        HStack {
                            Label("Body composition values are on their own screen", systemImage: "figure.arms.open")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .foregroundStyle(Theme.accent)
                        .albertCard(padding: 14)
                    }
                    .buttonStyle(Pressable())
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Theme.canvas)
        .navigationTitle("Lab values & readings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a reading")
            }
        }
        .sheet(isPresented: $adding) { ReadingEntrySheet() }
    }

    @ViewBuilder private func grid(_ tiles: [LabTile], all: [LabEntry]) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(0..<(tiles.count + columns - 1) / columns, id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { col in
                        let i = row * columns + col
                        if i < tiles.count {
                            let tile = tiles[i]
                            NavigationLink { LabMarkerHistoryView(marker: tile.marker) } label: { LabTileView(tile: tile) }
                                .buttonStyle(Pressable())
                                .accessibilityHint("Shows every value of this test")
                        } else {
                            Color.clear
                        }
                    }
                }
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "testtube.2").font(.title3).foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            Text("No lab values yet").font(.headline)
            Text("Open an attached lab report or scan and choose Find values in this file. Nothing is added until you confirm it. You can also enter a reading, such as blood pressure, by hand.")
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { adding = true } label: { Label("Add a reading", systemImage: "plus").font(.subheadline.weight(.semibold)) }
                .foregroundStyle(Theme.accent)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
            .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
    }
}

/// One test: its latest value, large, then when, where from, and how many.
struct LabTileView: View {
    let tile: LabTile

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous) }

    var body: some View {
        let e = tile.latest
        VStack(alignment: .leading, spacing: 8) {
            Text(tile.marker.name).font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(e.comparator)\(NSDecimalNumber(decimal: e.value).stringValue)")
                    .font(Theme.display(.title2, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                if !e.unit.isEmpty {
                    Text(e.unit).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(e.date.formatted(date: .abbreviated, time: .omitted))
                Text(e.source.detail).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(LabOverview.countText(tile)).padding(.top, 2)
            }
            .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                ForEach(e.tags, id: \.self) { ProvenanceTag(tag: $0, compact: true) }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            shape.fill(Theme.card)
            // The family's colour, faintly, in one corner: identity, never a reading.
            shape.fill(LinearGradient(colors: [tile.marker.group.color.opacity(0.07), .clear],
                                      startPoint: .topLeading, endPoint: .center))
        }
        .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}

/// Every value of one test, newest first, each with its own source.
struct LabMarkerHistoryView: View {
    let marker: LabMarker
    @Query private var values: [LabValue]
    @Query private var attachments: [RecordAttachment]

    var body: some View {
        let titles = Dictionary(attachments.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let byID = Dictionary(values.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
        let history = LabOverview.history(values.map { LabEntry($0, titles: titles) }, markerID: marker.id)
        List {
            Section {
                ForEach(history) { e in
                    if let v = byID[e.id] {
                        NavigationLink { LabValueDetailView(value: v) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(e.date.formatted(date: .abbreviated, time: .omitted)).font(.subheadline)
                                    Spacer()
                                    Text(e.display).font(Theme.display(.title3)).monospacedDigit()
                                }
                                HStack(spacing: 8) {
                                    Text(e.source.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    Spacer(minLength: 4)
                                    ForEach(e.tags, id: \.self) { ProvenanceTag(tag: $0, compact: true) }
                                }
                            }
                            .padding(.vertical, 4)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            } header: {
                Text(history.count == 1 ? "1 value" : "\(history.count) values")
            } footer: {
                Text("Each value as printed or entered and confirmed by you, with its own source. Values from different labs or devices are listed, never combined.")
            }
        }
        .albertList()
        .navigationTitle(marker.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
