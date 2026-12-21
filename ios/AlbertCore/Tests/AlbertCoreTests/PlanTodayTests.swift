import Foundation
import Testing
@testable import AlbertCore

// Fictional plans. Today is Sunday 22 November 2026.

@Suite struct PlanTodayTests {
    let today = LocalDay(2026, 11, 22)
    func plan(_ start: LocalDay, _ cadence: Cadence, end: LocalDay? = nil) -> Plan {
        Plan(name: "Fictional", start: start, end: end, cadence: cadence, timeZoneID: "America/New_York")
    }

    @Test func startingMidCycleIsUnderstoodAtOnce() {
        // 5 on / 2 off from Nov 3: day 20 of the plan, week 3, the first off day; back on the 24th.
        let p = plan(LocalDay(2026, 11, 3), .onOff(on: 5, off: 2), end: Plan.endDay(start: LocalDay(2026, 11, 3), weeks: 8))
        #expect(PlanToday.on(today, plan: p) == .dayOff(next: LocalDay(2026, 11, 24)))
        #expect(p.position(on: today)?.weekOfPlan == 3 && p.position(on: today)?.totalWeeks == 8)
    }

    @Test func weeklyFollowsTheStartDaysWeekday() {
        #expect(PlanToday.on(today, plan: plan(LocalDay(2026, 11, 1), .everyNDays(7))) == .dueToday)
        #expect(PlanToday.on(today, plan: plan(LocalDay(2026, 11, 3), .everyNDays(7)))
                == .notADoseDay(next: LocalDay(2026, 11, 24)))
    }

    @Test func futureStartEndedAndAsNeeded() {
        #expect(PlanToday.on(today, plan: plan(LocalDay(2026, 11, 25), .everyNDays(1))) == .startsLater(LocalDay(2026, 11, 25)))
        #expect(PlanToday.on(today, plan: plan(LocalDay(2026, 10, 1), .everyNDays(1), end: LocalDay(2026, 11, 1)))
                == .ended(LocalDay(2026, 11, 1)))
        #expect(PlanToday.on(today, plan: plan(LocalDay(2026, 10, 1), .asNeeded)) == .asNeeded)
    }

    @Test func aPauseSaysWhenItResumesIfKnown() {
        var p = plan(LocalDay(2026, 11, 1), .everyNDays(1))
        p.pauses = [Pause(start: LocalDay(2026, 11, 20), end: LocalDay(2026, 11, 24))]
        #expect(PlanToday.on(today, plan: p) == .paused(next: LocalDay(2026, 11, 25)))
    }
}

@Suite struct TrackedFromTests {
    // 5 on / 2 off from Nov 13, added to ALBERT today (Nov 22).
    let plan = Plan(name: "Fictional", start: LocalDay(2026, 11, 13), cadence: .onOff(on: 5, off: 2), timeZoneID: "America/New_York")
    let today = LocalDay(2026, 11, 22)
    let now = LocalDay(2026, 11, 22).date(hour: 12, minute: 0, in: TimeZone(identifier: "America/New_York")!)!

    @Test func aMidCycleStartHasNothingNotLoggedOnDayOne() {
        #expect(Upcoming.unanswered(plans: [plan], confirmed: [], now: now).count == 2)  // 20, 21 without the rule
        #expect(Upcoming.unanswered(plans: [plan], confirmed: [], now: now, trackedFrom: [plan.id: today]).isEmpty)
        #expect(RecordGaps.unrecorded(plans: [plan], answered: [], from: today.adding(days: -30), through: today.adding(days: -1),
                                      trackedFrom: [plan.id: today]).isEmpty)
    }

    @Test func theWeekShowsNoGapsBeforeTracking() {
        let cells = StackWeek.cells(plan: plan, days: StackWeek.days(around: today), today: today,
                                    answered: [:], loggedDays: [], trackedFrom: today)
        #expect(!cells.contains(.noRecord))
        #expect(cells[3] == .due)
    }

    @Test func gapsAfterTrackingBeganStillShow() {
        // Added Nov 20; Nov 21 (scheduled) has no record and still counts.
        let from = LocalDay(2026, 11, 20)
        #expect(Upcoming.unanswered(plans: [plan], confirmed: [], now: now, trackedFrom: [plan.id: from]).map(\.day)
                == [LocalDay(2026, 11, 21), LocalDay(2026, 11, 20)])
    }
}
