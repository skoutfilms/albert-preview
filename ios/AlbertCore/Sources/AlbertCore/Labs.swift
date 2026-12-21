import Foundation

// Reading lab values from a document's text, as *proposals*.
//
// The same rules as body composition: ALBERT finds a number printed next to a
// test name it knows, keeps the exact text it came from, and proposes it.
// It never reads or stores reference ranges or the lab's own high/low flags,
// never judges a value and never writes anything. The person confirms each
// value before it enters the record.
//
// Deterministic on purpose: every proposal can be traced to one printed line,
// the same text always gives the same proposals, and the rules are tested.

public enum LabGroup: String, CaseIterable, Sendable {
    case hormones, thyroid, metabolic, lipids, bloodCount, vitamins, kidneyLiver
    /// Printed on body-composition scans (InBody, DXA) beyond weight, body fat % and muscle.
    case bodyComposition
    /// Readings a person takes or is given: blood pressure, pulse, oxygen.
    case vitals

    /// Where values of this group live in the record.
    public var recordKind: RecordKind {
        switch self {
        case .bodyComposition: .measurement
        case .vitals: .vital
        default: .lab
        }
    }

    public var title: String {
        switch self {
        case .bodyComposition: "Body composition"
        case .vitals: "Vitals"
        case .hormones: "Hormones"
        case .thyroid: "Thyroid"
        case .metabolic: "Metabolic"
        case .lipids: "Lipids"
        case .bloodCount: "Blood count"
        case .vitamins: "Vitamins and iron"
        case .kidneyLiver: "Kidney and liver"
        }
    }
}

/// A test ALBERT can recognise by name. The catalog holds names and units
/// only: no reference ranges, no "optimal" values.
public struct LabMarker: Sendable, Identifiable, Equatable, Hashable {
    public let id: String
    /// How ALBERT shows it: "Total testosterone".
    public let name: String
    public let group: LabGroup
    /// Names as labs print them, normalised (see `LabCatalog.normalise`).
    /// A line must start with one of these.
    public let labels: [String]
    /// Words that, anywhere on the line, mean it is a different test.
    let excluded: [String]
    /// Units labs print for it, most common first.
    public let units: [String]
    /// Only rejects what cannot be a printed result (recognition noise).
    let possible: ClosedRange<Double>
    /// Words a question may use that are not printed names: "blood pressure" for systolic.
    let askedAs: [String]

    init(_ id: String, _ name: String, _ group: LabGroup, labels: [String], excluded: [String] = [],
         units: [String], possible: ClosedRange<Double>, askedAs: [String] = []) {
        self.id = id; self.name = name; self.group = group
        self.labels = labels.map(LabCatalog.normalise); self.excluded = excluded
        self.units = units; self.possible = possible; self.askedAs = askedAs.map(LabCatalog.normalise)
    }

    /// Words a question can use for it, longest first: "free testosterone", "vitamin d".
    public var searchPhrases: [String] {
        Array(Set(labels + askedAs + [LabCatalog.normalise(name)])).sorted { $0.count > $1.count }
    }
}

public enum LabCatalog {
    static let hormoneUnits = ["ng/dL", "nmol/L"]
    static let lipidUnits = ["mg/dL", "mmol/L"]
    static let thousandUnits = ["Thousand/uL", "x10E3/uL", "K/uL", "10^3/uL", "x10^9/L"]

    /// The markers people on peptide and hormone protocols most often have
    /// tested. Others stay in the document; the person can still open it.
    public static let markers: [LabMarker] = [
        .init("testosteroneTotal", "Total testosterone", .hormones,
              labels: ["testosterone total", "total testosterone", "testosterone serum", "testosterone"],
              excluded: ["free", "bioavailable"], units: hormoneUnits, possible: 0...5000),
        .init("testosteroneFree", "Free testosterone", .hormones,
              labels: ["testosterone free", "free testosterone"],
              units: ["pg/mL", "ng/dL", "pmol/L", "nmol/L"], possible: 0...5000),
        .init("testosteroneBioavailable", "Bioavailable testosterone", .hormones,
              labels: ["testosterone bioavailable", "bioavailable testosterone"],
              units: ["ng/dL", "nmol/L"], possible: 0...5000),
        .init("estradiol", "Estradiol", .hormones, labels: ["estradiol", "e2"],
              units: ["pg/mL", "pmol/L"], possible: 0...10000),
        .init("shbg", "SHBG", .hormones, labels: ["sex hormone binding globulin", "shbg"],
              units: ["nmol/L"], possible: 0...1000),
        .init("lh", "LH", .hormones, labels: ["luteinizing hormone", "lh"],
              units: ["mIU/mL", "IU/L"], possible: 0...1000),
        .init("fsh", "FSH", .hormones, labels: ["follicle stimulating hormone", "fsh"],
              units: ["mIU/mL", "IU/L"], possible: 0...1000),
        .init("prolactin", "Prolactin", .hormones, labels: ["prolactin"],
              units: ["ng/mL", "mIU/L"], possible: 0...10000),
        .init("dheaS", "DHEA sulfate", .hormones, labels: ["dhea sulfate", "dhea s", "dhea so4", "dheas"],
              units: ["mcg/dL", "ug/dL", "µg/dL", "umol/L"], possible: 0...5000),
        .init("cortisol", "Cortisol", .hormones, labels: ["cortisol"],
              units: ["mcg/dL", "ug/dL", "µg/dL", "nmol/L"], possible: 0...5000),
        .init("igf1", "IGF-1", .hormones,
              labels: ["igf 1", "igf i", "insulin like growth factor 1", "insulin like growth factor i", "somatomedin c"],
              units: ["ng/mL", "nmol/L"], possible: 0...5000),
        .init("psa", "PSA", .hormones, labels: ["psa total", "psa", "prostate specific antigen", "prostate specific ag"],
              excluded: ["free", "%", "percent"], units: ["ng/mL"], possible: 0...10000),

        .init("tsh", "TSH", .thyroid, labels: ["tsh", "thyroid stimulating hormone"],
              units: ["mIU/L", "uIU/mL", "µIU/mL"], possible: 0...1000),
        .init("freeT4", "Free T4", .thyroid, labels: ["t4 free", "free t4", "thyroxine free", "free thyroxine"],
              units: ["ng/dL", "pmol/L"], possible: 0...500),
        .init("freeT3", "Free T3", .thyroid, labels: ["t3 free", "free t3", "triiodothyronine free"],
              units: ["pg/mL", "pmol/L"], possible: 0...500),

        .init("glucose", "Glucose", .metabolic, labels: ["glucose"], units: lipidUnits, possible: 0...3000),
        .init("hba1c", "Hemoglobin A1c", .metabolic, labels: ["hemoglobin a1c", "hba1c", "a1c", "glycohemoglobin"],
              units: ["%", "mmol/mol"], possible: 0...300),
        .init("insulin", "Insulin", .metabolic, labels: ["insulin"],
              units: ["uIU/mL", "µIU/mL", "mIU/L", "pmol/L"], possible: 0...5000),

        .init("cholesterolTotal", "Total cholesterol", .lipids,
              labels: ["cholesterol total", "total cholesterol", "cholesterol"],
              excluded: ["hdl", "ldl", "ratio"], units: lipidUnits, possible: 0...10000),
        .init("hdl", "HDL cholesterol", .lipids, labels: ["hdl cholesterol", "hdl c", "hdl"],
              units: lipidUnits, possible: 0...10000),
        .init("ldl", "LDL cholesterol", .lipids, labels: ["ldl cholesterol", "ldl c", "ldl"],
              units: lipidUnits, possible: 0...10000),
        .init("triglycerides", "Triglycerides", .lipids, labels: ["triglycerides", "triglyceride"],
              units: lipidUnits, possible: 0...20000),

        .init("hemoglobin", "Hemoglobin", .bloodCount, labels: ["hemoglobin", "hgb"], excluded: ["a1c"],
              units: ["g/dL", "g/L"], possible: 0...300),
        .init("hematocrit", "Hematocrit", .bloodCount, labels: ["hematocrit", "hct"], units: ["%", "L/L"], possible: 0...100),
        .init("wbc", "White blood cells", .bloodCount, labels: ["white blood cell count", "white blood cell", "wbc"],
              units: thousandUnits, possible: 0...1000),
        .init("rbc", "Red blood cells", .bloodCount, labels: ["red blood cell count", "red blood cell", "rbc"],
              units: ["Million/uL", "x10E6/uL", "M/uL", "10^6/uL", "x10^12/L"], possible: 0...30),
        .init("platelets", "Platelets", .bloodCount, labels: ["platelet count", "platelets"],
              units: thousandUnits, possible: 0...10000),

        .init("vitaminD", "Vitamin D, 25-OH", .vitamins,
              labels: ["vitamin d 25 oh total", "vitamin d 25 oh", "vitamin d 25 hydroxy", "25 hydroxyvitamin d",
                       "25 oh vitamin d", "vitamin d"],
              units: ["ng/mL", "nmol/L"], possible: 0...1000),
        .init("vitaminB12", "Vitamin B12", .vitamins, labels: ["vitamin b12", "b12"],
              units: ["pg/mL", "pmol/L"], possible: 0...50000),
        .init("ferritin", "Ferritin", .vitamins, labels: ["ferritin"],
              units: ["ng/mL", "mcg/L", "ug/L"], possible: 0...100000),

        .init("creatinine", "Creatinine", .kidneyLiver, labels: ["creatinine"], excluded: ["ratio", "clearance"],
              units: ["mg/dL", "umol/L", "µmol/L"], possible: 0...5000),
        .init("egfr", "eGFR", .kidneyLiver, labels: ["egfr", "e gfr", "estimated gfr"],
              units: ["mL/min/1.73m2", "mL/min/1.73"], possible: 0...300),
        .init("alt", "ALT", .kidneyLiver, labels: ["alt", "alanine aminotransferase", "sgpt"],
              units: ["U/L", "IU/L"], possible: 0...20000),
        .init("ast", "AST", .kidneyLiver, labels: ["ast", "aspartate aminotransferase", "sgot"],
              units: ["U/L", "IU/L"], possible: 0...20000),

        // Body composition as scans print it. Weight, body fat % and skeletal
        // muscle mass are read by `DocumentExtractor` and are not repeated here.
        .init("bodyFatMass", "Body fat mass", .bodyComposition, labels: ["body fat mass", "fat mass", "total fat mass"],
              excluded: ["android", "gynoid", "trunk", "arms", "legs", "arm", "leg", "%"], units: massUnits, possible: 0...700,
              askedAs: ["body fat"]),
        .init("leanBodyMass", "Lean body mass", .bodyComposition,
              labels: ["lean body mass", "total lean mass", "lean mass", "fat free mass", "lbm"],
              excluded: ["android", "gynoid", "trunk", "arms", "legs", "arm", "leg", "%"], units: massUnits, possible: 0...900),
        .init("totalBodyWater", "Total body water", .bodyComposition, labels: ["total body water", "tbw"],
              units: ["L", "lb", "kg"], possible: 0...400),
        .init("visceralFatLevel", "Visceral fat level", .bodyComposition, labels: ["visceral fat level"],
              units: ["level"], possible: 0...60),
        .init("visceralFat", "Visceral fat (VAT)", .bodyComposition,
              labels: ["visceral adipose tissue", "vat mass", "visceral fat mass", "visceral fat area", "vat area"],
              excluded: ["volume"], units: ["lb", "kg", "g", "cm²", "cm2", "in³"], possible: 0...10000),
        .init("bmr", "Basal metabolic rate", .bodyComposition, labels: ["basal metabolic rate", "bmr"],
              units: ["kcal", "cal"], possible: 0...10000),
        .init("rmr", "Resting metabolic rate", .bodyComposition, labels: ["resting metabolic rate", "rmr"],
              units: ["kcal/day", "kcal", "cal"], possible: 0...10000),
        .init("bmiPrinted", "BMI (as printed)", .bodyComposition, labels: ["bmi", "body mass index"],
              units: ["kg/m²", "kg/m2"], possible: 0...150),
        .init("androidFat", "Android fat %", .bodyComposition, labels: ["android % fat", "android fat %", "android fat"],
              units: ["%"], possible: 0...90),
        .init("gynoidFat", "Gynoid fat %", .bodyComposition, labels: ["gynoid % fat", "gynoid fat %", "gynoid fat"],
              units: ["%"], possible: 0...90),
        .init("boneDensity", "Bone mineral density", .bodyComposition,
              labels: ["total body bmd", "bone mineral density", "total bmd", "bmd"],
              excluded: ["t score", "z score"], units: ["g/cm²", "g/cm2"], possible: 0...5),

        // Vitals. "Blood pressure 128/82" is split into these two by the reader.
        .init("bpSystolic", "Systolic blood pressure", .vitals, labels: ["systolic blood pressure", "systolic", "sbp", "sys"],
              units: ["mmHg"], possible: 40...300, askedAs: ["blood pressure", "bp"]),
        .init("bpDiastolic", "Diastolic blood pressure", .vitals, labels: ["diastolic blood pressure", "diastolic", "dbp", "dia"],
              units: ["mmHg"], possible: 20...200, askedAs: ["blood pressure", "bp"]),
        .init("pulse", "Pulse", .vitals, labels: ["resting heart rate", "heart rate", "pulse", "rhr", "pul"],
              units: ["bpm"], possible: 20...250, askedAs: ["heart rate"]),
        .init("spo2", "Oxygen saturation", .vitals, labels: ["oxygen saturation", "spo2", "o2 sat", "o2 saturation"],
              units: ["%"], possible: 50...100),
    ]

    static let massUnits = ["lb", "kg", "g"]
    /// Other spellings of a unit, read as the catalog's spelling.
    /// Some reports wrap a unit onto another line ("Thousand" / "/uL", "mL/min" / "/1.73m2");
    /// the first half alone is read as the whole unit.
    static let unitAliases: [String: [String]] = [
        // A photo reading often takes the "l" of "lb" for a capital "I".
        "lb": ["lbs", "Ib", "Ibs"], "kg/m²": ["kg/m2"], "cm²": ["cm2"], "g/cm²": ["g/cm2"],
        "Thousand/uL": ["Thousand"], "bpm": ["/min", "beats/min"], "Million/uL": ["Million"], "mL/min/1.73m2": ["mL/min"],
    ]

    /// The tests people ask about most. When a lab report is read, any of
    /// these not found on the pages read are named, so a miss is visible.
    public static let keyMarkerIDs = ["testosteroneTotal", "testosteroneFree", "estradiol", "shbg",
                                      "glucose", "hba1c", "cholesterolTotal", "hdl", "ldl", "triglycerides"]

    static let byID: [String: LabMarker] = Dictionary(markers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    public static func marker(_ id: String) -> LabMarker? { byID[id] }

    /// Lowercase, punctuation to spaces, single spaces: "TESTOSTERONE, TOTAL, MS" → "testosterone total ms".
    public static func normalise(_ s: String) -> String {
        let mapped = s.lowercased().map { c -> Character in
            c.isLetter || c.isNumber || c == "%" ? c : " "
        }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }

    /// Words that, just before a test name, make it a different test: "NON HDL", "FREE PSA".
    static let blockingWordsBefore: Set<String> = ["non", "free"]

    /// Splits text that holds several rows (PDF text layers often join a
    /// table into one paragraph) at each test name. A name in the middle of
    /// a line counts only when printed in capitals, as lab tables print them;
    /// mixed-case prose ("AST and ALT were…") is left alone.
    public static func segments(of line: String) -> [String] {
        // Normalised characters, each with the index of the original character.
        var chars: [Character] = []
        var origin: [String.Index] = []
        for i in line.indices {
            let c = line[i]
            if c.isLetter || c.isNumber || c == "%" {
                chars.append(Character(String(c).lowercased().first.map(String.init) ?? String(c)))
                origin.append(i)
            } else if let last = chars.last, last != " " {
                chars.append(" "); origin.append(i)
            }
        }
        let norm = String(chars)
        guard !norm.isEmpty else { return [line] }
        let labels = markers.flatMap { m in m.labels.map { ($0, m) } }
        var splits: [String.Index] = []
        var p = 0
        var previousWord = ""
        while p < chars.count {
            // Only at the start of a word.
            guard p == 0 || chars[p - 1] == " ", chars[p] != " " else { p += 1; continue }
            let rest = norm.dropFirst(p)
            var best: String?
            for (label, _) in labels where rest.hasPrefix(label) {
                let end = p + label.count
                if end == chars.count || chars[end] == " " {
                    if best == nil || label.count > best!.count { best = label }
                }
            }
            if let label = best {
                let start = origin[p]
                let firstWord = line[start...].prefix { !$0.isWhitespace && $0 != "," && $0 != "-" }
                let capitals = firstWord.filter(\.isLetter).allSatisfy(\.isUppercase)
                // In a table the result follows the name before any ordinary
                // word; in prose ("ALT were not ordered") it does not.
                let afterName = String(line[origin[min(p + label.count, chars.count) - 1]...].dropFirst())
                if p == 0 || (capitals && !blockingWordsBefore.contains(previousWord) && resultBeforeProse(afterName)) {
                    splits.append(start)
                }
                previousWord = String(label.split(separator: " ").last ?? "")
                p += label.count
                continue
            }
            let wordEnd = chars[p...].firstIndex(of: " ") ?? chars.count
            previousWord = String(chars[p..<wordEnd])
            p = wordEnd
        }
        guard !splits.isEmpty else { return [line] }
        var out: [String] = []
        if splits[0] != line.startIndex { out.append(String(line[..<splits[0]])) }
        for (k, start) in splits.enumerated() {
            let end = k + 1 < splits.count ? splits[k + 1] : line.endIndex
            out.append(String(line[start..<end]))
        }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// A result appears before the first lowercase word ("were", "and"; not units like "ng/dL").
    static func resultBeforeProse(_ text: String) -> Bool {
        var cut = text
        if let r = text.range(of: #"(?<!\S)[a-z]{2,}(?=[\s.,;:]|$)"#, options: .regularExpression) {
            cut = String(text[..<r.lowerBound])
        }
        return LabExtractor.firstResult(in: cut) != nil
    }

    /// The marker a printed line names, if it starts with a known test name.
    /// The longest matching name wins, so "Hemoglobin A1c" is never read as
    /// "Hemoglobin" and "Testosterone, Free" never as total testosterone.
    static func marker(startingLine line: String) -> (LabMarker, String)? {
        let n = normalise(line)
        guard !n.isEmpty else { return nil }
        var best: (LabMarker, String)?
        for m in markers {
            for label in m.labels where n == label || n.hasPrefix(label + " ") {
                if best == nil || label.count > best!.1.count { best = (m, label) }
            }
        }
        guard let (m, label) = best else { return nil }
        let words = Set(n.split(separator: " ").map(String.init))
        if m.excluded.contains(where: { words.contains($0) || (($0.count > 1) && n.contains($0)) }) { return nil }
        return (m, label)
    }
}

/// One lab value ALBERT thinks it saw, with the exact text it came from.
public struct LabCandidate: Equatable, Sendable, Identifiable {
    public var marker: LabMarker
    /// The test name as printed: "TESTOSTERONE, TOTAL, MS".
    public var printedName: String
    /// Decimal string as printed, e.g. "512" or "0.4".
    public var value: String
    /// "<", ">", "≤" or "≥" when the lab reported a limit rather than a number; otherwise "".
    public var comparator: String
    /// As printed, in the catalog's spelling; "" when no unit was printed nearby.
    public var unit: String
    public var sourceText: String
    public var confidence: Double = 1
    public var id: String { marker.id }
    public var needsCareCheck: Bool { confidence < ExtractedCandidate.checkCarefullyBelow }
    /// "<0.1 ng/mL", "512 ng/dL".
    public var display: String { LabValueText.display(value: value, comparator: comparator, unit: unit) }
}

public struct LabReading: Equatable, Sendable {
    /// In the order they appear on the document.
    public var candidates: [LabCandidate] = []
    /// The collection date, if one was printed.
    public var date: LocalDay?
    public var dateSource: String?
    /// "Quest Diagnostics", "Labcorp", when the document names one.
    public var provider: String?
    public init(candidates: [LabCandidate] = [], date: LocalDay? = nil, dateSource: String? = nil, provider: String? = nil) {
        self.candidates = candidates; self.date = date; self.dateSource = dateSource; self.provider = provider
    }
}

extension LabReading {
    /// Of the tests people ask about most, those not found here. Only for a
    /// lab report (at least one lab test found); scans and vitals say nothing.
    public var keyMarkersNotFound: [LabMarker] {
        guard candidates.contains(where: { $0.marker.group.recordKind == .lab }) else { return [] }
        let found = Set(candidates.map(\.marker.id))
        return LabCatalog.keyMarkerIDs.filter { !found.contains($0) }.compactMap(LabCatalog.marker)
    }
}

public enum LabValueText {
    public static func display(value: String, comparator: String, unit: String) -> String {
        ["\(comparator)\(value)", unit].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

public enum LabExtractor {
    /// How many lines after a test name its result may appear on (tables are
    /// often read cell by cell).
    static let lookahead = 3

    public static func extract(lines raw: [String]) -> LabReading {
        extract(recognized: raw.map { RecognizedLine($0) })
    }

    public static func extract(recognized raw: [RecognizedLine]) -> LabReading {
        let kept = LabRows.reassemble(raw).flatMap { line in
            LabCatalog.segments(of: line.text).map { RecognizedLine($0, confidence: line.confidence) }
        }
        .map { RecognizedLine($0.text.trimmingCharacters(in: .whitespaces), confidence: $0.confidence) }
        .filter { !$0.text.isEmpty }
        let lines = kept.map(\.text)
        var found: [LabCandidate] = []
        var seen: Set<String> = []

        // A screen that prints the numbers above their labels ("126/78",
        // "71", then "Systolic/Diastolic", "Pulse").
        for c in readingDisplay(in: lines, confidence: kept.map(\.confidence)) where !seen.contains(c.marker.id) {
            found.append(c); seen.insert(c.marker.id)
        }
        for (i, line) in lines.enumerated() {
            // "Blood pressure 128/82 mmHg": one printed reading, two values.
            if let (sys, dia) = bloodPressure(in: line), !seen.contains("bpSystolic") {
                for (id, v) in [("bpSystolic", sys), ("bpDiastolic", dia)] {
                    guard let m = LabCatalog.marker(id) else { continue }
                    found.append(LabCandidate(marker: m, printedName: "Blood pressure", value: v, comparator: "", unit: "mmHg",
                                              sourceText: line, confidence: kept[i].confidence))
                    seen.insert(id)
                }
                continue
            }
            guard let (marker, label) = LabCatalog.marker(startingLine: line), !seen.contains(marker.id) else { continue }
            // The result is after the name on this line, or on one of the next
            // few lines, up to the next test name.
            var window: [(index: Int, text: String)] = [(i, afterLabel(line, label: label))]
            var j = i + 1
            // A sentence of prose ends the window: a kiosk's "between 130 - 139"
            // explanation is never a result.
            while j < lines.count, j <= i + lookahead, LabCatalog.marker(startingLine: lines[j]) == nil, !isProse(lines[j]) {
                window.append((j, lines[j])); j += 1
            }
            for (offset, part) in window.enumerated() {
                guard let (comparator, value) = firstResult(in: part.text),
                      let v = Double(value), marker.possible.contains(v) else { continue }
                // The unit usually follows the value; otherwise it is elsewhere in the row.
                let unit = unitIn(window[offset...].map(\.text).joined(separator: " "), for: marker)
                    ?? unitIn(window.map(\.text).joined(separator: " "), for: marker)
                    // "Android % Fat 30.2": the unit is part of the printed name.
                    ?? unitIn(line, for: marker)
                    // A unitless scale ("Visceral Fat Level 9") has one possible unit.
                    ?? (marker.units == ["level"] ? "level" : "")
                let used = window[0...offset].map { lines[$0.index] }
                found.append(LabCandidate(marker: marker, printedName: printedName(line, label: label),
                                          value: value, comparator: comparator, unit: unit,
                                          sourceText: used.joined(separator: " / "),
                                          confidence: min(kept[i].confidence, kept[part.index].confidence)))
                seen.insert(marker.id)
                break
            }
        }
        // Dates and the lab's name come from the text as read, before rows were rejoined.
        let original = raw.map(\.text)
        let (date, source) = collectionDate(in: original)
        return LabReading(candidates: found, date: date, dateSource: source, provider: provider(in: original))
    }

    /// Two readings of the same document: for each marker the clearer one wins.
    public static func merge(_ a: LabReading, _ b: LabReading) -> LabReading {
        var out = a
        for c in b.candidates {
            if let k = out.candidates.firstIndex(where: { $0.marker == c.marker }) {
                if c.confidence > out.candidates[k].confidence { out.candidates[k] = c }
            } else {
                out.candidates.append(c)
            }
        }
        if out.date == nil { out.date = b.date; out.dateSource = b.dateSource }
        out.provider = out.provider ?? b.provider
        return out
    }

    // MARK: Pieces

    /// The text after the printed test name, found word by word in the original line.
    static func afterLabel(_ line: String, label: String) -> String {
        let lower = line.lowercased()
        var cursor = lower.startIndex
        for word in label.split(separator: " ") {
            guard let r = lower.range(of: word, range: cursor..<lower.endIndex) else { return line }
            cursor = r.upperBound
        }
        // Skip the rest of a word the label ended inside ("TESTOSTERONE," → ",").
        let offset = lower.distance(from: lower.startIndex, to: cursor)
        return String(line[line.index(line.startIndex, offsetBy: offset)...])
    }

    /// The name as printed: the line up to the first result-looking token.
    static func printedName(_ line: String, label: String) -> String {
        let tail = afterLabel(line, label: label)
        let head = String(line.dropLast(tail.count))
        // Keep trailing qualifiers such as ", TOTAL, MS" up to the value.
        if let r = firstResultRange(in: tail) {
            return (head + tail[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ",:")))
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    static let resultPattern = #"(?<!\S)(<=|>=|<|>|≤|≥)?\s?(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?)(?!\S)"#

    static func firstResultRange(in s: String) -> Range<String.Index>? {
        guard let re = try? NSRegularExpression(pattern: resultPattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return Range(m.range, in: s)
    }

    /// The first standalone number, with a "<" or ">" if one is attached.
    /// Numbers inside ranges ("250-1100"), dates, codes ("25-OH") and units
    /// ("1.73m2") are not standalone and are skipped.
    static func firstResult(in s: String) -> (String, String)? {
        guard let re = try? NSRegularExpression(pattern: resultPattern) else { return nil }
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let vr = Range(m.range(at: 2), in: s) else { continue }
            let comp = Range(m.range(at: 1), in: s).map { String(s[$0]) } ?? ""
            // A ">" introducing a range ("> OR = 40") is not a result.
            let after = s[vr.upperBound...].lowercased().trimmingCharacters(in: .whitespaces)
            if !comp.isEmpty, after.hasPrefix("or =") { continue }
            let normalisedComp = ["<=": "≤", ">=": "≥"][comp] ?? comp
            return (normalisedComp, String(s[vr]).replacingOccurrences(of: ",", with: ""))
        }
        return nil
    }

    /// A unit for the marker printed in the text, in the catalog's spelling.
    static func unitIn(_ text: String, for marker: LabMarker) -> String? {
        let lower = text.lowercased()
        var best: (String, String.Index)?
        for unit in marker.units {
          for spelling in [unit] + (LabCatalog.unitAliases[unit] ?? []) {
            let u = spelling.lowercased()
            var from = lower.startIndex
            while let r = lower.range(of: u, range: from..<lower.endIndex) {
                let before = r.lowerBound == lower.startIndex ? nil : lower[lower.index(before: r.lowerBound)]
                let after = r.upperBound == lower.endIndex ? nil : lower[r.upperBound]
                let cleanBefore = before.map { !$0.isLetter } ?? true
                let cleanAfter = u == "%" || (after.map { !$0.isLetter && !$0.isNumber } ?? true)
                if cleanBefore && cleanAfter {
                    if best == nil || r.lowerBound < best!.1 { best = (unit, r.lowerBound) }
                    break
                }
                from = r.upperBound
            }
          }
        }
        return best?.0
    }

    /// Four or more lowercase words: a sentence, not a table cell.
    static func isProse(_ line: String) -> Bool {
        line.split(separator: " ").filter { w in w.count > 1 && w.allSatisfy { $0.isLowercase || $0.isPunctuation } }.count >= 4
    }

    /// Kiosks and home monitors print the reading first and the labels under
    /// it: "126/78" / "71" / "Systolic/Diastolic" / "Pulse". A pair on its own
    /// line counts only with a systolic label within a few lines; a pulse
    /// only as a number on its own line beside it, with a pulse label near.
    static func readingDisplay(in lines: [String], confidence: [Double]) -> [LabCandidate] {
        let pair = #"^\s*(\d{2,3})\s?/\s?(\d{2,3})\s*(mmhg)?\s*$"#
        for (i, line) in lines.enumerated() {
            guard let r = line.range(of: pair, options: [.regularExpression, .caseInsensitive]) else { continue }
            let parts = line[r].lowercased().replacingOccurrences(of: "mmhg", with: "")
                .split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, let s = Double(parts[0]), let d = Double(parts[1]),
                  (40...300).contains(s), (20...200).contains(d), s > d else { continue }
            let near = lines[max(0, i - 3)...min(lines.count - 1, i + 4)].map { $0.lowercased() }
            guard let label = near.first(where: { $0.hasPrefix("sys") || $0.contains("systolic") }) else { continue }
            var out: [LabCandidate] = []
            let source = "\(line.trimmingCharacters(in: .whitespaces)) / \(lines[max(0, i - 3)...min(lines.count - 1, i + 4)].first { $0.lowercased() == label } ?? label)"
            for (id, v) in [("bpSystolic", parts[0]), ("bpDiastolic", parts[1])] {
                guard let m = LabCatalog.marker(id) else { continue }
                out.append(LabCandidate(marker: m, printedName: "Blood pressure", value: v, comparator: "", unit: "mmHg",
                                        sourceText: source, confidence: confidence[i]))
            }
            // The pulse: a lone number just after the pair, with "Pulse" printed nearby.
            if near.contains(where: { $0.hasPrefix("pulse") || $0.hasPrefix("pul ") || $0 == "pul" || $0.contains("heart rate") }),
               i + 1 < lines.count, let p = Double(lines[i + 1].trimmingCharacters(in: .whitespaces)),
               lines[i + 1].trimmingCharacters(in: .whitespaces).allSatisfy(\.isNumber), (20...250).contains(p),
               let m = LabCatalog.marker("pulse") {
                let pulseLabel = lines[max(0, i - 3)...min(lines.count - 1, i + 4)].first { $0.lowercased().hasPrefix("pul") || $0.lowercased().contains("heart rate") } ?? "Pulse"
                out.append(LabCandidate(marker: m, printedName: "Pulse", value: lines[i + 1].trimmingCharacters(in: .whitespaces),
                                        comparator: "", unit: "bpm", sourceText: "\(lines[i + 1].trimmingCharacters(in: .whitespaces)) / \(pulseLabel)",
                                        confidence: confidence[i + 1]))
            }
            return out
        }
        return []
    }

    /// "Blood pressure: 128/82", "BP 128/82 mmHg". Both numbers must be possible readings.
    static func bloodPressure(in line: String) -> (String, String)? {
        let n = line.lowercased()
        guard n.hasPrefix("blood pressure") || n.hasPrefix("bp ") || n.hasPrefix("bp:") else { return nil }
        guard let r = line.range(of: #"(?<![\d.])(\d{2,3})\s?/\s?(\d{2,3})(?![\d.])"#, options: .regularExpression) else { return nil }
        let parts = line[r].split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let s = Double(parts[0]), let d = Double(parts[1]),
              (40...300).contains(s), (20...200).contains(d), s > d else { return nil }
        return (parts[0], parts[1])
    }

    /// The source a body-composition or vitals document names, for searching ("InBody", "DXA").
    static func scanSource(in all: String) -> String? {
        if all.contains("inbody") { return "InBody" }
        if all.contains("dxa") || all.contains("dexa") || all.contains("hologic") || all.contains("lunar") { return "DXA" }
        return nil
    }

    static let skippedDateWords = ["dob", "birth", "report", "receiv", "print", "result", "fax", "phone"]

    /// The collection date: a line that says "collected", else the first
    /// date not on a birth, report or print line.
    static func collectionDate(in lines: [String]) -> (LocalDay?, String?) {
        for (i, line) in lines.enumerated() where line.lowercased().contains("collect") {
            // The date after the word, not a birth date earlier on the same line.
            let lower = line.lowercased()
            if let r = lower.range(of: "collect"),
               let d = DocumentExtractor.date(in: String(line[line.index(line.startIndex, offsetBy: lower.distance(from: lower.startIndex, to: r.lowerBound))...])) {
                return (d, line)
            }
            if let d = DocumentExtractor.date(in: line) { return (d, line) }
            if i + 1 < lines.count, let d = DocumentExtractor.date(in: lines[i + 1]) {
                return (d, "\(line) / \(lines[i + 1])")
            }
        }
        for line in lines {
            let l = line.lowercased()
            if skippedDateWords.contains(where: { l.contains($0) }) { continue }
            if let d = DocumentExtractor.date(in: line) { return (d, line) }
        }
        return (nil, nil)
    }

    static func provider(in lines: [String]) -> String? {
        let all = lines.joined(separator: " ").lowercased()
        if all.contains("quest diagnostics") { return "Quest Diagnostics" }
        if all.contains("labcorp") || all.contains("laboratory corporation of america") { return "Labcorp" }
        return scanSource(in: all)
    }
}

/// Table rows that a PDF or a photo reading split across lines, put back
/// together before values are looked for. Lab printouts wrap long test names
/// inside their cell, so the text comes back as
///
///     WHITE BLOOD CELL
///     COUNT
///     4.8 3.8-10.8 Thousand
///     /uL
///
/// which is rejoined as "WHITE BLOOD CELL COUNT 4.8 3.8-10.8 Thousand/uL".
/// Only lines in capitals with no digits count as pieces of a name, so
/// ordinary text is never merged.
public enum LabRows {
    /// Lab codes and time words printed in their own cell.
    static let codeWords: Set<String> = ["UTC", "AM", "PM", "OW", "CB", "EZ", "FINAL"]
    /// A name piece printed after its value attaches to the value above it.
    static let suffixLimit = 1

    struct Row {
        var name: [String] = []
        var rest: String
        var confidence: Double
        var joined = false
        var suffixes = 0
        var text: String { (name + [rest]).joined(separator: " ") }
    }

    public static func reassemble(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        var out: [Row] = []
        var pending: [RecognizedLine] = []
        func flush() {
            out += pending.map { Row(rest: $0.text, confidence: $0.confidence) }
            pending = []
        }
        for (i, line) in lines.enumerated() {
            let t = line.text.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            // "/uL" finishes a unit cut off at the end of a recent row.
            if t.hasPrefix("/"), !t.contains(" "),
               let k = out.indices.reversed().prefix(4).first(where: { endsWithCutUnit(out[$0].rest) }) {
                out[k].rest += t
                continue
            }
            if isCode(t) { out.append(Row(rest: t, confidence: line.confidence)); continue }
            // "SEX HORMONE BINDING GLOBULIN Collected: 07/16/2026 …" heads a
            // section; the name is kept, the collection stamp is dropped.
            if let r = t.range(of: #"\s+Collected:"#, options: .regularExpression), isHeading(String(t[..<r.lowerBound])) {
                flush()
                out.append(Row(rest: String(t[..<r.lowerBound]), confidence: line.confidence))
                continue
            }
            if isNameFragment(t) {
                let nextIsValue = i + 1 < lines.count && isBareValue(lines[i + 1].text)
                if !nextIsValue, pending.isEmpty, LabCatalog.marker(startingLine: t) == nil,
                   let k = lastRow(out), out[k].joined, out[k].suffixes < suffixLimit {
                    out[k].name.append(t)
                    out[k].suffixes += 1
                } else {
                    pending.append(line)
                }
                continue
            }
            if isBareValue(t) {
                if pending.isEmpty {
                    out.append(Row(rest: t, confidence: line.confidence))
                } else {
                    out.append(Row(name: pending.map { $0.text.trimmingCharacters(in: .whitespaces) }, rest: t,
                                   confidence: min(line.confidence, pending.map(\.confidence).min() ?? 1), joined: true))
                    pending = []
                }
                continue
            }
            // A complete row ("BILIRUBIN, TOTAL 0.6 …") can sit between a
            // wrapped name and its value; anything else ends the wait.
            if !isCompleteRow(t) { flush() }
            out.append(Row(rest: t, confidence: line.confidence))
        }
        flush()
        return out.map { RecognizedLine($0.text, confidence: $0.confidence) }
    }

    /// A test or panel name in capitals: "CBC (INCLUDES DIFF/PLT)", "LH".
    static func isHeading(_ t: String) -> Bool {
        let letters = t.filter(\.isLetter)
        return letters.count >= 2 && t.count <= 60 && !t.contains(":") && !t.contains(where: \.isNumber)
            && letters.allSatisfy(\.isUppercase)
    }

    /// The last row that is not a lab code.
    static func lastRow(_ rows: [Row]) -> Int? {
        rows.indices.reversed().first { !isCode(rows[$0].rest) }
    }

    /// "OW", "UTC", "H": a code or flag in a cell of its own.
    static func isCode(_ t: String) -> Bool {
        let letters = t.filter(\.isLetter)
        return (letters.count <= 2 && !t.contains(where: \.isNumber) && t.count <= 3) || codeWords.contains(t.uppercased())
    }

    /// Part of a test name: capitals, no digits, no colon, short.
    static func isNameFragment(_ t: String) -> Bool {
        let letters = t.filter(\.isLetter)
        guard letters.count >= 3, t.count <= 40, !t.contains(":"), !t.contains(where: \.isNumber) else { return false }
        return letters.allSatisfy(\.isUppercase) && !codeWords.contains(t)
    }

    /// Starts with a result: "15 7-25 mg/dL", "<0.5", "4.8".
    static func isBareValue(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let r = LabExtractor.firstResultRange(in: t) else { return false }
        return r.lowerBound == t.startIndex
    }

    /// A name in capitals followed by a result on the same line.
    static func isCompleteRow(_ t: String) -> Bool {
        guard let first = t.first, first.isLetter, first.isUppercase else { return false }
        return LabExtractor.firstResult(in: t) != nil
    }

    static func endsWithCutUnit(_ t: String) -> Bool {
        let l = t.lowercased()
        return l.hasSuffix("thousand") || l.hasSuffix("million") || l.hasSuffix("/min")
    }
}
