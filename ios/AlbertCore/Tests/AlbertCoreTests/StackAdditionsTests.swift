import Foundation
import Testing
@testable import AlbertCore

// Hormone entries, sleep and noted details, tape measurements, document
// kinds and Pause tracking. Fictional values only.
@Suite struct StackAdditionsTests {
    let day = LocalDay(2026, 11, 28)
    func plan(_ cadence: Cadence = .everyNDays(7), end: LocalDay? = nil, pauses: [Pause] = []) -> Plan {
        Plan(name: "Sample", start: LocalDay(2026, 10, 3), end: end, cadence: cadence, timeZoneID: "America/New_York", pauses: pauses)
    }

    // MARK: Entry kinds

    @Test func hormoneNamesPreselectHormoneAndEverythingElseIsAPeptide() {
        for name in ["Testosterone", "testosterone cypionate", "Test", "TRT", "hCG", "Estradiol"] {
            #expect(EntryKind.suggested(for: name) == .hormone, "\(name)")
        }
        for name in ["", "Retatrutide", "BPC-157", "Tesamorelin", "Testing blend", "Sample Peptide 1"] {
            #expect(EntryKind.suggested(for: name) == .peptide, "\(name)")
        }
    }

    @Test func aKindOnlyChangesTheWords() {
        #expect(EntryKind.hormone.title == "Hormone")
        #expect(EntryKind.peptide.noun == "peptide")
        #expect(EntryKind(rawValue: "unknown") == nil)
    }

    // MARK: Outcomes

    @Test func notedWordsToggleAndKeepWhatWasTyped() {
        var noted = "mild cramps"
        noted = Outcomes.toggling("Nausea", in: noted)
        #expect(noted == "mild cramps, Nausea")
        #expect(Outcomes.has("nausea", in: noted))
        noted = Outcomes.toggling("Nausea", in: noted)
        #expect(noted == "mild cramps")
    }

    @Test func sleepHoursAreANumberWithinADayOrNothing() {
        #expect(Outcomes.hours("7.5") == 7.5)
        #expect(Outcomes.hours("7,5") == 7.5)
        #expect(Outcomes.hours("") == nil)
        #expect(Outcomes.hours("25") == nil)
        #expect(Outcomes.hours("lots") == nil)
    }

    @Test func theSummaryRepeatsOnlyWhatWasLogged() {
        #expect(Outcomes.summary(sleepHours: "", sleepQuality: "", noted: "") == "")
        #expect(Outcomes.summary(sleepHours: "7.5", sleepQuality: "Sound", noted: "Nausea, Headache")
                == "slept 7.5 h · sleep sound · noted nausea, headache")
    }

    @Test func outcomeWordsNeverRateADay() {
        let words = (Outcomes.sleepQualities + Outcomes.noticedTags).joined(separator: " ").lowercased()
        for banned in ["good", "bad", "poor", "optimal", "normal", "healthy", "score"] {
            #expect(!words.contains(banned), "\(banned)")
        }
    }

    // MARK: Tape measurements

    func g(_ part: String, _ value: Decimal, _ unit: String, _ dayOffset: Int) -> GirthReading {
        GirthReading(part: part, value: value, unit: unit, date: Date(timeIntervalSince1970: Double(dayOffset) * 86_400))
    }

    @Test func inchesAndCentimetresConvertBothWays() {
        #expect(Girths.convert(10, from: "in", to: "cm") == Decimal(string: "25.4"))
        #expect(Girths.convert(Decimal(string: "25.4")!, from: "cm", to: "in") == 10)
        #expect(Girths.convert(37, from: "in", to: "in") == 37)
    }

    @Test func oneTilePerPartWithTheLatestAndTheArithmeticChange() {
        let tiles = Girths.tiles([g("Waist", 38.5, "in", 1), g("waist", 37, "in", 30), g("Chest", 42, "in", 1)], unit: "in")
        #expect(tiles.map(\.part) == ["Chest", "waist"])
        let waist = tiles[1]
        #expect(waist.latest.value == 37 && waist.count == 2)
        #expect(waist.change == Decimal(string: "-1.5"))
        #expect(Girths.changeText(waist.change!, unit: "in") == "\u{2212}1.5 in")
        #expect(tiles[0].change == nil && tiles[0].first == nil)
    }

    @Test func aChangeAcrossUnitsIsWorkedOutInTheDisplayUnit() {
        let tiles = Girths.tiles([g("Waist", 100, "cm", 1), g("Waist", 38, "in", 30)], unit: "cm")
        #expect(tiles[0].change == Decimal(string: "-3.48"))
        #expect(Girths.changeText(0, unit: "cm") == "0 cm")
        #expect(Girths.changeText(Decimal(string: "0.5")!, unit: "in") == "+0.5 in")
    }

    @Test func partNamesAreTidiedAndHistoryIsNewestFirst() {
        #expect(Girths.cleanPart("  left   arm ") == "left arm")
        let h = Girths.history([g("Waist", 38, "in", 1), g("WAIST", 37, "in", 9), g("Chest", 42, "in", 5)], part: "waist")
        #expect(h.map(\.value) == [37, 38])
    }

    // MARK: Documents

    @Test func aCertificateIsLabelledWithItsLotWhenGiven() {
        #expect(DocumentKind.coa.label(lot: " SAMPLE-0042 ") == "COA · SAMPLE-0042")
        #expect(DocumentKind.coa.label(lot: "") == "COA")
    }

    // MARK: Pause tracking

    @Test func pausingMakesEveryLaterDayPausedAndNeverDue() {
        let paused = QuietMode.pausing(plan(), from: day)!
        #expect(paused.status(on: day) == .paused)
        #expect(paused.status(on: day.adding(days: 21)) == .paused)
        // Days before the pause keep their meaning.
        #expect(paused.status(on: LocalDay(2026, 11, 21)) == .scheduled)
        #expect(paused.occurrences(from: day, through: day.adding(days: 60)).isEmpty)
    }

    @Test func nothingToPauseWhenUnscheduledEndedOrAlreadyPaused() {
        #expect(QuietMode.pausing(plan(.asNeeded), from: day) == nil)
        #expect(QuietMode.pausing(plan(end: LocalDay(2026, 11, 1)), from: day) == nil)
        #expect(QuietMode.pausing(plan(pauses: [Pause(start: LocalDay(2026, 11, 20))]), from: day) == nil)
    }

    @Test func resumingEndsThePauseTheDayBeforeAndKeepsItInThePlan() {
        let paused = QuietMode.pausing(plan(), from: day)!
        let back = day.adding(days: 14)
        let resumed = QuietMode.resuming(paused, on: back)!
        #expect(resumed.pauses == [Pause(start: day, end: back.adding(days: -1))])
        #expect(resumed.status(on: back) == .scheduled)
        #expect(resumed.status(on: day.adding(days: 7)) == .paused)
        // Resumed the same day: as if it never happened.
        #expect(QuietMode.resuming(paused, on: day)!.pauses.isEmpty)
        #expect(QuietMode.resuming(plan(), on: day) == nil)
    }

    // MARK: Backup

    func file(extras: BackupFile.Extras?) -> BackupFile {
        let c = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
        var f = BackupFile(exportedAt: Date(timeIntervalSince1970: 0),
                           compounds: [.init(id: c, name: "Testosterone", unit: "mL", usualAmount: "0.5", colorIndex: 0,
                                             isCustom: true, createdAt: Date(timeIntervalSince1970: 0), components: nil)],
                           sites: [], plans: [], logs: [])
        f.extras = extras
        return f
    }
    let entry = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
    let girthID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    var extras: BackupFile.Extras {
        .init(entryKinds: [.init(compoundID: entry, kind: .hormone)],
              outcomes: [.init(day: day, sleepHours: "7.5", sleepQuality: "Sound", noted: "Nausea", updatedAt: Date(timeIntervalSince1970: 0))],
              girths: [.init(id: girthID, part: "Waist", value: "37", unit: "in", takenAt: Date(timeIntervalSince1970: 0),
                             recordedAt: Date(timeIntervalSince1970: 0), note: "")],
              documentTags: [.init(attachmentID: UUID(), kind: .coa, lot: "SAMPLE-0042")])
    }

    @Test func extrasSurviveABackupRoundTripAndOlderFilesStillRead() throws {
        let f = file(extras: extras)
        #expect(try BackupCodec.decode(try BackupCodec.encode(f)) == f)
        let old = file(extras: nil)
        let data = try BackupCodec.encode(old)
        #expect(!String(decoding: data, as: UTF8.self).contains("extras"))
        #expect(try BackupCodec.decode(data).extras == nil)
    }

    @Test func aRestoreAddsExtrasOnceAndNeverReplacesWhatIsHere() {
        let f = file(extras: extras)
        let fresh = BackupMerge.plan(f, existing: ExistingRecords())
        #expect(fresh.entryKinds.count == 1 && fresh.outcomes.count == 1 && fresh.girths.count == 1)
        // The COA's file is not in this backup or on the device, so its tag is left out.
        #expect(fresh.documentTags.isEmpty)

        var here = ExistingRecords(compounds: [entry])
        here.entryKinds = [entry]; here.outcomeDays = [day]; here.girths = [girthID]
        let again = BackupMerge.plan(f, existing: here)
        #expect(again.entryKinds.isEmpty && again.outcomes.isEmpty && again.girths.isEmpty)
        #expect(again.isEmpty)
    }

    @Test func aMeasurementThatIsNotANumberStopsTheRestore() throws {
        var x = extras
        x.girths?[0].value = "about 37"
        let data = try BackupCodec.rawEncode(file(extras: x))
        #expect(throws: BackupError.self) { try BackupCodec.decode(data) }
    }
}
