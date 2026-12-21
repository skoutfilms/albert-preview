import Foundation

/// A file of past body readings the person already has: a spreadsheet they
/// kept, or numbers copied out of a scale's or scanner's own app. One reading
/// per row:
///
///     date,time,kind,value,unit,device
///     2025-03-01,08:30,weight,180.4,lb,Smart scale
///     2025-03-01,,bodyFatPercent,22.5,%,Smart scale
///
/// `time` and `device` are optional columns. ALBERT reads the rows as written
/// and checks only what it must: a real date that is not in the future, a
/// kind it can keep, a unit that kind is printed in, and a number. It never
/// says whether a value is high or low, and nothing here is added to the
/// record; the person ticks each reading first.
public enum ReadingsFile {
    /// What a row measures: one of the scan readings ALBERT reads from
    /// documents, or a body-composition marker from `LabCatalog`.
    public enum Kind: Hashable, Sendable {
        case body(ExtractedKind)
        case marker(LabMarker)

        public var title: String {
            switch self {
            case .body(let k): k.title
            case .marker(let m): m.name
            }
        }

        /// Stable key: the ExtractedKind raw value or the marker ID.
        public var key: String {
            switch self {
            case .body(let k): k.rawValue
            case .marker(let m): m.id
            }
        }

        public var units: [String] {
            switch self {
            case .body(.bodyFatPercent): ["%"]
            case .body: ["lb", "kg"]
            case .marker(let m): m.units
            }
        }

        /// Only rejects what cannot be a reading (a typo), never a judgment.
        var possible: ClosedRange<Double> {
            switch self {
            case .body(.weight): 0...1500
            case .body(.bodyFatPercent): 0...100
            case .body(.skeletalMuscleMass): 0...900
            case .marker(let m): m.possible
            }
        }

        /// Every kind a file can name.
        public static var all: [Kind] {
            ExtractedKind.allCases.map(Kind.body)
                + LabCatalog.markers.filter { $0.group == .bodyComposition }.map(Kind.marker)
        }

        /// "bodyFatPercent", "Body fat", "visceral fat level", "visceralFatLevel" all match.
        public static func named(_ text: String) -> Kind? {
            let n = squash(text)
            guard !n.isEmpty else { return nil }
            return all.first { squash($0.key) == n || squash($0.title) == n }
        }
    }

    public struct Reading: Identifiable, Equatable, Sendable {
        /// The file line it came from (1-based, header included).
        public let line: Int
        public let day: LocalDay
        /// "08:30" as written, if the file had a time.
        public let hour: Int?
        public let minute: Int?
        public let kind: Kind
        public let value: Decimal
        /// The value as written in the file, e.g. "180.40".
        public let valueText: String
        public let unit: String
        public let device: String
        /// The row exactly as it was in the file.
        public let rowText: String
        public var id: Int { line }
    }

    public struct Problem: Equatable, Sendable, Identifiable {
        public let line: Int
        public let rowText: String
        public let reason: String
        public var id: Int { line }
    }

    public struct Parsed: Equatable, Sendable {
        public var readings: [Reading] = []
        public var problems: [Problem] = []
        /// Set when the file can't be read at all (no header, missing columns).
        public var unreadable: String?
    }

    /// A reading already in the record, for "already in your record".
    public struct Existing: Sendable {
        public let key: String
        public let day: LocalDay
        public let value: Decimal
        public let unit: String
        public init(key: String, day: LocalDay, value: Decimal, unit: String) {
            self.key = key; self.day = day; self.value = value; self.unit = unit
        }
    }

    public static let requiredColumns = ["date", "kind", "value", "unit"]

    public static func parse(_ text: String, today: LocalDay) -> Parsed {
        var out = Parsed()
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        if let first = lines.first, first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }

        // The header is the first line that isn't blank or a # comment.
        guard let headerIndex = lines.firstIndex(where: { !skippable($0) }) else {
            out.unreadable = "The file is empty."
            return out
        }
        let header = fields(lines[headerIndex]).map { squash($0) }
        var column: [String: Int] = [:]
        for (i, name) in header.enumerated() where column[name] == nil { column[name] = i }
        let missing = requiredColumns.filter { column[$0] == nil }
        guard missing.isEmpty else {
            out.unreadable = "The first row needs the columns \(requiredColumns.joined(separator: ", ")). Missing: \(missing.joined(separator: ", "))."
            return out
        }

        var seen: [String: Int] = [:]
        for index in (headerIndex + 1)..<lines.count {
            let raw = lines[index]
            guard !skippable(raw) else { continue }
            let lineNumber = index + 1
            let row = fields(raw)
            func cell(_ name: String) -> String {
                guard let i = column[name], i < row.count else { return "" }
                return row[i].trimmingCharacters(in: .whitespaces)
            }
            func problem(_ reason: String) { out.problems.append(Problem(line: lineNumber, rowText: raw, reason: reason)) }

            guard let day = isoDay(cell("date")) else { problem("The date isn't written as year-month-day, like 2025-03-01."); continue }
            guard day <= today else { problem("The date is after today."); continue }
            var hour: Int?, minute: Int?
            let timeText = cell("time")
            if !timeText.isEmpty {
                guard let t = clock(timeText) else { problem("The time isn't written as hours:minutes, like 08:30."); continue }
                hour = t.0; minute = t.1
            }
            guard let kind = Kind.named(cell("kind")) else {
                problem(cell("kind").isEmpty ? "The kind is blank." : "ALBERT can't keep “\(cell("kind"))” as a body reading.")
                continue
            }
            let valueText = cell("value")
            guard let value = number(valueText), let d = Double(valueText) else { problem("The value isn't a number."); continue }
            guard kind.possible.contains(d), d > 0 else { problem("\(valueText) can't be a \(kind.title.lowercased()) reading."); continue }
            let unitText = cell("unit")
            guard let unit = kind.units.first(where: { $0.lowercased() == unitText.lowercased() }) else {
                problem("\(kind.title) is kept in \(kind.units.joined(separator: " or ")), not “\(unitText)”.")
                continue
            }
            let key = "\(kind.key)|\(day)"
            if let earlier = seen[key] {
                problem("Line \(earlier) already has \(kind.title.lowercased()) for this day.")
                continue
            }
            seen[key] = lineNumber
            out.readings.append(Reading(line: lineNumber, day: day, hour: hour, minute: minute, kind: kind, value: value,
                                        valueText: valueText, unit: unit, device: cell("device"), rowText: raw))
        }
        if out.readings.isEmpty, out.problems.isEmpty { out.unreadable = "The file has a header but no readings." }
        return out
    }

    /// The same kind, day, value and unit is already in the record.
    public static func alreadyRecorded(_ r: Reading, in existing: [Existing]) -> Bool {
        existing.contains { $0.key == r.kind.key && $0.day == r.day && $0.value == r.value && $0.unit == r.unit }
    }

    // MARK: Helpers

    static func squash(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    private static func skippable(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.isEmpty || t.hasPrefix("#") || t.allSatisfy { $0 == "," }
    }

    /// Comma-separated fields; double quotes may wrap a field that holds commas.
    static func fields(_ line: String) -> [String] {
        var out: [String] = [], current = "", quoted = false
        var chars = Array(line)[...]
        while let c = chars.popFirst() {
            if c == "\"" {
                if quoted, chars.first == "\"" { current.append("\""); chars.removeFirst() } else { quoted.toggle() }
            } else if c == ",", !quoted {
                out.append(current); current = ""
            } else {
                current.append(c)
            }
        }
        out.append(current)
        return out
    }

    static func isoDay(_ s: String) -> LocalDay? {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), d >= 1 else { return nil }
        let day = LocalDay(y, m, d)
        // Reject 2025-02-30: a real day survives the trip through a day number.
        return LocalDay(dayNumber: day.dayNumber) == day ? day : nil
    }

    private static func clock(_ s: String) -> (Int, Int)? {
        let parts = s.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
        return (h, m)
    }

    private static func number(_ s: String) -> Decimal? {
        guard !s.isEmpty, s.allSatisfy({ $0.isNumber || $0 == "." }), s.filter({ $0 == "." }).count <= 1 else { return nil }
        return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }
}
