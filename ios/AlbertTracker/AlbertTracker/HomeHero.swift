import AlbertCore
import Charts
import SwiftData
import SwiftUI

// Home's body block, in the order the founder asked for (2026-12-20): the
// latest weight large, then its line over time, then small tiles for body fat,
// muscle and the distance to a goal. Direction is an arrow and words in the
// same ink either way: never green for down or red for up, and no BMI label.

enum HomeRange: String, CaseIterable, Identifiable {
    case month = "1M", quarter = "3M", half = "6M", year = "1Y", all = "All"
    static let key = "home.weightRange"
    var id: String { rawValue }
    var days: Int? {
        switch self {
        case .month: 30
        case .quarter: 90
        case .half: 182
        case .year: 365
        case .all: nil
        }
    }
    var spoken: String {
        switch self {
        case .month: "last month"
        case .quarter: "last 3 months"
        case .half: "last 6 months"
        case .year: "last year"
        case .all: "all time"
        }
    }
}

/// "today", "yesterday", "Fri" within the week, otherwise "Nov 2".
private func relativeDay(_ date: Date, now: Date) -> String {
    switch LocalDay(now, in: .current).days(since: LocalDay(date, in: .current)) {
    case 0: "today"
    case 1: "yesterday"
    case 2...6: date.formatted(.dateTime.weekday(.abbreviated))
    default: date.formatted(.dateTime.month(.abbreviated).day())
    }
}

private func oneDecimal(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }

private extension WeightEntry {
    var number: Double { NSDecimalNumber(decimal: value).doubleValue }
}

// MARK: The big number

struct HomeWeightHero: View {
    let onOpen: () -> Void
    let onLogWeight: () -> Void
    let onAddReading: () -> Void
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]
    @AppStorage(BodyPrefs.show(.weight)) private var showWeight = true
    @AppStorage(BodyPrefs.goal(.weight)) private var weightGoal = ""
    @AppStorage(BodyPrefs.goalUnit(.weight)) private var weightGoalUnit = "lb"
    @Environment(AppClock.self) private var clock
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize: CGFloat = 54
    @State private var editingGoals = false

    private var glance: WeightGlance? {
        _ = (weightGoal, weightGoalUnit)
        return WeightGlance.make(weights.prefix(2).map { .init(date: $0.takenAt, value: $0.value, unit: $0.unit) },
                                 goal: BodyPrefs.goalValue(.weight))
    }

    var body: some View {
        if showWeight {
            Group {
                if let g = glance {
                    Button(action: onOpen) { content(g) }
                        .buttonStyle(Pressable())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(spoken(g))
                        .accessibilityHint("Opens Progress")
                } else {
                    empty
                }
            }
            .padding(.vertical, 16).padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(HeroBackdrop())
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius + 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius + 4, style: .continuous)
                .strokeBorder(Theme.heroEdge, lineWidth: 1))
            .contextMenu {
                Button { onLogWeight() } label: { Label("Log weight", systemImage: "scalemass") }
                Button { editingGoals = true } label: { Label("Goals…", systemImage: "flag") }
                Button { onAddReading() } label: { Label("Add body fat or muscle", systemImage: "list.clipboard") }
                Button { showWeight = false } label: { Label("Hide weight on Home", systemImage: "eye.slash") }
            }
            .sheet(isPresented: $editingGoals) { BodyGoalsSheet() }
        }
    }

    private func content(_ g: WeightGlance) -> some View {
        VStack(spacing: 2) {
            Text("Current weight · \(relativeDay(g.takenAt, now: clock.now))")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.heroSoft)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(g.value)
                    .font(.system(size: min(bigSize, 84), weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(g.unit).font(.title3.weight(.semibold)).foregroundStyle(Theme.heroSoft)
            }
            .foregroundStyle(Theme.heroInk)
            // The goal distance has its own tile below.
            change(g).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.heroInk.opacity(0.92))
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func change(_ g: WeightGlance) -> some View {
        switch g.change {
        case .first: Text("Your first weigh-in")
        case .same(let since): Label("Same as \(relativeDay(since, now: clock.now))", systemImage: "equal")
        case .down(let d, let since):
            Label("\(d) \(g.unit) since \(relativeDay(since, now: clock.now))", systemImage: "arrow.down.right").monospacedDigit()
        case .up(let d, let since):
            Label("\(d) \(g.unit) since \(relativeDay(since, now: clock.now))", systemImage: "arrow.up.right").monospacedDigit()
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text("Current weight").font(.subheadline.weight(.medium)).foregroundStyle(Theme.heroSoft)
            Text("—").font(.system(size: 56, weight: .heavy, design: .rounded)).foregroundStyle(Theme.heroInk)
            Button("Log your weight", action: onLogWeight).buttonStyle(PrimaryCapsule())
        }
        .frame(maxWidth: .infinity)
    }

    private func spoken(_ g: WeightGlance) -> String {
        let unit = g.unit == "lb" ? "pounds" : "kilograms"
        var parts = ["Current weight \(g.value) \(unit), \(relativeDay(g.takenAt, now: clock.now))"]
        switch g.change {
        case .first: parts.append("first weigh-in")
        case .same(let s): parts.append("same as \(relativeDay(s, now: clock.now))")
        case .down(let d, let s): parts.append("down \(d) \(unit) since \(relativeDay(s, now: clock.now))")
        case .up(let d, let s): parts.append("up \(d) \(unit) since \(relativeDay(s, now: clock.now))")
        }
        if let d = g.toGoal { parts.append("\(d) \(unit) from goal") } else if g.atGoal { parts.append("at goal") }
        return parts.joined(separator: ", ")
    }
}

/// The hero's cinematic wash: deep blue into violet, with a soft light from
/// the top. Decoration only; it never changes with the number.
private struct HeroBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.heroStart, Theme.heroEnd], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Theme.heroGlow.opacity(0.55), .clear], center: .top, startRadius: 0, endRadius: 260)
        }
    }
}

// MARK: The line over time

struct HomeWeightChart: View {
    let onOpen: () -> Void
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]
    @AppStorage(BodyPrefs.show(.weight)) private var showWeight = true
    @AppStorage(HomeRange.key) private var rangeRaw = HomeRange.year.rawValue
    @AppStorage(BodyPrefs.goal(.weight)) private var weightGoal = ""
    @Environment(AppClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var range: HomeRange { HomeRange(rawValue: rangeRaw) ?? .year }
    private var unit: String { weights.first?.unit ?? "lb" }

    private var all: [TrendPoint] {
        weights.reversed().map { TrendPoint(date: $0.takenAt, value: Trend.convert($0.number, from: $0.unit, to: unit)) }
    }

    private var start: Date? {
        range.days.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: clock.now) }
    }

    private var goal: Double? {
        _ = weightGoal
        return BodyPrefs.goalValue(.weight).map { Trend.convert(NSDecimalNumber(decimal: $0.value).doubleValue, from: $0.unit, to: unit) }
    }

    var body: some View {
        if showWeight, weights.count >= 2 {
            let points = all.filter { p in start.map { p.date >= $0 } ?? true }
            // With few weigh-ins a moving average bends oddly between them, so
            // the line goes through the weigh-ins themselves until there are
            // enough for the 7-day average to mean something.
            let average = points.count >= 20
                ? Trend.movingAverage(all, zone: .current).filter { p in start.map { p.date >= $0 } ?? true }
                : points
            VStack(alignment: .leading, spacing: 10) {
                header(points)
                if points.count >= 2 {
                    Button(action: onOpen) { chart(points, average) }
                        .buttonStyle(Pressable())
                        .accessibilityLabel(spoken(points))
                        .accessibilityHint("Opens Progress")
                } else {
                    Text("Fewer than two weigh-ins in the \(range.spoken). Pick a longer range.")
                        .font(.subheadline).foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 90)
                }
                chips
            }
            .albertCard(padding: 14)
        }
    }

    private func header(_ points: [TrendPoint]) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Weight").font(.headline.weight(.bold)).foregroundStyle(Theme.primaryText)
            if let first = points.first, let last = points.last, points.count >= 2 {
                let d = last.value - first.value
                Label("\(oneDecimal(abs(d))) \(unit) since \(first.date.formatted(.dateTime.month(.abbreviated).day()))",
                      systemImage: abs(d) < 0.05 ? "equal" : d < 0 ? "arrow.down.right" : "arrow.up.right")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Theme.chartLine)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
        }
    }

    private func chart(_ points: [TrendPoint], _ average: [TrendPoint]) -> some View {
        let values = points.map(\.value) + (goal.map { [$0] } ?? [])
        let lo = (values.min() ?? 0) - 3, hi = (values.max() ?? 0) + 3
        return Chart {
            ForEach(average, id: \.self) { p in
                AreaMark(x: .value("Date", p.date), yStart: .value("Floor", lo), yEnd: .value("Weight", p.value))
                    .foregroundStyle(LinearGradient(colors: [Theme.chartLine.opacity(0.35), Theme.chartLine.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
            ForEach(points, id: \.self) { p in
                PointMark(x: .value("Date", p.date), y: .value("Weight", p.value))
                    .symbolSize(22)
                    .foregroundStyle(Theme.chartLine.opacity(0.45))
            }
            ForEach(average, id: \.self) { p in
                LineMark(x: .value("Date", p.date), y: .value("Weight", p.value))
                    .foregroundStyle(Theme.chartLine)
                    .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = average.last ?? points.last {
                PointMark(x: .value("Date", last.date), y: .value("Weight", last.value))
                    .symbolSize(110)
                    .foregroundStyle(Theme.chartLine)
            }
            if let goal {
                RuleMark(y: .value("Goal", goal))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .foregroundStyle(Theme.secondaryText)
                    .annotation(position: .top, alignment: .leading) {
                        Text("goal \(oneDecimal(goal))").font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                    }
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4])).foregroundStyle(Theme.hairline)
                AxisValueLabel().foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(height: 120)
        .contentShape(Rectangle())
    }

    private var chips: some View {
        HStack(spacing: 8) {
            ForEach(HomeRange.allCases) { r in
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { rangeRaw = r.rawValue }
                } label: {
                    Text(r.rawValue)
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .foregroundStyle(r == range ? Theme.onPopBlue : Theme.primaryText)
                        .background(r == range ? Theme.chartLine : Theme.well, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(r.spoken)
                .accessibilityAddTraits(r == range ? .isSelected : [])
            }
        }
    }

    private func spoken(_ points: [TrendPoint]) -> String {
        guard let first = points.first, let last = points.last else { return "Weight chart" }
        return "Weight chart, \(range.spoken), \(points.count) weigh-ins, from \(oneDecimal(first.value)) to \(oneDecimal(last.value)) \(unit == "lb" ? "pounds" : "kilograms")"
    }
}

// MARK: Small tiles

struct HomeBodyTiles: View {
    let onOpen: () -> Void
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]
    @Query(sort: \BodyMeasurement.takenAt, order: .reverse) private var measurements: [BodyMeasurement]
    @AppStorage(BodyPrefs.show(.muscle)) private var showMuscle = true
    @AppStorage(BodyPrefs.show(.bodyFat)) private var showFat = true
    @AppStorage(BodyPrefs.goal(.weight)) private var weightGoal = ""
    @AppStorage(BodyPrefs.goal(.muscle)) private var muscleGoal = ""
    @AppStorage(BodyPrefs.goal(.bodyFat)) private var fatGoal = ""
    @Environment(AppClock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Tile: Identifiable {
        let id: String
        let title: String
        let value: String
        let unit: String
        let line: String
        let symbol: String?
        let color: Color
    }

    private func glance(_ m: BodyMetric) -> WeightGlance? {
        let list = measurements.filter { $0.kindRaw == m.measurementKind }.prefix(2)
            .map { WeightGlance.Entry(date: $0.takenAt, value: $0.value, unit: $0.unit) }
        return WeightGlance.make(Array(list), goal: BodyPrefs.goalValue(m))
    }

    private func tile(_ m: BodyMetric, _ g: WeightGlance, color: Color) -> Tile {
        let line: String, symbol: String?
        switch g.change {
        case .first: line = relativeDay(g.takenAt, now: clock.now); symbol = nil
        case .same: line = "Same"; symbol = "equal"
        case .down(let d, _): line = "\(d)\(g.unit == "%" ? "" : " ")\(g.unit)"; symbol = "arrow.down.right"
        case .up(let d, _): line = "\(d)\(g.unit == "%" ? "" : " ")\(g.unit)"; symbol = "arrow.up.right"
        }
        return Tile(id: m.rawValue, title: m.title, value: g.value, unit: g.unit, line: line, symbol: symbol, color: color)
    }

    private var tiles: [Tile] {
        _ = (weightGoal, muscleGoal, fatGoal)
        var out: [Tile] = []
        if showFat, let g = glance(.bodyFat) { out.append(tile(.bodyFat, g, color: Theme.popGold)) }
        if showMuscle, let g = glance(.muscle) { out.append(tile(.muscle, g, color: Theme.popPurple)) }
        let w = WeightGlance.make(weights.prefix(2).map { .init(date: $0.takenAt, value: $0.value, unit: $0.unit) },
                                  goal: BodyPrefs.goalValue(.weight))
        if let w, let d = w.toGoal {
            out.append(Tile(id: "goal", title: "Goal", value: d, unit: w.unit, line: "\(w.unit) from goal", symbol: nil, color: Theme.chartLine))
        } else if let w, w.atGoal {
            out.append(Tile(id: "goal", title: "Goal", value: "0", unit: w.unit, line: "At your goal", symbol: nil, color: Theme.chartLine))
        }
        return out
    }

    var body: some View {
        let list = tiles
        if !list.isEmpty {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            Button(action: onOpen) {
                layout {
                    ForEach(list) { t in
                        VStack(spacing: 6) {
                            Text(t.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.secondaryText)
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(t.value).font(.system(.title, design: .rounded, weight: .heavy)).monospacedDigit()
                                    .foregroundStyle(Theme.primaryText)
                                if t.unit == "%" { Text("%").font(.headline.weight(.bold)).foregroundStyle(Theme.primaryText) }
                            }
                            .lineLimit(1).minimumScaleFactor(0.6)
                            Group {
                                if let s = t.symbol { Label(t.line, systemImage: s) } else { Text(t.line) }
                            }
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(t.color)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16).padding(.horizontal, 8)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
                        .overlay(alignment: .top) {
                            Capsule().fill(t.color).frame(width: 28, height: 3).padding(.top, 7)
                        }
                        .overlay(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                            .strokeBorder(Theme.hairline, lineWidth: 1))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .buttonStyle(Pressable())
            .accessibilityHint("Opens Progress")
        }
    }
}
