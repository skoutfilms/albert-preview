import Foundation
import Testing
@testable import AlbertCore

private let zone = TimeZone(identifier: "America/New_York")!
private let today = LocalDay(2026, 11, 30)
private let now = today.date(hour: 20, minute: 0, in: zone)!
/// `ago` days before today, at 7 AM.
private func day(_ ago: Int) -> Date { today.adding(days: -ago).date(hour: 7, minute: 0, in: zone)! }
private func w(_ ago: Int, _ v: Double, _ source: String = "Entered by hand") -> WatchReading {
    WatchReading(date: day(ago), value: v, unit: "lb", source: source)
}
private func lab(_ ago: Int, _ v: Double, _ unit: String = "mmHg") -> WatchReading {
    WatchReading(date: day(ago), value: v, unit: unit, source: "Sample clinic")
}

private func items(weights: [WatchReading] = [], labs: [WatchSeries] = [],
                   steps: [(day: LocalDay, count: Double, source: String)] = [],
                   nights: [(day: LocalDay, word: String)] = [],
                   lines: WatchLines = WatchLines()) -> [WatchItem] {
    WorthWatching.items(weights: weights, weightUnit: "lb", labs: labs, steps: steps, nights: nights,
                        lines: lines, now: now, zone: zone)
}

@Suite struct WorthWatchingTests {
    // MARK: Weight over 28 days

    @Test func weightHeldLevelForFourWeeksIsMentioned() {
        let flat = [0, 3, 7, 10, 14, 18, 21, 25].map { w($0, 249.8 + Double($0 % 3) * 0.4) }
        let found = items(weights: flat)
        #expect(found.map(\.kind) == [.weightHeld])
        #expect(found[0].sentence == "Weight held within 0.8 lb over the last 28 days · 8 weigh-ins.")
        #expect(found[0].readings.count == 8)
    }

    @Test func weightNeedsThreeWeeksOfWeighInsBeforeAnythingIsSaid() {
        #expect(items(weights: [0, 2, 5, 9].map { w($0, 250) }).isEmpty)
        #expect(items(weights: [0, 25].map { w($0, 250) }).isEmpty)
    }

    @Test func weightMovingIsTheSameSentenceEitherWay() {
        let down = items(weights: [0, 2, 5, 21, 24, 27].map { w($0, $0 < 7 ? 244 : 250) })
        let up = items(weights: [0, 2, 5, 21, 24, 27].map { w($0, $0 < 7 ? 256 : 250) })
        #expect(down.first?.sentence == "Weight down 6 lb over the last 28 days: 250 → 244 lb, first week to last.")
        #expect(up.first?.sentence == "Weight up 6 lb over the last 28 days: 250 → 256 lb, first week to last.")
    }

    @Test func aSmallMoveIsNeitherHeldNorMoved() {
        #expect(items(weights: [0, 2, 5, 21, 24, 27].map { w($0, $0 < 7 ? 247 : 250) }).isEmpty)
    }

    @Test func kilogramsUseKilogramBands() {
        let flat = [0, 7, 14, 22].map { WatchReading(date: day($0), value: 113 + Double($0 % 2) * 0.5, unit: "kg", source: "x") }
        let found = WorthWatching.items(weights: flat, weightUnit: "kg", labs: [], steps: [], nights: [],
                                        lines: WatchLines(), now: now, zone: zone)
        #expect(found.first?.kind == .weightHeld)
    }

    // MARK: Lab values

    @Test func threeReadingsRisingInARowAreMentioned() {
        let bp = WatchSeries(markerID: "bpSystolic", name: "Systolic blood pressure",
                             readings: [lab(60, 124), lab(30, 129), lab(2, 134)])
        let found = items(labs: [bp])
        #expect(found.map(\.kind) == [.labRun])
        #expect(found[0].sentence == "Systolic blood pressure rose across your last 3 readings: 124 → 129 → 134 mmHg.")
    }

    @Test func fallingCountsTooAndTheWholeRunIsCounted() {
        let t = WatchSeries(markerID: "a1c", name: "HbA1c",
                            readings: [lab(200, 5.2, "%"), lab(150, 6.1, "%"), lab(90, 5.9, "%"), lab(40, 5.7, "%"), lab(5, 5.6, "%")])
        #expect(items(labs: [t]).first?.sentence == "HbA1c fell across your last 4 readings: 6.1 → 5.9 → 5.7 → 5.6%.")
    }

    @Test func aBrokenRunOrAnOldRunIsNotMentioned() {
        let broken = WatchSeries(markerID: "x", name: "X", readings: [lab(60, 124), lab(30, 120), lab(2, 134)])
        let level = WatchSeries(markerID: "x", name: "X", readings: [lab(60, 124), lab(30, 124), lab(2, 134)])
        let old = WatchSeries(markerID: "x", name: "X", readings: [lab(400, 1), lab(300, 2), lab(200, 3)])
        #expect(items(labs: [broken, level, old]).isEmpty)
    }

    @Test func onlyReadingsInTheLatestUnitAreCompared() {
        let mixed = WatchSeries(markerID: "t", name: "Testosterone",
                                readings: [lab(90, 20, "nmol/L"), lab(60, 600, "ng/dL"), lab(5, 650, "ng/dL")])
        #expect(items(labs: [mixed]).isEmpty)
    }

    // MARK: The person's own lines

    @Test func aWeightLineIsOnlyEverThePersonsNumber() {
        let week = [w(6, 252.4), w(3, 251), w(0, 250)]
        #expect(items(weights: week).isEmpty)
        let found = items(weights: week, lines: WatchLines(weightPerWeek: 2))
        #expect(found.first?.kind == .weightLine)
        #expect(found.first?.sentence == "Weight down 2.4 lb in 7 days, past the 2 lb line you set.")
        #expect(items(weights: week, lines: WatchLines(weightPerWeek: 3)).isEmpty)
    }

    @Test func aWeightLineSetInKilogramsIsConverted() {
        let week = [w(6, 250), w(0, 253)]
        #expect(items(weights: week, lines: WatchLines(weightPerWeek: 1, weightUnit: "kg")).first?.kind == .weightLine)
    }

    @Test func aPressureLineUsesTheLatestReading() {
        let bp = WatchSeries(markerID: "bpSystolic", name: "Systolic blood pressure", readings: [lab(30, 140), lab(4, 136)])
        let found = items(labs: [bp], lines: WatchLines(systolicAtOrAbove: 135))
        #expect(found.first?.sentence == "Systolic blood pressure read 136 on Nov 26, at or above the 135 line you set.")
        #expect(items(labs: [bp], lines: WatchLines(systolicAtOrAbove: 137)).isEmpty)
    }

    @Test func linesComeFirst() {
        let bp = WatchSeries(markerID: "bpSystolic", name: "Systolic blood pressure",
                             readings: [lab(60, 124), lab(30, 129), lab(2, 134)])
        #expect(items(labs: [bp], lines: WatchLines(systolicAtOrAbove: 130)).map(\.kind) == [.pressureLine, .labRun])
    }

    // MARK: Steps and nights

    @Test func stepsCompareTwoFortnightsAndAreImported() {
        let s = (0..<28).map { (day: today.adding(days: -$0), count: $0 < 14 ? 3_100.0 : 6_800.0, source: "iPhone") }
        let found = items(steps: s)
        #expect(found.first?.sentence == "Daily steps averaged 3,100 over the last 14 days, against 6,800 the 14 days before.")
        #expect(found.first?.imported == true)
        let close = (0..<28).map { (day: today.adding(days: -$0), count: $0 < 14 ? 6_000.0 : 6_800.0, source: "iPhone") }
        #expect(items(steps: close).isEmpty)
    }

    @Test func nightsUseThePersonsOwnWordButNeverUsual() {
        let broken = (0..<7).map { (day: today.adding(days: -$0), word: $0 < 5 ? "Broken" : "Usual") }
        #expect(items(nights: broken).first?.sentence == "Broken on 5 of your last 7 nights recorded.")
        let usual = (0..<7).map { (day: today.adding(days: -$0), word: "Usual") }
        #expect(items(nights: usual).isEmpty)
    }

    // MARK: Setting aside and words

    @Test func anIdChangesOnlyWhenTheReadingsDo() {
        let flat = [3, 7, 10, 14, 18, 21, 25].map { w($0, 250) }
        let before = items(weights: flat).first!.id
        #expect(items(weights: flat).first!.id == before)
        #expect(items(weights: flat + [w(0, 250.4)]).first!.id != before)
    }

    @Test func noSentenceJudges() {
        let bp = WatchSeries(markerID: "bpSystolic", name: "Systolic blood pressure",
                             readings: [lab(60, 124), lab(30, 129), lab(2, 134)])
        let s = (0..<28).map { (day: today.adding(days: -$0), count: $0 < 14 ? 3_100.0 : 6_800.0, source: "iPhone") }
        let all = (items(weights: [0, 2, 5, 21, 24, 27].map { w($0, $0 < 7 ? 244 : 250) }, labs: [bp], steps: s,
                         lines: WatchLines(systolicAtOrAbove: 130))
                   + items(weights: [0, 7, 14, 22].map { w($0, 250) }))
            .flatMap { [$0.sentence, $0.rule, $0.detailTitle] }.joined(separator: " ").lowercased()
        for word in ["too ", "healthy", "concern", "worry", "should", "warning", "risk", "improv", "worse",
                     "better", "normal", "high", "low ", "great", "keep it up"] {
            #expect(!all.contains(word), "\(word)")
        }
    }
}
