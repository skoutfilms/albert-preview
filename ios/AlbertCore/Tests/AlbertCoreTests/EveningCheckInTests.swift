import Foundation
import Testing
@testable import AlbertCore

// The evening check-in card: when it shows, and that it never judges.
@Suite struct EveningCheckInTests {
    let today = LocalDay(2026, 11, 29)

    func shows(enabled: Bool = true, paused: Bool = false, inUse: Bool = true, recorded: Int = 0,
               minute: Int = 19 * 60 + 17, start: Int = EveningCheckIn.defaultStartMinute,
               dismissed: LocalDay? = nil) -> Bool {
        EveningCheckIn.shows(enabled: enabled, paused: paused, inUse: inUse, recordedToday: recorded,
                             nowMinute: minute, startMinute: start, dismissed: dismissed, today: today)
    }

    @Test func showsInTheEveningWithNothingRecorded() {
        #expect(shows())
        #expect(shows(minute: 19 * 60))
        #expect(shows(minute: 23 * 60 + 59))
    }

    @Test func staysAwayBeforeEvening() {
        #expect(!shows(minute: 18 * 60 + 59))
        #expect(!shows(minute: 8 * 60))
    }

    @Test func anythingRecordedTodayRemovesIt() {
        #expect(!shows(recorded: 1))
    }

    @Test func neverWhilePaused() {
        #expect(!shows(paused: true))
    }

    @Test func neverWhenSwitchedOff() {
        #expect(!shows(enabled: false))
    }

    @Test func neverOnFirstRun() {
        #expect(!shows(inUse: false))
    }

    @Test func notTonightLastsTheDayOnly() {
        #expect(!shows(dismissed: today))
        #expect(shows(dismissed: today.adding(days: -1)))
    }

    @Test func startTimeIsThePersonsChoiceWithinTheEvening() {
        #expect(!shows(minute: 19 * 60 + 17, start: 20 * 60))
        #expect(shows(minute: 20 * 60, start: 20 * 60))
        // A stored time outside the evening is pulled back into it.
        #expect(!shows(minute: 12 * 60, start: 0))
        #expect(shows(minute: 17 * 60, start: 0))
    }

    func evenings(enabled: Bool = true, paused: Bool = false, inUse: Bool = true, recorded: Int = 0,
                  minute: Int = 9 * 60, dismissed: LocalDay? = nil) -> [LocalDay] {
        EveningCheckIn.evenings(enabled: enabled, paused: paused, inUse: inUse, recordedToday: recorded,
                                nowMinute: minute, dismissed: dismissed, today: today)
    }

    @Test func notificationQueuesTonightAndTheNextEvenings() {
        #expect(evenings() == [today, today.adding(days: 1), today.adding(days: 2)])
    }

    @Test func notificationSkipsTonightOnceAnythingIsRecorded() {
        #expect(evenings(recorded: 1) == [today.adding(days: 1), today.adding(days: 2)])
    }

    @Test func notificationSkipsTonightAfterNotTonight() {
        #expect(evenings(dismissed: today) == [today.adding(days: 1), today.adding(days: 2)])
    }

    @Test func notificationSkipsTonightOnceItsTimeHasPassed() {
        #expect(evenings(minute: 19 * 60) == [today.adding(days: 1), today.adding(days: 2)])
    }

    @Test func noNotificationWhenOffPausedOrUnused() {
        #expect(evenings(enabled: false).isEmpty)
        #expect(evenings(paused: true).isEmpty)
        #expect(evenings(inUse: false).isEmpty)
    }

    @Test func copyCarriesNoJudgment() {
        let all = [EveningCheckIn.eyebrow, EveningCheckIn.title, EveningCheckIn.body,
                   EveningCheckIn.logLabel, EveningCheckIn.dismissLabel,
                   EveningCheckIn.notificationTitle, EveningCheckIn.notificationBody,
                   EveningCheckIn.turnOffLabel].joined(separator: " ").lowercased()
        for word in ["miss", "incomplete", "fail", "streak", "behind", "forgot", "should", "overdue"] {
            #expect(!all.contains(word))
        }
    }
}
