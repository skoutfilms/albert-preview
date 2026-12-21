import Foundation
import Testing
@testable import AlbertCore

// Fictional plans only.

@Suite struct StackWeekTests {
    let today = LocalDay(2026, 11, 22)
    let zone = "America/New_York"

    @Test func theWeekCentresOnToday() {
        let days = StackWeek.days(around: today)
        #expect(days.count == 7 && days[3] == today && days.first == LocalDay(2026, 11, 19))
    }

    @Test func everyStateReadsFromThePlanAndTheRecord() {
        // Every 2 days from Nov 18: scheduled 18, 20, 22, 24; off 19, 21, 23, 25.
        let plan = Plan(name: "Fictional", start: LocalDay(2026, 11, 18), cadence: .everyNDays(2), timeZoneID: zone)
        let days = StackWeek.days(around: today)  // 19…25
        let cells = StackWeek.cells(plan: plan, days: days, today: today, answered: [:], loggedDays: [])
        // Between every-2-days doses is not "rest": nothing is shown.
        #expect(cells == [.none, .noRecord, .none, .due, .none, .upcoming, .none])

        let done = StackWeek.cells(plan: plan, days: days, today: today,
                                   answered: [plan.occurrenceID(on: LocalDay(2026, 11, 20)): false,
                                              plan.occurrenceID(on: today): true],
                                   loggedDays: [LocalDay(2026, 11, 20)])
        #expect(done[1] == .done && done[3] == .skipped)
    }

    @Test func onlyOnOffBreaksAndPausesAreRest() {
        // 2 on / 2 off from Nov 19: on 19, 20, off 21, 22, on 23, 24, off 25.
        let cycle = Plan(name: "Fictional", start: LocalDay(2026, 11, 19), cadence: .onOff(on: 2, off: 2), timeZoneID: zone,
                         pauses: [])
        let cells = StackWeek.cells(plan: cycle, days: StackWeek.days(around: today), today: today, answered: [:], loggedDays: [])
        #expect(cells == [.noRecord, .noRecord, .rest, .rest, .upcoming, .upcoming, .rest])
    }

    @Test func anExtraDoseOnARestDayStillShows() {
        let plan = Plan(name: "Fictional", start: LocalDay(2026, 11, 18), cadence: .everyNDays(2), timeZoneID: zone)
        let cells = StackWeek.cells(plan: plan, days: StackWeek.days(around: today), today: today,
                                    answered: [:], loggedDays: [LocalDay(2026, 11, 21)])
        #expect(cells[2] == .done)
    }

    @Test func outsideThePlanIsNothingNotRest() {
        let plan = Plan(name: "Fictional", start: LocalDay(2026, 11, 21), end: LocalDay(2026, 11, 23),
                        cadence: .everyNDays(1), timeZoneID: zone)
        let cells = StackWeek.cells(plan: plan, days: StackWeek.days(around: today), today: today,
                                    answered: [:], loggedDays: [])
        #expect(cells == [.none, .none, .noRecord, .due, .upcoming, .none, .none])
        #expect(WeekCell.noRecord.label == "No record")
    }
}
