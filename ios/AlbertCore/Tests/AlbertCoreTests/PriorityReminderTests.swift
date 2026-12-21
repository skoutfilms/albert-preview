import Foundation
import Testing
@testable import AlbertCore

// Fictional plans only. Sunday 22 November 2026, 06:00 New York.

private let ny = "America/New_York"
private let zone = TimeZone(identifier: ny)!
private func when(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
    LocalDay(2026, m, d).date(hour: h, minute: min, in: zone)!
}
private let now = when(11, 22, 6)

/// Weekly on Sundays from Nov 1, no usual time of its own.
private let weekly = Plan(name: "Fictional Weekly", start: LocalDay(2026, 11, 1), cadence: .weekdays([1]), timeZoneID: ny)
/// 5 on / 2 off from Nov 16: on 16–20, off 21–22, on 23–27, off 28–29 …, at 07:30.
private let cycle = Plan(name: "Fictional Cycle", start: LocalDay(2026, 11, 16), cadence: .onOff(on: 5, off: 2),
                         timeZoneID: ny, reminder: ReminderTime(hour: 7, minute: 30))
/// Every 3 days, eight days left, at 20:00.
private let finite = Plan(name: "Fictional Finite", start: LocalDay(2026, 11, 13), end: LocalDay(2026, 11, 30),
                          cadence: .everyNDays(3), timeZoneID: ny, reminder: ReminderTime(hour: 20, minute: 0))
private let plans = [weekly, cycle, finite]

private func queue(_ prefs: ReminderPrefs, confirmed: Set<String> = [], snoozes: [String: Date] = [:],
                   at time: Date = now, days: Int = 14) -> [ReminderRequest] {
    ReminderQueue.desired(plans: plans, prefs: prefs, confirmed: confirmed, snoozes: snoozes,
                          after: time, windowDays: days, limit: 48)
}

@Suite struct PriorityReminderTests {
    @Test func priorityOnlyRemindsForTheStarredEntryAtTheDefaultTime() {
        var prefs = ReminderPrefs(enabled: true, mode: .priority)
        #expect(queue(prefs).isEmpty)  // nothing starred, nothing sent
        prefs.toggleStar(weekly.id)
        let q = queue(prefs)
        #expect(Set(q.map(\.planID)) == [weekly.id])
        // Sundays only, at the 09:00 default: Nov 22, 29, Dec 6.
        #expect(q.map(\.fireDate) == [when(11, 22, 9), when(11, 29, 9), when(12, 6, 9)])
    }

    @Test func starringAnotherMovesThePriorityAndClearingWorks() {
        var prefs = ReminderPrefs(enabled: true, mode: .priority, priorityID: weekly.id)
        prefs.toggleStar(cycle.id)
        #expect(prefs.priorityID == cycle.id)
        #expect(Set(queue(prefs).map(\.planID)) == [cycle.id])
        prefs.toggleStar(cycle.id)
        #expect(prefs.priorityID == nil && queue(prefs).isEmpty)
    }

    @Test func theStarAndTheSwitchesAreIndependent() {
        var prefs = ReminderPrefs(enabled: true, mode: .choose, chosen: [finite.id])
        prefs.toggleStar(weekly.id)
        #expect(prefs.chosen == [finite.id])
        #expect(Set(queue(prefs).map(\.planID)) == [finite.id])
        prefs.mode = .priority
        #expect(Set(queue(prefs).map(\.planID)) == [weekly.id])
        #expect(prefs.chosen == [finite.id])  // still remembered for "Choose individually"
    }

    @Test func weeklyAndAFiveTwoCycleSideBySideKeepRestDaysAndTheEndDate() {
        let q = queue(ReminderPrefs(enabled: true, mode: .all))
        let cycleDays = q.filter { $0.planID == cycle.id }.map { LocalDay($0.fireDate, in: zone) }
        // 21–22 are planned off; the next block is 23–27, then 30.
        #expect(cycleDays.first == LocalDay(2026, 11, 23))
        #expect(!cycleDays.contains(LocalDay(2026, 11, 28)) && !cycleDays.contains(LocalDay(2026, 11, 29)))
        // The finite plan: 22, 25, 28, then its last day 30 is not a dose day, so nothing after 28.
        let finiteDays = q.filter { $0.planID == finite.id }.map { LocalDay($0.fireDate, in: zone) }
        #expect(finiteDays == [LocalDay(2026, 11, 22), LocalDay(2026, 11, 25), LocalDay(2026, 11, 28)])
    }

    @Test func aPausedPlanSendsNothingWhilePaused() {
        var paused = cycle
        paused.pauses = [Pause(start: LocalDay(2026, 11, 22), end: LocalDay(2026, 11, 30))]
        let q = ReminderQueue.desired(plans: [paused], prefs: ReminderPrefs(enabled: true, mode: .all), confirmed: [],
                                      snoozes: [:], after: now, windowDays: 14, limit: 48)
        #expect(q.allSatisfy { LocalDay($0.fireDate, in: zone) > LocalDay(2026, 11, 30) })
    }

    @Test func loggingBeforeTheReminderFiresRemovesIt() {
        let prefs = ReminderPrefs(enabled: true, mode: .all)
        let today = finite.occurrenceID(on: LocalDay(2026, 11, 22))
        let before = queue(prefs)
        let after = queue(prefs, confirmed: [today])
        let diff = ReminderQueue.reconcile(desired: after, pending: Set(before.map(\.id)))
        #expect(diff.add.isEmpty && diff.remove.count == 1 && diff.remove[0].contains(today))
    }

    @Test func repeatedReconciliationNeverDuplicates() {
        let prefs = ReminderPrefs(enabled: true, mode: .all)
        var pending: Set<String> = []
        for _ in 0..<5 {
            let diff = ReminderQueue.reconcile(desired: queue(prefs), pending: pending)
            pending.subtract(diff.remove)
            pending.formUnion(diff.add.map(\.id))
        }
        #expect(pending.count == queue(prefs).count)
        #expect(Set(queue(prefs).map(\.occurrenceID)).count == queue(prefs).count)
    }

    @Test func changingTheWordingReplacesEveryQueuedReminder() {
        var prefs = ReminderPrefs(enabled: true, mode: .all)
        let old = Set(queue(prefs).map(\.id))
        prefs.preview = .named
        let diff = ReminderQueue.reconcile(desired: queue(prefs), pending: old)
        #expect(diff.remove.count == old.count && diff.add.count == old.count)
    }

    @Test func turningRemindersOffEmptiesTheQueue() {
        var prefs = ReminderPrefs(enabled: true, mode: .all)
        let old = Set(queue(prefs).map(\.id))
        prefs.enabled = false
        #expect(queue(prefs).isEmpty)
        #expect(ReminderQueue.reconcile(desired: queue(prefs), pending: old).remove.count == old.count)
    }

    @Test func aSnoozeStaysWithItsOccurrenceAndClearsWhenResolved() {
        let prefs = ReminderPrefs(enabled: true, mode: .all)
        let occ = finite.occurrenceID(on: LocalDay(2026, 11, 22))
        let later = when(11, 22, 20, 15)
        let snoozes = [occ: later]
        let q = queue(prefs, snoozes: snoozes, at: when(11, 22, 20, 1))
        #expect(q.contains { $0.id.hasPrefix(ReminderQueue.snoozePrefix) && $0.occurrenceID == occ && $0.fireDate == later })
        #expect(!queue(prefs, confirmed: [occ], snoozes: snoozes, at: when(11, 22, 20, 1))
            .contains { $0.id.hasPrefix(ReminderQueue.snoozePrefix) })
        #expect(ReminderQueue.liveSnoozes(snoozes, confirmed: [], now: when(11, 22, 20, 16)).isEmpty)
    }

    @Test func migrationKeepsExistingRemindersExactlyAsTheyWere() {
        let prefs = ReminderPrefs.migrated(from: plans)
        #expect(prefs.enabled && prefs.mode == .choose && prefs.chosen == [cycle.id, finite.id])
        #expect(ReminderPrefs.migrated(from: [weekly]).enabled == false)
    }

    @Test func privateWordingNamesNothing() {
        #expect(ReminderPreview.private.title(for: "Fictional Weekly") == "ALBERT reminder")
        #expect(!ReminderPreview.private.body(for: "Fictional Weekly").contains("Fictional"))
        #expect(ReminderPreview.named.title(for: "Fictional Weekly") == "Fictional Weekly is scheduled")
        #expect(ReminderPrefs().preview == .private && ReminderPrefs().timeSensitive == false)
    }
}

@Suite struct ReminderLandingTests {
    let occ = cycle.occurrenceID(on: LocalDay(2026, 11, 23))

    @Test func anOccurrenceIDReadsBack() {
        let t = ReminderTarget(occurrenceID: occ)
        #expect(t?.planID == cycle.id && t?.day == LocalDay(2026, 11, 23))
        #expect(ReminderTarget(occurrenceID: "nonsense") == nil)
    }

    @Test func aStaleReminderShowsWhatIsTrueNow() {
        let t = ReminderTarget(occurrenceID: occ)!
        #expect(ReminderLanding.resolve(target: t, occurrenceID: occ, plan: cycle, answered: [:]) == .open)
        #expect(ReminderLanding.resolve(target: t, occurrenceID: occ, plan: cycle, answered: [occ: false]) == .logged)
        #expect(ReminderLanding.resolve(target: t, occurrenceID: occ, plan: cycle, answered: [occ: true]) == .skipped)
        var changed = cycle
        changed.cadence = .weekdays([1])  // Sundays only now; the 23rd is a Monday
        #expect(ReminderLanding.resolve(target: t, occurrenceID: occ, plan: changed, answered: [:]) == .noLongerScheduled)
        #expect(ReminderLanding.resolve(target: t, occurrenceID: occ, plan: nil, answered: [:]) == .entryRemoved)
    }
}
