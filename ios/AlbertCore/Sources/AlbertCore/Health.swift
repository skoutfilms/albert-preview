import Foundation

/// The kinds of health data ALBERT can read from a connected source.
public enum ObservationKind: String, Codable, Sendable, CaseIterable {
    case weight, steps, workout
    /// Body fat percentage and lean body mass, as a scale wrote them to Apple Health.
    case bodyFat, leanMass
}

/// One record exactly as a source reported it.
public struct SourceSample: Hashable, Codable, Sendable {
    /// The source's own stable ID for this record.
    public var id: String
    public var kind: ObservationKind
    public var start: Date
    public var end: Date
    /// Weight in `unit`; a step count; or a workout's duration in minutes.
    public var value: Double
    public var unit: String
    /// The device or app that recorded it, e.g. "Apple Watch".
    public var sourceName: String
    /// For a workout, the activity name.
    public var detail: String

    public init(id: String, kind: ObservationKind, start: Date, end: Date, value: Double,
                unit: String, sourceName: String, detail: String = "") {
        self.id = id; self.kind = kind; self.start = start; self.end = end
        self.value = value; self.unit = unit; self.sourceName = sourceName; self.detail = detail
    }
}

/// What ALBERT keeps and shows: one weight reading, one day's steps, or one
/// workout session. It always carries where it came from.
public struct HealthRecord: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var kind: ObservationKind
    public var start: Date
    public var end: Date
    public var value: Double
    public var unit: String
    public var sourceName: String
    public var detail: String
    /// The local day it belongs to, fixed when it was imported.
    public var day: LocalDay
    /// Other sources that recorded the same workout session.
    public var alsoRecordedBy: [String]

    public init(id: String, kind: ObservationKind, start: Date, end: Date, value: Double, unit: String,
                sourceName: String, detail: String = "", day: LocalDay, alsoRecordedBy: [String] = []) {
        self.id = id; self.kind = kind; self.start = start; self.end = end; self.value = value
        self.unit = unit; self.sourceName = sourceName; self.detail = detail; self.day = day
        self.alsoRecordedBy = alsoRecordedBy
    }
}

public enum HealthNormalize {
    /// Turns raw source samples into observations.
    ///
    /// - Weight: one observation per sample.
    /// - Steps: one total per local day. Where two sources cover the same
    ///   stretch of time, only the higher-priority source counts for that
    ///   stretch, so a phone and a watch on the same walk are not added together.
    /// - Workouts: two records that overlap by at least half of the shorter one
    ///   are one session, kept from the higher-priority source.
    ///
    /// `sourcePriority` lists source names, most trusted first. Unlisted
    /// sources rank after listed ones, by name.
    public static func observations(from samples: [SourceSample], zone: TimeZone,
                                    sourcePriority: [String]) -> [HealthRecord] {
        func rank(_ name: String) -> Int { sourcePriority.firstIndex(of: name) ?? sourcePriority.count }
        func ordered(_ kind: ObservationKind) -> [SourceSample] {
            samples.filter { $0.kind == kind }.sorted {
                let ra = rank($0.sourceName), rb = rank($1.sourceName)
                if ra != rb { return ra < rb }
                if $0.sourceName != $1.sourceName { return $0.sourceName < $1.sourceName }
                if $0.start != $1.start { return $0.start < $1.start }
                return $0.id < $1.id
            }
        }

        // Point readings (weight, body fat, lean mass) are kept one by one.
        var result: [HealthRecord] = [ObservationKind.weight, .bodyFat, .leanMass].flatMap { kind in
            ordered(kind).map {
                HealthRecord(id: $0.id, kind: kind, start: $0.start, end: $0.end, value: $0.value, unit: $0.unit,
                             sourceName: $0.sourceName, day: LocalDay($0.start, in: zone))
            }
        }

        // Steps.
        var covered: [(Double, Double)] = []
        var totals: [LocalDay: Double] = [:]
        var contributors: [LocalDay: [String]] = [:]
        for s in ordered(.steps) {
            let a = s.start.timeIntervalSince1970, b = max(s.end.timeIntervalSince1970, a)
            var counted = s.value
            if b > a {
                let overlap = covered.reduce(0.0) { $0 + max(0, min(b, $1.1) - max(a, $1.0)) }
                counted = s.value * max(0, (b - a) - overlap) / (b - a)
                covered = merge(covered + [(a, b)])
            }
            guard counted > 0 else { continue }
            let day = LocalDay(s.start, in: zone)
            totals[day, default: 0] += counted
            if !(contributors[day] ?? []).contains(s.sourceName) { contributors[day, default: []].append(s.sourceName) }
        }
        for (day, total) in totals {
            let start = day.date(hour: 0, minute: 0, in: zone) ?? Date(timeIntervalSince1970: 0)
            let end = day.adding(days: 1).date(hour: 0, minute: 0, in: zone) ?? start
            result.append(HealthRecord(id: "steps|\(day)", kind: .steps, start: start, end: end,
                                      value: total.rounded(), unit: "steps",
                                      sourceName: (contributors[day] ?? []).joined(separator: " + "), day: day))
        }

        // Workouts.
        var sessions: [HealthRecord] = []
        for w in ordered(.workout) {
            let match = sessions.firstIndex { s in
                let overlap = min(w.end, s.end).timeIntervalSince(max(w.start, s.start))
                let shorter = min(w.end.timeIntervalSince(w.start), s.end.timeIntervalSince(s.start))
                return shorter > 0 && overlap >= shorter * 0.5
            }
            if let match {
                if w.sourceName != sessions[match].sourceName, !sessions[match].alsoRecordedBy.contains(w.sourceName) {
                    sessions[match].alsoRecordedBy.append(w.sourceName)
                }
            } else {
                sessions.append(HealthRecord(id: w.id, kind: .workout, start: w.start, end: w.end, value: w.value,
                                            unit: w.unit, sourceName: w.sourceName, detail: w.detail,
                                            day: LocalDay(w.start, in: zone)))
            }
        }
        result += sessions
        return result.sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
    }

    private static func merge(_ intervals: [(Double, Double)]) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for i in intervals.sorted(by: { $0.0 < $1.0 }) {
            if let last = out.last, i.0 <= last.1 {
                out[out.count - 1].1 = max(last.1, i.1)
            } else {
                out.append(i)
            }
        }
        return out
    }

    /// True when an imported weight is the same reading as a manual weigh-in:
    /// within ten minutes and a tenth of a unit. The manual entry is the one
    /// kept in totals, because it may carry a photo or note.
    public static func isSameReading(importedAt: Date, importedValue: Double,
                                     manualAt: Date, manualValueInSameUnit: Double) -> Bool {
        abs(importedAt.timeIntervalSince(manualAt)) <= 600 && abs(importedValue - manualValueInSameUnit) <= 0.11
    }
}

public struct ImportResult: Equatable, Codable, Sendable {
    public var added = 0, updated = 0, removed = 0, unchanged = 0
    public init() {}
}

public enum ImportReconcile {
    /// Replaces what is cached for the given kinds inside the window with what
    /// the source reports now. A record the source no longer has is removed; a
    /// record that is the same is left alone, so refreshing twice changes
    /// nothing. Records outside the window, or of other kinds, are untouched.
    public static func apply(existing: [HealthRecord], incoming: [HealthRecord],
                             kinds: Set<ObservationKind>, window: ClosedRange<Date>)
        -> (observations: [HealthRecord], result: ImportResult) {
        func inScope(_ o: HealthRecord) -> Bool { kinds.contains(o.kind) && window.contains(o.start) }
        var result = ImportResult()
        let fresh = incoming.filter(inScope)
        let old = Dictionary(existing.filter(inScope).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let freshIDs = Set(fresh.map(\.id))
        for o in fresh {
            if let before = old[o.id] {
                if before == o { result.unchanged += 1 } else { result.updated += 1 }
            } else {
                result.added += 1
            }
        }
        result.removed = old.keys.filter { !freshIDs.contains($0) }.count
        let kept = existing.filter { !inScope($0) }
        return ((kept + fresh).sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }, result)
    }
}

/// Plain summaries a person can check against the records behind them.
public struct StepsInsight: Equatable, Sendable {
    public var average: Int
    public var daysWithData: Int
    public var daysInRange: Int
    public var from: LocalDay
    public var through: LocalDay
}

public enum HealthInsights {
    /// Average steps over the complete days before today. Today is left out
    /// because it is unfinished. Days with no data are unknown, not zero, so
    /// they are left out of the average and reported as coverage.
    public static func steps(_ observations: [HealthRecord], today: LocalDay, days: Int = 7) -> StepsInsight? {
        let from = today.adding(days: -days), through = today.adding(days: -1)
        let inRange = observations.filter { $0.kind == .steps && $0.day >= from && $0.day <= through }
        guard !inRange.isEmpty else { return nil }
        let total = inRange.reduce(0.0) { $0 + $1.value }
        return StepsInsight(average: Int((total / Double(inRange.count)).rounded()),
                            daysWithData: inRange.count, daysInRange: days, from: from, through: through)
    }

    /// Workout sessions in the last `days` days, including today.
    public static func workouts(_ observations: [HealthRecord], today: LocalDay, days: Int = 7) -> [HealthRecord] {
        let from = today.adding(days: -(days - 1))
        return observations.filter { $0.kind == .workout && $0.day >= from && $0.day <= today }
    }

    /// Whole days since the newest record of a kind, or nil if there is none.
    public static func daysSinceLatest(_ kind: ObservationKind, in observations: [HealthRecord],
                                       today: LocalDay) -> Int? {
        observations.filter { $0.kind == kind }.map(\.day).max().map { today.days(since: $0) }
    }
}

// What ALBERT reads: a quiet look, every 90 days, at what ALBERT is importing
// from Apple Health. iOS never tells an app which categories were allowed,
// so the check lists what ALBERT asked for and what actually arrived, and
// says so plainly. See docs/decisions.md, "What ALBERT reads".

public enum SourceCheck {
    public static let everyDays = 90

    /// Due when importing is on and 90 days have passed since it was turned
    /// on or last looked at. Never in the first 90 days, never while paused.
    public static func isDue(connected: Bool, anyEnabled: Bool, paused: Bool,
                             connectedSince: Date?, lastReviewed: Date?, now: Date) -> Bool {
        guard connected, anyEnabled, !paused, let since = lastReviewed ?? connectedSince else { return false }
        return now.timeIntervalSince(since) >= Double(everyDays) * 86_400
    }

    public struct Line: Equatable, Sendable {
        public let kind: ObservationKind
        /// "14 records in the last 30 days · newest Nov 30", or
        /// "Nothing received in the last 30 days".
        public let detail: String
    }

    /// One line per category ALBERT asks for, in a fixed order, from the
    /// records it holds now.
    public static func lines(enabled: Set<ObservationKind>, records: [HealthRecord], lookbackDays: Int,
                             zone: TimeZone) -> [Line] {
        ObservationKind.allCases.filter(enabled.contains).map { kind in
            let mine = records.filter { $0.kind == kind }
            guard let newest = mine.map(\.start).max() else {
                return Line(kind: kind, detail: "Nothing received in the last \(lookbackDays) days")
            }
            let d = LocalDay(newest, in: zone)
            let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.month - 1]
            return Line(kind: kind, detail: "\(mine.count) \(mine.count == 1 ? "record" : "records") in the last \(lookbackDays) days · newest \(month) \(d.day)")
        }
    }
}
