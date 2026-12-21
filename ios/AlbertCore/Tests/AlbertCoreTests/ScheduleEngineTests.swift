import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let newYork = "America/New_York"

/// The brief's reference plan: 5 on / 2 off, starts Wednesday
/// September 2, 2026, runs eight weeks.
private func fiveOnTwoOff(reminder: ReminderTime? = ReminderTime(hour: 8, minute: 0)) -> Plan {
    let start = LocalDay(2026, 9, 2)
    return Plan(
        name: "Fictional A",
        start: start,
        end: Plan.endDay(start: start, weeks: 8),
        cadence: .onOff(on: 5, off: 2),
        timeZoneID: newYork,
        reminder: reminder
    )
}

@Suite struct LocalDayTests {
    @Test func roundTripsThroughDayNumber() {
        for n in stride(from: -800_000, through: 800_000, by: 997) {
            #expect(LocalDay(dayNumber: n).dayNumber == n)
        }
        #expect(LocalDay(1970, 1, 1).dayNumber == 0)
    }

    @Test func weekdayMatchesKnownDates() {
        #expect(LocalDay(1970, 1, 1).weekday == 5)  // Thursday
        #expect(LocalDay(2026, 9, 2).weekday == 4)  // Wednesday
        #expect(LocalDay(2026, 9, 21).weekday == 2) // Monday
    }

    @Test func leapDayArithmetic() {
        #expect(LocalDay(2028, 2, 28).adding(days: 1) == LocalDay(2028, 2, 29))
        #expect(LocalDay(2028, 2, 28).adding(days: 2) == LocalDay(2028, 3, 1))
        #expect(LocalDay(2027, 2, 28).adding(days: 1) == LocalDay(2027, 3, 1))
    }

    @Test func localDayDependsOnZone() {
        // 03:30 UTC on Sept 18 is still Sept 17 in New York.
        let instant = LocalDay(2026, 9, 18).date(hour: 3, minute: 30, in: .gmt)!
        #expect(LocalDay(instant, in: .gmt) == LocalDay(2026, 9, 18))
        #expect(LocalDay(instant, in: TimeZone(identifier: newYork)!) == LocalDay(2026, 9, 17))
    }
}

@Suite struct ReferencePlanTests {
    let plan = fiveOnTwoOff()

    @Test func joiningSixteenDaysLaterShowsWeekThree() throws {
        let p = try #require(plan.position(on: LocalDay(2026, 9, 18)))
        #expect(p.weekOfPlan == 3)
        #expect(p.totalWeeks == 8)
        #expect(p.dayOfPlan == 17)
        #expect(p.totalDays == 56)
        #expect(p.isOnBlock == true)
        #expect(p.dayOfBlock == 3)
        #expect(p.blockLength == 5)
        #expect(plan.status(on: LocalDay(2026, 9, 18)) == .scheduled)
    }

    @Test func september21IsAPlannedOffDay() throws {
        #expect(plan.status(on: LocalDay(2026, 9, 21)) == .plannedOff)
        let p = try #require(plan.position(on: LocalDay(2026, 9, 21)))
        #expect(p.isOnBlock == false)
        #expect(p.dayOfBlock == 1)
        #expect(p.blockLength == 2)
    }

    @Test func fortyScheduledDaysAndSixteenOff() {
        let all = (0..<56).map { plan.status(on: plan.start.adding(days: $0)) }
        #expect(all.filter { $0 == .scheduled }.count == 40)
        #expect(all.filter { $0 == .plannedOff }.count == 16)
        #expect(plan.occurrences(from: LocalDay(2026, 1, 1), through: LocalDay(2027, 12, 31)).count == 40)
    }

    @Test func endDayIsInclusiveAndDay57HasNothing() {
        #expect(plan.end == LocalDay(2026, 10, 27))
        // Day 56 is the second off-day of week eight, still inside the plan.
        #expect(plan.status(on: LocalDay(2026, 10, 27)) == .plannedOff)
        #expect(plan.status(on: LocalDay(2026, 10, 28)) == .ended)
        #expect(plan.occurrences(from: LocalDay(2026, 10, 28), through: LocalDay(2026, 12, 31)).isEmpty)
        #expect(plan.status(on: LocalDay(2026, 9, 1)) == .notStarted)
        #expect(plan.position(on: LocalDay(2026, 9, 1)) == nil)
    }

    @Test func noReminderIsQueuedPastTheEndDate() {
        let zone = TimeZone(identifier: newYork)!
        // Last scheduled day is Sunday Oct 25 (day 54). Ask just after its reminder.
        let afterLast = LocalDay(2026, 10, 25).date(hour: 8, minute: 1, in: zone)!
        #expect(plan.desiredReminders(after: afterLast, windowDays: 60, limit: 64).isEmpty)

        let dayBefore = LocalDay(2026, 10, 24).date(hour: 9, minute: 0, in: zone)!
        let queued = plan.desiredReminders(after: dayBefore, windowDays: 60, limit: 64)
        #expect(queued.map(\.day) == [LocalDay(2026, 10, 25)])
    }

    @Test func occurrenceIDsAreStable() {
        let a = plan.occurrences(from: LocalDay(2026, 9, 2), through: LocalDay(2026, 9, 8))
        let b = plan.occurrences(from: LocalDay(2026, 9, 2), through: LocalDay(2026, 9, 8))
        #expect(a.map(\.id) == b.map(\.id))
        #expect(a.first?.id == "\(plan.id.uuidString)|2026-09-02")
        #expect(Set(a.map(\.id)).count == a.count)
    }
}

@Suite struct OverlappingPlanTests {
    @Test func weeklyItemIsDueWhileTheOtherPlanIsOff() {
        let first = fiveOnTwoOff()
        let weekly = Plan(
            name: "Fictional B",
            start: LocalDay(2026, 9, 21),
            cadence: .everyNDays(7),
            timeZoneID: newYork
        )
        let day = LocalDay(2026, 9, 21)
        #expect(first.status(on: day) == .plannedOff)
        #expect(weekly.status(on: day) == .scheduled)
        #expect(weekly.status(on: LocalDay(2026, 9, 28)) == .scheduled)
        #expect(weekly.status(on: LocalDay(2026, 9, 24)) == .plannedOff)
        // Editing one plan cannot touch the other: they share no state.
        var edited = weekly
        edited.cadence = .everyNDays(3)
        #expect(first.occurrences(from: first.start, through: first.end!).count == 40)
    }

    @Test func selectedWeekdays() {
        let plan = Plan(
            name: "Fictional C",
            start: LocalDay(2026, 9, 2),
            cadence: .weekdays([2, 5]), // Monday, Thursday
            timeZoneID: newYork
        )
        let days = plan.occurrences(from: LocalDay(2026, 9, 2), through: LocalDay(2026, 9, 15)).map(\.day)
        #expect(days == [LocalDay(2026, 9, 3), LocalDay(2026, 9, 7), LocalDay(2026, 9, 10), LocalDay(2026, 9, 14)])
    }

    @Test func asNeededNeverSchedulesOrReminds() {
        let plan = Plan(
            name: "Fictional D",
            start: LocalDay(2026, 9, 2),
            cadence: .asNeeded,
            timeZoneID: newYork,
            reminder: ReminderTime(hour: 8, minute: 0)
        )
        #expect(plan.status(on: LocalDay(2026, 9, 10)) == .asNeeded)
        #expect(plan.occurrences(from: LocalDay(2026, 9, 2), through: LocalDay(2026, 12, 31)).isEmpty)
        #expect(plan.position(on: LocalDay(2026, 9, 10))?.weekOfPlan == 2)
    }
}

@Suite struct PauseTests {
    @Test func pausedDaysAreNotDueAndThePatternStaysAnchored() {
        var plan = fiveOnTwoOff()
        plan.pauses = [Pause(start: LocalDay(2026, 9, 9), end: LocalDay(2026, 9, 11))]
        #expect(plan.status(on: LocalDay(2026, 9, 9)) == .paused)
        #expect(plan.status(on: LocalDay(2026, 9, 11)) == .paused)
        // Sept 12 would have been day 4 of the on-block and still is.
        #expect(plan.status(on: LocalDay(2026, 9, 12)) == .scheduled)
        #expect(plan.position(on: LocalDay(2026, 9, 12))?.dayOfBlock == 4)
        #expect(plan.occurrences(from: plan.start, through: plan.end!).count == 37)
    }

    @Test func openEndedPauseStopsEverythingAfterIt() {
        var plan = fiveOnTwoOff()
        plan.pauses = [Pause(start: LocalDay(2026, 9, 9))]
        #expect(plan.occurrences(from: plan.start, through: plan.end!).count == 5)
        let zone = TimeZone(identifier: newYork)!
        let now = LocalDay(2026, 9, 9).date(hour: 0, minute: 5, in: zone)!
        #expect(plan.desiredReminders(after: now, windowDays: 60, limit: 64).isEmpty)
    }
}

@Suite struct TimeZoneAndDSTTests {
    let zone = TimeZone(identifier: newYork)!

    private func daily(_ start: LocalDay, _ end: LocalDay, at time: ReminderTime) -> Plan {
        Plan(name: "Fictional E", start: start, end: end, cadence: .everyNDays(1),
             timeZoneID: newYork, reminder: time)
    }

    @Test func fallBackKeepsOneReminderPerDayAtTheSameWallClockTime() {
        // US clocks fall back on Sunday November 1, 2026.
        let plan = daily(LocalDay(2026, 10, 30), LocalDay(2026, 11, 3), at: ReminderTime(hour: 8, minute: 0))
        let occ = plan.occurrences(from: plan.start, through: plan.end!)
        #expect(occ.count == 5)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        for o in occ {
            let fire = o.fireDate!
            #expect(cal.component(.hour, from: fire) == 8)
            #expect(LocalDay(fire, in: zone) == o.day)
        }
        // Oct 31 08:00 to Nov 1 08:00 is 25 real hours.
        #expect(occ[2].fireDate!.timeIntervalSince(occ[1].fireDate!) == 25 * 3600)
    }

    @Test func springForwardStillFiresOnTheSameLocalDay() {
        // US clocks spring forward on Sunday March 8, 2026; 02:30 does not exist.
        let plan = daily(LocalDay(2026, 3, 7), LocalDay(2026, 3, 9), at: ReminderTime(hour: 2, minute: 30))
        let occ = plan.occurrences(from: plan.start, through: plan.end!)
        #expect(occ.count == 3)
        for o in occ {
            #expect(o.fireDate != nil)
            #expect(LocalDay(o.fireDate!, in: zone) == o.day)
        }
        #expect(occ[1].fireDate!.timeIntervalSince(occ[0].fireDate!) <= 24 * 3600)
    }

    @Test func dailyPlanCrossesLeapDay() {
        let plan = daily(LocalDay(2028, 2, 27), LocalDay(2028, 3, 2), at: ReminderTime(hour: 8, minute: 0))
        let days = plan.occurrences(from: plan.start, through: plan.end!).map(\.day)
        #expect(days.contains(LocalDay(2028, 2, 29)))
        #expect(days.count == 5)
        #expect(plan.position(on: LocalDay(2028, 3, 1))?.dayOfPlan == 4)
    }

    @Test func reminderQueueIsBoundedAndSkipsPastFireTimes() {
        let plan = Plan(name: "Fictional F", start: LocalDay(2026, 9, 2), cadence: .everyNDays(1),
                        timeZoneID: newYork, reminder: ReminderTime(hour: 8, minute: 0))
        let now = LocalDay(2026, 9, 18).date(hour: 9, minute: 0, in: zone)!
        let queued = plan.desiredReminders(after: now, windowDays: 14, limit: 10)
        #expect(queued.count == 10)
        #expect(queued.first?.day == LocalDay(2026, 9, 19))

        var off = plan
        off.reminder = nil
        #expect(off.desiredReminders(after: now).isEmpty)
        // The calendar still exists with reminders off.
        #expect(off.status(on: LocalDay(2026, 9, 19)) == .scheduled)
    }
}
