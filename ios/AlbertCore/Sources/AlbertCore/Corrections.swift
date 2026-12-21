import Foundation

/// A dose's values at one moment, as the correction history shows them.
public struct CorrectionValues: Equatable, Sendable {
    public var amount: String
    public var unit: String
    public var eventTime: Date
    /// The site's name, or empty when none was recorded.
    public var site: String
    public init(amount: String, unit: String, eventTime: Date, site: String) {
        self.amount = amount; self.unit = unit; self.eventTime = eventTime; self.site = site
    }
}

/// One correction: what the dose said before and after it, and when.
public struct CorrectionStep: Equatable, Sendable {
    public var changedAt: Date
    public var before: CorrectionValues
    public var after: CorrectionValues
    /// Field names that differ: "Amount", "Unit", "When", "Site".
    public var changed: [String] {
        var out: [String] = []
        if Decimal(string: before.amount) != Decimal(string: after.amount) { out.append("Amount") }
        if before.unit != after.unit { out.append("Unit") }
        if before.eventTime != after.eventTime { out.append("When") }
        if before.site != after.site { out.append("Site") }
        return out
    }
}

/// Rebuilds a dose's full history from its stored notes. Each note holds the
/// values immediately before one correction; the values after it are the next
/// note's, or the record as it is now. Nothing is guessed.
public enum CorrectionChain {
    /// Newest first.
    public static func steps(current: CorrectionValues,
                             priors: [(changedAt: Date, values: CorrectionValues)]) -> [CorrectionStep] {
        let ordered = priors.sorted { $0.changedAt < $1.changedAt }
        var steps: [CorrectionStep] = []
        for (i, prior) in ordered.enumerated() {
            let after = i + 1 < ordered.count ? ordered[i + 1].values : current
            steps.append(CorrectionStep(changedAt: prior.changedAt, before: prior.values, after: after))
        }
        return steps.reversed()
    }

    /// What the dose said when it was first recorded, if it was ever corrected.
    public static func original(priors: [(changedAt: Date, values: CorrectionValues)]) -> CorrectionValues? {
        priors.min { $0.changedAt < $1.changedAt }?.values
    }
}
