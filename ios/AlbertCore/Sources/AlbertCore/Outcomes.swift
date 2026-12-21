import Foundation

// How a day went, in the person's own words: sleep and anything they noticed,
// kept beside the daily check-in. Everything is optional. Nothing here is a
// score: the words are the person's, shown back as written, in the order of
// the scale they picked from.

public enum Outcomes {
    /// The person's own words for the night, lightest to deepest.
    public static let sleepQualities = ["Broken", "Usual", "Sound"]

    /// Common things people note. A tap adds the word; anything else is typed.
    public static let noticedTags = [
        "Nausea", "Headache", "Fatigue", "Dizziness", "Injection-site reaction",
        "Heartburn", "Constipation", "Trouble sleeping",
    ]

    /// The separate things in a noted line: "Nausea, mild headache" → two.
    public static func tags(in noted: String) -> [String] {
        noted.split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public static func has(_ tag: String, in noted: String) -> Bool {
        tags(in: noted).contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    /// Adds the tag, or removes it if it is already there. Typed words stay.
    public static func toggling(_ tag: String, in noted: String) -> String {
        var all = tags(in: noted)
        if let i = all.firstIndex(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            all.remove(at: i)
        } else {
            all.append(tag)
        }
        return all.joined(separator: ", ")
    }

    /// Hours typed as "7.5" or "7,5", within a day. Nil when not a number.
    public static func hours(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(t), v >= 0, v <= 24 else { return nil }
        return v
    }

    /// "7.5 h"
    public static func hoursText(_ hours: Double) -> String {
        "\(hours.formatted(.number.precision(.fractionLength(0...2)))) h"
    }

    /// "slept 7.5 h · sleep sound · noted nausea, headache". Empty when nothing was set.
    public static func summary(sleepHours: String, sleepQuality: String, noted: String) -> String {
        var parts: [String] = []
        if let h = hours(sleepHours) { parts.append("slept \(hoursText(h))") }
        if !sleepQuality.isEmpty { parts.append("sleep \(sleepQuality.lowercased())") }
        let n = tags(in: noted)
        if !n.isEmpty { parts.append("noted \(n.joined(separator: ", ").lowercased())") }
        return parts.joined(separator: " · ")
    }
}

// Tape measurements: the distance around a body part, as the person measured
// it. Parts are whatever they call them. Inches and centimetres are both kept
// as entered and converted only for display.

public struct GirthReading: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var part: String
    public var value: Decimal
    public var unit: String
    public var date: Date
    public var note: String

    public init(id: UUID = UUID(), part: String, value: Decimal, unit: String, date: Date, note: String = "") {
        self.id = id; self.part = part; self.value = value; self.unit = unit; self.date = date; self.note = note
    }
}

public struct GirthTile: Hashable, Sendable, Identifiable {
    public var part: String
    public var latest: GirthReading
    public var count: Int
    /// Latest minus first, in the display unit. Nil with a single reading.
    public var change: Decimal?
    public var first: GirthReading?
    public var id: String { part.lowercased() }
}

public enum Girths {
    public static let units = ["in", "cm"]
    public static let commonParts = [
        "Waist", "Chest", "Hips", "Neck", "Shoulders",
        "Left arm", "Right arm", "Left thigh", "Right thigh", "Left calf", "Right calf",
    ]

    /// Trimmed, single-spaced. "  left   arm " → "left arm".
    public static func cleanPart(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func convert(_ value: Decimal, from: String, to: String) -> Decimal {
        guard from != to else { return value }
        let cmPerInch = Decimal(string: "2.54")!
        var raw = from == "in" ? value * cmPerInch : value / cmPerInch
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 2, .plain)
        return rounded
    }

    /// Readings of one part (matched without regard to case), newest first.
    public static func history(_ readings: [GirthReading], part: String) -> [GirthReading] {
        readings.filter { $0.part.caseInsensitiveCompare(part) == .orderedSame }
            .sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
    }

    /// One tile per part, by name. The change is arithmetic only: latest
    /// minus first, both in `unit`.
    public static func tiles(_ readings: [GirthReading], unit: String) -> [GirthTile] {
        var groups: [String: [GirthReading]] = [:]
        for r in readings { groups[r.part.lowercased(), default: []].append(r) }
        return groups.values.compactMap { group -> GirthTile? in
            let sorted = group.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
            guard let first = sorted.first, let latest = sorted.last else { return nil }
            let change = sorted.count > 1
                ? convert(latest.value, from: latest.unit, to: unit) - convert(first.value, from: first.unit, to: unit) : nil
            return GirthTile(part: latest.part, latest: latest, count: sorted.count, change: change,
                             first: sorted.count > 1 ? first : nil)
        }
        .sorted { $0.part.localizedCaseInsensitiveCompare($1.part) == .orderedAscending }
    }

    /// "32.5"
    public static func plain(_ d: Decimal) -> String {
        NSDecimalNumber(decimal: d).doubleValue.formatted(.number.precision(.fractionLength(0...2)))
    }

    /// "+0.5 in", "−1.25 cm", "0 in": the difference as a signed number.
    public static func changeText(_ change: Decimal, unit: String) -> String {
        let sign = change > 0 ? "+" : (change < 0 ? "\u{2212}" : "")
        return "\(sign)\(plain(abs(change))) \(unit)"
    }
}
