import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!
private func at(_ d: Int, _ h: Int = 9) -> Date { LocalDay(2026, 9, d).date(hour: h, minute: 0, in: zone)! }

@Suite struct HistoricalUndoTests {
    let plan = Plan(name: "Fictional 5", start: LocalDay(2026, 9, 10), cadence: .everyNDays(1), timeZoneID: zoneID)
    let left = UUID(), right = UUID()
    let id = UUID()

    private func snap(_ d: Int, site: UUID?, amount: String = "2", unit: String = "mg") -> LogSnapshot {
        LogSnapshot(amount: amount, unit: unit, eventTime: at(d, 21), siteID: site,
                    occurrenceID: plan.occurrenceID(forEventAt: at(d, 21)), isSkip: false)
    }

    @Test func undoingANewPastEntryRemovesOnlyThatRecord() {
        // Logged on the 18th for the 17th.
        let saved = snap(17, site: left)
        let ticket = UndoTicket(recordID: id, before: nil, after: saved)
        #expect(UndoPlanner.decide(ticket, current: saved) == .remove)
        // Once removed, the 17th is unanswered again.
        #expect(Upcoming.unanswered(plans: [plan], confirmed: [], now: at(18)).map(\.day).contains(LocalDay(2026, 9, 17)))
    }

    @Test func undoingAnEditRestoresEveryOriginalValue() {
        let original = snap(18, site: left)
        let edited = snap(12, site: right, amount: "1.5", unit: "mL")
        let ticket = UndoTicket(recordID: id, before: original, after: edited)
        #expect(UndoPlanner.decide(ticket, current: edited) == .restore(original))
        guard case .restore(let back) = UndoPlanner.decide(ticket, current: edited) else { return }
        #expect(back.amount == "2" && back.unit == "mg" && back.eventTime == at(18, 21))
        #expect(back.siteID == left)
        #expect(back.occurrenceID == plan.occurrenceID(on: LocalDay(2026, 9, 18)))
    }

    @Test func bothSiteHistoriesAreCorrectAfterTheEditAndAfterUndo() {
        struct Rec { var site: UUID?; var time: Date }
        let other = Rec(site: right, time: at(10))            // an older entry at the other site
        let original = snap(18, site: left), edited = snap(12, site: right)
        func latest(_ s: LogSnapshot) -> [UUID: Rec] {
            SiteLedger.latestBySite([other, Rec(site: s.siteID, time: s.eventTime)], site: \.site, time: \.time)
        }
        // Before: left was last used on the 18th, right on the 10th.
        #expect(latest(original)[left]?.time == at(18, 21) && latest(original)[right]?.time == at(10))
        // After the move: left has no history, right was last used on the 12th.
        #expect(latest(edited)[left] == nil && latest(edited)[right]?.time == at(12, 21))
        // After Undo: back to how it was.
        guard case .restore(let back) = UndoPlanner.decide(UndoTicket(recordID: id, before: original, after: edited),
                                                           current: edited) else { Issue.record("no restore"); return }
        #expect(latest(back)[left]?.time == at(18, 21) && latest(back)[right]?.time == at(10))
    }

    @Test func aNewerChangeIsProtectedFromAStaleUndo() {
        let original = snap(18, site: left), edited = snap(12, site: right)
        let ticket = UndoTicket(recordID: id, before: original, after: edited)
        var changedAgain = edited
        changedAgain.amount = "3"
        #expect(UndoPlanner.decide(ticket, current: changedAgain) == .changedSince)
        // The same protection applies to a newly created record that was then edited.
        #expect(UndoPlanner.decide(UndoTicket(recordID: id, before: nil, after: edited), current: changedAgain) == .changedSince)
    }

    @Test func undoOnADeletedRecordDoesNothing() {
        let s = snap(18, site: left)
        #expect(UndoPlanner.decide(UndoTicket(recordID: id, before: nil, after: s), current: nil) == .gone)
    }

    @Test func undoingASkipRemovesIt() {
        var skip = snap(18, site: nil, amount: "0")
        skip.isSkip = true
        #expect(UndoPlanner.decide(UndoTicket(recordID: id, before: nil, after: skip), current: skip) == .remove)
    }
}
