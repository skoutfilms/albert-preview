import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!
private func at(_ d: Int, _ h: Int = 8) -> Date { LocalDay(2026, 9, d).date(hour: h, minute: 0, in: zone)! }

@Suite struct PlanTimelineTests {
    let id = UUID()

    private func daily() -> Plan {
        Plan(id: id, name: "Fictional A", start: LocalDay(2026, 9, 2), cadence: .everyNDays(1), timeZoneID: zoneID)
    }
    /// Mondays only, which excludes Saturday Sept 19.
    private func mondays() -> Plan {
        Plan(id: id, name: "Fictional A", start: LocalDay(2026, 9, 2), cadence: .weekdays([2]), timeZoneID: zoneID)
    }

    @Test func noRevisionsMeansNoPlan() {
        #expect(PlanTimeline.plan(at: at(18), revisions: []) == nil)
    }

    @Test func daysBeforeTheFirstRevisionUseTheFirstRevision() {
        // Installed on Sept 18 with an original start of Sept 2.
        let plan = PlanTimeline.plan(at: at(5), revisions: [(at(18), daily())])
        #expect(plan?.cadence == .everyNDays(1))
    }

    @Test func aPastEntryIsJudgedByThePlanInForceThatDay() {
        // Daily from install; changed to Mondays-only on Sept 20.
        let revisions = [(at(18), daily()), (at(20, 15), mondays())]

        let old = PlanTimeline.plan(at: at(19), revisions: revisions)!
        #expect(old.cadence == .everyNDays(1))
        // Under the plan in force on Sept 19, that day was scheduled.
        #expect(old.occurrenceID(forEventAt: at(19)) == old.occurrenceID(on: LocalDay(2026, 9, 19)))
        // Under the newest plan it would wrongly confirm nothing.
        #expect(mondays().occurrenceID(forEventAt: at(19)) == nil)
    }

    @Test func aRevisionAppliesFromTheStartOfTheDayItWasMade() {
        let revisions = [(at(18), daily()), (at(20, 15), mondays())]
        // 08:00 on Sept 20 is before the 15:00 edit but the same local day.
        #expect(PlanTimeline.plan(at: at(20, 8), revisions: revisions)?.cadence == .weekdays([2]))
        #expect(PlanTimeline.plan(at: at(25), revisions: revisions)?.cadence == .weekdays([2]))
    }

    @Test func orderOfRevisionsDoesNotMatter() {
        let a = PlanTimeline.plan(at: at(19), revisions: [(at(20, 15), mondays()), (at(18), daily())])
        #expect(a?.cadence == .everyNDays(1))
    }

    @Test func occurrenceIDsStayStableAcrossRevisions() {
        let day = LocalDay(2026, 9, 21)
        #expect(daily().occurrenceID(on: day) == mondays().occurrenceID(on: day))
    }
}
