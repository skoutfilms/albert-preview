import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!
private func at(_ d: Int, _ h: Int = 21) -> Date { LocalDay(2026, 11, d).date(hour: h, minute: 15, in: zone)! }
private func v(_ amount: String, _ d: Int, _ site: String) -> CorrectionValues {
    CorrectionValues(amount: amount, unit: "mcg", eventTime: at(d), site: site)
}

@Suite struct CorrectionChainTests {
    @Test func everyStepShowsBeforeAndAfterNewestFirst() {
        let current = v("275", 16, "Right abdomen")
        let priors = [(changedAt: at(21, 22), values: v("300", 16, "Right abdomen")),
                      (changedAt: at(21, 21), values: v("250", 18, "Left upper arm"))]
        let steps = CorrectionChain.steps(current: current, priors: priors)
        #expect(steps.count == 2)
        #expect(steps[0].before.amount == "300" && steps[0].after == current && steps[0].changed == ["Amount"])
        #expect(steps[1].before == v("250", 18, "Left upper arm") && steps[1].after.amount == "300")
        #expect(steps[1].changed == ["Amount", "When", "Site"])
        #expect(CorrectionChain.original(priors: priors) == v("250", 18, "Left upper arm"))
    }

    @Test func aNeverCorrectedDoseHasNoSteps() {
        #expect(CorrectionChain.steps(current: v("250", 18, ""), priors: []).isEmpty)
        #expect(CorrectionChain.original(priors: []) == nil)
    }
}

@Suite struct FingerprintTests {
    private func file() -> BackupFile {
        let c = UUID(), dose = UUID()
        var f = BackupFile(exportedAt: at(21),
                           compounds: [.init(id: c, name: "Fictional 2", unit: "mcg", usualAmount: "250",
                                             colorIndex: 1, isCustom: true, createdAt: at(1))],
                           sites: [], plans: [],
                           logs: [.init(id: dose, compoundID: c, siteID: nil, occurrenceID: nil, amount: "275", unit: "mcg",
                                        eventTime: at(16), zoneID: zoneID, recordedAt: at(18), note: "", isSkip: false)])
        f.corrections = [.init(id: UUID(), logID: dose, changedAt: at(21, 22), amount: "250", unit: "mcg",
                               eventTime: at(18), siteID: nil, siteName: "")]
        return f
    }

    @Test func createEditExportRestoreKeepsTheTrailAndVerifies() throws {
        let data = try BackupCodec.encode(file())
        let (back, manifest) = try BackupCodec.decodeVerified(data)
        #expect(manifest?.doseCount == 1 && manifest?.correctionCount == 1 && manifest?.entryCount == 1)
        #expect(manifest?.fingerprint.count == 64)
        #expect(back.corrections?.first?.amount == "250")
        // Restoring into an empty device brings the dose and its note together.
        let plan = BackupMerge.plan(back, existing: ExistingRecords())
        #expect(plan.logs.count == 1 && plan.corrections.count == 1)
        // Exporting the restored data gives the same fingerprint.
        #expect(try BackupCodec.manifest(for: back).fingerprint == manifest?.fingerprint)
    }

    @Test func aChangedFileIsRefused() throws {
        let data = try BackupCodec.encode(file())
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"275\"", with: "\"2750\"")
        #expect(throws: BackupError.fingerprintMismatch) { try BackupCodec.decodeVerified(Data(text.utf8)) }
    }

    @Test func weekdayPlansExportIdenticallyEveryTime() throws {
        let c = Cadence.weekdays([7, 1, 4, 2, 6])
        let a = try JSONEncoder().encode(c), b = try JSONEncoder().encode(try JSONDecoder().decode(Cadence.self, from: a))
        #expect(a == b && String(decoding: a, as: UTF8.self).contains("[1,2,4,6,7]"))
        // The old compiler-made shape still reads.
        #expect(try JSONDecoder().decode(Cadence.self, from: Data(#"{"onOff":{"on":5,"off":2}}"#.utf8)) == .onOff(on: 5, off: 2))
        #expect(try JSONDecoder().decode(Cadence.self, from: Data(#"{"asNeeded":{}}"#.utf8)) == .asNeeded)
    }

    @Test func aFileWithoutAManifestStillReads() throws {
        let plain = try BackupCodec.rawEncode(file())
        let (back, manifest) = try BackupCodec.decodeVerified(plain)
        #expect(manifest == nil && back.logs.count == 1)
    }
}

@Suite struct TrendSourceTests {
    @Test func theExplanationUsesExactlyTheSummarysWeighIns() {
        let now = at(21, 9)
        let points = [0, 2, 5, 7, 9, 13, 14, 20].map { TrendPoint(date: at(21 - $0, 7), value: 200 - Double($0) / 10) }
        let w = Trend.windows(points, now: now, zone: zone)
        let s = Trend.summary(points, now: now, zone: zone)
        #expect(w.recent.count == 3 && w.previous.count == 3)
        #expect(s.recentCount == w.recent.count && s.previousCount == w.previous.count)
        let mean = w.recent.map(\.value).reduce(0, +) / Double(w.recent.count)
        #expect(abs((s.recentAverage ?? 0) - mean) < 1e-9)
    }
}
