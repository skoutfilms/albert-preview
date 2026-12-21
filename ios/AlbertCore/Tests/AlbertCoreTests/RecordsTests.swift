import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!

private struct Entry {
    var compound: String
    var site: UUID?
    var time: Date
}

private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 8) -> Date {
    LocalDay(y, m, d).date(hour: h, minute: 0, in: zone)!
}

@Suite struct OccurrenceResolutionTests {
    let plan = Plan(
        name: "Fictional A",
        start: LocalDay(2026, 9, 2),
        end: Plan.endDay(start: LocalDay(2026, 9, 2), weeks: 8),
        cadence: .onOff(on: 5, off: 2),
        timeZoneID: zoneID
    )

    @Test func repeatedTapsResolveToOneOccurrence() {
        let first = plan.occurrenceID(forEventAt: at(2026, 9, 18, 8))
        let second = plan.occurrenceID(forEventAt: at(2026, 9, 18, 8))
        #expect(first != nil)
        #expect(first == second)
        #expect(first == plan.occurrenceID(on: LocalDay(2026, 9, 18)))
        // Once that occurrence is confirmed, a second entry that day is an extra.
        #expect(plan.occurrenceID(forEventAt: at(2026, 9, 18, 20), taken: [first!]) == nil)
    }

    @Test func backdatingMovesTheEntryToTheDayItHappened() {
        let today = plan.occurrenceID(forEventAt: at(2026, 9, 18))
        let yesterday = plan.occurrenceID(forEventAt: at(2026, 9, 17))
        #expect(today != yesterday)
        #expect(yesterday == plan.occurrenceID(on: LocalDay(2026, 9, 17)))
    }

    @Test func entriesOnOffDaysOrOutsideThePlanConfirmNothing() {
        #expect(plan.occurrenceID(forEventAt: at(2026, 9, 21)) == nil)  // planned off-day
        #expect(plan.occurrenceID(forEventAt: at(2026, 9, 1)) == nil)   // before start
        #expect(plan.occurrenceID(forEventAt: at(2026, 10, 28)) == nil) // after end
        var asNeeded = plan
        asNeeded.cadence = .asNeeded
        #expect(asNeeded.occurrenceID(forEventAt: at(2026, 9, 18)) == nil)
    }

    @Test func lateNightEntryUsesThePlanZoneForItsDay() {
        // 23:30 in New York on Sept 18 is already Sept 19 in UTC.
        let late = LocalDay(2026, 9, 18).date(hour: 23, minute: 30, in: zone)!
        #expect(plan.occurrenceID(forEventAt: late) == plan.occurrenceID(on: LocalDay(2026, 9, 18)))
    }
}

@Suite struct SiteLedgerTests {
    let x = UUID()
    let y = UUID()

    private func latest(_ entries: [Entry]) -> [UUID: Entry] {
        SiteLedger.latestBySite(entries, site: \.site, time: \.time)
    }

    @Test func twoCompoundsShareOneSiteHistory() {
        let entries = [
            Entry(compound: "A", site: x, time: at(2026, 9, 10)),
            Entry(compound: "B", site: x, time: at(2026, 9, 14)),
            Entry(compound: "A", site: y, time: at(2026, 9, 12)),
        ]
        let result = latest(entries)
        #expect(result[x]?.compound == "B")
        #expect(result[x]?.time == at(2026, 9, 14))
        #expect(result[y]?.compound == "A")
    }

    @Test func movingTheLatestEntryUpdatesBothSites() {
        var entries = [
            Entry(compound: "A", site: x, time: at(2026, 9, 10)),
            Entry(compound: "B", site: x, time: at(2026, 9, 14)),
        ]
        entries[1].site = y
        let result = latest(entries)
        #expect(result[x]?.time == at(2026, 9, 10))
        #expect(result[y]?.time == at(2026, 9, 14))
    }

    @Test func backdatingAndDeletingRecalculate() {
        var entries = [
            Entry(compound: "A", site: x, time: at(2026, 9, 10)),
            Entry(compound: "B", site: x, time: at(2026, 9, 14)),
        ]
        entries[1].time = at(2026, 9, 5)
        #expect(latest(entries)[x]?.compound == "A")
        entries.remove(at: 0)
        #expect(latest(entries)[x]?.time == at(2026, 9, 5))
        entries.removeAll()
        #expect(latest(entries)[x] == nil)
    }

    @Test func entriesWithNoSiteAreIgnored() {
        let entries = [
            Entry(compound: "A", site: nil, time: at(2026, 9, 20)),
            Entry(compound: "A", site: x, time: at(2026, 9, 10)),
        ]
        let result = latest(entries)
        #expect(result.count == 1)
        #expect(result[x]?.time == at(2026, 9, 10))
    }
}
