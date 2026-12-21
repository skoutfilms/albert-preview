import Foundation

// Body composition: weight, body fat, lean and skeletal muscle mass and
// visceral fat, from every place they can come from, kept apart by source.
//
// Provenance for each reading (no schema change was needed):
//  - source: a confirmed document (its title), entered by hand (with the
//    device the person names, if any), or Apple Health (with the app or
//    device that wrote it). Apple Health readings stay in their own cache
//    and are never written into the record.
//  - method: the device or document it came from, as named.
//  - unit, date: as recorded; shown in the person's unit, never rewritten.
//  - estimate: everything but weight is a device calculation, so labelled.
//  - confirmed: document values exist only after the person ticks them;
//    hand entries are the person's own; Apple Health readings are shown as
//    imported, not confirmed.
// Readings from different sources are never merged into one number.

public enum BodySource: Hashable, Sendable {
    /// Read from an attached file and confirmed by the person.
    case document(title: String)
    /// Typed in, optionally naming the device ("Hume Body Pod").
    case hand(device: String)
    /// Imported from Apple Health; `name` is the app or device that wrote it.
    case appleHealth(name: String)

    /// The filter a reading belongs to: the device or app when known.
    public var label: String {
        switch self {
        case .document: "Documents"
        case .hand(let device): device.isEmpty ? "Entered by hand" : device
        case .appleHealth(let name): name.isEmpty ? "Apple Health" : name
        }
    }

    /// "From “Sample InBody”", "Entered by hand · Hume Body Pod", "Apple Health · Hume Health".
    public var detail: String {
        switch self {
        case .document(let title): "From “\(title)”"
        case .hand(let device): device.isEmpty ? "Entered by hand" : "Entered by hand · \(device)"
        case .appleHealth(let name): name.isEmpty ? "Apple Health" : "Apple Health · \(name)"
        }
    }

    /// Imported readings are shown, not confirmed into the record.
    public var isConfirmed: Bool {
        if case .appleHealth = self { return false }
        return true
    }

    /// The device named in a hand entry's source text: "Entered by hand · Hume Body Pod" → "Hume Body Pod".
    public static func handDevice(from sourceText: String) -> String {
        let prefix = "Entered by hand · "
        return sourceText.hasPrefix(prefix) ? String(sourceText.dropFirst(prefix.count)) : ""
    }
}

/// What the Body Composition screen shows. Weight, body fat % and skeletal
/// muscle mass are the body reader's own kinds (`ExtractedKind`); lean body
/// mass and visceral fat are lab-catalog body-composition values, read from
/// the same printouts or entered by hand.
public enum BodyKind: String, CaseIterable, Sendable, Identifiable {
    case weight, bodyFat, leanMass, muscle, visceralFat
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .weight: "Weight"
        case .bodyFat: "Body fat"
        case .leanMass: "Lean body mass"
        case .muscle: "Skeletal muscle mass"
        case .visceralFat: "Visceral fat"
        }
    }
    /// Weight is measured directly; the rest is each device's own calculation.
    public var isEstimate: Bool { self != .weight }

    public init?(extracted: ExtractedKind) {
        switch extracted {
        case .weight: self = .weight
        case .bodyFatPercent: self = .bodyFat
        case .skeletalMuscleMass: self = .muscle
        }
    }

    public init?(markerID: String) {
        switch markerID {
        case "leanBodyMass": self = .leanMass
        case "visceralFatLevel": self = .visceralFat
        default: return nil
        }
    }

    /// Record measure keys that are device estimates: the body reader's
    /// non-weight kinds and every printed body-composition value except BMI.
    public static let estimateKeys: Set<String> = Set(["bodyFatPercent", "skeletalMuscleMass"]
        + LabCatalog.markers.filter { $0.group == .bodyComposition && $0.id != "bmiPrinted" }.map(\.id))
}

public struct BodyReading: Hashable, Sendable, Identifiable {
    public var id: String
    public var kind: BodyKind
    public var value: Double
    public var unit: String
    public var date: Date
    public var source: BodySource

    public init(id: String, kind: BodyKind, value: Double, unit: String, date: Date, source: BodySource) {
        self.id = id; self.kind = kind; self.value = value; self.unit = unit; self.date = date; self.source = source
    }

    public var isEstimate: Bool { kind.isEstimate }

    /// The two facts shown beside every number, in this order: how it was
    /// obtained (measured or a device estimate), then whether the person
    /// confirmed it into the record or it was imported and only shown.
    public var tags: [BodyTag] {
        [isEstimate ? .estimate : .measured, source.isConfirmed ? .confirmed : .imported]
    }

    /// "18.2 %", "148.6 lb", "level 9".
    public var valueText: String {
        let n = value.formatted(.number.precision(.fractionLength(0...1)))
        switch unit {
        case "%": return "\(n) %"
        case "level", "": return "Level \(n)"
        default: return "\(n) \(unit)"
        }
    }
}

/// A provenance label. Never a verdict: it says how a number was obtained
/// and where it stands in the record, nothing about the number itself.
public enum BodyTag: String, Sendable, CaseIterable {
    case measured, estimate, confirmed, imported
    public var title: String {
        switch self {
        case .measured: "Measured"
        case .estimate: "Estimate"
        case .confirmed: "Confirmed"
        case .imported: "Imported"
        }
    }
    /// For VoiceOver and the legend.
    public var meaning: String {
        switch self {
        case .measured: "Measured directly"
        case .estimate: "The device's own estimate"
        case .confirmed: "Confirmed by you"
        case .imported: "Imported from Apple Health, not confirmed"
        }
    }
}

public enum BodyComposition {
    /// Kinds in the order the screen shows them.
    public static let kinds: [BodyKind] = BodyKind.allCases

    /// Source labels present, for the filter: "All" first, then by name.
    public static func sourceLabels(_ readings: [BodyReading]) -> [String] {
        Array(Set(readings.map(\.source.label))).sorted()
    }

    /// Readings from one source label (nil: all).
    public static func filter(_ readings: [BodyReading], source: String?) -> [BodyReading] {
        guard let source else { return readings }
        return readings.filter { $0.source.label == source }
    }

    /// One reading per kind, source and day: the latest recorded that day.
    /// The same scan synced twice, or typed in after it also arrived from
    /// Apple Health, is the same reading only when the source matches.
    public static func deduplicated(_ readings: [BodyReading], zone: TimeZone) -> [BodyReading] {
        var best: [String: BodyReading] = [:]
        for r in readings {
            let key = "\(r.kind.rawValue)|\(r.source.label)|\(LocalDay(r.date, in: zone))"
            if let old = best[key], old.date >= r.date { continue }
            best[key] = r
        }
        return best.values.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    /// The most recent reading of each kind, in `kinds` order.
    public static func latest(_ readings: [BodyReading]) -> [BodyKind: BodyReading] {
        var out: [BodyKind: BodyReading] = [:]
        for r in readings where (out[r.kind]?.date ?? .distantPast) < r.date { out[r.kind] = r }
        return out
    }

    /// Points for a chart: one kind, from `since`, oldest first, in `unit`.
    public static func series(_ readings: [BodyReading], kind: BodyKind, since: Date, unit: String) -> [BodyReading] {
        readings.filter { $0.kind == kind && $0.date >= since }
            .map { r in
                var c = r
                if r.unit != unit, ["lb", "kg"].contains(r.unit), ["lb", "kg"].contains(unit) {
                    c.value = Trend.convert(r.value, from: r.unit, to: unit); c.unit = unit
                }
                return c
            }
            .filter { $0.unit == unit }
            .sorted { $0.date < $1.date }
    }

    /// True when the readings of a kind come from more than one source, so
    /// a comparison across them mixes methods.
    public static func mixesSources(_ readings: [BodyReading]) -> Bool {
        Set(readings.map(\.source.label)).count > 1
    }
}
