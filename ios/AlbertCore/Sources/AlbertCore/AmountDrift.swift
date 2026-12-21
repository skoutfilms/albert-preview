import Foundation

// "Your last 3 entries were 100 mg. The saved amount is 200 mg."
//
// When what the person logs has settled on one amount that differs from the
// item's saved amount, ALBERT shows both facts and asks which the saved
// amount should be. It never recommends either: the person has already
// chosen what they take, and the question is only whether the saved
// default should match their own entries. Nothing changes until they tap.
// See docs/decisions.md, "Saved amount that no longer matches the entries".

public enum AmountDrift {

    /// One logged entry, as typed.
    public struct Entry: Sendable {
        public var amount: String
        public var unit: String
        public var date: Date
        public init(amount: String, unit: String, date: Date) {
            self.amount = amount; self.unit = unit; self.date = date
        }
    }

    public struct Finding: Equatable, Sendable {
        /// The amount every recent entry holds, as the newest one typed it.
        public var amount: String
        public var unit: String
        /// How many of the newest entries in a row hold it.
        public var count: Int
        /// The oldest entry in that run.
        public var since: Date
        /// "100 mg"
        public var line: String { [amount, UnitText.display(unit)].filter { !$0.isEmpty }.joined(separator: " ") }
        /// A key for "Keep": the same run is not asked about twice.
        public var key: String { "\(Self.number(amount).map { "\($0)" } ?? amount)|\(UnitText.display(unit).lowercased())" }

        static func number(_ text: String) -> Decimal? {
            Decimal(string: text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        }
    }

    /// Entries in a row needed before ALBERT asks.
    public static let run = 3

    /// The newest entries' shared amount, when at least `run` of them in a
    /// row hold one amount and unit, span more than one day, and differ from
    /// the saved amount. Nil otherwise: fewer entries, mixed amounts, an
    /// entry with no amount, or entries that already match.
    public static func check(savedAmount: String, savedUnit: String, entries: [Entry],
                             zone: TimeZone = .current) -> Finding? {
        let newest = entries.sorted { $0.date > $1.date }
        guard let first = newest.first, let value = Finding.number(first.amount), value > 0 else { return nil }
        let unit = UnitText.display(first.unit).lowercased()
        let same = newest.prefix { Finding.number($0.amount) == value && UnitText.display($0.unit).lowercased() == unit }
        guard same.count >= run, let oldest = same.last else { return nil }
        // "The past couple of days", not three entries in one morning.
        guard LocalDay(oldest.date, in: zone) != LocalDay(first.date, in: zone) else { return nil }
        if Finding.number(savedAmount) == value, UnitText.display(savedUnit).lowercased() == unit { return nil }
        return Finding(amount: first.amount.trimmingCharacters(in: .whitespaces), unit: first.unit.trimmingCharacters(in: .whitespaces),
                       count: same.count, since: oldest.date)
    }
}
