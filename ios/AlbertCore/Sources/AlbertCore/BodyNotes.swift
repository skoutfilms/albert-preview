import Foundation

/// Body notes: an optional, private log of water, bowel movements and
/// discomfort the person wants to remember. A memory aid, not a diary:
/// no goals, no ranges, no counts that break, no verdicts. See
/// docs/decisions.md, "Body notes".
public enum BodyNotes {
    public static let title = "Body notes"

    // MARK: Water

    public static let waterUnits = ["oz", "ml"]
    /// US fluid ounce.
    static let mlPerOunce = 29.5735295625

    /// ounces where the person measures in US units, millilitres elsewhere.
    public static func defaultWaterUnit(usesMetric: Bool) -> String { usesMetric ? "ml" : "oz" }

    public static func convertWater(_ value: Double, from: String, to: String) -> Double {
        guard from != to else { return value }
        return from == "oz" ? value * mlPerOunce : value / mlPerOunce
    }

    /// The one-tap amounts, in the unit shown.
    public static func quickAdds(_ unit: String) -> [Double] { unit == "ml" ? [250, 500] : [8, 16] }

    /// "24 oz", "8.5 oz", "750 ml", "1,250 ml".
    public static func waterText(_ value: Double, _ unit: String) -> String {
        let rounded = unit == "ml" ? value.rounded() : (value * 10).rounded() / 10
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        f.maximumFractionDigits = unit == "ml" ? 0 : 1
        return "\(f.string(from: NSNumber(value: rounded)) ?? "\(rounded)") \(unit)"
    }

    /// Everything added on one local day, in the unit shown.
    public static func waterTotal(_ entries: [(date: Date, amount: Double, unit: String)], on day: LocalDay,
                                  zone: TimeZone, in unit: String) -> Double {
        entries.filter { LocalDay($0.date, in: zone) == day }
            .reduce(0) { $0 + convertWater($1.amount, from: $1.unit, to: unit) }
    }

    /// Reads a typed amount: "12", "12.5", "12,5". Nil when not a positive number.
    public static func amount(_ text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(cleaned), v > 0, v < 100_000 else { return nil }
        return v
    }

    // MARK: Bowel movements

    /// The seven types of the Bristol Stool Form Scale, described plainly.
    /// No type is labelled as better or worse than another.
    public struct StoolType: Hashable, Sendable, Identifiable {
        public let number: Int
        public let label: String
        public var id: Int { number }
        public var title: String { "Type \(number)" }
    }

    public static let stoolTypes: [StoolType] = [
        .init(number: 1, label: "Separate hard lumps"),
        .init(number: 2, label: "Lumpy, sausage-shaped"),
        .init(number: 3, label: "Sausage-shaped, cracked surface"),
        .init(number: 4, label: "Smooth and soft, sausage-shaped"),
        .init(number: 5, label: "Soft pieces with clear edges"),
        .init(number: 6, label: "Mushy, ragged edges"),
        .init(number: 7, label: "Watery, no solid pieces"),
    ]

    public static func stoolType(_ number: Int) -> StoolType? { stoolTypes.first { $0.number == number } }

    /// How it went, in the person's choice of word. "Usual", never "normal".
    public static let eases = ["Easy", "Usual", "Difficult"]

    /// One line for a bowel entry: "Type 4 · Easy", "Logged", "None recorded".
    public static func bowelLine(type: Int, ease: String, isNone: Bool) -> String {
        if isNone { return "None recorded" }
        let parts = [stoolType(type)?.title, ease.isEmpty ? nil : ease].compactMap { $0 }
        return parts.isEmpty ? "Logged" : parts.joined(separator: " · ")
    }

    /// A day's bowel entries in a few words: "2 logged", "None today".
    /// A day with a real entry never reads as "None", whatever else was noted.
    public static func bowelDay(count: Int, noneNoted: Bool) -> String {
        if count > 0 { return "\(count) logged" }
        return noneNoted ? "None today" : "Nothing noted"
    }

    // MARK: Discomfort

    /// Optional, and only ever the person's own word for it.
    public static let severities = ["Mild", "Moderate", "Strong"]

    /// One or more whole local days, first to last.
    public struct DaySpan: Hashable, Sendable {
        public var start: LocalDay
        public var end: LocalDay
        public init(_ start: LocalDay, _ end: LocalDay? = nil) {
            let last = end ?? start
            self.start = min(start, last); self.end = max(start, last)
        }
        public var days: Int { end.days(since: start) + 1 }
        public func contains(_ day: LocalDay) -> Bool { start <= day && day <= end }
    }

    /// Joins notes that overlap or touch into the stretches they make, so
    /// four single-day notes in a row read as one four-day stretch.
    public static func stretches(_ spans: [DaySpan]) -> [DaySpan] {
        var merged: [DaySpan] = []
        for s in spans.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, s.start <= last.end.adding(days: 1) {
                merged[merged.count - 1].end = max(last.end, s.end)
            } else {
                merged.append(s)
            }
        }
        return merged
    }

    /// "Mar 3", "Mar 3 – 6 · 4 days", "Mar 30 – Apr 2 · 4 days",
    /// "Dec 30, 2025 – Jan 2, 2026 · 4 days", "Since Mar 3 · 4 days so far".
    /// `ongoing` is a stretch the person marked as still going, up to today.
    public static func spanText(_ s: DaySpan, ongoing: Bool = false, today: LocalDay) -> String {
        let crossesYear = s.start.year != s.end.year
        let showYear = crossesYear || s.start.year != today.year
        func md(_ d: LocalDay, year: Bool) -> String { "\(monthName(d.month)) \(d.day)" + (year ? ", \(d.year)" : "") }
        let days = "\(s.days) \(s.days == 1 ? "day" : "days")"
        if ongoing { return "Since \(md(s.start, year: showYear)) · \(days) so far" }
        if s.days == 1 { return md(s.start, year: showYear) }
        let end: String
        if crossesYear { end = md(s.end, year: true) }
        else if s.start.month == s.end.month { end = "\(s.end.day)" + (showYear ? ", \(s.end.year)" : "") }
        else { end = md(s.end, year: showYear) }
        return "\(md(s.start, year: crossesYear)) – \(end) · \(days)"
    }

    static func monthName(_ m: Int) -> String {
        ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][max(0, min(11, m - 1))]
    }

    /// Common ones, offered as one-tap names. Only names: no grouping is
    /// stored, nothing says what causes them, and anything can be typed instead.
    public struct CommonGroup: Sendable {
        public let title: String
        /// What the chip shows, and the name it saves.
        public let items: [(chip: String, name: String)]
    }

    public static let common: [CommonGroup] = [
        CommonGroup(title: "Injection site", items: [
            ("Redness", "Injection site redness"), ("Swelling", "Injection site swelling"),
            ("Itching", "Injection site itching"), ("Bruising", "Injection site bruising"),
            ("Pain or tenderness", "Injection site pain or tenderness"), ("Lump", "Injection site lump"),
        ]),
        CommonGroup(title: "Stomach and digestion", items: [
            ("Nausea", "Nausea"), ("Vomiting", "Vomiting"), ("Diarrhea", "Diarrhea"), ("Constipation", "Constipation"),
            ("Abdominal discomfort or cramping", "Abdominal discomfort or cramping"), ("Reduced appetite", "Reduced appetite"),
        ]),
        CommonGroup(title: "General", items: [
            ("Headache", "Headache"), ("Fatigue", "Fatigue"), ("Dizziness", "Dizziness"), ("Flushing", "Flushing"),
            ("Water retention or bloating", "Water retention or bloating"), ("Joint pain", "Joint pain"),
            ("Hand numbness or tingling", "Hand numbness or tingling"),
        ]),
    ]

    /// A short name for a body area: trimmed, single-spaced, first letter
    /// capitalised as typed otherwise ("right knee" → "Right knee").
    public static func issueName(_ raw: String) -> String {
        let words = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = words.first else { return "" }
        return first.uppercased() + words.dropFirst()
    }
}
