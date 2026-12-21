import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!
private func at(_ d: Int, _ h: Int = 21, _ m: Int = 15) -> Date { LocalDay(2026, 11, d).date(hour: h, minute: m, in: zone)! }

private struct Sample {
    let compound = UUID(), left = UUID(), right = UUID(), dose = UUID(), note1 = UUID(), note2 = UUID()

    /// One dose corrected twice: 250 mcg · Nov 18 · left → 300 mcg · Nov 16 · right → 275 mcg.
    var file: BackupFile {
        var f = BackupFile(
            exportedAt: at(21),
            compounds: [.init(id: compound, name: "Fictional 2", unit: "mcg", usualAmount: "250",
                              colorIndex: 1, isCustom: true, createdAt: at(1))],
            sites: [.init(id: left, name: "Left upper arm", sortOrder: 4),
                    .init(id: right, name: "Right abdomen", sortOrder: 1)],
            plans: [],
            logs: [.init(id: dose, compoundID: compound, siteID: right, occurrenceID: nil, amount: "275",
                         unit: "mcg", eventTime: at(16), zoneID: zoneID, recordedAt: at(18), note: "", isSkip: false)])
        f.corrections = [
            .init(id: note1, logID: dose, changedAt: at(21, 21, 54), amount: "250", unit: "mcg",
                  eventTime: at(18), siteID: left, siteName: "Left upper arm"),
            .init(id: note2, logID: dose, changedAt: at(21, 21, 57), amount: "300", unit: "mcg",
                  eventTime: at(16), siteID: right, siteName: "Right abdomen"),
        ]
        return f
    }
}

@Suite struct CorrectionBackupTests {
    @Test func correctionNotesSurviveExportAndRestoreExactly() throws {
        let s = Sample()
        let back = try BackupCodec.decode(try BackupCodec.encode(s.file))
        #expect(back.corrections == s.file.corrections)
        #expect(back.corrections?.first?.siteID == s.left)
    }

    @Test func aRestoreAddsEveryNoteWithItsDose() {
        let s = Sample()
        let plan = BackupMerge.plan(s.file, existing: ExistingRecords())
        #expect(plan.logs.map(\.id) == [s.dose])
        #expect(Set(plan.corrections.map(\.id)) == [s.note1, s.note2])
    }

    @Test func restoringTheSameBackupTwiceAddsNoNotesTheSecondTime() {
        let s = Sample()
        let afterFirst = ExistingRecords(compounds: [s.compound], logs: [s.dose],
                                         sitesByID: [s.left, s.right], corrections: [s.note1, s.note2])
        let second = BackupMerge.plan(s.file, existing: afterFirst)
        #expect(second.corrections.isEmpty)
        #expect(second.isEmpty)
    }

    @Test func notesJoinADoseAlreadyOnTheDevice() {
        // The dose is here but its notes are not: they are added, the dose is left alone.
        let s = Sample()
        let plan = BackupMerge.plan(s.file, existing: ExistingRecords(compounds: [s.compound], logs: [s.dose],
                                                                      sitesByID: [s.left, s.right]))
        #expect(plan.logs.isEmpty)
        #expect(plan.corrections.count == 2)
    }

    @Test func aBackupFromBeforeNotesWereIncludedStillReads() throws {
        var old = Sample().file
        old.corrections = nil
        let data = try BackupCodec.encode(old)
        #expect(!String(decoding: data, as: UTF8.self).contains("corrections"))
        let back = try BackupCodec.decode(data)
        #expect(back.corrections == nil)
        #expect(BackupMerge.plan(back, existing: ExistingRecords()).corrections.isEmpty)
    }

    @Test func aNoteWithoutItsDoseIsRejected() throws {
        var f = Sample().file
        f.corrections?[0].logID = UUID()
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.encode(f)) }
    }

    @Test func aNoteAtASiteTheBackupDoesNotIncludeIsRejected() throws {
        var f = Sample().file
        f.corrections?[0].siteID = UUID()
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.encode(f)) }
    }
}
