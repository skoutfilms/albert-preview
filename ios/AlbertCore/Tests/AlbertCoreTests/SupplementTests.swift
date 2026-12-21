import Foundation
import Testing
@testable import AlbertCore

// All items here are fictional.

private let sunday = LocalDay(2026, 11, 22)
private let monday = LocalDay(2026, 11, 23)
private let morning = SupplementSlot(id: "morning", label: "Morning")
private let evening = SupplementSlot(id: "evening", label: "Evening")

@Suite struct SupplementTests {
    let daily = UUID(), twice = UUID(), mwf = UUID(), asNeeded = UUID()
    var items: [(id: UUID, schedule: SupplementSchedule)] {
        [(daily, .daily([morning])),
         (twice, .daily([evening, morning])),
         (mwf, .weekdays([2, 4, 6], [morning])),
         (asNeeded, .asNeeded)]
    }

    @Test func weekdaysFollowTheChosenDays() {
        #expect(sunday.weekday == 1)
        let sun = SupplementPlanner.occurrences(items: items, on: sunday)
        let mon = SupplementPlanner.occurrences(items: items, on: monday)
        #expect(!sun.contains { $0.itemID == mwf })
        #expect(mon.contains { $0.itemID == mwf })
        #expect(sun.count == 3 && mon.count == 4)
    }

    @Test func morningAndEveningAreSeparateOccurrencesInDayOrder() {
        let occ = SupplementPlanner.occurrences(items: items, on: sunday).filter { $0.itemID == twice }
        #expect(occ.map(\.slot.id) == ["morning", "evening"])
        #expect(Set(occ.map(\.id)).count == 2)
    }

    @Test func asNeededIsNeverScheduled() {
        #expect(!SupplementPlanner.occurrences(items: items, on: sunday).contains { $0.itemID == asNeeded })
    }

    @Test func summaryCountsOnlyScheduledOccurrences() {
        let occ = SupplementPlanner.occurrences(items: items, on: sunday)
        #expect(SupplementPlanner.summary(scheduled: occ, loggedOccurrenceIDs: [], asNeededToday: 0) == "3 for today")
        // An as-needed log and a log for another day do not count.
        let logged: Set<String> = [occ[0].id, "supp|x|2026-11-21|morning"]
        #expect(SupplementPlanner.summary(scheduled: occ, loggedOccurrenceIDs: logged, asNeededToday: 2) == "1 of 3 logged")
        #expect(SupplementPlanner.summary(scheduled: [], loggedOccurrenceIDs: [], asNeededToday: 1) == "1 as-needed logged today")
    }

    @Test func occurrenceIDsAreStablePerItemDayAndSlot() {
        let id = SupplementPlanner.occurrenceID(item: daily, day: sunday, slot: "morning")
        #expect(id == SupplementPlanner.occurrenceID(item: daily, day: sunday, slot: "morning"))
        #expect(id != SupplementPlanner.occurrenceID(item: daily, day: monday, slot: "morning"))
    }

    @Test func supplementsRoundTripAndMergeInBackups() throws {
        let item = BackupFile.SupplementItem(id: daily, name: "Fictional D", category: .vitamin, amount: "1000",
                                             unit: "IU", schedule: .weekdays([2, 4], [morning, evening]), notes: "with food",
                                             createdAt: Date(timeIntervalSince1970: 1), archivedAt: nil, sortOrder: 0)
        let log = BackupFile.SupplementLog(id: UUID(), itemID: daily, itemName: "Fictional D", occurrenceID: "supp|a",
                                           amount: "1000", unit: "IU", takenAt: Date(timeIntervalSince1970: 100),
                                           zoneID: "America/New_York", recordedAt: Date(timeIntervalSince1970: 100), note: "")
        var file = BackupFile(exportedAt: Date(), compounds: [], sites: [], plans: [], logs: [])
        file.supplementItems = [item]; file.supplementLogs = [log]
        let back = try BackupCodec.decode(try BackupCodec.encode(file))
        #expect(back.supplementItems == [item] && back.supplementLogs == [log])
        let first = BackupMerge.plan(back, existing: ExistingRecords())
        #expect(first.supplementItems.count == 1 && first.supplementLogs.count == 1)
        var after = ExistingRecords(); after.supplementItems = [daily]; after.supplementLogs = [log.id]
        #expect(BackupMerge.plan(back, existing: after).isEmpty)
        // A log for an item the file does not include is rejected.
        var bad = file; bad.supplementItems = []
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.encode(bad)) }
    }
}

@Suite struct SupplementSkipTests {
    private let day = LocalDay(2026, 12, 1)
    private var occ: [SupplementOccurrence] {
        ["Morning", "Noon", "Evening"].enumerated().map {
            SupplementOccurrence(itemID: UUID(uuidString: "00000000-0000-0000-0000-00000000000\($0.offset + 1)")!, day: day,
                                 slot: SupplementSlot(id: "s\($0.offset)", label: $0.element))
        }
    }

    @Test func aSkipIsSaidPlainlyAndCountsAsAnswered() {
        let o = occ
        #expect(SupplementPlanner.summary(scheduled: o, loggedOccurrenceIDs: [o[0].id], skippedOccurrenceIDs: [o[1].id],
                                          asNeededToday: 0) == "1 of 3 logged · 1 skipped")
        #expect(SupplementPlanner.summary(scheduled: o, loggedOccurrenceIDs: [o[0].id, o[2].id], skippedOccurrenceIDs: [o[1].id],
                                          asNeededToday: 0) == "2 logged · 1 skipped")
        #expect(SupplementPlanner.summary(scheduled: o, loggedOccurrenceIDs: [], skippedOccurrenceIDs: Set(o.map(\.id)),
                                          asNeededToday: 0) == "All 3 skipped")
        #expect(SupplementPlanner.summary(scheduled: [o[0]], loggedOccurrenceIDs: [], skippedOccurrenceIDs: [o[0].id],
                                          asNeededToday: 0) == "Skipped for today")
        // Logged wins over a leftover skip for the same slot.
        #expect(SupplementPlanner.summary(scheduled: [o[0]], loggedOccurrenceIDs: [o[0].id], skippedOccurrenceIDs: [o[0].id],
                                          asNeededToday: 0) == "Logged for today")
    }

    @Test func skipsTravelInABackupOnceAndNeverOverAnAnsweredSlot() throws {
        let skip = BackupFile.SupplementSkip(id: UUID(), itemID: UUID(), itemName: "Sample Creatine",
                                             occurrenceID: "a|2026-12-01|s0", recordedAt: Date(timeIntervalSince1970: 0))
        var file = BackupFile(exportedAt: Date(timeIntervalSince1970: 0), compounds: [], sites: [], plans: [], logs: [])
        file.extras = .init(supplementSkips: [skip])
        let decoded = try BackupCodec.decode(try BackupCodec.encode(file))
        #expect(BackupMerge.plan(decoded, existing: ExistingRecords()).supplementSkips == [skip])
        var here = ExistingRecords(); here.supplementOccurrences = [skip.occurrenceID]
        #expect(BackupMerge.plan(decoded, existing: here).supplementSkips.isEmpty)
    }
}

@Suite struct EntryArchiveTests {
    private let start = LocalDay(2026, 11, 25)
    private var plan: Plan { Plan(name: "Sample Blend", start: start, cadence: .everyNDays(7), timeZoneID: "America/New_York") }

    @Test func archivingStopsEverythingAfterTodayAndKeepsTheRest() throws {
        let today = LocalDay(2026, 12, 2)
        let archived = try #require(EntryArchive.archiving(plan, on: today))
        #expect(archived.archivedOn == today)
        #expect(archived.status(on: today) == .paused)
        #expect(archived.status(on: today.adding(days: 7)) == .paused)
        #expect(archived.status(on: start) == plan.status(on: start))
        #expect(EntryArchive.archiving(archived, on: today) == nil)
    }

    @Test func restoringResumesFromThatDayAndOldPlansDecodeAsActive() throws {
        let archived = try #require(EntryArchive.archiving(plan, on: LocalDay(2026, 12, 2)))
        let back = try #require(EntryArchive.restoring(archived, on: LocalDay(2026, 12, 16)))
        #expect(back.archivedOn == nil)
        #expect(back.status(on: LocalDay(2026, 12, 16)) == plan.status(on: LocalDay(2026, 12, 16)))
        #expect(back.status(on: LocalDay(2026, 12, 9)) == .paused)
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as! [String: Any]
        old.removeValue(forKey: "archivedOn")
        let decoded = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(decoded.archivedOn == nil)
    }
}

@Suite struct SourceCheckTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    @Test func dueEveryNinetyDaysOnlyWhileImporting() {
        #expect(!SourceCheck.isDue(connected: true, anyEnabled: true, paused: false, connectedSince: ago(89), lastReviewed: nil, now: now))
        #expect(SourceCheck.isDue(connected: true, anyEnabled: true, paused: false, connectedSince: ago(90), lastReviewed: nil, now: now))
        #expect(!SourceCheck.isDue(connected: true, anyEnabled: true, paused: false, connectedSince: ago(400), lastReviewed: ago(10), now: now))
        #expect(SourceCheck.isDue(connected: true, anyEnabled: true, paused: false, connectedSince: ago(400), lastReviewed: ago(91), now: now))
        #expect(!SourceCheck.isDue(connected: false, anyEnabled: true, paused: false, connectedSince: ago(400), lastReviewed: nil, now: now))
        #expect(!SourceCheck.isDue(connected: true, anyEnabled: false, paused: false, connectedSince: ago(400), lastReviewed: nil, now: now))
        #expect(!SourceCheck.isDue(connected: true, anyEnabled: true, paused: true, connectedSince: ago(400), lastReviewed: nil, now: now))
        #expect(!SourceCheck.isDue(connected: true, anyEnabled: true, paused: false, connectedSince: nil, lastReviewed: nil, now: now))
    }

    @Test func linesSayWhatArrivedAndWhatDidNot() {
        let zone = TimeZone(identifier: "America/New_York")!
        let day = LocalDay(2026, 11, 30)
        let r = { (k: ObservationKind, d: Int) in
            HealthRecord(id: "\(k)\(d)", kind: k, start: day.adding(days: -d).date(hour: 8, minute: 0, in: zone)!,
                         end: day.adding(days: -d).date(hour: 8, minute: 0, in: zone)!, value: 1, unit: "x",
                         sourceName: "Sample", detail: "", day: day.adding(days: -d))
        }
        let lines = SourceCheck.lines(enabled: [.steps, .weight], records: [r(.weight, 0), r(.weight, 3), r(.steps, 99)].filter { $0.kind == .weight },
                                      lookbackDays: 30, zone: zone)
        #expect(lines == [.init(kind: .weight, detail: "2 records in the last 30 days · newest Nov 30"),
                          .init(kind: .steps, detail: "Nothing received in the last 30 days")])
    }
}
