import AlbertCore
import SwiftData
import SwiftUI

// Body numbers on Home: a quiet readout below Today, never above it. Weight,
// muscle and body fat are each optional, each remembered, and each gone
// without a trace when hidden. A goal is only ever a distance.

enum BodyPrefs {
    // Weight keeps the keys it shipped with.
    static func show(_ m: BodyMetric) -> String { m == .weight ? "weight.showOnHome" : "\(m.rawValue).showOnHome" }
    static func goal(_ m: BodyMetric) -> String { m == .weight ? "weight.goal" : "\(m.rawValue).goal" }
    static func goalUnit(_ m: BodyMetric) -> String { m == .weight ? "weight.goalUnit" : "\(m.rawValue).goalUnit" }

    static func goalValue(_ m: BodyMetric) -> (value: Decimal, unit: String)? {
        let d = UserDefaults.standard
        guard let raw = d.string(forKey: goal(m)), !raw.isEmpty,
              let v = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return (v, d.string(forKey: goalUnit(m)) ?? m.units[0])
    }
}

/// Kept for the weight keys used elsewhere.
enum WeightPrefs {
    static let showOnHome = BodyPrefs.show(.weight)
    static let goal = BodyPrefs.goal(.weight)
    static let goalUnit = BodyPrefs.goalUnit(.weight)
}

struct BodyGlanceCard: View {
    let onOpen: () -> Void
    let onLogWeight: () -> Void
    let onAddReading: () -> Void
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]
    @Query(sort: \BodyMeasurement.takenAt, order: .reverse) private var measurements: [BodyMeasurement]
    @AppStorage(BodyPrefs.show(.weight)) private var showWeight = true
    @AppStorage(BodyPrefs.show(.muscle)) private var showMuscle = true
    @AppStorage(BodyPrefs.show(.bodyFat)) private var showFat = true
    // Read so the card refreshes when a goal changes.
    @AppStorage(BodyPrefs.goal(.weight)) private var weightGoal = ""
    @AppStorage(BodyPrefs.goal(.muscle)) private var muscleGoal = ""
    @AppStorage(BodyPrefs.goal(.bodyFat)) private var fatGoal = ""
    @AppStorage(BodyPrefs.goalUnit(.weight)) private var weightGoalUnit = "lb"
    @AppStorage(BodyPrefs.goalUnit(.muscle)) private var muscleGoalUnit = "lb"
    @Environment(AppClock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editingGoals = false

    private func shown(_ m: BodyMetric) -> Bool {
        switch m { case .weight: showWeight; case .muscle: showMuscle; case .bodyFat: showFat }
    }

    private func entries(_ m: BodyMetric) -> [WeightGlance.Entry] {
        if m == .weight {
            return weights.prefix(2).map { .init(date: $0.takenAt, value: $0.value, unit: $0.unit) }
        }
        return measurements.filter { $0.kindRaw == m.measurementKind }.prefix(2)
            .map { .init(date: $0.takenAt, value: $0.value, unit: $0.unit) }
    }

    private var glances: [(BodyMetric, WeightGlance)] {
        _ = (weightGoal, muscleGoal, fatGoal, weightGoalUnit, muscleGoalUnit)
        return BodyMetric.allCases.compactMap { m in
            guard shown(m), let g = WeightGlance.make(entries(m), goal: BodyPrefs.goalValue(m)) else { return nil }
            return (m, g)
        }
    }

    var body: some View {
        let list = glances
        if !list.isEmpty {
            Button(action: onOpen) {
                Group {
                    if list.count == 1 || typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(list, id: \.0) { m, g in single(m, g) }
                        }
                    } else {
                        columns(list)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            .albertCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(list.map { spoken($0.0, $0.1) }.joined(separator: ". "))
            .accessibilityHint("Opens Progress")
            .contextMenu { menu }
            .sheet(isPresented: $editingGoals) { BodyGoalsSheet() }
        }
    }

    @ViewBuilder private var menu: some View {
        Section("Show on Home") {
            Toggle(BodyMetric.weight.title, isOn: $showWeight)
            Toggle(BodyMetric.muscle.title, isOn: $showMuscle)
            Toggle(BodyMetric.bodyFat.title, isOn: $showFat)
        }
        Button { editingGoals = true } label: { Label("Goals…", systemImage: "flag") }
        Button { onLogWeight() } label: { Label("Log weight", systemImage: "scalemass") }
        Button { onAddReading() } label: { Label("Add body fat or muscle", systemImage: "list.clipboard") }
    }

    // MARK: One number: the full readout

    private func single(_ m: BodyMetric, _ g: WeightGlance) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                                  : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(m.title) · \(day(g.takenAt))").eyebrow()
                number(g, font: Theme.display(.title2, weight: .semibold))
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                change(g, long: true).font(.subheadline)
                goal(g, long: true)
            }
        }
    }

    // MARK: Two or three numbers: columns, dates in one quiet line

    private func columns(_ list: [(BodyMetric, WeightGlance)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.0) { i, item in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(width: 1).padding(.horizontal, 12) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.0.title).eyebrow()
                        number(item.1, font: Theme.display(.title3, weight: .semibold))
                        change(item.1, long: false).font(.caption)
                        goal(item.1, long: false)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text(datesLine(list)).font(.caption2).foregroundStyle(.tertiary)
        }
    }

    private func number(_ g: WeightGlance, font: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(g.value).font(font).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Text(g.unit).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Direction as a neutral arrow, in grey. Never a colour, never a verdict.
    @ViewBuilder private func change(_ g: WeightGlance, long: Bool) -> some View {
        switch g.change {
        case .first:
            Text(long ? "First entry" : "First").foregroundStyle(.secondary)
        case .same(let since):
            Label(long ? "Same as \(day(since))" : "Same", systemImage: "equal").foregroundStyle(.secondary)
        case .down(let d, let since):
            Label(long ? "\(d) \(g.unit) since \(day(since))" : "\(d) \(g.unit)", systemImage: "arrow.down.right")
                .foregroundStyle(.secondary).monospacedDigit()
        case .up(let d, let since):
            Label(long ? "\(d) \(g.unit) since \(day(since))" : "\(d) \(g.unit)", systemImage: "arrow.up.right")
                .foregroundStyle(.secondary).monospacedDigit()
        }
    }

    @ViewBuilder private func goal(_ g: WeightGlance, long: Bool) -> some View {
        if let d = g.toGoal {
            Text(long ? "\(d) \(g.unit) from goal" : "\(d) from goal").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        } else if g.atGoal {
            Text("At your goal").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// "Weight today · Muscle, body fat Oct 5": when each number was measured.
    private func datesLine(_ list: [(BodyMetric, WeightGlance)]) -> String {
        var order: [String] = []
        var groups: [String: [String]] = [:]
        for (m, g) in list {
            let d = day(g.takenAt)
            if groups[d] == nil { order.append(d) }
            groups[d, default: []].append(m.title.lowercased())
        }
        return order.map { d in
            let names = groups[d]!.joined(separator: ", ")
            return names.prefix(1).uppercased() + names.dropFirst() + " " + d
        }.joined(separator: " · ")
    }

    /// "today", "yesterday", "Fri" within the week, otherwise "Nov 2".
    private func day(_ date: Date) -> String {
        let days = LocalDay(clock.now, in: .current).days(since: LocalDay(date, in: .current))
        switch days {
        case 0: return "today"
        case 1: return "yesterday"
        case 2...6: return date.formatted(.dateTime.weekday(.abbreviated))
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private func spoken(_ m: BodyMetric, _ g: WeightGlance) -> String {
        let unit = g.unit == "lb" ? "pounds" : g.unit == "kg" ? "kilograms" : "percent"
        var parts = ["\(m.fullName) \(g.value) \(unit), \(day(g.takenAt))"]
        switch g.change {
        case .first: parts.append("first entry")
        case .same(let s): parts.append("same as \(day(s))")
        case .down(let d, let s): parts.append("down \(d) \(unit) since \(day(s))")
        case .up(let d, let s): parts.append("up \(d) \(unit) since \(day(s))")
        }
        if let d = g.toGoal { parts.append("\(d) \(unit) from goal") } else if g.atGoal { parts.append("at goal") }
        return parts.joined(separator: ", ")
    }
}

/// Optional goals for weight, muscle and body fat. Each is used only to show
/// a distance, in either direction. Kept on this iPhone.
struct BodyGoalsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text: [BodyMetric: String] = [:]
    @State private var unit: [BodyMetric: String] = [:]

    private func valid(_ m: BodyMetric) -> Bool { (text[m] ?? "").isEmpty || (Double(text[m] ?? "") ?? 0) > 0 }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(BodyMetric.allCases) { m in
                    Section(m.fullName) {
                        HStack {
                            TextField("No goal", text: Binding(get: { text[m] ?? "" }, set: { text[m] = $0 }))
                                .keyboardType(.decimalPad).font(.title3.monospacedDigit())
                            if m.units.count > 1 {
                                Picker("Unit", selection: Binding(get: { unit[m] ?? m.units[0] }, set: { unit[m] = $0 })) {
                                    ForEach(m.units, id: \.self) { Text($0).tag($0) }
                                }
                                .pickerStyle(.segmented).frame(width: 110)
                            } else {
                                Text(m.units[0]).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {} footer: {
                    Text("Optional. Home shows only how far your latest entry is from each goal, in either direction. Leave a field empty for no goal. ALBERT doesn't judge the numbers or the pace.")
                }
            }
            .albertList()
            .navigationTitle("Goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(); dismiss() }
                        .sheetPrimaryAction()
                        .disabled(!BodyMetric.allCases.allSatisfy(valid))
                }
            }
            .onAppear {
                let d = UserDefaults.standard
                for m in BodyMetric.allCases {
                    text[m] = d.string(forKey: BodyPrefs.goal(m)) ?? ""
                    unit[m] = d.string(forKey: BodyPrefs.goalUnit(m)) ?? m.units[0]
                }
            }
        }
    }

    private func save() {
        let d = UserDefaults.standard
        for m in BodyMetric.allCases {
            let raw = (text[m] ?? "").trimmingCharacters(in: .whitespaces)
            if let v = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")), v > 0 {
                d.set(BackupCodec.formatAmount(v), forKey: BodyPrefs.goal(m))
                d.set(unit[m] ?? m.units[0], forKey: BodyPrefs.goalUnit(m))
            } else {
                d.set("", forKey: BodyPrefs.goal(m))
            }
        }
    }
}
