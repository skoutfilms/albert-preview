import Foundation

extension Plan {
    /// The stable ID of this plan's occurrence on a day, whether or not the
    /// day is scheduled.
    public func occurrenceID(on day: LocalDay) -> String {
        "\(id.uuidString)|\(day)"
    }

    /// Which scheduled occurrence an entry at `date` confirms.
    ///
    /// Returns `nil` when the plan has nothing scheduled that day (an off-day,
    /// a pause, as-needed, outside the plan) or when another entry already
    /// confirms that occurrence. Such an entry is still a valid record; it is
    /// simply an extra one. Call this again whenever an entry's time is
    /// edited, so a backdated entry confirms the day it actually happened.
    public func occurrenceID(forEventAt date: Date, taken: Set<String> = []) -> String? {
        let day = LocalDay(date, in: timeZone)
        guard status(on: day) == .scheduled else { return nil }
        let id = occurrenceID(on: day)
        return taken.contains(id) ? nil : id
    }
}

/// Site history, derived from confirmed entries every time it is asked for.
/// Nothing is cached, so editing, backdating or deleting an entry changes the
/// answer immediately.
public enum SiteLedger {
    /// The most recent record at each site, across every compound.
    /// Records with no site are ignored. Callers pass confirmed entries only:
    /// skipped occurrences and reminders are not site use.
    public static func latestBySite<R>(
        _ records: some Sequence<R>,
        site: (R) -> UUID?,
        time: (R) -> Date
    ) -> [UUID: R] {
        var latest: [UUID: R] = [:]
        for record in records {
            guard let id = site(record) else { continue }
            if let current = latest[id], time(current) >= time(record) { continue }
            latest[id] = record
        }
        return latest
    }
}

/// Which revision of a plan applies to a given moment.
///
/// A plan is revised, never rewritten. A revision applies from the local day it
/// was made onward. Days before the first revision use the first revision,
/// because that revision describes a plan that had already started.
public enum PlanTimeline {
    public static func plan(
        at date: Date,
        revisions: [(effectiveFrom: Date, plan: Plan)]
    ) -> Plan? {
        let sorted = revisions.sorted { $0.effectiveFrom < $1.effectiveFrom }
        guard var chosen = sorted.first?.plan else { return nil }
        for revision in sorted {
            let zone = revision.plan.timeZone
            if LocalDay(revision.effectiveFrom, in: zone) <= LocalDay(date, in: zone) {
                chosen = revision.plan
            }
        }
        return chosen
    }
}
