import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zone = TimeZone(identifier: "America/New_York")!
private func at(_ d: Int, _ h: Int = 7) -> Date { LocalDay(2026, 9, d).date(hour: h, minute: 0, in: zone)! }
private func p(_ d: Int, _ v: Double) -> TrendPoint { TrendPoint(date: at(d), value: v) }

@Suite struct TrendTests {
    @Test func latestAndTrendAreReportedSeparately() {
        // Previous week averages 200; this week averages 198; today's reading is a blip up.
        let points = [p(5, 201), p(7, 199), p(9, 200), p(13, 197), p(15, 197), p(18, 200)]
        let s = Trend.summary(points, now: at(18, 12), zone: zone)
        #expect(s.latest == p(18, 200))
        #expect(s.recentAverage == 198)
        #expect(s.previousAverage == 200)
        #expect(s.change == -2)
        // The latest reading went up while the trend went down.
        #expect(s.latest!.value > s.recentAverage!)
    }

    @Test func windowsAreSevenLocalDaysEach() {
        // Sept 12 is 6 days before Sept 18 (recent); Sept 11 is 7 days before (previous).
        let s = Trend.summary([p(12, 10), p(18, 20), p(11, 30), p(5, 50), p(4, 999)], now: at(18, 12), zone: zone)
        #expect(s.recentCount == 2)
        #expect(s.recentAverage == 15)
        #expect(s.previousCount == 2)
        #expect(s.previousAverage == 40)
    }

    @Test func noTrendUntilThereAreEnoughEntries() {
        let empty = Trend.summary([], now: at(18), zone: zone)
        #expect(empty.latest == nil)
        #expect(empty.change == nil)

        let one = Trend.summary([p(18, 200)], now: at(18, 12), zone: zone)
        #expect(one.latest?.value == 200)
        #expect(one.recentAverage == nil)
        #expect(one.change == nil)

        // Enough this week, nothing the week before: an average, but no change.
        let recentOnly = Trend.summary([p(16, 200), p(18, 198)], now: at(18, 12), zone: zone)
        #expect(recentOnly.recentAverage == 199)
        #expect(recentOnly.change == nil)
    }

    @Test func movingAverageNeedsTwoEntriesInTheWindow() {
        let line = Trend.movingAverage([p(1, 200), p(3, 198), p(20, 190), p(21, 192)], zone: zone)
        #expect(line.map(\.value) == [199, 191])
        #expect(line.map(\.date) == [at(3), at(21)])
        #expect(Trend.movingAverage([p(1, 200)], zone: zone).isEmpty)
    }

    @Test func unitConversion() {
        #expect(abs(Trend.convert(100, from: "kg", to: "lb") - 220.46226218) < 1e-6)
        #expect(abs(Trend.convert(220.46226218, from: "lb", to: "kg") - 100) < 1e-6)
        #expect(Trend.convert(180, from: "lb", to: "lb") == 180)
    }
}

@Suite struct WeightBackupTests {
    private func file(weights: [BackupFile.Weight]?) -> BackupFile {
        BackupFile(exportedAt: at(30), compounds: [], sites: [], plans: [], logs: [], weights: weights)
    }
    private let w = BackupFile.Weight(id: UUID(), value: "182.4", unit: "lb", takenAt: at(18),
                                      zoneID: "America/New_York", recordedAt: at(18, 8), note: "after travel")

    @Test func weightsRoundTripExactly() throws {
        let decoded = try BackupCodec.decode(BackupCodec.encode(file(weights: [w])))
        #expect(decoded.weights == [w])
        #expect(decoded.weights?[0].value == "182.4")
    }

    @Test func importingWeightsTwiceAddsNothing() {
        let f = file(weights: [w])
        #expect(BackupMerge.plan(f, existing: ExistingRecords()).weights == [w])
        let again = BackupMerge.plan(f, existing: ExistingRecords(weights: [w.id]))
        #expect(again.isEmpty)
        #expect(again.alreadyPresent == 1)
    }

    @Test func aBackupWithoutWeightsStillReads() throws {
        let data = try BackupCodec.encode(file(weights: nil))
        #expect(!String(decoding: data, as: UTF8.self).contains("weights"))
        #expect(try BackupCodec.decode(data).weights == nil)
    }

    @Test func aWeightThatIsNotANumberIsRejected() throws {
        var bad = w
        bad.value = "heavy"
        #expect(throws: BackupError.badAmount("weight \(bad.id.uuidString)")) {
            try BackupCodec.decode(BackupCodec.encode(file(weights: [bad])))
        }
    }
}
