import Foundation
import Testing
@testable import AlbertCore

// Fictional records only.

private let zone = TimeZone(identifier: "America/New_York")!
private let today = LocalDay(2026, 11, 22)
private func at(_ m: Int, _ d: Int) -> Date { LocalDay(2026, m, d).date(hour: 9, minute: 0, in: zone)! }

private let items: [RecordItem] = [
    .init(id: "1", kind: .dose, date: at(11, 21), title: "Sample Peptide 2", detail: "250 mcg · Left thigh", keywords: ["left thigh"]),
    .init(id: "2", kind: .dose, date: at(7, 16), title: "Sample Peptide 1", detail: "2 mg · Right abdomen", sources: [.corrected]),
    .init(id: "3", kind: .weight, date: at(7, 16), title: "Weight", detail: "200 lb", keywords: ["sample scan"], sources: [.fromDocument]),
    .init(id: "4", kind: .weight, date: at(11, 20), title: "Weight", detail: "198.4 lb"),
    .init(id: "5", kind: .document, date: at(7, 16), title: "Sample lab panel", detail: "PDF · 17 KB"),
    .init(id: "6", kind: .dose, date: at(11, 18), title: "Sample Peptide 2", detail: "250 mcg · Left thigh", sources: [.backdated]),
]

@Suite struct RecordQueryTests {
    func ids(_ q: String) -> [String] { RecordQuery.parse(q, today: today).run(items, zone: zone).map(\.id) }

    @Test func aSiteFindsEveryDoseThereNewestFirst() {
        #expect(ids("left thigh") == ["1", "6"])
        #expect(ids("when did I last use my left thigh?") == ["1", "6"])
    }

    @Test func kindsSourcesAndMonthsCombine() {
        #expect(ids("corrected doses in July") == ["2"])
        #expect(ids("weight from documents") == ["3"])
        #expect(ids("documents") == ["5"])
        #expect(ids("weigh-ins november") == ["4"])
        #expect(ids("backdated") == ["6"])
    }

    @Test func relativePeriods() {
        #expect(ids("last 7 days") == ["1", "4", "6"])
        #expect(ids("yesterday") == ["1"])
        #expect(ids("july 2026").count == 3)
    }

    @Test func theExplanationShowsHowTheQuestionWasRead() {
        let q = RecordQuery.parse("corrected doses in July left thigh", today: today)
        #expect(q.explanation.contains("Doses") && q.explanation.contains("Corrected") && q.explanation.contains("July 2026"))
        #expect(q.terms == ["left", "thigh"])
    }

    @Test func anEmptyQueryMatchesEverythingAndNonsenseMatchesNothing() {
        #expect(RecordQuery.parse("", today: today).isEmpty)
        #expect(ids("").count == items.count)
        #expect(ids("zzzz").isEmpty)
    }

    @Test func aMonthWithoutAYearMeansTheMostRecentOne() {
        let q = RecordQuery.parse("december", today: today)
        #expect(q.from == LocalDay(2025, 12, 1) && q.through == LocalDay(2025, 12, 31))
    }
}

@Suite struct RecordIntentTests {
    @Test func lastFirstAndHowMany() {
        let latest = RecordQuery.parse("when did I last use my left thigh", today: today)
        #expect(latest.intent == .latest && latest.terms == ["left", "thigh"])
        #expect(latest.answer(latest.run(items, zone: zone))?.id == "1")
        let first = RecordQuery.parse("first weigh-in", today: today)
        #expect(first.intent == .earliest && first.run(items, zone: zone).first?.id == "3")
        let count = RecordQuery.parse("how many doses in november", today: today)
        #expect(count.intent == .count && count.run(items, zone: zone).count == 2)
        // "last 7 days" stays a period, not a "latest" question.
        #expect(RecordQuery.parse("doses last 7 days", today: today).intent == .list)
    }

    @Test func titleMatchesRankAboveKeywordOnlyMatches() {
        let q = RecordQuery.parse("scan", today: today)
        // "Sample scan…"-titled items are not present; the weigh-in matches by keyword only.
        #expect(q.run(items, zone: zone).map(\.id) == ["3"])
        let r = RecordQuery.parse("peptide 2", today: today).run(items, zone: zone)
        // Both words in the title rank first; "2 mg" also matches "2", so it follows.
        #expect(r.map(\.id) == ["1", "6", "2"])
    }

    @Test func zeroResultsOfferTheFiltersThatWouldFindSomething() {
        let q = RecordQuery.parse("corrected weigh-ins in july", today: today)
        #expect(q.run(items, zone: zone).isEmpty)
        let options = q.relaxations(items, zone: zone)
        #expect(options.contains { $0.dropped == "Corrected" && $0.count == 1 })
        #expect(options.contains { $0.dropped == "Weigh-ins" && $0.count == 1 })
    }

    @Test func pluralsReadNaturally() {
        #expect(RecordKind.measurement.count(1) == "1 body measurement")
        #expect(RecordKind.supplement.count(2) == "2 supplement entries")
        #expect(RecordKind.weight.count(1_248) == "1,248 weigh-ins")
    }

    @Test func exportCarriesTheSearchAndEveryRecord() {
        let q = RecordQuery.parse("left thigh", today: today)
        let csv = RecordExport.csv(q.run(items, zone: zone), query: q, zone: zone, exportedAt: at(11, 22))
        #expect(csv.contains("# Search: “left” · “thigh”"))
        #expect(csv.contains("2026-11-21 09:00,Doses,Sample Peptide 2,250 mcg · Left thigh,,,"))
        #expect(csv.components(separatedBy: "\n").filter { $0.hasPrefix("2026-") }.count == 2)
    }
}

@Suite struct RecordSummaryAndGapTests {
    @Test func summaryCountsKindsAndSources() {
        let s = RecordSummary.of(items)
        #expect(s.total == 6 && s.byKind[.dose] == 3 && s.fromDocuments == 1 && s.corrected == 1)
        #expect(s.earliest == at(7, 16))
    }

    @Test func gapsAreScheduledDaysWithNoRecordOnly() {
        let plan = Plan(name: "Fictional", start: LocalDay(2026, 11, 15), cadence: .onOff(on: 5, off: 2), timeZoneID: zone.identifier)
        // Scheduled 15–19, off 20–21, scheduled 22. Answered: 15, 16, 18 (one a skip). 17 and 19 have nothing.
        let answered: Set<String> = [15, 16, 18].map { plan.occurrenceID(on: LocalDay(2026, 11, $0)) }.reduce(into: []) { $0.insert($1) }
        let gaps = RecordGaps.unrecorded(plans: [plan], answered: answered, from: LocalDay(2026, 11, 10), through: LocalDay(2026, 11, 21))
        #expect(gaps.map(\.day) == [LocalDay(2026, 11, 19), LocalDay(2026, 11, 17)])
    }
}
