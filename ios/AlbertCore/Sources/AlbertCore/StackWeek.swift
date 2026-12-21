import Foundation

/// One day of one plan, as the week grid shows it. Words, not judgements:
/// a scheduled past day with nothing recorded is "no record", never "missed".
public enum WeekCell: Hashable, Sendable {
    /// A dose was recorded on this day.
    case done
    /// The scheduled dose was marked skipped.
    case skipped
    /// Scheduled, in the past, and nothing was recorded.
    case noRecord
    /// Scheduled today and not yet answered.
    case due
    /// Scheduled on a later day.
    case upcoming
    /// A planned break: the off block of an on/off cycle, or a pause.
    case rest
    /// Nothing scheduled: outside the plan, or simply not a dose day (the six
    /// days between weekly doses are not "rest", they are just not dose days).
    case none

    public var label: String {
        switch self {
        case .done: "Logged"
        case .skipped: "Skipped"
        case .noRecord: "No record"
        case .due: "Due"
        case .upcoming: "Scheduled"
        case .rest: "Day off"
        case .none: "Nothing scheduled"
        }
    }
}

/// The whole stack across a week: one row per plan, one column per day.
/// Pure, so every state is testable for any "today".
public enum StackWeek {
    /// Three days back, today, three days ahead: what just happened and what
    /// is coming, with today in the middle.
    public static func days(around today: LocalDay, back: Int = 3, ahead: Int = 3) -> [LocalDay] {
        (-back...ahead).map { today.adding(days: $0) }
    }

    /// - Parameters:
    ///   - answered: occurrence IDs with a record, mapped to whether it was a skip.
    ///   - loggedDays: days with any non-skip record for this plan, including
    ///     unscheduled extras, so a dose taken on an off day still shows.
    public static func cells(plan: Plan, days: [LocalDay], today: LocalDay,
                             answered: [String: Bool], loggedDays: Set<LocalDay>,
                             trackedFrom: LocalDay? = nil, history: PlanHistory? = nil) -> [WeekCell] {
        days.map { day in
            // Past days are judged by the plan in force that day.
            let plan = history?.plan(on: day) ?? plan
            if day <= today, loggedDays.contains(day) { return .done }
            // Before the entry was added to ALBERT there is no record to
            // judge, so a past scheduled day shows as nothing, not a gap.
            let untracked = trackedFrom.map { day < $0 } ?? false
            switch plan.status(on: day) {
            case .scheduled:
                if let isSkip = answered[plan.occurrenceID(on: day)] { return isSkip ? .skipped : .done }
                if day < today { return untracked ? .none : .noRecord }
                return day == today ? .due : .upcoming
            case .paused:
                return .rest
            case .plannedOff:
                if case .onOff = plan.cadence { return .rest }
                return .none
            case .notStarted, .ended, .asNeeded:
                return .none
            }
        }
    }
}
