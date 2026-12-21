import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zone = TimeZone(identifier: "America/New_York")!
private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { LocalDay(2026, 9, d).date(hour: h, minute: m, in: zone)! }
private func day(_ d: Int) -> LocalDay { LocalDay(2026, 9, d) }
private let priority = ["Apple Watch", "iPhone"]

private func steps(_ id: String, _ source: String, _ d: Int, _ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int, _ n: Double) -> SourceSample {
    SourceSample(id: id, kind: .steps, start: at(d, h1, m1), end: at(d, h2, m2), value: n, unit: "steps", sourceName: source)
}
private func workout(_ id: String, _ source: String, _ d: Int, _ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int, _ name: String = "Walk") -> SourceSample {
    let s = at(d, h1, m1), e = at(d, h2, m2)
    return SourceSample(id: id, kind: .workout, start: s, end: e, value: e.timeIntervalSince(s) / 60, unit: "min",
                        sourceName: source, detail: name)
}
private func normalize(_ s: [SourceSample]) -> [HealthRecord] {
    HealthNormalize.observations(from: s, zone: zone, sourcePriority: priority)
}

@Suite struct StepMergeTests {
    @Test func phoneAndWatchOnTheSameWalkAreNotAddedTogether() {
        let samples = [
            steps("w1", "Apple Watch", 18, 8, 0, 9, 0, 4000),
            steps("p1", "iPhone", 18, 8, 0, 9, 0, 3700),      // same walk, in a pocket
            steps("w2", "Apple Watch", 18, 12, 0, 13, 0, 2000),
            steps("p2", "iPhone", 18, 15, 0, 15, 30, 900),    // watch was charging
        ]
        let out = normalize(samples)
        #expect(out.count == 1)
        #expect(out[0].value == 6900)        // 4000 + 2000 + 900, not 10600
        #expect(out[0].id == "steps|2026-09-18")
        #expect(out[0].sourceName == "Apple Watch + iPhone")
        #expect(out[0].day == day(18))
    }

    @Test func partialOverlapCountsOnlyTheUncoveredShare() {
        // Phone 08:30–09:30 overlaps the watch for half its length.
        let out = normalize([steps("w", "Apple Watch", 18, 8, 0, 9, 0, 3000),
                             steps("p", "iPhone", 18, 8, 30, 9, 30, 2000)])
        #expect(out[0].value == 4000)
    }

    @Test func orderOfSamplesDoesNotChangeTheTotal() {
        let samples = [steps("p", "iPhone", 18, 8, 0, 9, 0, 3700), steps("w", "Apple Watch", 18, 8, 0, 9, 0, 4000)]
        #expect(normalize(samples)[0].value == 4000)
        #expect(normalize(samples.reversed())[0].value == 4000)
    }

    @Test func eachLocalDayGetsItsOwnTotalAndGapsStayMissing() {
        let out = normalize([steps("a", "Apple Watch", 16, 8, 0, 9, 0, 5000),
                             steps("b", "Apple Watch", 18, 8, 0, 9, 0, 7000)])
        #expect(out.map(\.day) == [day(16), day(18)])   // no record invented for the 17th
        #expect(out.map(\.value) == [5000, 7000])
    }

    @Test func aDailyTotalFromOneCombinedSourcePassesThrough() {
        let whole = SourceSample(id: "hk", kind: .steps, start: at(18, 0), end: at(19, 0), value: 8123,
                                 unit: "steps", sourceName: "Apple Watch + iPhone")
        #expect(normalize([whole])[0].value == 8123)
    }
}

@Suite struct WorkoutMergeTests {
    @Test func theSameWalkRecordedTwiceIsOneSession() {
        let out = normalize([workout("p", "iPhone", 18, 18, 1, 18, 34), workout("w", "Apple Watch", 18, 18, 0, 18, 35)])
        #expect(out.count == 1)
        #expect(out[0].id == "w")
        #expect(out[0].sourceName == "Apple Watch")
        #expect(out[0].alsoRecordedBy == ["iPhone"])
        #expect(out[0].value == 35)
    }

    @Test func separateWorkoutsTheSameDayStaySeparate() {
        let out = normalize([workout("a", "Apple Watch", 18, 7, 0, 7, 30, "Run"),
                             workout("b", "Apple Watch", 18, 18, 0, 18, 45, "Strength")])
        #expect(out.count == 2)
    }

    @Test func aBriefOverlapIsNotTreatedAsTheSameSession() {
        // 60-minute walk, then a 30-minute run starting 5 minutes before the walk ends.
        let out = normalize([workout("a", "Apple Watch", 18, 17, 0, 18, 0), workout("b", "iPhone", 18, 17, 55, 18, 25, "Run")])
        #expect(out.count == 2)
    }
}

@Suite struct ImportReconcileTests {
    private let window = at(1, 0)...at(30, 0)
    private let all: Set<ObservationKind> = [.weight, .steps, .workout]
    private func weight(_ id: String, _ d: Int, _ v: Double) -> SourceSample {
        SourceSample(id: id, kind: .weight, start: at(d, 7), end: at(d, 7), value: v, unit: "lb", sourceName: "Smart Scale")
    }

    @Test func refreshingTwiceChangesNothing() {
        let incoming = normalize([weight("a", 10, 200), steps("s", "Apple Watch", 10, 8, 0, 9, 0, 5000),
                                  workout("w", "Apple Watch", 10, 18, 0, 18, 30)])
        let first = ImportReconcile.apply(existing: [], incoming: incoming, kinds: all, window: window)
        #expect(first.result.added == 3)
        let second = ImportReconcile.apply(existing: first.observations, incoming: incoming, kinds: all, window: window)
        #expect(second.result.added == 0 && second.result.updated == 0 && second.result.removed == 0)
        #expect(second.result.unchanged == 3)
        #expect(second.observations == first.observations)
    }

    @Test func aSampleDeletedAtTheSourceIsRemovedHere() {
        let before = normalize([weight("a", 10, 200), weight("b", 12, 199)])
        let cached = ImportReconcile.apply(existing: [], incoming: before, kinds: all, window: window).observations
        let after = ImportReconcile.apply(existing: cached, incoming: normalize([weight("b", 12, 199)]), kinds: all, window: window)
        #expect(after.result.removed == 1)
        #expect(after.observations.map(\.id) == ["b"])
    }

    @Test func aCorrectedSampleIsUpdatedNotDuplicated() {
        let cached = normalize([weight("a", 10, 200)])
        let after = ImportReconcile.apply(existing: cached, incoming: normalize([weight("a", 10, 199.4)]), kinds: all, window: window)
        #expect(after.result.updated == 1)
        #expect(after.observations.count == 1)
        #expect(after.observations[0].value == 199.4)
    }

    @Test func otherKindsAndOlderRecordsAreLeftAlone() {
        let old = HealthRecord(id: "old", kind: .weight, start: at(1, 0).addingTimeInterval(-86_400 * 40), end: at(1, 0),
                              value: 205, unit: "lb", sourceName: "Smart Scale", day: LocalDay(2026, 7, 23))
        let cached = [old] + normalize([weight("a", 10, 200), steps("s", "Apple Watch", 10, 8, 0, 9, 0, 5000)])
        // Refresh weight only, and the source now has nothing in the window.
        let after = ImportReconcile.apply(existing: cached, incoming: [], kinds: [.weight], window: window)
        #expect(after.result.removed == 1)
        #expect(Set(after.observations.map(\.id)) == ["old", "steps|2026-09-10"])
    }

    @Test func aSecondStepSourceUpdatesTheDayInsteadOfAddingOne() {
        let cached = normalize([steps("w", "Apple Watch", 10, 8, 0, 9, 0, 5000)])
        let incoming = normalize([steps("w", "Apple Watch", 10, 8, 0, 9, 0, 5000), steps("p", "iPhone", 10, 15, 0, 15, 30, 800)])
        let after = ImportReconcile.apply(existing: cached, incoming: incoming, kinds: all, window: window)
        #expect(after.result.updated == 1 && after.result.added == 0)
        #expect(after.observations.count == 1)
        #expect(after.observations[0].value == 5800)
    }
}

@Suite struct HealthInsightTests {
    @Test func averageUsesOnlyDaysWithDataAndReportsCoverage() {
        // Seven complete days before the 19th: 12...18. Two have no data.
        let obs = normalize([12, 13, 14, 16, 18].map { steps("s\($0)", "Apple Watch", $0, 8, 0, 9, 0, 7000) }
                            + [steps("today", "Apple Watch", 19, 8, 0, 9, 0, 300),
                               steps("old", "Apple Watch", 5, 8, 0, 9, 0, 20000)])
        let insight = HealthInsights.steps(obs, today: day(19))
        #expect(insight == StepsInsight(average: 7000, daysWithData: 5, daysInRange: 7, from: day(12), through: day(18)))
    }

    @Test func noDataIsUnknownNotZero() {
        #expect(HealthInsights.steps([], today: day(19)) == nil)
        #expect(HealthInsights.daysSinceLatest(.steps, in: [], today: day(19)) == nil)
    }

    @Test func workoutsThisWeekIncludesTodayAndCountsSessions() {
        let obs = normalize([workout("a", "Apple Watch", 19, 7, 0, 7, 30), workout("b", "Apple Watch", 13, 7, 0, 7, 30),
                             workout("c", "Apple Watch", 12, 7, 0, 7, 30),
                             workout("d", "iPhone", 19, 7, 1, 7, 29)])   // duplicate of "a"
        #expect(HealthInsights.workouts(obs, today: day(19)).map(\.id) == ["b", "a"])
    }

    @Test func staleDataReportsItsAge() {
        let obs = normalize([steps("s", "Apple Watch", 9, 8, 0, 9, 0, 5000)])
        #expect(HealthInsights.daysSinceLatest(.steps, in: obs, today: day(19)) == 10)
    }

    @Test func anImportedWeightMatchingAManualOneIsTheSameReading() {
        #expect(HealthNormalize.isSameReading(importedAt: at(18, 7, 12), importedValue: 199.6,
                                              manualAt: at(18, 7, 10), manualValueInSameUnit: 199.6))
        #expect(!HealthNormalize.isSameReading(importedAt: at(18, 9, 0), importedValue: 199.6,
                                               manualAt: at(18, 7, 10), manualValueInSameUnit: 199.6))
        #expect(!HealthNormalize.isSameReading(importedAt: at(18, 7, 12), importedValue: 198.9,
                                               manualAt: at(18, 7, 10), manualValueInSameUnit: 199.6))
    }

    @Test func aTimeZoneChangeReassignsDaysOnTheNextImport() {
        // 23:30 in New York is the next day in Paris.
        let s = [steps("s", "Apple Watch", 18, 23, 30, 23, 50, 1000)]
        let ny = HealthNormalize.observations(from: s, zone: zone, sourcePriority: priority)
        let paris = HealthNormalize.observations(from: s, zone: TimeZone(identifier: "Europe/Paris")!, sourcePriority: priority)
        #expect(ny[0].id == "steps|2026-09-18" && paris[0].id == "steps|2026-09-19")
        let after = ImportReconcile.apply(existing: ny, incoming: paris, kinds: [.steps], window: at(1, 0)...at(30, 0))
        #expect(after.observations.count == 1)       // moved, not doubled
        #expect(after.result.added == 1 && after.result.removed == 1)
    }
}
