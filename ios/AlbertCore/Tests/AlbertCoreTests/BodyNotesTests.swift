import Foundation
import Testing
@testable import AlbertCore

private let zone = TimeZone(identifier: "America/New_York")!
private let today = LocalDay(2026, 11, 30)

@Suite struct BodyNotesTests {
    // MARK: Water

    @Test func waterTotalsOneLocalDayInTheUnitShown() {
        let at = { (d: LocalDay, h: Int) in d.date(hour: h, minute: 0, in: zone)! }
        let entries: [(date: Date, amount: Double, unit: String)] = [
            (at(today, 8), 8, "oz"), (at(today, 13), 500, "ml"), (at(today.adding(days: -1), 23), 16, "oz"),
        ]
        let oz = BodyNotes.waterTotal(entries, on: today, zone: zone, in: "oz")
        #expect(BodyNotes.waterText(oz, "oz") == "24.9 oz")
        #expect(BodyNotes.waterText(BodyNotes.waterTotal(entries, on: today, zone: zone, in: "ml"), "ml") == "737 ml")
    }

    @Test func waterWordsAndQuickAdds() {
        #expect(BodyNotes.waterText(1250, "ml") == "1,250 ml")
        #expect(BodyNotes.waterText(8, "oz") == "8 oz")
        #expect(BodyNotes.quickAdds("oz") == [8, 16])
        #expect(BodyNotes.quickAdds("ml") == [250, 500])
        #expect(BodyNotes.defaultWaterUnit(usesMetric: true) == "ml")
        #expect(BodyNotes.amount("12,5") == 12.5)
        #expect(BodyNotes.amount("0") == nil && BodyNotes.amount("a lot") == nil)
    }

    // MARK: Bowel movements

    @Test func sevenTypesDescribedPlainly() {
        #expect(BodyNotes.stoolTypes.map(\.number) == Array(1...7))
        let words = BodyNotes.stoolTypes.map(\.label).joined(separator: " ").lowercased()
        for judged in ["normal", "ideal", "healthy", "constipat", "diarrh", "bad", "good"] {
            #expect(!words.contains(judged), "\(judged)")
        }
        #expect(!BodyNotes.eases.map { $0.lowercased() }.contains("normal"))
    }

    @Test func bowelLinesAndDays() {
        #expect(BodyNotes.bowelLine(type: 4, ease: "Easy", isNone: false) == "Type 4 · Easy")
        #expect(BodyNotes.bowelLine(type: 0, ease: "", isNone: false) == "Logged")
        #expect(BodyNotes.bowelLine(type: 0, ease: "", isNone: true) == "None recorded")
        #expect(BodyNotes.bowelDay(count: 2, noneNoted: true) == "2 logged")
        #expect(BodyNotes.bowelDay(count: 0, noneNoted: true) == "None today")
    }

    // MARK: Discomfort

    @Test func singleDaysInARowJoinIntoOneStretch() {
        let mar = { (d: Int) in LocalDay(2026, 3, d) }
        let found = BodyNotes.stretches([.init(mar(4)), .init(mar(3)), .init(mar(5)), .init(mar(6)), .init(mar(20))])
        #expect(found == [.init(mar(3), mar(6)), .init(mar(20))])
        #expect(BodyNotes.spanText(found[0], today: today) == "Mar 3 – 6 · 4 days")
        #expect(BodyNotes.spanText(found[1], today: today) == "Mar 20")
    }

    @Test func overlappingStretchesMerge() {
        let a = BodyNotes.DaySpan(LocalDay(2026, 10, 1), LocalDay(2026, 10, 21))
        let b = BodyNotes.DaySpan(LocalDay(2026, 10, 10), LocalDay(2026, 10, 25))
        #expect(BodyNotes.stretches([b, a]) == [.init(LocalDay(2026, 10, 1), LocalDay(2026, 10, 25))])
        #expect(BodyNotes.stretches([b, a])[0].days == 25)
    }

    @Test func spanWordsAcrossMonthsYearsAndOngoing() {
        #expect(BodyNotes.spanText(.init(LocalDay(2026, 3, 30), LocalDay(2026, 4, 2)), today: today) == "Mar 30 – Apr 2 · 4 days")
        #expect(BodyNotes.spanText(.init(LocalDay(2025, 12, 30), LocalDay(2026, 1, 2)), today: today)
                == "Dec 30, 2025 – Jan 2, 2026 · 4 days")
        #expect(BodyNotes.spanText(.init(LocalDay(2025, 6, 3), LocalDay(2025, 6, 5)), today: today) == "Jun 3 – 5, 2025 · 3 days")
        #expect(BodyNotes.spanText(.init(LocalDay(2026, 11, 28), today), ongoing: true, today: today) == "Since Nov 28 · 3 days so far")
    }

    @Test func areaNamesAreTidiedNotRewritten() {
        #expect(BodyNotes.issueName("  right   knee ") == "Right knee")
        #expect(BodyNotes.issueName("left eye (pressure)") == "Left eye (pressure)")
        #expect(BodyNotes.issueName("   ") == "")
    }

    @Test func commonNamesAreUniquePlainAndUnchangedWhenTidied() {
        let names = BodyNotes.common.flatMap { $0.items.map(\.name) }
        #expect(names.count == 19 && Set(names.map { $0.lowercased() }).count == 19)
        #expect(names.allSatisfy { BodyNotes.issueName($0) == $0 })
        #expect(BodyNotes.common[0].items.allSatisfy { $0.name.hasPrefix("Injection site ") })
        let words = (names + BodyNotes.common.map(\.title)).joined(separator: " ").lowercased()
        for judged in ["side effect", "peptide", "glp", "common on", "normal", "should", "warning", "risk"] {
            #expect(!words.contains(judged), "\(judged)")
        }
    }

    // MARK: Backup

    @Test func bodyNotesTravelInABackupAndAreNeverDuplicated() throws {
        let area = UUID(), note = UUID(), water = UUID(), orphan = UUID()
        var file = BackupFile(exportedAt: Date(timeIntervalSince1970: 0), compounds: [], sites: [], plans: [], logs: [])
        file.extras = .init(bodyNotes: .init(
            water: [.init(id: water, amount: "8", unit: "oz", takenAt: .init(timeIntervalSince1970: 0), recordedAt: .init(timeIntervalSince1970: 0))],
            areas: [.init(id: area, name: "Right knee", createdAt: .init(timeIntervalSince1970: 0))],
            areaNotes: [.init(id: note, areaID: area, start: LocalDay(2026, 3, 3), end: LocalDay(2026, 3, 6), ongoing: false,
                              time: nil, severity: "Mild", note: "", recordedAt: .init(timeIntervalSince1970: 0)),
                        .init(id: orphan, areaID: UUID(), start: LocalDay(2026, 3, 3), end: nil, ongoing: false,
                              time: nil, severity: "", note: "", recordedAt: .init(timeIntervalSince1970: 0))]))
        let decoded = try BackupCodec.decode(try BackupCodec.encode(file))
        #expect(decoded.extras?.bodyNotes == file.extras?.bodyNotes)
        let fresh = BackupMerge.plan(decoded, existing: ExistingRecords())
        #expect(fresh.bodyNotes.water.count == 1 && fresh.bodyNotes.areas.count == 1)
        #expect(fresh.bodyNotes.areaNotes.map(\.id) == [note])
        var here = ExistingRecords(); here.bodyNotes = [area, note, water]
        let again = BackupMerge.plan(decoded, existing: here)
        #expect(again.bodyNotes.isEmpty && again.alreadyPresent == 3)
    }

    @Test func aWaterAmountThatIsNotANumberIsRefused() throws {
        var file = BackupFile(exportedAt: Date(timeIntervalSince1970: 0), compounds: [], sites: [], plans: [], logs: [])
        file.extras = .init(bodyNotes: .init(water: [.init(id: UUID(), amount: "lots", unit: "oz",
                                                            takenAt: .init(timeIntervalSince1970: 0), recordedAt: .init(timeIntervalSince1970: 0))]))
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.encode(file)) }
    }
}
