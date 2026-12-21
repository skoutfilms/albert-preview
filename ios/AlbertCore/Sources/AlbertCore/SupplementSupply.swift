import Foundation

/// A pause on one supplement or medication ("out of it until the next order").
/// While paused it is not due, and paused days are never counted as skipped
/// or not recorded. Resuming ends the pause on that day.
public struct SupplementPausePeriod: Equatable, Sendable {
    public let from: LocalDay
    /// The day it was resumed, or nil while still paused.
    public let until: LocalDay?
    public init(from: LocalDay, until: LocalDay?) { self.from = from; self.until = until }

    public func covers(_ day: LocalDay) -> Bool {
        from <= day && (until.map { day < $0 } ?? true)
    }

    public static func isPaused(_ day: LocalDay, in periods: [SupplementPausePeriod]) -> Bool {
        periods.contains { $0.covers(day) }
    }
}

/// How much of a bottle (or box, or pack) is left, counted from the person's
/// own entries since they opened it. Arithmetic only: ALBERT never says when
/// or whether to buy more, and never suggests taking more or less.
public enum SupplyCount {
    public struct Entry: Sendable {
        public let amount: Decimal?
        public let unit: String
        public let takenAt: Date
        public init(amount: Decimal?, unit: String, takenAt: Date) {
            self.amount = amount; self.unit = unit; self.takenAt = takenAt
        }
    }

    public struct Result: Equatable, Sendable {
        /// What the bottle held, in its unit.
        public let held: Decimal
        public let unit: String
        /// Added up from entries since it was opened.
        public let used: Decimal
        public var left: Decimal { max(0, held - used) }
        /// Entries counted, and entries since opening that couldn't be (no
        /// amount, or a different unit).
        public let counted: Int
        public let notCounted: Int
        /// The amount logged per day over the last full days (up to 14),
        /// or nil before there is a full day to go by.
        public let perDay: Decimal?
        /// Whole days `left` lasts at `perDay`, or nil.
        public let daysLeft: Int?
    }

    /// Full days of entries the pace is read from, at most.
    public static let paceDays = 14

    public static func count(held: Decimal, unit: String, openedAt: Date, entries: [Entry],
                             now: Date, zone: TimeZone) -> Result {
        let since = entries.filter { $0.takenAt >= openedAt && $0.takenAt <= now }
        let usable = since.filter { $0.amount != nil && sameUnit($0.unit, unit) }
        let used = usable.reduce(Decimal(0)) { $0 + ($1.amount ?? 0) }

        // Pace: full days only (opening day through yesterday, at most the
        // last 14), so a morning's entries don't read as a whole day.
        let today = LocalDay(now, in: zone)
        let opened = LocalDay(openedAt, in: zone)
        let first = max(opened.dayNumber, today.dayNumber - paceDays)
        let fullDays = today.dayNumber - first
        var perDay: Decimal?
        if fullDays >= 1 {
            let inWindow = usable.filter {
                let d = LocalDay($0.takenAt, in: zone).dayNumber
                return d >= first && d < today.dayNumber
            }
            let total = inWindow.reduce(Decimal(0)) { $0 + ($1.amount ?? 0) }
            if total > 0 { perDay = total / Decimal(fullDays) }
        }
        let left = max(0, held - used)
        var daysLeft: Int?
        if let p = perDay, p > 0 {
            daysLeft = Int(truncating: NSDecimalNumber(decimal: left / p).rounding(accordingToBehavior:
                NSDecimalNumberHandler(roundingMode: .down, scale: 0, raiseOnExactness: false, raiseOnOverflow: false,
                                       raiseOnUnderflow: false, raiseOnDivideByZero: false)))
        }
        return Result(held: held, unit: unit, used: used, counted: usable.count,
                      notCounted: since.count - usable.count, perDay: perDay, daysLeft: daysLeft)
    }

    /// "capsule" and "Capsules" are one unit; "mg" and "capsules" are not.
    public static func sameUnit(_ a: String, _ b: String) -> Bool {
        func base(_ u: String) -> String {
            var s = UnitText.display(u.trimmingCharacters(in: .whitespaces)).lowercased()
            if s.count > 2, s.hasSuffix("s") { s.removeLast() }
            return s
        }
        return base(a) == base(b)
    }

    // MARK: Words

    static func amount(_ d: Decimal) -> String {
        let n = NSDecimalNumber(decimal: d).rounding(accordingToBehavior:
            NSDecimalNumberHandler(roundingMode: .plain, scale: 1, raiseOnExactness: false, raiseOnOverflow: false,
                                   raiseOnUnderflow: false, raiseOnDivideByZero: false))
        return n.stringValue
    }

    /// "About 18 capsules left by your entries since Dec 1."
    public static func leftLine(_ r: Result, openedAt: Date, zone: TimeZone) -> String {
        let since = openedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone))
        if r.used > r.held {
            return "Your entries since \(since) add up to \(amount(r.used)) \(r.unit), more than the \(amount(r.held)) it held."
        }
        return "About \(amount(r.left)) \(r.unit) left by your entries since \(since)."
    }

    /// "At the 2 a day you've logged, that's about 9 days." Nil without a pace.
    public static func paceLine(_ r: Result) -> String? {
        guard let p = r.perDay, let d = r.daysLeft, r.left > 0 else { return nil }
        return "At the \(amount(p)) a day you've logged, that's about \(d) \(d == 1 ? "day" : "days")."
    }

    /// "3 entries since then aren't counted: they have no amount or are in another unit."
    public static func notCountedLine(_ r: Result) -> String? {
        guard r.notCounted > 0 else { return nil }
        return "\(r.notCounted) \(r.notCounted == 1 ? "entry" : "entries") since then \(r.notCounted == 1 ? "isn't" : "aren't") counted: no amount, or a different unit than \(r.unit)."
    }

    /// The note the person asked for: shown once the days left reach the
    /// number they chose. Nil when they chose none, or it isn't reached.
    public static func notice(name: String, _ r: Result, noticeAtDays: Int) -> String? {
        guard noticeAtDays > 0 else { return nil }
        if r.left == 0 { return "\(name): none left by your entries." }
        guard let d = r.daysLeft, d <= noticeAtDays else { return nil }
        return "\(name): about \(d) \(d == 1 ? "day" : "days") left by your entries."
    }
}
