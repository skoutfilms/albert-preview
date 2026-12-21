import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zone = TimeZone(identifier: "America/New_York")!
private func at(_ d: Int, _ h: Int = 21, _ m: Int = 15) -> Date { LocalDay(2026, 11, d).date(hour: h, minute: m, in: zone)! }
private let left = UUID(), right = UUID()
private func snap(_ amount: String = "250", _ unit: String = "mcg", time: Date = at(18), site: UUID? = left) -> LogSnapshot {
    LogSnapshot(amount: amount, unit: unit, eventTime: time, siteID: site, occurrenceID: nil, isSkip: false)
}

@Suite struct LogChangeTests {
    @Test func aSaveWithNothingChangedHasNoChanges() {
        #expect(LogChange.between(snap(), snap(), zone: zone).isEmpty)
        // The same amount written differently is not a change.
        #expect(LogChange.between(snap("250"), snap("250.0"), zone: zone).isEmpty)
    }

    @Test func amountDateAndSiteAreEachReported() {
        let c = LogChange.between(snap(), snap("300", "mcg", time: at(16), site: right), zone: zone)
        #expect(c.amount && c.day && c.site)
        #expect(!c.unit && !c.time)
    }

    @Test func aUnitChangeIsReportedEvenWhenTheNumberStays() {
        let c = LogChange.between(snap("250", "mcg"), snap("250", "IU"), zone: zone)
        #expect(c.unit && !c.amount)
    }

    @Test func aSameDayTimeChangeIsATimeChangeNotAMove() {
        let c = LogChange.between(snap(time: at(18, 21, 15)), snap(time: at(18, 8, 0)), zone: zone)
        #expect(c.time && !c.day)
    }

    @Test func clearingASiteIsAChange() {
        #expect(LogChange.between(snap(site: left), snap(site: nil), zone: zone).site)
    }
}
