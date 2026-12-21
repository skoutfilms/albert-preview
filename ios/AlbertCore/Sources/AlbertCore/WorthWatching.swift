import Foundation

// Worth watching: one plain fact from the person's own record that they
// might want in front of them, such as weight holding level for four weeks
// or a lab value moving the same way three readings running. Each rule is
// arithmetic, works the same in both directions, and is stated on the
// detail screen. ALBERT never says whether a change is good or bad, and
// never decides how much is "too much": that only comes from a line the
// person sets themselves. See docs/decisions.md, "Worth watching".

/// One reading behind a fact, with where it came from.
public struct WatchReading: Hashable, Sendable {
    public var date: Date
    public var value: Double
    public var unit: String
    /// "Entered by hand", "Apple Health · Withings", "Sample July labs".
    public var source: String
    public init(date: Date, value: Double, unit: String, source: String) {
        self.date = date; self.value = value; self.unit = unit; self.source = source
    }
}

/// Every reading of one lab marker, in any order.
public struct WatchSeries: Sendable {
    public var markerID: String
    public var name: String
    public var readings: [WatchReading]
    public init(markerID: String, name: String, readings: [WatchReading]) {
        self.markerID = markerID; self.name = name; self.readings = readings
    }
}

/// Lines the person draws for themselves. ALBERT never suggests a number.
public struct WatchLines: Codable, Equatable, Sendable {
    /// Weight moving more than this, in either direction, within 7 days.
    public var weightPerWeek: Double?
    /// The unit `weightPerWeek` was set in.
    public var weightUnit: String
    /// A systolic or diastolic reading at or above this.
    public var systolicAtOrAbove: Double?
    public var diastolicAtOrAbove: Double?

    public init(weightPerWeek: Double? = nil, weightUnit: String = "lb",
                systolicAtOrAbove: Double? = nil, diastolicAtOrAbove: Double? = nil) {
        self.weightPerWeek = weightPerWeek; self.weightUnit = weightUnit
        self.systolicAtOrAbove = systolicAtOrAbove; self.diastolicAtOrAbove = diastolicAtOrAbove
    }
    public var isEmpty: Bool { weightPerWeek == nil && systolicAtOrAbove == nil && diastolicAtOrAbove == nil }
}

public struct WatchItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case weightLine, pressureLine, labRun, weightHeld, weightMoved, steps, nights }
    /// Changes whenever the readings behind it change, so a fact set aside
    /// comes back only when there is something new.
    public var id: String
    public var kind: Kind
    public var sentence: String
    /// Shown above the readings on the detail screen.
    public var detailTitle: String
    /// The readings the sentence is computed from, newest first.
    public var readings: [WatchReading]
    /// The rule, in plain words, for the detail screen.
    public var rule: String
    /// Imported from Apple Health rather than entered or confirmed.
    public var imported: Bool
    /// One of the person's own lines.
    public var isLine: Bool { kind == .weightLine || kind == .pressureLine }
}

public enum WorthWatching {
    public static let weightDays = 28
    public static let weightMinimumEntries = 4
    /// Every weigh-in in the 28 days within this band counts as held.
    public static func heldBand(_ unit: String) -> Double { unit == "kg" ? 1 : 2 }
    /// The first and last weeks' averages this far apart counts as moved.
    public static func movedBy(_ unit: String) -> Double { unit == "kg" ? 2 : 4 }
    public static let labRun = 3
    /// A lab run counts only while its latest reading is this recent.
    public static let labRecentDays = 180
    public static let stepsDays = 14
    public static let stepsMinimumDays = 10
    /// Each half's average this many percent apart.
    public static let stepsPercent = 25.0
    public static let nightsWindow = 7
    public static let nightsSame = 5
    /// A pressure reading counts against a line while this recent.
    public static let pressureRecentDays = 90

    public static let heading = "Worth watching"

    /// Everything worth watching right now, the person's own lines first.
    public static func items(weights: [WatchReading], weightUnit: String, labs: [WatchSeries],
                             steps: [(day: LocalDay, count: Double, source: String)],
                             nights: [(day: LocalDay, word: String)],
                             lines: WatchLines, now: Date, zone: TimeZone) -> [WatchItem] {
        let today = LocalDay(now, in: zone)
        func age(_ d: Date) -> Int { today.days(since: LocalDay(d, in: zone)) }
        var out: [WatchItem] = []

        // MARK: The person's own lines
        let byDate = weights.sorted { $0.date > $1.date }
        if let line = lines.weightPerWeek, line > 0 {
            let limit = Trend.convert(line, from: lines.weightUnit, to: weightUnit)
            let week = byDate.filter { age($0.date) <= 6 && age($0.date) >= 0 }
            if let latest = week.first, let first = week.last, week.count >= 2 {
                let change = latest.value - first.value
                if abs(change) > limit {
                    out.append(WatchItem(
                        id: "weightLine|\(stamp(latest.date))|\(stamp(first.date))|\(num(limit))",
                        kind: .weightLine,
                        sentence: "Weight \(change > 0 ? "up" : "down") \(num(abs(change))) \(weightUnit) in 7 days, past the \(num(limit)) \(weightUnit) line you set.",
                        detailTitle: "Weigh-ins in the last 7 days",
                        readings: week,
                        rule: "You asked to see weight moving more than \(num(limit)) \(weightUnit) within 7 days, in either direction. This compares your earliest and latest weigh-ins of the last 7 days. Change or clear the line in Data › Worth watching.",
                        imported: false))
                }
            }
        }
        for (id, label, line) in [("bpSystolic", "Systolic", lines.systolicAtOrAbove),
                                  ("bpDiastolic", "Diastolic", lines.diastolicAtOrAbove)] {
            guard let line, let series = labs.first(where: { $0.markerID == id }),
                  let latest = series.readings.max(by: { $0.date < $1.date }),
                  age(latest.date) <= pressureRecentDays, latest.value >= line else { continue }
            out.append(WatchItem(
                id: "pressureLine|\(id)|\(stamp(latest.date))|\(num(line))",
                kind: .pressureLine,
                sentence: "\(label) blood pressure read \(num(latest.value)) on \(monthDay(latest.date, zone)), at or above the \(num(line)) line you set.",
                detailTitle: series.name,
                readings: series.readings.sorted { $0.date > $1.date }.prefix(6).map { $0 },
                rule: "You asked to see any \(label.lowercased()) reading of \(num(line)) or more. This is your latest one. Change or clear the line in Data › Worth watching.",
                imported: false))
        }

        // MARK: Lab values moving one way
        for series in labs {
            guard let latest = series.readings.max(by: { $0.date < $1.date }),
                  age(latest.date) <= labRecentDays else { continue }
            let same = series.readings.filter { $0.unit == latest.unit }.sorted { $0.date > $1.date }
            guard same.count >= labRun else { continue }
            // Count the run back from the latest reading.
            let up = same[0].value > same[1].value
            var run = 1
            while run < same.count, up ? same[run - 1].value > same[run].value : same[run - 1].value < same[run].value {
                run += 1
            }
            guard run >= labRun else { continue }
            let members = Array(same.prefix(run))
            let path = members.reversed().map { num($0.value) }.joined(separator: " → ")
            out.append(WatchItem(
                id: "labRun|\(series.markerID)|\(stamp(latest.date))|\(run)",
                kind: .labRun,
                sentence: "\(series.name) \(up ? "rose" : "fell") across your last \(run) readings: \(path)\(latest.unit == "%" ? "" : " ")\(latest.unit).",
                detailTitle: series.name,
                readings: members,
                rule: "ALBERT mentions a value that has moved the same way \(labRun) or more readings in a row, with the latest in the last \(labRecentDays) days. Up or down, it says nothing about whether that is good or bad.",
                imported: false))
        }

        // MARK: Weight over 28 days
        let month = byDate.filter { age($0.date) >= 0 && age($0.date) < weightDays }
        if month.count >= weightMinimumEntries, let newest = month.first, let oldest = month.last,
           newest.date.timeIntervalSince(oldest.date) >= 21 * 86_400 {
            let values = month.map(\.value)
            let spread = values.max()! - values.min()!
            let firstWeek = month.filter { LocalDay($0.date, in: zone).days(since: LocalDay(oldest.date, in: zone)) < 7 }
            let lastWeek = month.filter { age($0.date) < 7 }
            let anyImported = month.contains { $0.source.hasPrefix("Apple Health") }
            let key = "\(stamp(newest.date))|\(month.count)"
            if spread <= heldBand(weightUnit) {
                out.append(WatchItem(
                    id: "weightHeld|\(key)", kind: .weightHeld,
                    sentence: "Weight held within \(num(spread)) \(weightUnit) over the last \(weightDays) days · \(month.count) weigh-ins.",
                    detailTitle: "Weigh-ins in the last \(weightDays) days",
                    readings: month,
                    rule: "ALBERT mentions weight when every weigh-in of the last \(weightDays) days sits within \(num(heldBand(weightUnit))) \(weightUnit) of each other, or when the first and last weeks' averages are \(num(movedBy(weightUnit))) \(weightUnit) or more apart. It says nothing about whether either is good.",
                    imported: anyImported))
            } else if !firstWeek.isEmpty, !lastWeek.isEmpty {
                let a = mean(firstWeek.map(\.value)), b = mean(lastWeek.map(\.value))
                if abs(b - a) >= movedBy(weightUnit) {
                    out.append(WatchItem(
                        id: "weightMoved|\(key)", kind: .weightMoved,
                        sentence: "Weight \(b > a ? "up" : "down") \(num(abs(b - a))) \(weightUnit) over the last \(weightDays) days: \(num(a)) → \(num(b)) \(weightUnit), first week to last.",
                        detailTitle: "First week averaged \(num(a)) \(weightUnit) · last week \(num(b)) \(weightUnit)",
                        readings: month,
                        rule: "This compares the average of your weigh-ins in the first 7 days of the last \(weightDays) with the average of the last 7. ALBERT mentions it when they are \(num(movedBy(weightUnit))) \(weightUnit) or more apart, in either direction, and says nothing about whether that is good.",
                        imported: anyImported))
                }
            }
        }

        // MARK: Steps, imported
        let recentSteps = steps.filter { (0..<stepsDays).contains(today.days(since: $0.day)) }
        let earlierSteps = steps.filter { (stepsDays..<(2 * stepsDays)).contains(today.days(since: $0.day)) }
        if recentSteps.count >= stepsMinimumDays, earlierSteps.count >= stepsMinimumDays {
            let a = mean(earlierSteps.map { $0.count }), b = mean(recentSteps.map { $0.count })
            if a > 0, abs(b - a) / a * 100 >= stepsPercent {
                let rows = (recentSteps + earlierSteps).sorted { $0.day > $1.day }.map {
                    WatchReading(date: $0.day.date(hour: 12, minute: 0, in: zone) ?? now, value: $0.count,
                                 unit: "steps", source: "Apple Health · \($0.source)")
                }
                out.append(WatchItem(
                    id: "steps|\(today)|\(Int(b))|\(Int(a))", kind: .steps,
                    sentence: "Daily steps averaged \(count(b)) over the last \(stepsDays) days, against \(count(a)) the \(stepsDays) days before.",
                    detailTitle: "Daily steps, imported from Apple Health",
                    readings: rows,
                    rule: "This compares the average daily steps of the last \(stepsDays) days with the \(stepsDays) days before, each needing at least \(stepsMinimumDays) days of data, rounded to the nearest hundred. ALBERT mentions it when they are \(Int(stepsPercent))% or more apart, in either direction.",
                    imported: true))
            }
        }

        // MARK: Nights, in the person's own words
        let lastNights = nights.filter { !$0.word.isEmpty }.sorted { $0.day > $1.day }.prefix(nightsWindow)
        if lastNights.count == nightsWindow {
            let counts = Dictionary(grouping: lastNights, by: { $0.word }).mapValues { $0.count }
            if let (word, n) = counts.max(by: { $0.value < $1.value }), n >= nightsSame, word != "Usual" {
                out.append(WatchItem(
                    id: "nights|\(lastNights.first!.day)|\(word)|\(n)", kind: .nights,
                    sentence: "\(word) on \(n) of your last \(nightsWindow) nights recorded.",
                    detailTitle: "How the night was, in your words",
                    readings: [],
                    rule: "ALBERT mentions a word you chose for the night when it appears on \(nightsSame) or more of the last \(nightsWindow) nights you recorded. “Usual” is never mentioned.",
                    imported: false))
            }
        }
        return out
    }

    // MARK: Formatting

    static func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }

    /// Up to one decimal, without a trailing ".0".
    public static func num(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }

    /// A whole count with thousands separators: "6,800".
    public static func count(_ v: Double) -> String {
        let n = Int(((v / 100).rounded()) * 100)
        var s = String(abs(n)), out = ""
        while s.count > 3 { out = "," + s.suffix(3) + out; s = String(s.dropLast(3)) }
        return (n < 0 ? "-" : "") + s + out
    }

    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static func monthDay(_ d: Date, _ zone: TimeZone) -> String {
        let day = LocalDay(d, in: zone)
        return "\(months[day.month - 1]) \(day.day)"
    }
    static func stamp(_ d: Date) -> Int { Int(d.timeIntervalSince1970) }
}
