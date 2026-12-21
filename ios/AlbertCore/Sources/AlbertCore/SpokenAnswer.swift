import Foundation

/// An answer as it is heard: short, calm sentences carrying exactly the
/// facts on screen (value, unit in words, date, source) and nothing else.
/// No encouragement, no judgment, no advice.
public enum SpokenAnswer {
    /// Two sentences per record, so the voice can pause between them:
    /// "Your most recent total testosterone is 640 nanograms per deciliter."
    /// "Collected on October 20, 2026, from Sample October labs."
    /// `spoken: false` gives the same sentences for the screen: units as printed ("ng/dL").
    public static func sentences(_ items: [RecordItem], latest: Bool, zone: TimeZone, spoken: Bool = true) -> [String] {
        let say: (String) -> String = { spoken ? SpokenAnswer.say($0) : $0 }
        // A file is never read out as a value: say nothing is confirmed yet,
        // and name the file that might hold it.
        let values = items.filter { $0.kind != .document }
        if values.isEmpty, let file = items.first(where: { $0.kind == .document }) {
            let when = file.date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: zone))
            return ["Nothing confirmed in your record answers that yet.",
                    "The \(latest ? "most recent" : "first") match is a file, “\(file.title)”, from \(when).",
                    "Find values can read it. Nothing is added until you confirm."]
        }
        // Systolic, diastolic and pulse taken together are one reading:
        // "126 over 78 millimeters of mercury, with a pulse of 71 beats per minute."
        var used = Set<String>()
        var out: [String] = []
        for item in values where !used.contains(item.id) {
            if let reading = bloodPressure(at: item, in: values) {
                reading.parts.forEach { used.insert($0.id) }
                let lead = latest ? "Your most recent blood pressure is" : "Your first blood pressure on record is"
                let pulse = reading.pulse.map { ", with a pulse of \(say($0.display))" } ?? ""
                out.append(spoken ? "\(lead) \(reading.systolic) over \(reading.diastolic) \(say(reading.unit))\(pulse)."
                           : "\(lead) \(reading.systolic)/\(reading.diastolic) \(reading.unit)\(pulse).")
                out.append(dateLine(item, zone: zone))
                continue
            }
            used.insert(item.id)
            out += single(item, latest: latest, zone: zone, spoken: spoken)
        }
        return out
    }

    struct BloodPressureReading {
        var systolic: String, diastolic: String, unit: String
        var pulse: RecordMeasure?
        var parts: [RecordItem]
    }

    /// The reading `item` belongs to, if a systolic and a diastolic share its moment.
    static func bloodPressure(at item: RecordItem, in items: [RecordItem]) -> BloodPressureReading? {
        let keys = ["bpSystolic", "bpDiastolic", "pulse"]
        guard let key = item.measure?.key, keys.contains(key) else { return nil }
        let same = items.filter { $0.date == item.date && keys.contains($0.measure?.key ?? "") }
        guard let sys = same.first(where: { $0.measure?.key == "bpSystolic" })?.measure,
              let dia = same.first(where: { $0.measure?.key == "bpDiastolic" })?.measure else { return nil }
        let plain = { (m: RecordMeasure) in NSDecimalNumber(decimal: m.value).stringValue }
        return BloodPressureReading(systolic: plain(sys), diastolic: plain(dia), unit: sys.unit,
                                    pulse: same.first { $0.measure?.key == "pulse" }?.measure, parts: same)
    }

    static func dateLine(_ item: RecordItem, zone: TimeZone) -> String {
        let when = item.date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: zone))
        let verb = item.kind == .lab ? "Collected on" : "Recorded on"
        let source = item.detail.components(separatedBy: " · ").dropFirst().joined(separator: ", ")
        switch source {
        case "": return "\(verb) \(when)."
        case "entered by hand": return "\(verb) \(when), entered by hand."
        case let s where s.hasPrefix("file deleted"): return "\(verb) \(when), from a file since deleted."
        default: return "\(verb) \(when), from \(source)."
        }
    }

    static func single(_ item: RecordItem, latest: Bool, zone: TimeZone, spoken: Bool = true) -> [String] {
        // A dose or supplement entry: its own name as entered, the amount, where.
        if [.dose, .skip, .supplement].contains(item.kind) {
            let parts = item.detail.components(separatedBy: " · ")
            let amount = spoken ? say(parts.first ?? "") : (parts.first ?? "")
            let site = parts.count > 1 && parts[1] != "site not recorded" ? " in the \(parts[1].lowercased())" : ""
            let noun = item.kind == .supplement ? "entry" : "dose"
            let lead = latest ? "Your most recent \(item.title) \(noun)" : "Your first \(item.title) \(noun)"
            let when = item.date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: zone))
            let first = item.kind == .skip ? "\(lead) was skipped." : "\(lead) was \(amount)\(site)."
            return [first, "Logged on \(when)."]
        }
        let name = (spoken ? speakable(item.title) : item.title).lowercasedFirstIfCommon
        let raw = item.measure?.display ?? (item.detail.components(separatedBy: " · ").first ?? item.detail)
        let value = spoken ? say(raw) : raw
        let lead = latest ? "Your most recent \(name) is \(value)." : "Your first \(name) on record is \(value)."
        return [lead, dateLine(item, zone: zone)]
    }

    /// Units and limit signs as words: "<0.1 ng/mL" → "less than 0.1 nanograms per milliliter".
    public static func say(_ s: String) -> String {
        var out = s
        for (a, b) in units { out = out.replacingOccurrences(of: a, with: b) }
        return out.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// Test names a voice would mispronounce, spelled the way people say them.
    public static func speakable(_ name: String) -> String {
        var out = name
        for (a, b) in names { out = out.replacingOccurrences(of: a, with: b) }
        return out
    }

    static let units: [(String, String)] = [
        ("<", "less than "), (">", "more than "), ("≤", "at most "), ("≥", "at least "),
        ("ng/dL", "nanograms per deciliter"), ("pg/mL", "picograms per milliliter"), ("ng/mL", "nanograms per milliliter"),
        ("mg/dL", "milligrams per deciliter"), ("mIU/mL", "milli-international units per milliliter"),
        ("mIU/L", "milli-international units per liter"), ("uIU/mL", "micro-international units per milliliter"),
        ("nmol/L", "nanomoles per liter"), ("pmol/L", "picomoles per liter"), ("mmol/L", "millimoles per liter"),
        ("mcg/dL", "micrograms per deciliter"), ("g/dL", "grams per deciliter"), ("U/L", "units per liter"),
        ("mL/min/1.73m2", "milliliters per minute"), ("mmHg", "millimeters of mercury"), ("bpm", "beats per minute"),
        ("kg/m²", "kilograms per square meter"), ("Thousand/uL", "thousand per microliter"),
        ("Million/uL", "million per microliter"), ("kcal", "kilocalories"),
        ("mcg", "micrograms"), ("mg", "milligrams"), ("IU", "international units"),
        (" lb", " pounds"), (" kg", " kilograms"), ("%", " percent"),
    ]
    static let names: [(String, String)] = [
        ("HbA1c", "hemoglobin A 1 C"), ("A1c", "A 1 C"), ("IGF-1", "I G F 1"), ("eGFR", "e G F R"), ("SHBG", "S H B G"),
        ("DHEA", "D H E A"), ("TSH", "T S H"), ("PSA", "P S A"), ("HDL", "H D L"), ("LDL", "L D L"), ("FSH", "F S H"),
        ("ALT", "A L T"), ("AST", "A S T"), ("LH", "L H"), ("BMI", "B M I"), ("VAT", "V A T"), ("T4", "T 4"), ("T3", "T 3"),
    ]
}

private extension String {
    /// "Total testosterone" → "total testosterone" inside a sentence; "T S H" stays as it is.
    var lowercasedFirstIfCommon: String {
        guard let first = first, first.isUppercase, dropFirst().first?.isLowercase == true else { return self }
        return first.lowercased() + dropFirst()
    }
}
