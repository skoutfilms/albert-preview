import Foundation

/// A plan together with its revisions, answering "which plan governed this
/// day?". Every past-day judgement (gaps, the four-week tally, Today's
/// not-logged rows, the week grid) goes through here, so changing a start
/// date, schedule, pause or cycle length never rewrites how earlier days are
/// counted. Built on `PlanTimeline`.
///
/// Days before the first known revision are judged by that first revision,
/// because it describes a plan that had already started. Records made before
/// plan history existed have a single revision, so for them every day is
/// judged by today's plan; callers also stop counting before `trackedFrom`.
public struct PlanHistory: Sendable {
    public struct Revision: Sendable {
        public let effectiveFrom: Date
        public let plan: Plan
        public init(effectiveFrom: Date, plan: Plan) { self.effectiveFrom = effectiveFrom; self.plan = plan }
    }

    /// The plan in force now.
    public let current: Plan
    public let revisions: [Revision]

    public init(current: Plan, revisions: [Revision] = []) {
        self.current = current
        self.revisions = revisions.sorted { $0.effectiveFrom < $1.effectiveFrom }
    }

    public var id: UUID { current.id }

    /// True when only one plan is known, so past days use today's plan.
    public var hasHistory: Bool { revisions.count > 1 }

    /// The earliest start any revision has given. An edit can move the
    /// start; days under earlier revisions still count.
    public var earliestStart: LocalDay {
        revisions.map(\.plan.start).min().map { min($0, current.start) } ?? current.start
    }

    /// The revision governing `day` (judged at local noon in today's zone).
    public func plan(on day: LocalDay) -> Plan {
        guard !revisions.isEmpty, let noon = day.date(hour: 12, minute: 0, in: current.timeZone) else { return current }
        return PlanTimeline.plan(at: noon, revisions: revisions.map { (effectiveFrom: $0.effectiveFrom, plan: $0.plan) }) ?? current
    }

    public func status(on day: LocalDay) -> DayStatus { plan(on: day).status(on: day) }

    public func occurrenceID(on day: LocalDay) -> String { plan(on: day).occurrenceID(on: day) }

    /// Scheduled days in `from…through`, each judged by its own revision.
    public func scheduledDays(from: LocalDay, through: LocalDay) -> [LocalDay] {
        guard from <= through else { return [] }
        var out: [LocalDay] = []
        var day = from
        while day <= through {
            if status(on: day) == .scheduled { out.append(day) }
            day = day.adding(days: 1)
        }
        return out
    }

    /// Which scheduled occurrence an entry at `date` answers.
    ///
    /// Normally the occurrence on the day it happened. When the person
    /// started from a particular scheduled dose (`intended`: a reminder, a
    /// Today row, Next up) and took it a day or two late or early, it stays
    /// that dose, as long as no other scheduled day lies strictly between
    /// the two. So "Sunday's dose, taken Monday" answers Sunday instead of
    /// leaving Sunday looking missed. Never returns an occurrence in `taken`.
    public func occurrenceID(forEventAt date: Date, intended: String? = nil, taken: Set<String> = []) -> String? {
        let eventDay = LocalDay(date, in: current.timeZone)
        if let intended, !taken.contains(intended), let target = ReminderTarget(occurrenceID: intended),
           target.planID == id, status(on: target.day) == .scheduled {
            let lo = min(target.day, eventDay), hi = max(target.day, eventDay)
            let between = lo == hi ? [] : scheduledDays(from: lo.adding(days: 1), through: hi.adding(days: -1))
            if between.isEmpty { return intended }
        }
        guard status(on: eventDay) == .scheduled else { return nil }
        let id = occurrenceID(on: eventDay)
        return taken.contains(id) ? nil : id
    }
}
