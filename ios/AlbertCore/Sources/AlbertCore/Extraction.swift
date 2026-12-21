import Foundation

// Turning recognised text from an attached document into *proposals*.
//
// This file only finds numbers next to labels the person would recognise
// ("Weight", "Percent Body Fat") and a date. It never judges a value, never
// compares it with a reference range, and never writes anything. The app
// shows every proposal for review; nothing is saved without a tap.

public enum ExtractedKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case weight
    case bodyFatPercent
    case skeletalMuscleMass
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .weight: "Weight"
        case .bodyFatPercent: "Body fat"
        case .skeletalMuscleMass: "Skeletal muscle mass"
        }
    }
}

/// One value ALBERT thinks it saw, with the exact text it came from.
public struct ExtractedCandidate: Equatable, Sendable, Identifiable {
    public var kind: ExtractedKind
    /// Decimal string as printed, e.g. "264.0".
    public var value: String
    /// "lb", "kg" or "%".
    public var unit: String
    /// The recognised line(s) the value was read from, shown to the person.
    public var sourceText: String
    /// How sure the text recogniser was about those lines, 0…1 (1 for text
    /// read straight from a PDF). Shown only as "clear" or "check carefully".
    public var confidence: Double = 1
    public var id: String { kind.rawValue }

    /// Below this, the review screen asks the person to compare with the original.
    public static let checkCarefullyBelow = 0.5
    public var needsCareCheck: Bool { confidence < Self.checkCarefullyBelow }
}

/// One line of recognised text and how sure the recogniser was.
public struct RecognizedLine: Equatable, Sendable {
    public var text: String
    public var confidence: Double
    public init(_ text: String, confidence: Double = 1) { self.text = text; self.confidence = confidence }
}

public struct ExtractionResult: Equatable, Sendable {
    /// Mean recogniser confidence over every line read, 0…1; nil when nothing was read.
    public var overallConfidence: Double? = nil
    public var candidates: [ExtractedCandidate]
    /// A date printed on the document, if one was found.
    public var date: LocalDay?
    /// The line the date came from.
    public var dateSource: String?
}

public enum DocumentExtractor {
    /// Below this mean recogniser confidence, the review screen says parts
    /// were hard to read.
    public static let lowConfidenceBelow = 0.6

    /// `lines` are recognised text lines in reading order.
    public static func extract(lines raw: [String]) -> ExtractionResult {
        extract(recognized: raw.map { RecognizedLine($0) })
    }

    public static func extract(recognized raw: [RecognizedLine]) -> ExtractionResult {
        let kept = raw.map { RecognizedLine($0.text.trimmingCharacters(in: .whitespaces), confidence: $0.confidence) }
            .filter { !$0.text.isEmpty }
        let lines = kept.map(\.text)
        var found: [ExtractedCandidate] = []

        func lower(_ s: String) -> String { s.lowercased() }

        // Labels, most specific first, with words that disqualify a line.
        let rules: [(ExtractedKind, [String], [String])] = [
            (.bodyFatPercent, ["percent body fat", "body fat %", "body fat percentage", "body fat percent", "pbf",
                               "total body fat %", "total body % fat", "total % fat", "% body fat", "total body fat percent"],
             ["android", "gynoid", "trunk", "arms", "legs", "region"]),
            (.skeletalMuscleMass, ["skeletal muscle mass", "smm"], []),
            (.weight, ["weight", "body weight"], ["lean", "fat", "muscle", "ideal", "target", "control", "dry", "goal"]),
        ]

        for (kind, labels, excluded) in rules where !found.contains(where: { $0.kind == kind }) {
            for (i, line) in lines.enumerated() {
                let l = lower(line)
                guard labels.contains(where: { l.contains($0) }) else { continue }
                if excluded.contains(where: { l.contains($0) }) { continue }
                // The number is on the label line, or on the next line (screens
                // and printouts often put it underneath).
                let window = [line] + (i + 1 < lines.count ? [lines[i + 1]] : [])
                for (offset, text) in window.enumerated() {
                    // Skip the label's own digits in "(%)" or "(lb)".
                    guard let number = firstNumber(in: offset == 0 ? afterLabel(text, labels: labels) : text) else { continue }
                    let unit = unitFor(kind, label: line, value: text)
                    guard plausible(kind, number, unit: unit) else { continue }
                    let source = offset == 0 ? line : "\(line) / \(text)"
                    let confidence = min(kept[i].confidence, kept[i + offset].confidence)
                    found.append(ExtractedCandidate(kind: kind, value: number, unit: unit, sourceText: source,
                                                    confidence: confidence))
                    break
                }
                if found.contains(where: { $0.kind == kind }) { break }
            }
        }

        let (date, dateLine) = firstDate(in: lines)
        let ordered = ExtractedKind.allCases.compactMap { k in found.first { $0.kind == k } }
        let overall = kept.isEmpty ? nil : kept.map(\.confidence).reduce(0, +) / Double(kept.count)
        return ExtractionResult(overallConfidence: overall, candidates: ordered, date: date, dateSource: dateLine)
    }

    // MARK: Numbers and units

    static func afterLabel(_ line: String, labels: [String]) -> String {
        let l = line.lowercased()
        for label in labels {
            if let r = l.range(of: label) {
                let tail = String(line[r.upperBound...])
                // Drop a unit bracket such as "(lb)" or "(%)".
                return tail.replacingOccurrences(of: #"^\s*\([^)]*\)"#, with: "", options: .regularExpression)
            }
        }
        return line
    }

    static func firstNumber(in s: String) -> String? {
        guard let r = s.range(of: #"\d{1,4}(?:[.,]\d{1,2})?"#, options: .regularExpression) else { return nil }
        return String(s[r]).replacingOccurrences(of: ",", with: ".")
    }

    static func unitFor(_ kind: ExtractedKind, label: String, value: String) -> String {
        if kind == .bodyFatPercent { return "%" }
        let both = (label + " " + value).lowercased()
        if both.range(of: #"\bkg\b|\(kg\)"#, options: .regularExpression) != nil { return "kg" }
        return "lb"
    }

    /// Only rejects what cannot be a reading at all (OCR noise). It is not a
    /// judgement about the person.
    static func plausible(_ kind: ExtractedKind, _ value: String, unit: String) -> Bool {
        guard let v = Double(value) else { return false }
        switch kind {
        case .weight: return unit == "kg" ? (20...400).contains(v) : (40...900).contains(v)
        case .bodyFatPercent: return (1...80).contains(v)
        case .skeletalMuscleMass: return unit == "kg" ? (5...150).contains(v) : (10...330).contains(v)
        }
    }

    // MARK: Dates

    static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func firstDate(in lines: [String]) -> (LocalDay?, String?) {
        for line in lines {
            if let d = date(in: line) { return (d, line) }
        }
        return (nil, nil)
    }

    /// 2026-07-16, 07/16/2026, 7/16/26, Jul 16, 2026, July 16 2026, 16 Jul 2026.
    static func date(in line: String) -> LocalDay? {
        let l = line.lowercased()
        func valid(_ y: Int, _ m: Int, _ d: Int) -> LocalDay? {
            guard (2000...2100).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
            return LocalDay(y, m, d)
        }
        func groups(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)) else { return nil }
            return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: l).map { String(l[$0]) } }
        }
        if let g = groups(#"\b([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})\b"#), g.count == 3,
           let d = valid(Int(g[0])!, Int(g[1])!, Int(g[2])!) { return d }
        if let g = groups(#"\b([0-9]{1,2})/([0-9]{1,2})/([0-9]{2,4})\b"#), g.count == 3 {
            var y = Int(g[2])!; if y < 100 { y += 2000 }
            // US order, as printed by US labs and devices.
            if let d = valid(y, Int(g[0])!, Int(g[1])!) { return d }
        }
        let monthAlt = months.joined(separator: "|")
        if let g = groups(#"\b("# + monthAlt + #")[a-z]*\.?\s+([0-9]{1,2}),?\s+([0-9]{4})\b"#), g.count == 3,
           let m = months.firstIndex(of: g[0]), let d = valid(Int(g[2])!, m + 1, Int(g[1])!) { return d }
        if let g = groups(#"\b([0-9]{1,2})\s+("# + monthAlt + #")[a-z]*\.?\s+([0-9]{4})\b"#), g.count == 3,
           let m = months.firstIndex(of: g[1]), let d = valid(Int(g[2])!, m + 1, Int(g[0])!) { return d }
        return nil
    }
}

extension DocumentExtractor {
    /// Combines two readings of the same document (for example the original
    /// photo and a contrast-enhanced copy): for each kind, the value read with
    /// higher confidence wins; the first reading's date is kept if it has one.
    /// Each value still carries the exact text it came from.
    public static func merge(_ a: ExtractionResult, _ b: ExtractionResult) -> ExtractionResult {
        var byKind: [ExtractedKind: ExtractedCandidate] = [:]
        for c in a.candidates + b.candidates {
            if let existing = byKind[c.kind], existing.confidence >= c.confidence { continue }
            byKind[c.kind] = c
        }
        let overall = [a.overallConfidence, b.overallConfidence].compactMap { $0 }.max()
        return ExtractionResult(overallConfidence: overall,
                                candidates: ExtractedKind.allCases.compactMap { byKind[$0] },
                                date: a.date ?? b.date, dateSource: a.date != nil ? a.dateSource : b.dateSource)
    }

    /// Kinds this reader looks for that were not found.
    public static func missing(_ r: ExtractionResult) -> [ExtractedKind] {
        ExtractedKind.allCases.filter { k in !r.candidates.contains { $0.kind == k } }
    }

    /// Whether a second, enhanced pass is worth running: something is missing
    /// or something was hard to read.
    public static func wantsSecondPass(_ r: ExtractionResult) -> Bool {
        !missing(r).isEmpty || r.candidates.contains(where: \.needsCareCheck)
            || (r.overallConfidence ?? 0) < lowConfidenceBelow
    }
}
