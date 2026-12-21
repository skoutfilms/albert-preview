import Foundation

/// Home's weight readout: the latest weigh-in, how it differs from the one
/// before, and the distance to a goal if the person set one. Facts only:
/// direction is a fact, never a judgment, and no colour or word implies one.
public struct WeightGlance: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        /// Only one weigh-in so far.
        case first
        /// Within 0.05 of the previous one.
        case same(since: Date)
        case down(String, since: Date)
        case up(String, since: Date)
    }

    /// As recorded: "244" or "244.2".
    public var value: String
    public var unit: String
    public var takenAt: Date
    public var change: Change
    /// One decimal, in the latest weigh-in's unit; nil when no goal is set.
    public var toGoal: String?
    public var atGoal = false

    public struct Entry: Sendable {
        public var date: Date
        public var value: Decimal
        public var unit: String
        public init(date: Date, value: Decimal, unit: String) { self.date = date; self.value = value; self.unit = unit }
    }

    /// Nil when nothing has been weighed.
    public static func make(_ entries: [Entry], goal: (value: Decimal, unit: String)? = nil) -> WeightGlance? {
        let sorted = entries.sorted { $0.date > $1.date }
        guard let latest = sorted.first else { return nil }
        let now = NSDecimalNumber(decimal: latest.value).doubleValue
        var change = Change.first
        if let previous = sorted.dropFirst().first {
            let before = Trend.convert(NSDecimalNumber(decimal: previous.value).doubleValue, from: previous.unit, to: latest.unit)
            let delta = now - before
            if abs(delta) < 0.05 { change = .same(since: previous.date) }
            else if delta < 0 { change = .down(one(-delta), since: previous.date) }
            else { change = .up(one(delta), since: previous.date) }
        }
        var glance = WeightGlance(value: NSDecimalNumber(decimal: latest.value).stringValue, unit: latest.unit,
                                  takenAt: latest.date, change: change)
        if let goal {
            let target = Trend.convert(NSDecimalNumber(decimal: goal.value).doubleValue, from: goal.unit, to: latest.unit)
            let distance = abs(now - target)
            if distance < 0.05 { glance.atGoal = true } else { glance.toGoal = one(distance) }
        }
        return glance
    }

    static func one(_ v: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), v) }
}

/// The body numbers Home can show, each optional and each with an optional
/// goal shown only as a distance.
public enum BodyMetric: String, CaseIterable, Sendable, Identifiable {
    case weight, muscle, bodyFat
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .weight: "Weight"
        case .muscle: "Muscle"
        case .bodyFat: "Body fat"
        }
    }
    /// "Skeletal muscle mass", for settings and VoiceOver.
    public var fullName: String {
        switch self {
        case .weight: "Weight"
        case .muscle: "Skeletal muscle mass"
        case .bodyFat: "Body fat"
        }
    }
    public var units: [String] { self == .bodyFat ? ["%"] : ["lb", "kg"] }
    /// The `ExtractedKind` raw value its confirmed measurements use.
    public var measurementKind: String? {
        switch self {
        case .weight: nil
        case .muscle: "skeletalMuscleMass"
        case .bodyFat: "bodyFatPercent"
        }
    }
}
