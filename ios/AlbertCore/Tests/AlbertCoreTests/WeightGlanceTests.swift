import Foundation
import Testing
@testable import AlbertCore

// Fictional weigh-ins only.

@Suite struct WeightGlanceTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    func e(_ days: Double, _ v: Decimal, _ unit: String = "lb") -> WeightGlance.Entry {
        .init(date: t0.addingTimeInterval(days * 86_400), value: v, unit: unit)
    }

    @Test func nothingWeighedShowsNothing() {
        #expect(WeightGlance.make([]) == nil)
    }

    @Test func oneWeighInHasNoChange() {
        let g = WeightGlance.make([e(0, 200)])
        #expect(g?.value == "200" && g?.unit == "lb")
        #expect(g?.change == .first)
    }

    @Test func changeSinceThePreviousWeighInNotAnyOther() {
        let g = WeightGlance.make([e(-30, 210), e(-3, 201.4), e(0, 200.2)])
        #expect(g?.change == .down("1.2", since: t0.addingTimeInterval(-3 * 86_400)))
        let up = WeightGlance.make([e(-1, 199), e(0, 200.5)])
        #expect(up?.change == .up("1.5", since: t0.addingTimeInterval(-86_400)))
    }

    @Test func sameWithinATwentieth() {
        let g = WeightGlance.make([e(-1, 200.0), e(0, 200.04)])
        #expect(g?.change == .same(since: t0.addingTimeInterval(-86_400)))
    }

    @Test func veryLargeAndVerySmallChangesAreOneDecimal() {
        #expect(WeightGlance.make([e(-200, 308.4), e(0, 244.0)])?.change == .down("64.4", since: t0.addingTimeInterval(-200 * 86_400)))
        #expect(WeightGlance.make([e(-1, 200), e(0, 200.1)])?.change == .up("0.1", since: t0.addingTimeInterval(-86_400)))
    }

    @Test func aPreviousWeighInInAnotherUnitIsConverted() {
        // 90 kg ≈ 198.4 lb.
        let g = WeightGlance.make([e(-1, 90, "kg"), e(0, 200, "lb")])
        #expect(g?.change == .up("1.6", since: t0.addingTimeInterval(-86_400)))
    }

    @Test func goalIsADistanceNotAVerdict() {
        #expect(WeightGlance.make([e(0, 244)], goal: (222, "lb"))?.toGoal == "22.0")
        // A goal above the current weight reads the same way: a distance.
        #expect(WeightGlance.make([e(0, 150)], goal: (160, "lb"))?.toGoal == "10.0")
        let at = WeightGlance.make([e(0, 222.02)], goal: (222, "lb"))
        #expect(at?.atGoal == true && at?.toGoal == nil)
        #expect(WeightGlance.make([e(0, 200)])?.toGoal == nil)
        #expect(WeightGlance.make([e(0, 100, "kg")], goal: (200, "lb"))?.toGoal == "9.3")
    }
}

@Suite struct BodyGlanceTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    @Test func muscleAndBodyFatReadTheSameWay() {
        let muscle = WeightGlance.make([.init(date: t0.addingTimeInterval(-90 * 86_400), value: 88.0, unit: "lb"),
                                        .init(date: t0, value: 90.5, unit: "lb")], goal: (100.5, "lb"))
        #expect(muscle?.change == .up("2.5", since: t0.addingTimeInterval(-90 * 86_400)))
        #expect(muscle?.toGoal == "10.0")
        let fat = WeightGlance.make([.init(date: t0.addingTimeInterval(-30 * 86_400), value: 24.1, unit: "%"),
                                     .init(date: t0, value: 22.4, unit: "%")], goal: (18, "%"))
        #expect(fat?.change == .down("1.7", since: t0.addingTimeInterval(-30 * 86_400)))
        #expect(fat?.toGoal == "4.4")
    }

    @Test func metricsKnowTheirUnits() {
        #expect(BodyMetric.bodyFat.units == ["%"])
        #expect(BodyMetric.muscle.measurementKind == ExtractedKind.skeletalMuscleMass.rawValue)
        #expect(BodyMetric.bodyFat.measurementKind == ExtractedKind.bodyFatPercent.rawValue)
    }
}
