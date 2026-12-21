import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!
private func at(_ d: Int, _ h: Int = 9, month: Int = 11) -> Date { LocalDay(2026, month, d).date(hour: h, minute: 0, in: zone)! }
private let entry = UUID()
private func log(_ id: UUID = UUID(), day: Int, amount: String = "250", occ: String? = nil, recorded: Int? = nil) -> BackupFile.Log {
    .init(id: id, compoundID: entry, siteID: nil, occurrenceID: occ, amount: amount, unit: "mcg",
          eventTime: at(day), zoneID: zoneID, recordedAt: at(recorded ?? day, 10), note: "", isSkip: false)
}
private func file(logs: [BackupFile.Log], removals: [BackupFile.Removal]? = nil,
                  corrections: [BackupFile.Correction]? = nil) -> BackupFile {
    var f = BackupFile(exportedAt: at(21),
                       compounds: [.init(id: entry, name: "Sample Peptide 1", unit: "mcg", usualAmount: "250",
                                         colorIndex: 0, isCustom: true, createdAt: at(1))],
                       sites: [], plans: [], logs: logs)
    f.removals = removals; f.corrections = corrections
    return f
}

@Suite struct RemovalTests {
    @Test func aRemovedDoseTravelsInTheBackupWithItsCorrectionsAndVerifies() throws {
        let gone = log(day: 10)
        let note = BackupFile.Correction(id: UUID(), logID: gone.id, changedAt: at(11), amount: "300", unit: "mcg",
                                         eventTime: at(10), siteID: nil, siteName: "")
        let f = file(logs: [log(day: 12)],
                     removals: [.init(id: UUID(), log: gone, compoundName: "Sample Peptide 1", siteName: "", removedAt: at(14))],
                     corrections: [note])
        let (back, manifest) = try BackupCodec.decodeVerified(try BackupCodec.encode(f))
        #expect(manifest?.removalCount == 1 && manifest?.doseCount == 1 && manifest?.correctionCount == 1)
        #expect(back.removals?.first?.log == gone)
        let plan = BackupMerge.plan(back, existing: ExistingRecords())
        #expect(plan.logs.count == 1 && plan.removals.count == 1 && plan.corrections.count == 1)
        // Restoring twice adds nothing the second time.
        var here = ExistingRecords(compounds: [entry], logs: Set(plan.logs.map(\.id)), corrections: Set(plan.corrections.map(\.id)))
        here.removals = Set(plan.removals.map(\.id)); here.removedLogs = [gone.id]
        #expect(BackupMerge.plan(back, existing: here).isEmpty)
    }

    @Test func aDoseCannotBeBothInTheRecordAndRemoved() {
        let d = log(day: 10)
        let f = file(logs: [d], removals: [.init(id: UUID(), log: d, compoundName: "x", siteName: "", removedAt: at(12))])
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.rawEncode(f)) }
        // Once put back, it is in the record and its removal is history.
        let back = file(logs: [d], removals: [.init(id: UUID(), log: d, compoundName: "x", siteName: "",
                                                     removedAt: at(12), restoredAt: at(13))])
        #expect((try? BackupCodec.decode(try BackupCodec.rawEncode(back))) != nil)
    }

    @Test func aRestoreNeverBringsBackADoseRemovedOnThisDevice() {
        let d = log(day: 10)
        var here = ExistingRecords()
        here.removedLogs = [d.id]
        let plan = BackupMerge.plan(file(logs: [d]), existing: here)
        #expect(plan.logs.isEmpty && plan.alreadyPresent == 1)
    }

    @Test func aRestoreNeverRemovesADoseThatIsInTheRecordHere() {
        let d = log(day: 10)
        let f = file(logs: [], removals: [.init(id: UUID(), log: d, compoundName: "x", siteName: "", removedAt: at(12))])
        let plan = BackupMerge.plan(f, existing: ExistingRecords(logs: [d.id]))
        #expect(plan.removals.isEmpty && plan.alreadyPresent == 1)
    }

    @Test func olderBackupsWithoutRemovalsStillVerify() throws {
        let (back, manifest) = try BackupCodec.decodeVerified(try BackupCodec.encode(file(logs: [log(day: 3)])))
        #expect(back.removals == nil && manifest?.removalCount == nil)
    }

    @Test func puttingBackKeepsItsScheduledDoseUnlessAnotherEntryAnsweredIt() {
        #expect(RemovalPolicy.restoredOccurrence("p|2026-11-10", answered: []) == "p|2026-11-10")
        #expect(RemovalPolicy.restoredOccurrence("p|2026-11-10", answered: ["p|2026-11-10"]) == nil)
        #expect(RemovalPolicy.restoredOccurrence(nil, answered: []) == nil)
    }
}

@Suite struct LedgerTests {
    @Test func theTrailReadsWrittenCorrectedRemovedPutBackNewestFirst() {
        let id = UUID()
        let removed = BackupFile.Removal(id: UUID(), log: log(id, day: 10, recorded: 11), compoundName: "Sample Peptide 1",
                                         siteName: "", removedAt: at(14), restoredAt: at(15))
        let entries = RecordLedger.entries(
            doses: [.init(id: id, compoundName: "Sample Peptide 1", eventTime: at(10), recordedAt: at(11, 10))],
            removals: [removed],
            corrections: [.init(id: UUID(), logID: id, changedAt: at(12), fields: ["Amount"])],
            plans: [.init(id: UUID(), compoundName: "Sample Peptide 1", savedAt: at(1))])
        #expect(entries.map(\.kind) == [.restored, .removed, .corrected, .recorded, .planSaved])
        // The dose is written down once, even though it is both live and in a removal.
        #expect(entries.filter { $0.kind == .recorded }.count == 1)
        #expect(entries[2].fields == ["Amount"])
    }

    @Test func aRemovedDoseKeepsItsWrittenDownLine() {
        let gone = log(day: 10, recorded: 10)
        let entries = RecordLedger.entries(doses: [], removals: [.init(id: UUID(), log: gone, compoundName: "Sample Peptide 2",
                                                                         siteName: "", removedAt: at(12))],
                                           corrections: [], plans: [])
        #expect(entries.map(\.kind) == [.removed, .recorded])
        #expect(entries.allSatisfy { $0.compoundName == "Sample Peptide 2" })
    }

    @Test func aCorrectionWhoseDoseWasErasedIsLeftOut() {
        let entries = RecordLedger.entries(doses: [], removals: [],
                                           corrections: [.init(id: UUID(), logID: UUID(), changedAt: at(3), fields: ["When"])],
                                           plans: [])
        #expect(entries.isEmpty)
    }

    @Test func sinceTheLastBackupCountsOnlyLaterChanges() {
        let a = UUID(), b = UUID()
        let entries = RecordLedger.entries(
            doses: [.init(id: a, compoundName: "P", eventTime: at(2), recordedAt: at(2)),
                    .init(id: b, compoundName: "P", eventTime: at(9), recordedAt: at(9))],
            removals: [], corrections: [.init(id: UUID(), logID: a, changedAt: at(10), fields: ["Site"])], plans: [])
        let s = RecordLedger.summary(entries, after: at(5))
        #expect(s.recorded == 1 && s.corrected == 1 && s.total == 2)
        #expect(s.line == "1 entry written down · 1 correction")
        #expect(RecordLedger.summary(entries, after: nil).total == 3)
        #expect(RecordLedger.summary(entries, after: at(20)).line.isEmpty)
    }
}

@Suite struct RecordFactsTests {
    private func d(_ day: Int, _ h: Int = 9, _ amount: Decimal = 2.5, site: String = "", skip: Bool = false, month: Int = 11) -> RecordFacts.Dose {
        .init(eventTime: at(day, h, month: month), amount: amount, unit: "mg", site: site, isSkip: skip)
    }

    @Test func aStepUpShowsAsTheLadderActuallyFollowed() {
        let facts = RecordFacts(doses: [d(1), d(8), d(15), d(22, 9, 5), d(29, 9, 5), d(6, 9, 5, month: 12)], zone: zone)
        #expect(facts.logged == 6)
        #expect(facts.amountRuns.count == 2)
        #expect(facts.amountRuns[0].amount == 2.5 && facts.amountRuns[0].count == 3)
        #expect(facts.amountRuns[0].first == LocalDay(2026, 11, 1) && facts.amountRuns[0].last == LocalDay(2026, 11, 15))
        #expect(facts.amountRuns[1].amount == 5 && facts.amountRuns[1].first == LocalDay(2026, 11, 22))
        #expect(facts.medianDaysBetween == 7)
    }

    @Test func oneSteadyAmountHasNoLadder() {
        #expect(RecordFacts(doses: [d(1), d(2), d(3)], zone: zone).amountRuns.isEmpty)
    }

    @Test func factsNeedEnoughEntriesAndAreLeftOutOtherwise() {
        let few = RecordFacts(doses: [d(1), d(8)], zone: zone)
        #expect(few.medianDaysBetween == nil && few.usualHours == nil)
        let none = RecordFacts(doses: [], zone: zone)
        #expect(none.logged == 0 && none.first == nil && none.recentSites.isEmpty)
    }

    @Test func usualHoursAreTheMiddleHalfAndOnlyWhenTight() {
        let tight = RecordFacts(doses: [d(1, 7), d(2, 8), d(3, 8), d(4, 9), d(5, 21)], zone: zone)
        #expect(tight.usualHours == 8...9)
        let scattered = RecordFacts(doses: [d(1, 6), d(2, 6), d(3, 12), d(4, 20), d(5, 22)], zone: zone)
        #expect(scattered.usualHours == nil)
    }

    @Test func skipsAreCountedButNeverTreatedAsDoses() {
        let facts = RecordFacts(doses: [d(1), d(2, skip: true), d(3)], zone: zone)
        #expect(facts.logged == 2 && facts.skipped == 1 && facts.latest == LocalDay(2026, 11, 3))
    }

    @Test func recentSitesCountTheLatestTwelveWithASite() {
        var doses = (1...10).map { d($0, site: "Left abdomen") }
        doses += (11...16).map { d($0, site: $0 % 2 == 0 ? "Right abdomen" : "Left thigh") }
        let facts = RecordFacts(doses: doses, zone: zone)
        #expect(facts.recentSites.map(\.name).first == "Left abdomen")
        #expect(facts.recentSites.reduce(0) { $0 + $1.count } == 12)
    }
}

@Suite struct OtherRemovalTests {
    private let item = UUID()
    private func weight(_ id: UUID = UUID()) -> BackupFile.Weight {
        .init(id: id, value: "181.4", unit: "lb", takenAt: at(10), zoneID: zoneID, recordedAt: at(10), note: "")
    }
    private func supp(_ id: UUID = UUID()) -> BackupFile.SupplementLog {
        .init(id: id, itemID: item, itemName: "Sample Vitamin", occurrenceID: nil, amount: "1", unit: "tablet",
              takenAt: at(10), zoneID: zoneID, recordedAt: at(10), note: "")
    }
    private func base() -> BackupFile {
        var f = file(logs: [])
        f.supplementItems = [.init(id: item, name: "Sample Vitamin", category: nil, amount: "1", unit: "tablet",
                                   schedule: .asNeeded, notes: "", createdAt: at(1), archivedAt: nil, sortOrder: 0)]
        return f
    }

    @Test func removedWeighInsAndSupplementEntriesTravelAndVerify() throws {
        var f = base()
        let w = weight()
        f.removedWeights = [.init(id: UUID(), weight: w, photo: .init(weightID: w.id, jpeg: Data([1, 2, 3]), takenAt: nil),
                                  removedAt: at(12))]
        f.removedSupplementLogs = [.init(id: UUID(), log: supp(), removedAt: at(12))]
        let (back, manifest) = try BackupCodec.decodeVerified(try BackupCodec.encode(f))
        #expect(manifest?.removedWeighInCount == 1 && manifest?.removedSupplementEntryCount == 1)
        #expect(back.removedWeights?.first?.photo?.jpeg == Data([1, 2, 3]))
        let plan = BackupMerge.plan(back, existing: ExistingRecords())
        #expect(plan.removedWeights.count == 1 && plan.removedSupplementLogs.count == 1)
    }

    @Test func aWeighInCannotBeBothLiveAndRemoved() {
        var f = base()
        let w = weight()
        f.weights = [w]
        f.removedWeights = [.init(id: UUID(), weight: w, removedAt: at(12))]
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.rawEncode(f)) }
    }

    @Test func aRestoreNeverBringsBackWhatWasRemovedHereNorRemovesWhatIsLive() {
        var f = base()
        let live = weight(), gone = supp()
        f.weights = [live]
        f.photos = [.init(weightID: live.id, jpeg: Data([9]), takenAt: nil)]
        f.supplementLogs = [gone]
        var here = ExistingRecords()
        here.supplementItems = [item]
        here.removedWeights = [live.id]
        here.removedSupplementLogs = [gone.id]
        let plan = BackupMerge.plan(f, existing: here)
        #expect(plan.weights.isEmpty && plan.photos.isEmpty && plan.supplementLogs.isEmpty)

        var g = base()
        g.removedSupplementLogs = [.init(id: UUID(), log: gone, removedAt: at(12))]
        var there = ExistingRecords()
        there.supplementItems = [item]; there.supplementLogs = [gone.id]
        #expect(BackupMerge.plan(g, existing: there).removedSupplementLogs.isEmpty)
    }

    @Test func otherRecordsReadWrittenRemovedPutBack() {
        let id = UUID()
        let entries = RecordLedger.sorted(RecordLedger.otherEntries(
            recordID: id, name: "Weigh-in", noun: "weigh-in", eventTime: at(10), recordedAt: at(10, 10),
            removals: [(id: UUID(), removedAt: at(12), restoredAt: at(13))]))
        #expect(entries.map(\.kind) == [.restored, .removed, .recorded])
        #expect(entries.allSatisfy { $0.noun == "weigh-in" })
    }
}
