import Foundation

/// What happened to each scheduled dose over a window, per entry, counted
/// against the person's own schedule rather than calendar days. A weekly
/// plan has four chances in four weeks, not twenty-eight; a planned day off
/// or a pause is never a chance, and nothing before the entry was added to
/// ALBERT is counted. Each day is judged by the plan in force that day
/// (`PlanHistory`). Counts only: no percentages, no scores.
///
/// Four separate facts about a logged dose, never merged:
/// - **which scheduled dose it answers** (its occurrence),
/// - **when it happened** (event time: on the scheduled day, or not),
/// - **when it was entered** (recorded time: the same day it happened, or later),
/// - **whether it was corrected afterwards** (any correction note).
public enum Opportunities {
    /// How a scheduled occurrence was answered.
    public struct Answer: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case logged, skipped }
        public let kind: Kind
        /// Logged and taken on the scheduled day itself (event time).
        public let takenOnScheduledDay: Bool
        /// Entered on a later calendar day than it happened (recorded time).
        public let enteredLater: Bool
        /// Changed after it was first saved.
        public let corrected: Bool

        public init(kind: Kind, takenOnScheduledDay: Bool = true, enteredLater: Bool = false, corrected: Bool = false) {
            self.kind = kind; self.takenOnScheduledDay = takenOnScheduledDay
            self.enteredLater = enteredLater; self.corrected = corrected
        }

        public static let skipped = Answer(kind: .skipped)

        /// Builds an answer from a record's facts. Days are local to `zone`.
        public static func logged(occurrenceDay: LocalDay, eventTime: Date, recordedAt: Date,
                                  zone: TimeZone, corrected: Bool) -> Answer {
            let taken = LocalDay(eventTime, in: zone)
            return Answer(kind: .logged, takenOnScheduledDay: taken == occurrenceDay,
                          enteredLater: LocalDay(recordedAt, in: zone) > taken, corrected: corrected)
        }

        /// When several records answer one occurrence, the one that says the
        /// most wins: a log over a skip, on-the-day over not, entered the
        /// same day over later.
        var rank: Int {
            guard kind == .logged else { return 1 }
            return 2 + (takenOnScheduledDay ? 2 : 0) + (enteredLater ? 0 : 1)
        }
    }

    public struct Tally: Equatable, Sendable {
        public let planID: UUID
        /// First day counted: the window start, the plan start or the day
        /// the entry was added to ALBERT, whichever is latest.
        public let from: LocalDay
        public var scheduled = 0
        public var logged = 0
        public var skipped = 0
        public var noRecord = 0
        /// Of the logged: taken on another day than scheduled.
        public var takenOnAnotherDay = 0
        /// Of the logged: entered on a later day than it happened.
        public var enteredLater = 0
        /// Of the logged or skipped: corrected afterwards.
        public var corrected = 0
        /// Off-blocks of an on/off cycle, and paused days. Gaps between
        /// weekly or every-N-days doses are not "days off".
        public var daysOff = 0
        public var isAsNeeded = false
        /// Only one plan is known, so earlier days used today's plan.
        public var judgedByCurrentPlanOnly = false

        public var takenOnScheduledDay: Int { logged - takenOnAnotherDay }
    }

    /// Picks the strongest answer per occurrence ID.
    public static func merge(_ answers: [(occurrenceID: String, answer: Answer)]) -> [String: Answer] {
        var out: [String: Answer] = [:]
        for (id, a) in answers where (out[id]?.rank ?? 0) < a.rank { out[id] = a }
        return out
    }

    /// Tallies `from…today`. Today counts only once it has an answer, so a
    /// dose still due later today is never "no record".
    public static func tally(histories: [PlanHistory], answers: [String: Answer], from: LocalDay, today: LocalDay,
                             trackedFrom: [UUID: LocalDay] = [:]) -> [Tally] {
        histories.compactMap { h in
            let start = h.earliestStart
            let first = max(from, start, trackedFrom[h.id] ?? start)
            guard first <= today else { return nil }
            var t = Tally(planID: h.id, from: first)
            t.judgedByCurrentPlanOnly = !h.hasHistory
            if case .asNeeded = h.current.cadence { t.isAsNeeded = true; return t }
            var day = first
            while day <= today {
                let plan = h.plan(on: day)
                switch plan.status(on: day) {
                case .scheduled:
                    let answer = answers[plan.occurrenceID(on: day)]
                    if day == today && answer == nil { break }
                    t.scheduled += 1
                    guard let answer else { t.noRecord += 1; break }
                    if answer.corrected { t.corrected += 1 }
                    switch answer.kind {
                    case .skipped: t.skipped += 1
                    case .logged:
                        t.logged += 1
                        if !answer.takenOnScheduledDay { t.takenOnAnotherDay += 1 }
                        if answer.enteredLater { t.enteredLater += 1 }
                    }
                case .paused:
                    t.daysOff += 1
                case .plannedOff:
                    if case .onOff = plan.cadence { t.daysOff += 1 }
                case .notStarted, .ended, .asNeeded:
                    break
                }
                day = day.adding(days: 1)
            }
            return t
        }
    }

    /// Plans without revision history: every day judged by the given plan.
    public static func tally(plans: [Plan], answers: [String: Answer], from: LocalDay, today: LocalDay,
                             trackedFrom: [UUID: LocalDay] = [:]) -> [Tally] {
        tally(histories: plans.map { PlanHistory(current: $0) }, answers: answers, from: from, today: today,
              trackedFrom: trackedFrom)
    }
}
