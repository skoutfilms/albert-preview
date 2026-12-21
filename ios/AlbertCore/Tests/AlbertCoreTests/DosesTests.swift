import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!
private func at(_ d: Int, _ h: Int = 9) -> Date { LocalDay(2026, 9, d).date(hour: h, minute: 0, in: zone)! }
private func day(_ d: Int) -> LocalDay { LocalDay(2026, 9, d) }

@Suite struct UpcomingTests {
    let weekly = Plan(name: "Fictional 1", start: day(4), cadence: .everyNDays(7), timeZoneID: zoneID,
                      reminder: ReminderTime(hour: 8, minute: 0))
    let cycle = Plan(name: "Fictional 2", start: day(2), end: Plan.endDay(start: day(2), weeks: 8),
                     cadence: .onOff(on: 5, off: 2), timeZoneID: zoneID)
    let everyThird = Plan(name: "Fictional 3", start: day(11), cadence: .everyNDays(3), timeZoneID: zoneID)

    @Test func dueTodayIsNextUntilItIsConfirmed() {
        // Sept 18: weekly is due (4, 11, 18); the cycle is on day 17, an on-day.
        let next = Upcoming.next(plans: [weekly], confirmed: [], now: at(18, 19))
        #expect(next.map(\.day) == [day(18)])
        let after = Upcoming.next(plans: [weekly], confirmed: [weekly.occurrenceID(on: day(18))], now: at(18, 19))
        #expect(after.map(\.day) == [day(25)])
    }

    @Test func plannedOffDaysPausedAndFinishedPlansStayOut() {
        // Sept 21 is the cycle's first off-day.
        #expect(Upcoming.next(plans: [cycle], confirmed: [], now: at(21)).map(\.day) == [day(23)])

        var paused = weekly
        paused.pauses = [Pause(start: day(10))]
        #expect(Upcoming.queue(plans: [paused], confirmed: [], now: at(18)).isEmpty)

        let finished = Plan(name: "Fictional 4", start: day(1), end: day(14), cadence: .everyNDays(1), timeZoneID: zoneID)
        #expect(Upcoming.queue(plans: [finished], confirmed: [], now: at(18)).isEmpty)

        var asNeeded = weekly
        asNeeded.cadence = .asNeeded
        #expect(Upcoming.queue(plans: [asNeeded], confirmed: [], now: at(18)).isEmpty)
    }

    @Test func entriesDueTheSameDayComeBackTogether() {
        // Sept 23: cycle resumes (on-day) and every-third lands (11, 14, 17, 20, 23).
        let next = Upcoming.next(plans: [cycle, everyThird], confirmed: [], now: at(21))
        #expect(Set(next.map(\.planID)) == [cycle.id, everyThird.id])
        #expect(next.allSatisfy { $0.day == day(23) })
    }

    @Test func queueIsEarliestFirstAcrossPlans() {
        let q = Upcoming.queue(plans: [weekly, cycle, everyThird], confirmed: [], now: at(21))
        #expect(q.map(\.day) == q.map(\.day).sorted())
        #expect(q.first?.day == day(23))
        // A skipped occurrence counts as answered.
        let skipped = Upcoming.next(plans: [everyThird], confirmed: [everyThird.occurrenceID(on: day(23))], now: at(21))
        #expect(skipped.map(\.day) == [day(26)])
    }
}

@Suite struct UnansweredTests {
    let daily = Plan(name: "Fictional 5", start: day(10), cadence: .everyNDays(1), timeZoneID: zoneID)
    let cycle = Plan(name: "Fictional 2", start: day(2), end: Plan.endDay(start: day(2), weeks: 8),
                     cadence: .onOff(on: 5, off: 2), timeZoneID: zoneID)

    @Test func recentUnconfirmedDaysAreListedNewestFirstAndTodayIsNot() {
        let out = Upcoming.unanswered(plans: [daily], confirmed: [], now: at(18))
        #expect(out.map(\.day) == [day(17), day(16)])
    }

    @Test func confirmedSkippedOffAndOlderDaysAreLeftOut() {
        let confirmed: Set<String> = [daily.occurrenceID(on: day(17))]
        #expect(Upcoming.unanswered(plans: [daily], confirmed: confirmed, now: at(18)).map(\.day) == [day(16)])
        // Sept 21 and 22 are the cycle's days off: nothing was scheduled, so nothing is unanswered.
        #expect(Upcoming.unanswered(plans: [cycle], confirmed: [], now: at(23)).isEmpty)
        // Before the plan started there is nothing to answer.
        #expect(Upcoming.unanswered(plans: [daily], confirmed: [], now: at(10)).isEmpty)
    }

    @Test func aBackdatedEntryAnswersItsOwnDay() {
        let late = at(17, 21)   // logged for the 17th, entered on the 18th
        let id = daily.occurrenceID(forEventAt: late)!
        #expect(Upcoming.unanswered(plans: [daily], confirmed: [id], now: at(18)).map(\.day) == [day(16)])
    }
}

@Suite struct DoseSequenceTests {
    struct Dose { let id = UUID(); var time: Date }

    @Test func numbersFollowActualEventTime() {
        let doses = [Dose(time: at(10)), Dose(time: at(3)), Dose(time: at(17))]
        let numbered = DoseSequence.numbered(doses, time: \.time, id: \.id)
        #expect(numbered.map(\.number) == [1, 2, 3])
        #expect(numbered.map(\.record.time) == [at(3), at(10), at(17)])
    }

    @Test func aBackdatedDoseTakesItsPlaceAndKeepsItsID() {
        var doses = [Dose(time: at(3)), Dose(time: at(10)), Dose(time: at(17))]
        let moved = doses[2].id
        #expect(DoseSequence.numbered(doses, time: \.time, id: \.id).first { $0.record.id == moved }?.number == 3)
        doses[2].time = at(5) // corrected to an earlier day
        let after = DoseSequence.numbered(doses, time: \.time, id: \.id)
        #expect(after.first { $0.record.id == moved }?.number == 2)
        #expect(after.count == 3)
        #expect(after.last?.record.time == at(10))
    }

    @Test func fiftyTwoDosesAreNumberedOneToFiftyTwo() {
        let doses = (0..<52).map { Dose(time: at(1).addingTimeInterval(Double($0) * 7 * 86_400)) }.shuffled()
        let numbered = DoseSequence.numbered(doses, time: \.time, id: \.id)
        #expect(numbered.last?.number == 52)
        #expect(numbered.map(\.record.time) == numbered.map(\.record.time).sorted())
    }

    @Test func backdatedMeansEnteredOnALaterLocalDay() {
        #expect(Backdating.isBackdated(eventTime: at(10, 21), recordedAt: at(11, 8), zone: zone))
        #expect(!Backdating.isBackdated(eventTime: at(10, 8), recordedAt: at(10, 23), zone: zone))
    }
}

@Suite struct CheckInBackupTests {
    private func file(_ items: [BackupFile.CheckIn]?) -> BackupFile {
        var f = BackupFile(exportedAt: at(30), compounds: [], sites: [], plans: [], logs: [])
        f.checkIns = items
        return f
    }
    private func checkIn(_ d: Int, _ feeling: String = "Good") -> BackupFile.CheckIn {
        .init(id: UUID(), day: day(d), feeling: feeling, energy: "Usual", appetite: "", note: "slept well",
              recordedAt: at(d, 20), updatedAt: at(d, 21))
    }

    @Test func checkInsRoundTrip() throws {
        let original = file([checkIn(17), checkIn(18, "Rough")])
        #expect(try BackupCodec.decode(BackupCodec.encode(original)) == original)
    }

    @Test func aDayThatAlreadyHasACheckInKeepsIt() {
        let f = file([checkIn(17), checkIn(18)])
        let plan = BackupMerge.plan(f, existing: ExistingRecords(checkInDays: [day(18)]))
        #expect(plan.checkIns.map(\.day) == [day(17)])
        #expect(BackupMerge.plan(f, existing: ExistingRecords(checkInDays: [day(17), day(18)])).isEmpty)
    }

    @Test func twoCheckInsForOneDayAreRejected() throws {
        #expect(throws: BackupError.duplicateID("check-in 2026-09-18")) {
            try BackupCodec.decode(BackupCodec.encode(file([checkIn(18), checkIn(18)])))
        }
    }

    @Test func olderBackupsWithoutCheckInsStillRead() throws {
        #expect(try BackupCodec.decode(BackupCodec.encode(file(nil))).checkIns == nil)
    }
}
