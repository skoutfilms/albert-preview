import Foundation

/// Pure schedule math. Every answer is derived from the plan and the day asked
/// about, so the same inputs always give the same output and tests can pick
/// any "today" they like.
extension Plan {

    public func status(on day: LocalDay) -> DayStatus {
        if day < start { return .notStarted }
        if let end, day > end { return .ended }
        if pauses.contains(where: { $0.contains(day) }) { return .paused }

        let offset = day.days(since: start)
        switch cadence {
        case .asNeeded:
            return .asNeeded
        case .everyNDays(let n):
            return offset % max(n, 1) == 0 ? .scheduled : .plannedOff
        case .weekdays(let set):
            return set.contains(day.weekday) ? .scheduled : .plannedOff
        case .onOff(let on, let off):
            let cycle = max(on + off, 1)
            return offset % cycle < on ? .scheduled : .plannedOff
        }
    }

    /// `nil` before the start day. After the end day the position keeps
    /// counting, so callers should check `status` first.
    public func position(on day: LocalDay) -> PlanPosition? {
        guard day >= start else { return nil }
        let offset = day.days(since: start)
        let totalDays = end.map { $0.days(since: start) + 1 }

        var dayOfBlock: Int?
        var blockLength: Int?
        var isOnBlock: Bool?
        if case .onOff(let on, let off) = cadence, on + off > 0 {
            let inCycle = offset % (on + off)
            let onBlock = inCycle < on
            isOnBlock = onBlock
            dayOfBlock = onBlock ? inCycle + 1 : inCycle - on + 1
            blockLength = onBlock ? on : off
        }

        return PlanPosition(
            dayOfPlan: offset + 1,
            weekOfPlan: offset / 7 + 1,
            totalDays: totalDays,
            totalWeeks: totalDays.map { ($0 + 6) / 7 },
            dayOfBlock: dayOfBlock,
            blockLength: blockLength,
            isOnBlock: isOnBlock
        )
    }

    /// Scheduled days in the inclusive range, oldest first. Planned off-days,
    /// paused days and days outside the plan produce nothing.
    public func occurrences(from first: LocalDay, through last: LocalDay) -> [Occurrence] {
        let lower = max(first, start)
        let upper = end.map { min(last, $0) } ?? last
        guard lower <= upper else { return [] }

        let zone = timeZone
        var result: [Occurrence] = []
        for n in lower.dayNumber...upper.dayNumber {
            let day = LocalDay(dayNumber: n)
            guard status(on: day) == .scheduled else { continue }
            result.append(Occurrence(
                id: occurrenceID(on: day),
                planID: id,
                day: day,
                fireDate: reminder.flatMap { day.date(hour: $0.hour, minute: $0.minute, in: zone) }
            ))
        }
        return result
    }

    /// The reminders that should be queued with the OS right now: fire dates
    /// after `now`, inside a bounded window, capped at `limit`. Compare this
    /// with what is actually pending after every edit, pause or app reopen.
    public func desiredReminders(after now: Date, windowDays: Int = 14, limit: Int = 20) -> [Occurrence] {
        guard reminder != nil else { return [] }
        let today = LocalDay(now, in: timeZone)
        return occurrences(from: today, through: today.adding(days: windowDays))
            .filter { ($0.fireDate ?? .distantPast) > now }
            .prefix(limit)
            .map { $0 }
    }
}
