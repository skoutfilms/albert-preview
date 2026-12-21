import Foundation

/// What is coming up across every plan.
public enum Upcoming {
    /// Scheduled occurrences from today onward that have not been confirmed or
    /// skipped, earliest first. Planned days off, paused days, finished plans
    /// and as-needed entries never appear, because they have no occurrences.
    public static func queue(
        plans: [Plan],
        confirmed: Set<String>,
        now: Date,
        horizonDays: Int = 90
    ) -> [Occurrence] {
        plans.flatMap { plan -> [Occurrence] in
            let today = LocalDay(now, in: plan.timeZone)
            return plan.occurrences(from: today, through: today.adding(days: horizonDays))
                .filter { !confirmed.contains($0.id) }
        }
        .sorted { a, b in
            if a.day != b.day { return a.day < b.day }
            let fa = a.fireDate ?? .distantFuture, fb = b.fireDate ?? .distantFuture
            if fa != fb { return fa < fb }
            return a.id < b.id
        }
    }

    /// Scheduled occurrences on recent past days that were never confirmed or
    /// skipped, newest first. These are shown as "not logged", never as an
    /// accusation: the person may simply not have entered them yet. Each past
    /// day is judged by the plan in force that day.
    public static func unanswered(
        histories: [PlanHistory],
        confirmed: Set<String>,
        now: Date,
        lookbackDays: Int = 2,
        trackedFrom: [UUID: LocalDay] = [:]
    ) -> [Occurrence] {
        histories.flatMap { h -> [Occurrence] in
            let today = LocalDay(now, in: h.current.timeZone)
            let first = max(today.adding(days: -lookbackDays), trackedFrom[h.id] ?? today.adding(days: -lookbackDays))
            return h.scheduledDays(from: first, through: today.adding(days: -1)).compactMap { day in
                h.plan(on: day).occurrences(from: day, through: day).first
            }
            .filter { !confirmed.contains($0.id) }
        }
        .sorted { $0.day != $1.day ? $0.day > $1.day : $0.id < $1.id }
    }

    /// As above for plans without revision history.
    public static func unanswered(
        plans: [Plan],
        confirmed: Set<String>,
        now: Date,
        lookbackDays: Int = 2,
        trackedFrom: [UUID: LocalDay] = [:]
    ) -> [Occurrence] {
        plans.flatMap { plan -> [Occurrence] in
            let today = LocalDay(now, in: plan.timeZone)
            // Nothing before the entry was added to ALBERT can be "not logged".
            let first = max(today.adding(days: -lookbackDays), trackedFrom[plan.id] ?? today.adding(days: -lookbackDays))
            return plan.occurrences(from: first, through: today.adding(days: -1))
                .filter { !confirmed.contains($0.id) }
        }
        .sorted { $0.day != $1.day ? $0.day > $1.day : $0.id < $1.id }
    }

    /// Everything on the earliest upcoming day. More than one entry means
    /// several are due together.
    public static func next(plans: [Plan], confirmed: Set<String>, now: Date) -> [Occurrence] {
        let all = queue(plans: plans, confirmed: confirmed, now: now)
        guard let first = all.first else { return [] }
        return all.filter { $0.day == first.day }
    }
}

public struct NumberedRecord<R> {
    /// 1 for the earliest dose by the time it actually happened.
    public let number: Int
    public let record: R
}

/// "Dose #52": a count of confirmed doses for one entry, ordered by when each
/// actually happened. A backdated dose takes its true place, so numbers after
/// it shift; callers keep hold of a record by its stable ID, never its number.
public enum DoseSequence {
    public static func numbered<R>(
        _ records: some Sequence<R>,
        time: (R) -> Date,
        id: (R) -> UUID
    ) -> [NumberedRecord<R>] {
        records
            .sorted { a, b in
                let ta = time(a), tb = time(b)
                return ta != tb ? ta < tb : id(a).uuidString < id(b).uuidString
            }
            .enumerated()
            .map { NumberedRecord(number: $0.offset + 1, record: $0.element) }
    }
}

public enum Backdating {
    /// True when a record was entered on a later local day than it happened.
    public static func isBackdated(eventTime: Date, recordedAt: Date, zone: TimeZone) -> Bool {
        LocalDay(recordedAt, in: zone) > LocalDay(eventTime, in: zone)
    }
}
