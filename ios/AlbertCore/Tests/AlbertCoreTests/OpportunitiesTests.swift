import Foundation
import Testing
@testable import AlbertCore

// Fictional plans only.

@Suite struct OpportunitiesTests {
    let today = LocalDay(2026, 11, 22)  // a Sunday
    let zoneID = "America/New_York"
    var zone: TimeZone { TimeZone(identifier: zoneID)! }
    var window: LocalDay { today.adding(days: -27) }  // Oct 26

    func at(_ day: LocalDay, _ hour: Int = 9) -> Date { day.date(hour: hour, minute: 0, in: zone)! }
    func plan(_ start: LocalDay, _ cadence: Cadence, id: UUID = UUID(), end: LocalDay? = nil, pauses: [Pause] = []) -> Plan {
        Plan(id: id, name: "Fictional", start: start, end: end, cadence: cadence, timeZoneID: zoneID, pauses: pauses)
    }
    func logged(_ day: LocalDay, takenOn: LocalDay? = nil, enteredOn: LocalDay? = nil, corrected: Bool = false) -> Opportunities.Answer {
        .logged(occurrenceDay: day, eventTime: at(takenOn ?? day), recordedAt: at(enteredOn ?? takenOn ?? day, 20),
                zone: zone, corrected: corrected)
    }

    // MARK: Counting against the schedule

    @Test func aWeeklyPlanHasFourChancesInFourWeeksNotTwentyEight() {
        // Weekly from Sunday Oct 25: Nov 1, 8, 15 in the window; Nov 22 is today and unanswered.
        let p = plan(LocalDay(2026, 10, 25), .everyNDays(7))
        let answers: [String: Opportunities.Answer] = [
            p.occurrenceID(on: LocalDay(2026, 11, 1)): logged(LocalDay(2026, 11, 1)),
            p.occurrenceID(on: LocalDay(2026, 11, 8)): logged(LocalDay(2026, 11, 8), enteredOn: LocalDay(2026, 11, 9)),
            p.occurrenceID(on: LocalDay(2026, 11, 15)): .skipped,
        ]
        let t = Opportunities.tally(plans: [p], answers: answers, from: window, today: today)[0]
        #expect(t.scheduled == 3 && t.logged == 2 && t.skipped == 1 && t.noRecord == 0)
        #expect(t.enteredLater == 1 && t.takenOnAnotherDay == 0 && t.takenOnScheduledDay == 2)
        #expect(t.daysOff == 0)  // the six days between weekly doses are not "days off"
    }

    @Test func enteredTheNextDayIsStillTakenOnTheScheduledDay() {
        let day = LocalDay(2026, 11, 20)
        let a = logged(day, takenOn: day, enteredOn: day.adding(days: 1))
        #expect(a.takenOnScheduledDay && a.enteredLater)
        let late = logged(day, takenOn: day.adding(days: 1))
        #expect(!late.takenOnScheduledDay && !late.enteredLater)
    }

    @Test func correctionsAreCountedSeparately() {
        let p = plan(LocalDay(2026, 11, 15), .everyNDays(7))
        let answers = [p.occurrenceID(on: LocalDay(2026, 11, 15)): logged(LocalDay(2026, 11, 15), corrected: true)]
        let t = Opportunities.tally(plans: [p], answers: answers, from: window, today: today)[0]
        #expect(t.logged == 1 && t.corrected == 1 && t.takenOnScheduledDay == 1)
    }

    @Test func todayCountsOnceAnswered() {
        let p = plan(today, .everyNDays(7))
        #expect(Opportunities.tally(plans: [p], answers: [:], from: today, today: today)[0].scheduled == 0)
        let done = Opportunities.tally(plans: [p], answers: [p.occurrenceID(on: today): logged(today)],
                                       from: today, today: today)[0]
        #expect(done.scheduled == 1 && done.logged == 1)
    }

    @Test func offBlocksAndPausesAreDaysOffNeverMissed() {
        // 5 on / 2 off from Nov 9: on 9–13, off 14–15, on 16–20, off 21–22.
        let cycle = plan(LocalDay(2026, 11, 9), .onOff(on: 5, off: 2))
        let t = Opportunities.tally(plans: [cycle], answers: [:], from: window, today: today)[0]
        #expect(t.from == LocalDay(2026, 11, 9) && t.scheduled == 10 && t.noRecord == 10 && t.daysOff == 4)
    }

    @Test func nothingBeforeTheEntryWasAddedIsCounted() {
        let p = plan(LocalDay(2026, 11, 1), .everyNDays(1))
        let t = Opportunities.tally(plans: [p], answers: [:], from: window, today: today,
                                    trackedFrom: [p.id: LocalDay(2026, 11, 18)])[0]
        #expect(t.from == LocalDay(2026, 11, 18) && t.scheduled == 4 && t.noRecord == 4)
    }

    @Test func asNeededHasNoChances() {
        let t = Opportunities.tally(plans: [plan(LocalDay(2026, 11, 1), .asNeeded)], answers: [:], from: window, today: today)[0]
        #expect(t.isAsNeeded && t.scheduled == 0)
    }

    @Test func twoPeptidesDueTheSameDayAreTwoChances() {
        let a = plan(LocalDay(2026, 11, 15), .everyNDays(7)), b = plan(LocalDay(2026, 11, 15), .everyNDays(7))
        let answers = [a.occurrenceID(on: LocalDay(2026, 11, 15)): logged(LocalDay(2026, 11, 15))]
        let ts = Opportunities.tally(plans: [a, b], answers: answers, from: window, today: today)
        #expect(ts.map(\.scheduled) == [1, 1] && ts[0].logged == 1 && ts[1].noRecord == 1)
    }

    @Test func theStrongestAnswerWins() {
        let d = LocalDay(2026, 11, 20)
        let merged = Opportunities.merge([("a", .skipped), ("a", logged(d, enteredOn: d.adding(days: 1))),
                                          ("b", logged(d, takenOn: d.adding(days: 1))), ("b", logged(d))])
        #expect(merged["a"]?.kind == .logged && merged["a"]?.enteredLater == true)
        #expect(merged["b"]?.takenOnScheduledDay == true)
    }

    // MARK: History: the plan in force on each day

    /// The fixture for the memo: a schedule changes midway through the window.
    /// Daily from Nov 9; on Nov 16 the person changes it to every 7 days.
    func midwayChange() -> PlanHistory {
        let id = UUID()
        let daily = plan(LocalDay(2026, 11, 9), .everyNDays(1), id: id)
        let weekly = plan(LocalDay(2026, 11, 9), .everyNDays(7), id: id)
        return PlanHistory(current: weekly, revisions: [.init(effectiveFrom: at(LocalDay(2026, 11, 9), 8), plan: daily),
                                                        .init(effectiveFrom: at(LocalDay(2026, 11, 16), 8), plan: weekly)])
    }

    @Test func aScheduleChangedMidwayKeepsEarlierDaysAsTheyWere() {
        let h = midwayChange()
        // Nov 9–15 daily: 7 chances. From Nov 16, weekly from Nov 9: Nov 16 only (today unanswered).
        let t = Opportunities.tally(histories: [h], answers: [:], from: window, today: today,
                                    trackedFrom: [h.id: LocalDay(2026, 11, 9)])[0]
        #expect(t.scheduled == 8 && t.noRecord == 8 && !t.judgedByCurrentPlanOnly)
        // Judged by today's plan alone, the old daily week would shrink to one chance.
        let naive = Opportunities.tally(plans: [h.current], answers: [:], from: window, today: today,
                                        trackedFrom: [h.id: LocalDay(2026, 11, 9)])[0]
        #expect(naive.scheduled == 2 && naive.judgedByCurrentPlanOnly)
    }

    @Test func gapsAndTheTallyAgreeOnTheSameDates() {
        let h = midwayChange()
        let answered: Set<String> = [h.occurrenceID(on: LocalDay(2026, 11, 10)), h.occurrenceID(on: LocalDay(2026, 11, 16))]
        let answers = Dictionary(uniqueKeysWithValues: answered.map { ($0, Opportunities.Answer(kind: .logged)) })
        let tracked = [h.id: LocalDay(2026, 11, 9)]
        let t = Opportunities.tally(histories: [h], answers: answers, from: window, today: today, trackedFrom: tracked)[0]
        let gaps = RecordGaps.unrecorded(histories: [h], answered: answered, from: window, through: today.adding(days: -1),
                                         trackedFrom: tracked)
        #expect(t.noRecord == gaps.count && gaps.count == 6)
        #expect(Set(gaps.map(\.day)) == [LocalDay(2026, 11, 9), LocalDay(2026, 11, 11), LocalDay(2026, 11, 12),
                                         LocalDay(2026, 11, 13), LocalDay(2026, 11, 14), LocalDay(2026, 11, 15)])
    }

    @Test func movingTheStartLaterNeverErasesDaysAlreadyCounted() {
        let id = UUID()
        let first = plan(LocalDay(2026, 11, 1), .everyNDays(1), id: id)
        let moved = plan(LocalDay(2026, 11, 20), .everyNDays(1), id: id)
        let h = PlanHistory(current: moved, revisions: [.init(effectiveFrom: at(LocalDay(2026, 11, 1), 8), plan: first),
                                                        .init(effectiveFrom: at(LocalDay(2026, 11, 15), 8), plan: moved)])
        let t = Opportunities.tally(histories: [h], answers: [:], from: window, today: today,
                                    trackedFrom: [id: LocalDay(2026, 11, 1)])[0]
        // Nov 1–14 under the first plan (14), Nov 15–19 not started, Nov 20–21 (2); today unanswered.
        #expect(t.from == LocalDay(2026, 11, 1) && t.scheduled == 16)
    }

    @Test func aPauseAddedLaterOnlyAffectsDaysFromThen() {
        let id = UUID()
        let p = plan(LocalDay(2026, 11, 9), .everyNDays(1), id: id)
        let paused = plan(LocalDay(2026, 11, 9), .everyNDays(1), id: id,
                          pauses: [Pause(start: LocalDay(2026, 11, 18), end: LocalDay(2026, 11, 20))])
        let h = PlanHistory(current: paused, revisions: [.init(effectiveFrom: at(LocalDay(2026, 11, 9), 8), plan: p),
                                                         .init(effectiveFrom: at(LocalDay(2026, 11, 18), 8), plan: paused)])
        let t = Opportunities.tally(histories: [h], answers: [:], from: window, today: today,
                                    trackedFrom: [id: LocalDay(2026, 11, 9)])[0]
        // Nov 9–17 (9) and Nov 21 (1) scheduled; Nov 18–20 paused; today unanswered.
        #expect(t.scheduled == 10 && t.daysOff == 3)
    }

    @Test func shorteningACycleStopsCountingOnlyAfterTheNewEnd() {
        let id = UUID()
        let long = plan(LocalDay(2026, 11, 2), .onOff(on: 5, off: 2), id: id, end: LocalDay(2026, 12, 27))
        let short = plan(LocalDay(2026, 11, 2), .onOff(on: 5, off: 2), id: id, end: LocalDay(2026, 11, 15))
        let h = PlanHistory(current: short, revisions: [.init(effectiveFrom: at(LocalDay(2026, 11, 2), 8), plan: long),
                                                        .init(effectiveFrom: at(LocalDay(2026, 11, 17), 8), plan: short)])
        let t = Opportunities.tally(histories: [h], answers: [:], from: window, today: today,
                                    trackedFrom: [id: LocalDay(2026, 11, 2)])[0]
        // Under the long plan through Nov 16: on Nov 2–6, 9–13, 16 = 11; off 7–8, 14–15 = 4. From Nov 17, ended.
        #expect(t.scheduled == 11 && t.daysOff == 4)
    }

    @Test func aRecordFromBeforePlanHistoryUsesTodaysPlanAndSaysSo() {
        // One revision only (made when the entry was added): every day uses it, and the tally says so.
        let p = plan(LocalDay(2026, 11, 9), .everyNDays(2))
        let h = PlanHistory(current: p, revisions: [.init(effectiveFrom: at(LocalDay(2026, 11, 9), 8), plan: p)])
        let t = Opportunities.tally(histories: [h], answers: [:], from: window, today: today,
                                    trackedFrom: [p.id: LocalDay(2026, 11, 9)])[0]
        #expect(t.judgedByCurrentPlanOnly && t.scheduled == 7)  // 9, 11, 13, 15, 17, 19, 21
    }

    @Test func todaysNotLoggedRowsUseThePlanInForce() {
        // Changed today from daily to weekly: yesterday and the day before were daily days.
        let id = UUID()
        let daily = plan(LocalDay(2026, 11, 1), .everyNDays(1), id: id)
        let weekly = plan(LocalDay(2026, 11, 1), .everyNDays(7), id: id)
        let h = PlanHistory(current: weekly, revisions: [.init(effectiveFrom: at(LocalDay(2026, 11, 1), 8), plan: daily),
                                                         .init(effectiveFrom: at(today, 8), plan: weekly)])
        let rows = Upcoming.unanswered(histories: [h], confirmed: [], now: at(today, 10))
        #expect(rows.map(\.day) == [LocalDay(2026, 11, 21), LocalDay(2026, 11, 20)])
    }

    // MARK: Which scheduled dose an entry answers

    @Test func aDoseTakenADayLateStillAnswersItsScheduledDay() {
        let p = plan(LocalDay(2026, 11, 1), .everyNDays(7))  // Sundays
        let h = PlanHistory(current: p)
        let sunday = p.occurrenceID(on: LocalDay(2026, 11, 15))
        // Without a starting dose, a Monday entry answers nothing (Monday isn't scheduled).
        #expect(h.occurrenceID(forEventAt: at(LocalDay(2026, 11, 16))) == nil)
        // Started from Sunday's dose, it answers Sunday.
        #expect(h.occurrenceID(forEventAt: at(LocalDay(2026, 11, 16)), intended: sunday) == sunday)
        // Taken a day early, likewise.
        #expect(h.occurrenceID(forEventAt: at(LocalDay(2026, 11, 14)), intended: sunday) == sunday)
        // Never once another scheduled day lies between.
        #expect(h.occurrenceID(forEventAt: at(LocalDay(2026, 11, 23)), intended: sunday) == nil)
        // Never twice.
        #expect(h.occurrenceID(forEventAt: at(LocalDay(2026, 11, 16)), intended: sunday, taken: [sunday]) == nil)
    }

    @Test func aDailyDoseTakenNextMorningAnswersYesterdayWhenStartedFromIt() {
        let p = plan(LocalDay(2026, 11, 1), .everyNDays(1))
        let h = PlanHistory(current: p)
        let yesterday = p.occurrenceID(on: LocalDay(2026, 11, 21))
        #expect(h.occurrenceID(forEventAt: at(today, 7), intended: yesterday) == yesterday)
        #expect(h.occurrenceID(forEventAt: at(today, 7)) == p.occurrenceID(on: today))
    }
}
