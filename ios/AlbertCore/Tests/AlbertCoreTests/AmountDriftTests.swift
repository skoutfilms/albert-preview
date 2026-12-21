import Foundation
import Testing
@testable import AlbertCore

// The saved amount and the person's own entries: ALBERT asks only when the
// entries have settled on one other amount, and never says which is right.

private let zone = TimeZone(identifier: "America/New_York")!
private func on(_ day: Int, _ hour: Int = 9) -> Date { LocalDay(2026, 12, day).date(hour: hour, minute: 0, in: zone)! }
private func e(_ amount: String, _ day: Int, unit: String = "mg", hour: Int = 9) -> AmountDrift.Entry {
    .init(amount: amount, unit: unit, date: on(day, hour))
}
private func check(_ saved: String, _ entries: [AmountDrift.Entry], unit: String = "mg") -> AmountDrift.Finding? {
    AmountDrift.check(savedAmount: saved, savedUnit: unit, entries: entries, zone: zone)
}

@Suite struct AmountDriftTests {
    @Test func entriesSettledOnAnotherAmountAreFound() throws {
        let f = try #require(check("200", [e("150", 1), e("100", 2), e("100", 3), e("100", 4), e("100", 7)]))
        #expect(f.line == "100 mg")
        #expect(f.count == 4)
        #expect(f.since == on(2))
    }

    @Test func fewerThanThreeInARowAskNothing() {
        #expect(check("200", [e("200", 1), e("100", 2), e("100", 3)]) == nil)
    }

    @Test func mixedAmountsAskNothing() {
        #expect(check("200", [e("100", 1), e("150", 2), e("100", 3)]) == nil)
    }

    @Test func entriesThatMatchTheSavedAmountAskNothing() {
        #expect(check("200", [e("200", 1), e("200", 2), e("200", 3)]) == nil)
        // The same amount typed another way, and the unit in another spelling.
        #expect(check("100.0", [e("100", 1, unit: "Mg"), e("100", 2, unit: "MG"), e("100", 3)], unit: "mg") == nil)
    }

    @Test func threeEntriesInOneDayAskNothing() {
        #expect(check("200", [e("100", 3, hour: 8), e("100", 3, hour: 12), e("100", 3, hour: 18)]) == nil)
    }

    @Test func anEntryWithNoAmountBreaksTheRun() {
        #expect(check("200", [e("100", 1), e("", 2), e("100", 3), e("100", 4)]) == nil)
    }

    @Test func aDifferentUnitIsADifferentAmount() throws {
        let f = try #require(check("200", [e("100", 1, unit: "g"), e("100", 2, unit: "g"), e("100", 3, unit: "g")]))
        #expect(f.line == "100 g")
    }

    @Test func aBlankSavedAmountCanBeFilledFromTheEntries() {
        #expect(check("", [e("2", 1, unit: "capsules"), e("2", 2, unit: "capsules"), e("2", 3, unit: "capsules")], unit: "")?.line == "2 capsules")
    }

    @Test func theKeyIgnoresHowTheAmountWasTyped() {
        let a = check("200", [e("100", 1), e("100", 2), e("100", 3)])
        let b = check("200", [e("100.0", 1, unit: "Mg"), e("100.0", 2, unit: "Mg"), e("100.0", 3, unit: "Mg")], unit: "mg")
        #expect(a?.key == b?.key)
    }
}
