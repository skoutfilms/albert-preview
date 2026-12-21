import Foundation

/// What a plan means for one day, in the words a person would use. Shown live
/// while a plan is being entered, so they see that ALBERT has understood it
/// (including a start date weeks ago) before anything is saved.
public enum PlanToday: Equatable, Sendable {
    /// The plan has not begun yet.
    case startsLater(LocalDay)
    /// A dose is scheduled today.
    case dueToday
    /// A planned break in an on/off cycle.
    case dayOff(next: LocalDay?)
    /// Not a dose day (between weekly or every-N-day doses). Not a "rest day".
    case notADoseDay(next: LocalDay?)
    case paused(next: LocalDay?)
    /// The last day has passed.
    case ended(LocalDay)
    case asNeeded

    public static func on(_ day: LocalDay, plan: Plan) -> PlanToday {
        let next = plan.occurrences(from: day.adding(days: 1), through: day.adding(days: 400)).first?.day
        switch plan.status(on: day) {
        case .notStarted: return .startsLater(plan.start)
        case .scheduled: return .dueToday
        case .paused: return .paused(next: next)
        case .ended: return .ended(plan.end ?? day)
        case .asNeeded: return .asNeeded
        case .plannedOff:
            if case .onOff = plan.cadence { return .dayOff(next: next) }
            return .notADoseDay(next: next)
        }
    }
}
