import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!

private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 8, _ min: Int = 0) -> Date {
    LocalDay(y, m, d).date(hour: h, minute: min, in: zone)!
}

private func sampleFile() -> BackupFile {
    let a = UUID(), b = UUID(), s1 = UUID(), s2 = UUID()
    let planA = Plan(id: a, name: "Fictional A", start: LocalDay(2026, 9, 2),
                     end: LocalDay(2026, 10, 27), cadence: .onOff(on: 5, off: 2),
                     timeZoneID: zoneID, reminder: ReminderTime(hour: 8, minute: 0),
                     pauses: [Pause(start: LocalDay(2026, 9, 9), end: LocalDay(2026, 9, 10))])
    let planB = Plan(id: b, name: "Fictional B", start: LocalDay(2026, 9, 21),
                     cadence: .weekdays([2, 5]), timeZoneID: zoneID)
    return BackupFile(
        exportedAt: at(2026, 9, 30),
        compounds: [
            .init(id: a, name: "Fictional A", unit: "mcg", usualAmount: "250", colorIndex: 0, isCustom: true, createdAt: at(2026, 9, 2)),
            .init(id: b, name: "Fictional, \"B\"", unit: "mg", usualAmount: "0.25", colorIndex: 1, isCustom: true, createdAt: at(2026, 9, 21)),
        ],
        sites: [
            .init(id: s1, name: "Abdomen, upper left", sortOrder: 0),
            .init(id: s2, name: "Custom spot", sortOrder: 9),
        ],
        plans: [
            .init(id: UUID(), compoundID: a, effectiveFrom: at(2026, 9, 2), plan: planA),
            .init(id: UUID(), compoundID: b, effectiveFrom: at(2026, 9, 21), plan: planB),
        ],
        logs: [
            .init(id: UUID(), compoundID: a, siteID: s1, occurrenceID: planA.occurrenceID(on: LocalDay(2026, 9, 18)),
                  amount: "250", unit: "mcg", eventTime: at(2026, 9, 18), zoneID: zoneID,
                  recordedAt: at(2026, 9, 18, 8, 1), note: "", isSkip: false),
            .init(id: UUID(), compoundID: b, siteID: s2, occurrenceID: nil,
                  amount: "0.125", unit: "mg", eventTime: at(2026, 9, 20), zoneID: "Europe/Paris",
                  recordedAt: at(2026, 9, 22), note: "backdated", isSkip: false),
            .init(id: UUID(), compoundID: a, siteID: nil, occurrenceID: planA.occurrenceID(on: LocalDay(2026, 9, 19)),
                  amount: "0", unit: "mcg", eventTime: at(2026, 9, 19), zoneID: zoneID,
                  recordedAt: at(2026, 9, 19), note: "", isSkip: true),
        ])
}

private func existing(after file: BackupFile) -> ExistingRecords {
    ExistingRecords(
        compounds: Set(file.compounds.map(\.id)),
        plans: Set(file.plans.map(\.id)),
        logs: Set(file.logs.map(\.id)),
        sitesByID: Set(file.sites.map(\.id)),
        sitesByName: Dictionary(uniqueKeysWithValues: file.sites.map { ($0.name.lowercased(), $0.id) }),
        occurrenceIDs: Set(file.logs.compactMap(\.occurrenceID)))
}

@Suite struct BackupTests {
    @Test func roundTripPreservesEveryField() throws {
        let file = sampleFile()
        let decoded = try BackupCodec.decode(BackupCodec.encode(file))
        #expect(decoded == file)
        #expect(decoded.logs[1].amount == "0.125")
        #expect(decoded.logs[1].unit == "mg")
        #expect(decoded.logs[1].zoneID == "Europe/Paris")
        #expect(decoded.logs[1].eventTime != decoded.logs[1].recordedAt)
        #expect(decoded.plans[0].plan.pauses.count == 1)
    }

    @Test func amountsKeepTheirPrecision() {
        #expect(BackupCodec.formatAmount(Decimal(string: "0.125")!) == "0.125")
        #expect(BackupCodec.parseAmount("0.125") == Decimal(string: "0.125"))
        #expect(BackupCodec.parseAmount("abc") == nil)
    }

    @Test func restoreOnACleanInstallAddsEverything() {
        let file = sampleFile()
        let plan = BackupMerge.plan(file, existing: ExistingRecords())
        #expect(plan.compounds.count == 2)
        #expect(plan.sites.count == 2)
        #expect(plan.plans.count == 2)
        #expect(plan.logs == file.logs)
        #expect(plan.alreadyPresent == 0)
    }

    @Test func importingTheSameBackupTwiceAddsNothing() {
        let file = sampleFile()
        let second = BackupMerge.plan(file, existing: existing(after: file))
        #expect(second.isEmpty)
        #expect(second.alreadyPresent == 9)
    }

    @Test func aSiteWithAnExistingNameIsReusedNotDuplicated() {
        let file = sampleFile()
        let local = UUID()
        let plan = BackupMerge.plan(file, existing: ExistingRecords(
            sitesByID: [local], sitesByName: ["abdomen, upper left": local]))
        #expect(plan.sites.map(\.name) == ["Custom spot"])
        #expect(plan.siteRemap[file.sites[0].id] == local)
    }

    @Test func aSecondRecordForAConfirmedOccurrenceBecomesAnExtra() {
        let file = sampleFile()
        let occ = file.logs[0].occurrenceID!
        let plan = BackupMerge.plan(file, existing: ExistingRecords(occurrenceIDs: [occ]))
        #expect(plan.logs.count == 3)
        #expect(plan.logs[0].occurrenceID == nil)
        #expect(plan.logs[2].occurrenceID != nil)
    }

    @Test func aTruncatedFileIsRejectedWhole() throws {
        let data = try BackupCodec.encode(sampleFile())
        for cut in [0, 10, data.count / 2, data.count - 2] {
            #expect(throws: BackupError.unreadable) {
                try BackupCodec.decode(data.prefix(cut))
            }
        }
        #expect(throws: BackupError.unreadable) { try BackupCodec.decode(Data("not json".utf8)) }
    }

    @Test func aNewerFormatVersionIsRejectedWithItsNumber() throws {
        var file = sampleFile()
        file.schemaVersion = 99
        let data = try BackupCodec.encode(file)
        #expect(throws: BackupError.unsupportedVersion(99)) { try BackupCodec.decode(data) }
    }

    @Test func malformedRowsAreRejectedWithAUsefulError() throws {
        var badAmount = sampleFile()
        badAmount.logs[1].amount = "lots"
        #expect(throws: BackupError.badAmount("log \(badAmount.logs[1].id.uuidString)")) {
            try BackupCodec.decode(BackupCodec.encode(badAmount))
        }

        var orphan = sampleFile()
        orphan.logs[0].compoundID = UUID()
        #expect(throws: BackupError.missingCompound("log \(orphan.logs[0].id.uuidString)")) {
            try BackupCodec.decode(BackupCodec.encode(orphan))
        }

        var twice = sampleFile()
        twice.logs.append(twice.logs[0])
        #expect(throws: BackupError.duplicateID(twice.logs[0].id.uuidString)) {
            try BackupCodec.decode(BackupCodec.encode(twice))
        }
        #expect(BackupError.unreadable.errorDescription?.contains("Nothing was changed") == true)
    }
}

@Suite struct CSVTests {
    @Test func quotesCommasQuotesAndNewlines() {
        let out = CSV.table(header: ["Entry", "Note"], rows: [["Fictional, \"B\"", "line1\nline2"], ["A", ""]])
        #expect(out == "Entry,Note\r\n\"Fictional, \"\"B\"\"\",\"line1\nline2\"\r\nA,\r\n")
    }

    @Test func neutralisesFormulaText() {
        #expect(CSV.text("=SUM(A1)") == "'=SUM(A1)")
        #expect(CSV.text("@home") == "'@home")
        #expect(CSV.text("felt fine") == "felt fine")
        #expect(CSV.text("") == "")
    }
}

@Suite struct ReminderQueueTests {
    private func plan(_ name: String, start: LocalDay, end: LocalDay? = nil,
                      _ cadence: Cadence = .everyNDays(1), at hour: Int = 8) -> Plan {
        Plan(name: name, start: start, end: end, cadence: cadence, timeZoneID: zoneID,
             reminder: ReminderTime(hour: hour, minute: 0))
    }

    @Test func anExpiredPlanQueuesNothing() {
        let expired = plan("Fictional A", start: LocalDay(2026, 9, 2), end: LocalDay(2026, 10, 27))
        #expect(ReminderQueue.desired(plans: [expired], after: at(2026, 10, 28, 0, 1)).isEmpty)
        // On its last day, only that day's reminder remains.
        let last = ReminderQueue.desired(plans: [expired], after: at(2026, 10, 27, 0, 1))
        #expect(last.count == 1)
    }

    @Test func confirmedOrSkippedOccurrencesGetNoReminder() {
        let p = plan("Fictional A", start: LocalDay(2026, 9, 2))
        let now = at(2026, 9, 18, 6)
        let all = ReminderQueue.desired(plans: [p], after: now, windowDays: 3)
        let today = p.occurrenceID(on: LocalDay(2026, 9, 18))
        #expect(all.first?.occurrenceID == today)
        let rest = ReminderQueue.desired(plans: [p], confirmed: [today], after: now, windowDays: 3)
        #expect(rest.count == all.count - 1)
        #expect(!rest.contains { $0.occurrenceID == today })
    }

    @Test func theQueueIsCappedAcrossPlansEarliestFirst() {
        let plans = (0..<5).map { plan("Fictional \($0)", start: LocalDay(2026, 9, 2), at: 8 + $0) }
        let q = ReminderQueue.desired(plans: plans, after: at(2026, 9, 18, 6), windowDays: 30, limit: 48)
        #expect(q.count == 48)
        #expect(q.map(\.fireDate) == q.map(\.fireDate).sorted())
        #expect(Set(q.map(\.id)).count == 48)
        #expect(LocalDay(q.last!.fireDate, in: zone) <= LocalDay(2026, 9, 27))
    }

    @Test func shorteningOnePlanRemovesOnlyItsObsoleteReminders() {
        var a = plan("Fictional A", start: LocalDay(2026, 9, 2), end: LocalDay(2026, 9, 30))
        let b = plan("Fictional B", start: LocalDay(2026, 9, 2), at: 20)
        let now = at(2026, 9, 18, 6)
        let before = ReminderQueue.desired(plans: [a, b], after: now, windowDays: 5)
        let pending = Set(before.map(\.id)).union(["someone.elses|notification"])

        a.end = LocalDay(2026, 9, 19)
        let after = ReminderQueue.desired(plans: [a, b], after: now, windowDays: 5)
        let diff = ReminderQueue.reconcile(desired: after, pending: pending)

        #expect(diff.add.isEmpty)
        #expect(diff.remove.count == 4) // Sept 20, 21, 22, 23 for plan A
        #expect(diff.remove.allSatisfy { $0.contains(a.id.uuidString) })
        #expect(!diff.remove.contains("someone.elses|notification"))
        #expect(after.filter { $0.planID == b.id }.count == before.filter { $0.planID == b.id }.count)
    }

    @Test func changingTheReminderTimeReplacesPendingReminders() {
        var p = plan("Fictional A", start: LocalDay(2026, 9, 2))
        let now = at(2026, 9, 18, 6)
        let before = ReminderQueue.desired(plans: [p], after: now, windowDays: 2)
        p.reminder = ReminderTime(hour: 21, minute: 30)
        let after = ReminderQueue.desired(plans: [p], after: now, windowDays: 2)
        let diff = ReminderQueue.reconcile(desired: after, pending: Set(before.map(\.id)))
        #expect(diff.add.count == 3)
        #expect(diff.remove.count == 3)
    }

    @Test func turningRemindersOffRemovesThem() {
        var p = plan("Fictional A", start: LocalDay(2026, 9, 2))
        let now = at(2026, 9, 18, 6)
        let before = ReminderQueue.desired(plans: [p], after: now, windowDays: 2)
        p.reminder = nil
        let diff = ReminderQueue.reconcile(
            desired: ReminderQueue.desired(plans: [p], after: now, windowDays: 2),
            pending: Set(before.map(\.id)))
        #expect(diff.add.isEmpty)
        #expect(diff.remove.count == 3)
    }
}
