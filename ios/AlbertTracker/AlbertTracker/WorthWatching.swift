import AlbertCore
import SwiftData
import SwiftUI

// Worth watching on Home: one plain fact from the record, with the readings
// behind it a tap away. The rules live in AlbertCore's `WorthWatching`; this
// file gathers the record, remembers what was set aside, and holds the
// person's own lines. See docs/decisions.md, "Worth watching".

enum WatchPrefs {
    static let enabledKey = "watching.enabled"
    /// The person's own lines, as JSON.
    static let linesKey = "watching.lines"
    /// IDs of facts set aside, as JSON. An ID changes when its readings do.
    static let dismissedKey = "watching.dismissed"

    static func lines(_ raw: String) -> WatchLines {
        (try? JSONDecoder().decode(WatchLines.self, from: Data(raw.utf8))) ?? WatchLines()
    }
    static func raw(_ lines: WatchLines) -> String {
        (try? String(data: JSONEncoder().encode(lines), encoding: .utf8) ?? "") ?? ""
    }
    static func dismissed(_ raw: String) -> Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: Data(raw.utf8))) ?? [])
    }
}

/// Reads the record into what the rules need.
struct WatchRecord: View {
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]
    @Query private var labs: [LabValue]
    @Query private var details: [OutcomeDetail]
    @Environment(AppClock.self) private var clock
    @AppStorage(WatchPrefs.linesKey) private var linesRaw = ""
    private var health = HealthStore.shared
    let content: ([WatchItem]) -> AnyView

    init(@ViewBuilder content: @escaping ([WatchItem]) -> some View) {
        self.content = { AnyView(content($0)) }
    }

    private var unit: String { weights.first?.unit ?? WeightEntry.units[0] }

    var items: [WatchItem] {
        let imported = health.enabled.contains(.weight) ? health.distinctWeights(manual: weights) : []
        let weightReadings = weights.map {
            WatchReading(date: $0.takenAt,
                         value: Trend.convert(NSDecimalNumber(decimal: $0.value).doubleValue, from: $0.unit, to: unit),
                         unit: unit, source: "Entered by hand")
        } + imported.map {
            WatchReading(date: $0.start, value: Trend.convert($0.value, from: $0.unit, to: unit),
                         unit: unit, source: "Apple Health · \($0.sourceName)")
        }
        let series = Dictionary(grouping: labs.filter { $0.comparator.isEmpty }, by: \.markerID).map { id, values in
            WatchSeries(markerID: id, name: values.first?.marker?.name ?? values.first?.name ?? id,
                        readings: values.map { v in
                            WatchReading(date: v.collectedAt, value: NSDecimalNumber(decimal: v.value).doubleValue,
                                         unit: v.unit,
                                         source: v.sourceText == LabValue.enteredByHand ? "Entered by hand"
                                             : (v.provider.isEmpty ? "From an attached document" : v.provider))
                        })
        }.sorted { a, b in
            // Blood pressure reads systolic first, then diastolic.
            let order = ["bpSystolic": 0, "bpDiastolic": 1]
            return (order[a.markerID] ?? 2, a.name) < (order[b.markerID] ?? 2, b.name)
        }
        let steps = health.enabled.contains(.steps)
            ? health.observations.filter { $0.kind == .steps }.map { (day: $0.day, count: $0.value, source: $0.sourceName) }
            : []
        let nights = details.compactMap { d in LocalDay(key: d.dayKey).map { (day: $0, word: d.sleepQuality) } }
        return WorthWatching.items(weights: weightReadings, weightUnit: unit, labs: series, steps: steps,
                                   nights: nights, lines: WatchPrefs.lines(linesRaw), now: clock.now, zone: .current)
    }

    var body: some View { content(items) }
}

/// The card on Home. One fact at a time; nothing when there is nothing.
struct WorthWatchingCard: View {
    @AppStorage(WatchPrefs.enabledKey) private var enabled = true
    @AppStorage(WatchPrefs.dismissedKey) private var dismissedRaw = ""
    @AppStorage(QuietTracking.sinceKey) private var quietSince = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open: WatchItem?

    var body: some View {
        if enabled && quietSince.isEmpty {
            WatchRecord { all in
                let shown = all.filter { !WatchPrefs.dismissed(dismissedRaw).contains($0.id) }
                if let item = shown.first {
                    card(item, more: shown.count - 1)
                }
            }
            .sheet(item: $open) { item in
                WatchDetailSheet(item: item, onSetAside: { setAside(item) })
            }
        }
    }

    private func card(_ item: WatchItem, more: Int) -> some View {
        Button { open = item } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: item.isLine ? "flag" : "eye")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.popGold)
                    Text(WorthWatching.heading)
                        .font(Theme.display(.title3, weight: .bold))
                        .foregroundStyle(Theme.primaryText)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                Text(item.sentence)
                    .font(.body)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if item.imported || more > 0 {
                    Text([item.imported ? "Imported from Apple Health" : nil,
                          more > 0 ? "\(more) more" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.popGold.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the readings behind this")
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
    }

    private func setAside(_ item: WatchItem) {
        var ids = WatchPrefs.dismissed(dismissedRaw)
        ids.insert(item.id)
        // Keep the list small; old IDs can never match again anyway.
        let kept = Array(ids.suffix(60))
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
            dismissedRaw = (try? String(data: JSONEncoder().encode(kept), encoding: .utf8) ?? "") ?? ""
        }
        open = nil
    }
}

/// The readings behind a fact, each with its source, and the rule in words.
struct WatchDetailSheet: View {
    let item: WatchItem
    var onSetAside: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(item.sentence)
                        .font(Theme.display(.title3))
                        .fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                }
                if !item.readings.isEmpty {
                    Section(item.detailTitle) {
                        ForEach(item.readings, id: \.self) { r in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                    Text(r.source).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(r.unit == "steps"
                                     ? "\(Int(r.value.rounded()).formatted()) steps"
                                     : "\(WorthWatching.num(r.value)) \(r.unit)")
                                    .monospacedDigit()
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                } else {
                    Section(item.detailTitle) {
                        Text("See Progress › How you felt for each night, in the words you chose.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Set this aside") { onSetAside() }
                } footer: {
                    Text(item.rule + " Set aside, it stays away until the readings change.")
                }
            }
            .navigationTitle(WorthWatching.heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// In Data: on or off, and the person's own lines.
struct WorthWatchingSection: View {
    @AppStorage(WatchPrefs.enabledKey) private var enabled = true
    @AppStorage(WatchPrefs.linesKey) private var linesRaw = ""
    @AppStorage(WatchPrefs.dismissedKey) private var dismissedRaw = ""
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]

    private var unit: String { weights.first?.unit ?? WeightEntry.units[0] }

    var body: some View {
        Section {
            Toggle("Worth watching on Home", isOn: $enabled)
            if enabled {
                lineField("Weight moves over", suffix: "\(unit) / 7 days",
                          value: lines.weightPerWeek.map { Trend.convert($0, from: lines.weightUnit, to: unit) }) { v in
                    var l = lines; l.weightPerWeek = v; l.weightUnit = unit; save(l)
                }
                lineField("Systolic at or above", suffix: "mmHg", value: lines.systolicAtOrAbove) { v in
                    var l = lines; l.systolicAtOrAbove = v; save(l)
                }
                lineField("Diastolic at or above", suffix: "mmHg", value: lines.diastolicAtOrAbove) { v in
                    var l = lines; l.diastolicAtOrAbove = v; save(l)
                }
                if !dismissedRaw.isEmpty && !WatchPrefs.dismissed(dismissedRaw).isEmpty {
                    Button("Show what I set aside") { dismissedRaw = "" }
                }
            }
        } header: {
            Text("Worth watching")
        } footer: {
            Text("Home can show one plain fact from your record, such as weight holding level for four weeks or a lab value moving the same way three readings in a row. It never says whether a change is good or bad. The lines are yours and optional: leave a field empty and ALBERT says nothing about it. ALBERT never suggests a number.")
        }
        // The number pad has no return key.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
    }

    private var lines: WatchLines { WatchPrefs.lines(linesRaw) }
    private func save(_ l: WatchLines) { linesRaw = WatchPrefs.raw(l) }

    private func lineField(_ title: String, suffix: String, value: Double?, set: @escaping (Double?) -> Void) -> some View {
        LineField(title: title, suffix: suffix, value: value, set: set)
    }
}

private struct LineField: View {
    let title: String
    let suffix: String
    let value: Double?
    let set: (Double?) -> Void
    @State private var text = ""

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                TextField("None", text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 70)
                Text(suffix).foregroundStyle(.secondary).font(.footnote)
            }
        } label: {
            Text(title)
        }
        .onAppear { text = value.map(WorthWatching.num) ?? "" }
        // Saved as typed, so leaving the screen never loses a line.
        .onChange(of: text) { _, t in
            let cleaned = t.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
            if let v = Double(cleaned), v > 0 { set(v) } else { set(nil) }
        }
    }
}
