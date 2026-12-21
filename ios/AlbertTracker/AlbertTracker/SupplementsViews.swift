import AlbertCore
import SwiftData
import SwiftUI

// Supplements & Medications. The person's own items and what they recorded,
// kept apart from peptide plans: nothing here counts toward dose numbers or
// injection-site history. Saving an item never records it as taken.

enum SupplementPrefs {
    static let showOnHome = "supplements.showOnHome"
    static let expanded = "supplements.expanded"
}

/// "Skip for today": the person's answer for one scheduled slot, with
/// nothing taken. Logging that slot later replaces it.
@Model
final class SupplementSkip {
    @Attribute(.unique) var id: UUID
    var itemID: UUID
    var itemName: String
    /// "item|2026-12-01|slot", the slot it answers.
    var occurrenceID: String
    var recordedAt: Date

    init(id: UUID = UUID(), itemID: UUID, itemName: String, occurrenceID: String, recordedAt: Date = Date()) {
        self.id = id; self.itemID = itemID; self.itemName = itemName
        self.occurrenceID = occurrenceID; self.recordedAt = recordedAt
    }
}

// MARK: Recording, receipts and Undo

@MainActor
enum SupplementRecords {
    /// Erases an item for good: the item, every entry logged for it, and any
    /// removed entries of it kept for Put back. Only after the person confirms.
    static func delete(_ item: SupplementItem, context: ModelContext) {
        let id = item.id
        for l in (try? context.fetch(FetchDescriptor<SupplementLog>(predicate: #Predicate { $0.itemID == id }))) ?? [] {
            context.delete(l)
        }
        for r in (try? context.fetch(FetchDescriptor<RemovedRecord>())) ?? [] where r.supplementLog?.itemID == id {
            context.delete(r)
        }
        for k in (try? context.fetch(FetchDescriptor<SupplementSkip>(predicate: #Predicate { $0.itemID == id }))) ?? [] {
            context.delete(k)
        }
        for p in (try? context.fetch(FetchDescriptor<SupplementPause>(predicate: #Predicate { $0.itemID == id }))) ?? [] {
            context.delete(p)
        }
        for b in (try? context.fetch(FetchDescriptor<SupplementSupply>(predicate: #Predicate { $0.itemID == id }))) ?? [] {
            context.delete(b)
        }
        SupplementLinks.remove(for: id, in: context)
        context.delete(item)
        try? context.save()
    }

    static func log(_ id: UUID?, in context: ModelContext) -> SupplementLog? {
        guard let id else { return nil }
        var d = FetchDescriptor<SupplementLog>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return (try? context.fetch(d))?.first
    }

    /// "2000 IU · 8:05 AM"
    static func line(_ log: SupplementLog) -> String {
        let time = log.takenAt.formatted(date: .omitted, time: .shortened)
        return log.amountLine.isEmpty ? time : "\(log.amountLine) · \(time)"
    }

    /// The receipt for a save that has already succeeded.
    static func saved(_ log: SupplementLog, before: LogSnapshot?, context: ModelContext, now: Date) -> SavedNotice {
        let zone = TimeZone.current
        let day = LocalDay(log.takenAt, in: zone)
        let isToday = day == LocalDay(now, in: zone)
        let headline: String
        if let before {
            let moved = LocalDay(before.eventTime, in: zone) != day
            headline = moved ? "Moved to \(day.shortDisplay)" : (isToday ? "Updated" : "Updated · \(day.shortDisplay)")
        } else {
            headline = isToday ? "Logged" : "Logged under \(day.shortDisplay)"
        }
        var notice = SavedNotice(kind: before == nil ? .saved : .updated, eventID: log.id, headline: headline,
                                 entry: log.itemName, detail: line(log),
                                 ticket: UndoTicket(recordID: log.id, before: before, after: log.snapshot),
                                 changes: before.map { Receipts.changeLines(from: $0, to: log.snapshot, context: context) } ?? [])
        notice.isSupplement = true
        return notice
    }

    /// Undo for a supplement record, with the same rule as doses: it acts
    /// only if the record is still exactly as that save left it.
    static func undo(_ ticket: UndoTicket, context: ModelContext) -> SavedNotice {
        let record = log(ticket.recordID, in: context)
        let name = record?.itemName ?? "Item"
        func info(_ headline: String, _ detail: String) -> SavedNotice {
            var n = SavedNotice(kind: .info, eventID: nil, headline: headline, entry: name, detail: detail)
            n.isSupplement = true
            return n
        }
        switch UndoPlanner.decide(ticket, current: record?.snapshot) {
        case .gone:
            return info("Nothing to undo", "That entry has already been removed.")
        case .changedSince:
            return info("Can't undo that earlier change",
                        "You changed this entry again after that save, so ALBERT kept your newer change.")
        case .remove:
            guard let record else { return info("Not undone", "Nothing was changed.") }
            context.delete(record)
            guard (try? context.save()) != nil else { context.rollback(); return info("Not undone", "ALBERT could not save that change. Try again.") }
            var undone = info("Undone", "Removed that entry.")
            undone = SavedNotice(kind: .undone, eventID: nil, headline: undone.headline, entry: undone.entry, detail: undone.detail)
            undone.isSupplement = true
            return undone
        case .restore(let before):
            guard let record else { return info("Not undone", "Nothing was changed.") }
            let undone = record.snapshot
            record.amountText = before.amount
            record.unit = before.unit
            record.takenAt = before.eventTime
            record.occurrenceID = before.occurrenceID
            guard (try? context.save()) != nil else { context.rollback(); return info("Not undone", "ALBERT could not save that change. Try again.") }
            var n = SavedNotice(kind: .restored, eventID: record.id, headline: "Restored", entry: name,
                                detail: line(record),
                                changes: Receipts.changeLines(from: undone, to: record.snapshot, context: context))
            n.isSupplement = true
            return n
        }
    }

    /// The occurrence a log on `day` confirms: the first scheduled slot that
    /// day not already logged. Nil when the item is not scheduled then.
    static func openOccurrence(for item: SupplementItem, on day: LocalDay, taken: Set<String>) -> String? {
        SupplementPlanner.occurrences(items: [(item.id, item.schedule)], on: day)
            .first { !taken.contains($0.id) }?.id
    }
}

// MARK: Log sheet

struct SupplementLogTarget: Identifiable {
    let id = UUID()
    let item: SupplementItem
    /// The scheduled occurrence tapped on Home, if any.
    var occurrenceID: String? = nil
    var editing: SupplementLog? = nil
    var defaultTime: Date? = nil
}

/// Confirm what was actually taken and when, or correct a saved entry.
struct SupplementLogSheet: View {
    let target: SupplementLogTarget
    var onSaved: ((SupplementLog, LogSnapshot?) -> Void)? = nil
    /// Told after a slot is skipped, for the receipt.
    var onSkipped: ((SavedNotice) -> Void)? = nil
    /// Given, removing happens at once and the screen shows a receipt with
    /// Put back. Without it, the sheet asks first.
    var onRemoved: ((SavedNotice) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var logs: [SupplementLog]
    @Query private var skips: [SupplementSkip]
    @Query private var pauses: [SupplementPause]

    @State private var amountText = ""
    @State private var unit = ""
    @State private var takenAt = Date()
    @State private var note = ""
    @State private var loaded = false
    /// Set on the first Save so a second tap cannot make a second record.
    @State private var finished = false
    @State private var saveFailed = false
    @State private var confirmRemove = false
    @State private var pausing = false
    @State private var pauseNote = "Out of it"
    /// The entries have settled on another amount than the saved one.
    @State private var drift: AmountDrift.Finding?
    /// What the person chose, said back in place of the question.
    @State private var driftAnswer: String?

    var body: some View {
        NavigationStack {
            Form {
                if target.editing == nil, drift != nil || driftAnswer != nil {
                    driftSection
                }
                Section {
                    HStack {
                        Text("Amount")
                        Spacer()
                        TextField("Optional", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110)
                        TextField("Unit", text: $unit)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80)
                    }
                    DatePicker("When you took it", selection: $takenAt, in: ...max(clock.now, takenAt))
                } header: {
                    Text(target.item.name)
                } footer: {
                    Text("Set the actual time, even if you are entering it later.")
                }
                Section("Note") {
                    TextField("Optional", text: $note, axis: .vertical).lineLimit(1...3)
                }
                if let editing = target.editing {
                    Section {
                        Button(onRemoved == nil ? "Remove from record…" : "Remove from record", role: .destructive) {
                            if let onRemoved {
                                if let n = Receipts.removed(editing, context: context, now: clock.now) {
                                    dismiss()
                                    onRemoved(n)
                                }
                            } else {
                                confirmRemove = true
                            }
                        }
                    } footer: {
                        Text("Recorded \(editing.recordedAt.formatted(date: .abbreviated, time: .shortened)). A removed entry is kept in Data › Removed entries and can be put back.")
                    }
                    .confirmationDialog("Remove this entry from your record?", isPresented: $confirmRemove,
                                        titleVisibility: .visible) {
                        Button("Remove from record", role: .destructive) {
                            if (try? RecordTrail.remove(editing, context: context, now: clock.now)) != nil { dismiss() }
                        }
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("It is kept exactly as it is in Data › Removed entries, where you can put it back.")
                    }
                }
                pauseSection
            }
            .albertList()
            .navigationTitle(target.editing == nil ? "Log" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    // A new entry says what the button does; a filled button marks it as the one action.
                    Button(target.editing == nil ? "Log it" : "Save") { save() }
                        .sheetPrimaryAction()
                        .disabled(!amountValid)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let occ = skippable {
                    let day = LocalDay(takenAt, in: .current)
                    Button { skip(occ) } label: {
                        Label(day == LocalDay(clock.now, in: .current) ? "Skip for today" : "Skip for \(day.shortDisplay)",
                              systemImage: "forward.end.fill")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.onDue)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Theme.due, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .accessibilityHint("Records that you skipped \(target.item.name). Nothing is logged as taken.")
                }
            }
            .onAppear(perform: load)
            .alert("Not saved", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("ALBERT could not save this entry, so nothing was changed. Try again.")
            }
        }
    }

    // MARK: Saved amount that no longer matches the entries

    private var savedLine: String { target.item.amountLine }

    /// Both facts and both choices, with no recommendation: the person
    /// already chose what they take; this only asks what the saved amount
    /// should say. Nothing changes until they tap.
    @ViewBuilder private var driftSection: some View {
        Section {
            if let driftAnswer {
                Text(driftAnswer).foregroundStyle(.secondary)
            } else if let d = drift {
                Text("Your last \(d.count) entries were \(d.line), since \(d.since.formatted(.dateTime.month(.abbreviated).day())). "
                     + (savedLine.isEmpty ? "No amount is saved for \(target.item.name)." : "The saved amount is \(savedLine)."))
                // Same colour and weight for both: neither is the suggested one.
                Button("Save \(d.line) as the amount") { useDrift(d) }.foregroundStyle(Theme.accent)
                Button(savedLine.isEmpty ? "Leave it blank" : "Keep \(savedLine)") { keepSaved(d) }.foregroundStyle(Theme.accent)
            }
        } header: {
            Text("Saved amount")
        }
    }

    private static func keptKey(_ item: SupplementItem) -> String { "amountDrift.kept.\(item.id.uuidString)" }

    private func findDrift() {
        let id = target.item.id
        let entries = logs.filter { $0.itemID == id }
            .map { AmountDrift.Entry(amount: $0.amountText, unit: $0.unit, date: $0.takenAt) }
        guard let d = AmountDrift.check(savedAmount: target.item.amountText, savedUnit: target.item.unit, entries: entries),
              UserDefaults.standard.string(forKey: Self.keptKey(target.item)) != d.key else { return }
        drift = d
    }

    private func useDrift(_ d: AmountDrift.Finding) {
        let item = target.item
        let old = (item.amountText, item.unit)
        let wasPrefilled = amountText == item.amountText && unit == item.unit
        item.amountText = d.amount; item.unit = d.unit
        do { try context.save() } catch {
            context.rollback(); item.amountText = old.0; item.unit = old.1; saveFailed = true; return
        }
        if wasPrefilled { amountText = d.amount; unit = d.unit }
        UserDefaults.standard.removeObject(forKey: Self.keptKey(item))
        withAnimation { driftAnswer = "The saved amount is now \(d.line). Your earlier entries are unchanged." }
    }

    private func keepSaved(_ d: AmountDrift.Finding) {
        UserDefaults.standard.set(d.key, forKey: Self.keptKey(target.item))
        withAnimation {
            driftAnswer = (savedLine.isEmpty ? "Left blank." : "Kept \(savedLine).")
                + " ALBERT won't ask about \(d.line) again for \(target.item.name)."
        }
    }

    /// The scheduled slot this sheet would skip on the chosen day: the one
    /// tapped, or the first one that day not yet logged or skipped. Nil for a
    /// correction, an as-needed item, or a day with nothing scheduled.
    /// Pause the item from here, for when it has run out: no daily Skip
    /// until it is back. Paused, the row says since when and offers Resume.
    @ViewBuilder private var pauseSection: some View {
        if target.item.archivedAt == nil {
            Section {
                if let open = SupplementPauses.open(target.item.id, pauses) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paused since \(LocalDay(key: open.fromDay)?.display ?? open.fromDay)")
                        if !open.note.isEmpty { Text(open.note).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    .accessibilityElement(children: .combine)
                    Button("Resume from today") { SupplementPauses.resume(open, context: context, now: clock.now) }
                        .foregroundStyle(Theme.accent)
                    BuyAgainButton(item: target.item)
                } else {
                    BuyAgainButton(item: target.item)
                    Button("Pause for now") { pauseNote = "Out of it"; pausing = true }
                        .foregroundStyle(Theme.accent)
                        .alert("Pause \(target.item.name)?", isPresented: $pausing) {
                            TextField("Note (optional)", text: $pauseNote)
                            Button("Cancel", role: .cancel) {}
                            Button("Pause") {
                                SupplementPauses.pause(target.item, note: pauseNote, context: context, now: clock.now)
                                if target.editing == nil { dismiss() }
                            }
                        } message: {
                            Text("From today until you resume it.")
                        }
                }
            } footer: {
                Text("For when you've run out. While paused it isn't due on Home and isn't counted as skipped. Resume here or on the item when you have it again.")
            }
        }
    }

    private var skippable: String? {
        guard target.editing == nil else { return nil }
        let day = LocalDay(takenAt, in: .current)
        if let occ = target.occurrenceID, occ.contains("|\(day.description)|") {
            return logs.contains { $0.occurrenceID == occ } || skips.contains { $0.occurrenceID == occ } ? nil : occ
        }
        let answered = Set(logs.compactMap(\.occurrenceID)).union(skips.map(\.occurrenceID))
        return SupplementRecords.openOccurrence(for: target.item, on: day, taken: answered)
    }

    private func skip(_ occurrence: String) {
        guard !finished else { return }
        finished = true
        context.insert(SupplementSkip(itemID: target.item.id, itemName: target.item.name, occurrenceID: occurrence))
        do { try context.save() } catch { context.rollback(); finished = false; saveFailed = true; return }
        let day = LocalDay(takenAt, in: .current)
        var n = SavedNotice(kind: .skipped, eventID: nil,
                            headline: day == LocalDay(clock.now, in: .current) ? "Skipped for today" : "Skipped · \(day.shortDisplay)",
                            entry: target.item.name, detail: "Nothing was logged. Undo is on its row.")
        n.isSupplement = true
        onSkipped?(n)
        dismiss()
    }

    private var amountValid: Bool {
        let t = amountText.trimmingCharacters(in: .whitespaces)
        return t.isEmpty || ((try? Decimal(t, format: .number)) ?? -1) > 0
    }

    private var amountString: String {
        let t = amountText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let d = try? Decimal(t, format: .number) else { return "" }
        return BackupCodec.formatAmount(d)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let e = target.editing {
            amountText = e.amountText; unit = e.unit; takenAt = e.takenAt; note = e.note
        } else {
            amountText = target.item.amountText; unit = target.item.unit
            takenAt = target.defaultTime ?? clock.now
            findDrift()
        }
    }

    private func save() {
        guard !finished, amountValid else { return }
        finished = true
        let zone = TimeZone.current
        let day = LocalDay(takenAt, in: zone)

        if let e = target.editing {
            let before = e.snapshot
            e.amountText = amountString; e.unit = unit; e.takenAt = takenAt; e.note = note
            // A scheduled confirmation moved to another day no longer confirms the original slot.
            if let occ = e.occurrenceID, !occ.contains("|\(day.description)|") {
                let taken = Set(logs.filter { $0.id != e.id }.compactMap(\.occurrenceID))
                e.occurrenceID = SupplementRecords.openOccurrence(for: target.item, on: day, taken: taken)
            }
            finish(e, before: before, receipt: e.snapshot != before)
            return
        }

        let taken = Set(logs.compactMap(\.occurrenceID))
        // Confirming a scheduled row twice updates the first record instead of adding one.
        if let occ = target.occurrenceID, occ.contains("|\(day.description)|"),
           let existing = logs.first(where: { $0.occurrenceID == occ }) {
            let before = existing.snapshot
            existing.amountText = amountString; existing.unit = unit; existing.takenAt = takenAt; existing.note = note
            finish(existing, before: before, receipt: existing.snapshot != before)
            return
        }
        let occurrence: String?
        if let occ = target.occurrenceID, occ.contains("|\(day.description)|") {
            occurrence = occ
        } else {
            occurrence = SupplementRecords.openOccurrence(for: target.item, on: day, taken: taken)
        }
        let log = SupplementLog(itemID: target.item.id, itemName: target.item.name, occurrenceID: occurrence,
                                amountText: amountString, unit: unit, takenAt: takenAt,
                                zoneID: zone.identifier, recordedAt: Date(), note: note)
        context.insert(log)
        // Taken after all: the log replaces an earlier skip of the same slot.
        for k in skips where k.occurrenceID == occurrence { context.delete(k) }
        finish(log, before: nil, receipt: true)
    }

    /// Saves, and only then reports back. A change to the note alone is
    /// saved without a receipt.
    private func finish(_ log: SupplementLog, before: LogSnapshot?, receipt: Bool) {
        if context.hasChanges {
            do { try context.save() } catch {
                context.rollback(); finished = false; saveFailed = true; return
            }
        }
        if receipt { onSaved?(log, before) }
        dismiss()
    }
}

// MARK: Home section

/// Below the Today timeline: collapsed to one summary line, expanded to the
/// day's items by time of day.
struct SupplementsSection: View {
    @Binding var notice: SavedNotice?

    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SupplementItem.sortOrder) private var allItems: [SupplementItem]
    @Query(sort: \SupplementLog.takenAt) private var logs: [SupplementLog]
    @Query private var skips: [SupplementSkip]
    @Query private var compounds: [Compound]
    @AppStorage(SupplementPrefs.expanded) private var expanded = false
    @AppStorage(DuplicateMatch.keptBothKey + ".rev") private var keptRevision = 0

    @State private var logging: SupplementLogTarget?
    @State private var addingItem = false

    @Query private var pauses: [SupplementPause]
    @Query private var supplies: [SupplementSupply]
    private var pausedToday: Set<UUID> { SupplementPauses.paused(on: today, pauses) }
    /// Paused items rest: not listed, not due, not counted.
    private var items: [SupplementItem] { allItems.filter { $0.archivedAt == nil && !pausedToday.contains($0.id) } }
    private var today: LocalDay { LocalDay(clock.now, in: .current) }
    private var todaysLogs: [SupplementLog] { logs.filter { LocalDay($0.takenAt, in: .current) == today } }

    var body: some View {
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let scheduled = SupplementPlanner.occurrences(items: items.map { ($0.id, $0.schedule) }, on: today)
        let byOccurrence = Dictionary(todaysLogs.compactMap { l in l.occurrenceID.map { ($0, l) } },
                                      uniquingKeysWith: { a, _ in a })
        let asNeeded = items.filter { $0.schedule == .asNeeded }
        let asNeededIDs = Set(asNeeded.map(\.id))
        let asNeededToday = todaysLogs.filter { asNeededIDs.contains($0.itemID) }.count
        let skipped = Dictionary(skips.map { ($0.occurrenceID, $0) }, uniquingKeysWith: { a, _ in a })
        let summary = SupplementPlanner.summary(scheduled: scheduled, loggedOccurrenceIDs: Set(byOccurrence.keys),
                                                skippedOccurrenceIDs: Set(skipped.keys), asNeededToday: asNeededToday)

        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { expanded.toggle() }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Supplements & Medications").eyebrow()
                        Text(summary).font(.headline).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Supplements & Medications, \(summary)")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityHint(expanded ? "Collapses the list" : "Shows today's items")
            .accessibilityAddTraits(.isButton)

            ForEach(DuplicateMatch.find(items: items, compounds: compounds)) { DuplicateNotice(match: $0) }
            ForEach(SupplyStatus.notices(items: items, supplies: supplies, pausedToday: pausedToday, logs: logs, now: clock.now),
                    id: \.id) { n in
                VStack(alignment: .leading, spacing: 4) {
                    Label(n.text, systemImage: "shippingbox")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .labelStyle(.titleAndIcon)
                    if let item = items.first(where: { $0.id == n.id }) {
                        BuyAgainButton(item: item).font(.subheadline.weight(.semibold))
                    }
                }
            }

            if expanded {
                let groups = Dictionary(grouping: scheduled, by: \.slot.label)
                    .sorted { ($0.value.first?.slot.sortKey ?? 0) < ($1.value.first?.slot.sortKey ?? 0) }
                ForEach(groups, id: \.key) { label, occurrences in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        // Still to record first, then what is logged; each in
                        // the order the person keeps their list.
                        ForEach(occurrences.sorted {
                            let a = byOccurrence[$0.id] != nil || skipped[$0.id] != nil
                            let b = byOccurrence[$1.id] != nil || skipped[$1.id] != nil
                            if a != b { return !a }
                            return (byID[$0.itemID]?.sortOrder ?? 0) < (byID[$1.itemID]?.sortOrder ?? 0)
                        }) { occ in
                            if let item = byID[occ.itemID] {
                                scheduledRow(item, occ, logged: byOccurrence[occ.id],
                                             skipped: byOccurrence[occ.id] == nil ? skipped[occ.id] : nil)
                            }
                        }
                    }
                }
                if !asNeeded.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("As needed").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(asNeeded) { item in
                            asNeededRow(item, logs: todaysLogs.filter { $0.itemID == item.id })
                        }
                    }
                }
                if scheduled.isEmpty && asNeeded.isEmpty {
                    Text("Nothing scheduled today.").font(.subheadline).foregroundStyle(.secondary)
                }
                PausedItemsLine(items: allItems.filter { $0.archivedAt == nil }, pauses: pauses)
                Divider().overlay(Theme.hairline)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { footerLinks }
                    VStack(alignment: .leading, spacing: 12) { footerLinks }
                }
            }
        }
        .albertCard()
        .sheet(item: $logging) { target in
            SupplementLogSheet(target: target, onSaved: { log, before in
                notice = SupplementRecords.saved(log, before: before, context: context, now: clock.now)
            }, onSkipped: { notice = $0 }, onRemoved: { notice = $0 })
        }
        .sheet(isPresented: $addingItem) { NavigationStack { SupplementItemEditor(item: nil) } }
    }

    @ViewBuilder private var footerLinks: some View {
        NavigationLink { SupplementHistoryView() } label: {
            Label("View history", systemImage: "clock.arrow.circlepath")
        }
        NavigationLink { SupplementListView() } label: {
            Label("Manage", systemImage: "slider.horizontal.3")
        }
        Button { addingItem = true } label: { Label("Add item", systemImage: "plus") }
    }

    private func detail(_ item: SupplementItem) -> String? {
        let parts = [item.amountLine.isEmpty ? nil : item.amountLine, item.category?.title].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Scheduled for a time that has not come yet today.
    private func isLater(_ occ: SupplementOccurrence) -> Bool {
        let known = occ.slot.hour != nil || SupplementSlot.presets.map { $0.lowercased() }.contains(occ.slot.label.lowercased())
        let cal = Calendar.current
        let now = cal.component(.hour, from: clock.now) * 60 + cal.component(.minute, from: clock.now)
        return known && occ.slot.sortKey > now
    }

    private func scheduledRow(_ item: SupplementItem, _ occ: SupplementOccurrence, logged: SupplementLog?,
                              skipped: SupplementSkip?) -> some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                           : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                if let logged {
                    StateWord(text: "Logged · \(logged.takenAt.formatted(date: .omitted, time: .shortened))")
                } else if skipped != nil {
                    StateWord(text: "Skipped")
                } else if isLater(occ) {
                    StateWord(text: "Later · \(occ.slot.label)")
                } else {
                    StateWord(text: "Due", strong: true)
                }
                Text(item.name).font(.body.weight(.medium))
                if let d = logged.map({ $0.amountLine }).flatMap({ $0.isEmpty ? nil : $0 }) ?? detail(item) {
                    Text(d).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if !large { Spacer(minLength: 8) }
            if let logged {
                Button("Edit") { logging = SupplementLogTarget(item: item, editing: logged) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    .accessibilityLabel("Edit \(item.name), logged at \(logged.takenAt.formatted(date: .omitted, time: .shortened))")
            } else if let skipped {
                Button("Undo") {
                    // The skip's receipt goes with it.
                    if notice?.kind == .skipped, notice?.isSupplement == true { notice = nil }
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
                        context.delete(skipped)
                        try? context.save()
                    }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                .accessibilityLabel("Undo skip for \(item.name)")
            } else {
                Button { logging = SupplementLogTarget(item: item, occurrenceID: occ.id) } label: {
                    Label("Log", systemImage: "checkmark")
                }
                .buttonStyle(QuietCapsule())
                .accessibilityLabel("Log \(item.name), \(occ.slot.label)")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            logging = logged.map { SupplementLogTarget(item: item, editing: $0) }
                ?? SupplementLogTarget(item: item, occurrenceID: occ.id)
        }
    }

    private func asNeededRow(_ item: SupplementItem, logs: [SupplementLog]) -> some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                           : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.body.weight(.medium))
                if let last = logs.last {
                    Button {
                        logging = SupplementLogTarget(item: item, editing: last)
                    } label: {
                        Text(logs.count == 1 ? "Logged · \(last.takenAt.formatted(date: .omitted, time: .shortened))"
                                             : "Logged \(logs.count)× today · last \(last.takenAt.formatted(date: .omitted, time: .shortened))")
                            .font(.subheadline).foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit the latest entry")
                } else if let d = detail(item) {
                    Text(d).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if !large { Spacer(minLength: 8) }
            Button { logging = SupplementLogTarget(item: item) } label: { Label("Log", systemImage: "plus") }
                .buttonStyle(QuietCapsule())
                .accessibilityLabel("Log \(item.name)")
        }
    }
}

// MARK: Item editor

struct SupplementItemEditor: View {
    let item: SupplementItem?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var allItems: [SupplementItem]

    enum Kind: String, CaseIterable, Identifiable { case daily = "Daily", weekdays = "Selected days", asNeeded = "As needed"; var id: String { rawValue } }

    @State private var name = ""
    @State private var category: SupplementCategory?
    @State private var amountText = ""
    @State private var unit = ""
    @State private var kind: Kind = .daily
    @State private var weekdays: Set<Int> = [2, 3, 4, 5, 6]
    @State private var slots: [SupplementSlot] = [SupplementSlot(id: "morning", label: "Morning")]
    @State private var notes = ""
    @State private var loaded = false
    @State private var confirmArchive = false
    @State private var movingToProtocols = false
    @State private var confirmDelete = false
    @Query private var itemLogs: [SupplementLog]

    private let dayNames = ["S", "M", "T", "W", "T", "F", "S"]
    private let dayFull = Calendar.current.weekdaySymbols

    var body: some View {
        Form {
            Section {
                TextField("Name, as you write it", text: $name)
                Picker("Category", selection: $category) {
                    Text("None").tag(SupplementCategory?.none)
                    ForEach(SupplementCategory.allCases) { Text($0.title).tag(SupplementCategory?.some($0)) }
                }
                HStack {
                    Text("Amount")
                    Spacer()
                    TextField("Optional", text: $amountText).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).frame(maxWidth: 110)
                    TextField("Unit", text: $unit).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                }
            } footer: {
                Text("The category is your own label.")
            }

            Section {
                Picker("Schedule", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if kind == .weekdays {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { d in
                            let on = weekdays.contains(d)
                            Button {
                                if on { weekdays.remove(d) } else { weekdays.insert(d) }
                            } label: {
                                Text(dayNames[d - 1]).font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .foregroundStyle(on ? Theme.onAccent : Theme.accent)
                                    .background(on ? Theme.accent : Theme.well, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(dayFull[d - 1])
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            } header: {
                Text("Schedule")
            } footer: {
                Text(kind == .asNeeded ? "Log it whenever you take it. It is never counted as scheduled."
                                       : "Saving an item never records it as taken.")
            }

            if kind != .asNeeded {
                Section {
                    ForEach(SupplementSlot.presets, id: \.self) { label in
                        let on = slots.contains { $0.label == label && $0.hour == nil }
                        Button {
                            if on { slots.removeAll { $0.label == label && $0.hour == nil } }
                            else { slots.append(SupplementSlot(id: label.lowercased(), label: label)) }
                        } label: {
                            HStack {
                                Text(label).foregroundStyle(.primary)
                                Spacer()
                                if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    ForEach($slots.filter { $0.wrappedValue.hour != nil }) { $slot in
                        DatePicker(slot.label, selection: Binding(
                            get: { Calendar.current.date(bySettingHour: slot.hour ?? 8, minute: slot.minute ?? 0, second: 0, of: clock.now) ?? clock.now },
                            set: { d in
                                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                slot.hour = c.hour; slot.minute = c.minute
                            }), displayedComponents: .hourAndMinute)
                    }
                    .onDelete { offsets in
                        let timed = slots.filter { $0.hour != nil }
                        let ids = Set(offsets.map { timed[$0].id })
                        slots.removeAll { ids.contains($0.id) }
                    }
                    Button("Add a set time") {
                        let n = slots.filter { $0.hour != nil }.count + 1
                        slots.append(SupplementSlot(id: "time\(UUID().uuidString.prefix(6))", label: "Time \(n)", hour: 8, minute: 0))
                    }
                } header: {
                    Text("When")
                } footer: {
                    Text("Each time is logged on its own, so a morning and an evening entry are separate.")
                }
            }

            Section("Notes") {
                TextField("Optional", text: $notes, axis: .vertical).lineLimit(1...4)
            }

            if let item, item.archivedAt == nil {
                SupplementPauseSupplySections(item: item)
                BuyLinkSection(item: item)
            }

            if let item, item.archivedAt == nil, item.schedule != .asNeeded {
                Section {
                    Button("Track in Protocols instead") { movingToProtocols = true }
                } footer: {
                    Text("For something injected on a schedule, such as a hormone: Protocols keep injection sites, rotation and corrections. You set the plan there; this item is then archived with its history kept.")
                }
            }
            if let item {
                Section {
                    Button(item.archivedAt == nil ? "Archive item" : "Restore item") {
                        if item.archivedAt == nil { confirmArchive = true } else { item.archivedAt = nil; try? context.save(); dismiss() }
                    }
                    .foregroundStyle(item.archivedAt == nil ? Theme.due : Theme.accent)
                    Button("Delete item", role: .destructive) { confirmDelete = true }
                } footer: {
                    let n = itemLogs.filter { $0.itemID == item.id }.count
                    Text(n == 0 ? "Archiving hides the item and keeps it under Manage. Deleting removes it; nothing has been logged for it."
                         : "Archiving hides the item and keeps the \(n) \(n == 1 ? "entry" : "entries") you logged. Deleting erases the item and all \(n) \(n == 1 ? "entry" : "entries") from this iPhone.")
                }
            }
        }
        .albertList()
        .navigationTitle(item == nil ? "New item" : "Edit item")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if item == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(item == nil ? "Add" : "Save") { save() }.sheetPrimaryAction().disabled(!valid)
            }
        }
        .sheet(isPresented: $movingToProtocols) {
            if let item {
                NavigationStack {
                    PlanEditor(compound: nil, initialKind: item.category == .hormone ? .hormone : EntryKind.suggested(for: item.name),
                               prefill: .init(name: item.name, amount: item.amountText, unit: item.unit),
                               onAdded: { _ in
                                   item.archivedAt = clock.now
                                   try? context.save()
                                   dismiss()
                               })
                }
            }
        }
        .confirmationDialog("Delete \(item?.name ?? "")?", isPresented: $confirmDelete, titleVisibility: .visible) {
            if let item {
                let n = itemLogs.filter { $0.itemID == item.id }.count
                Button(n == 0 ? "Delete item" : "Delete item and \(n) \(n == 1 ? "entry" : "entries")", role: .destructive) {
                    SupplementRecords.delete(item, context: context)
                    dismiss()
                }
                Button("Archive instead") { item.archivedAt = clock.now; try? context.save(); dismiss() }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            let n = item.map { i in itemLogs.filter { $0.itemID == i.id }.count } ?? 0
            Text(n == 0 ? "Nothing has been logged for it. This can't be undone."
                 : "Its \(n) logged \(n == 1 ? "entry is" : "entries are") erased too and can't be put back. Save a backup first if you may want them, or archive it to keep them.")
        }
        .confirmationDialog("Archive \(item?.name ?? "")?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive") { item?.archivedAt = clock.now; try? context.save(); dismiss() }
        } message: {
            Text("It leaves Home. Its history stays in View history.")
        }
        .onAppear(perform: load)
    }

    private var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let t = amountText.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty, ((try? Decimal(t, format: .number)) ?? -1) <= 0 { return false }
        switch kind {
        case .asNeeded: return true
        case .daily: return !slots.isEmpty
        case .weekdays: return !slots.isEmpty && !weekdays.isEmpty
        }
    }

    private func load() {
        guard !loaded, let item else { loaded = true; return }
        loaded = true
        name = item.name; category = item.category; amountText = item.amountText; unit = item.unit; notes = item.notes
        switch item.schedule {
        case .daily(let s): kind = .daily; slots = s
        case .weekdays(let d, let s): kind = .weekdays; weekdays = Set(d); slots = s
        case .asNeeded: kind = .asNeeded; slots = []
        }
    }

    private func save() {
        let ordered = slots.sorted { $0.sortKey < $1.sortKey }
        let schedule: SupplementSchedule = switch kind {
        case .daily: .daily(ordered)
        case .weekdays: .weekdays(weekdays.sorted(), ordered)
        case .asNeeded: .asNeeded
        }
        let t = amountText.trimmingCharacters(in: .whitespaces)
        let amount = t.isEmpty ? "" : ((try? Decimal(t, format: .number)).map(BackupCodec.formatAmount) ?? "")
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let item {
            // Past records keep the name they were recorded under.
            item.name = trimmed; item.category = category; item.amountText = amount; item.unit = unit
            item.schedule = schedule; item.notes = notes
        } else {
            context.insert(SupplementItem(name: trimmed, category: category, amountText: amount, unit: unit,
                                          schedule: schedule, notes: notes, createdAt: clock.now,
                                          sortOrder: (allItems.map(\.sortOrder).max() ?? -1) + 1))
        }
        try? context.save()
        dismiss()
    }
}

extension SupplementSchedule {
    /// "Daily · Morning, Evening", "Mon, Wed, Fri · Morning", "As needed".
    var summary: String {
        let times = slots.map { s in
            s.hour.map { h in Calendar.current.date(bySettingHour: h, minute: s.minute ?? 0, second: 0, of: Date())?
                .formatted(date: .omitted, time: .shortened) ?? s.label } ?? s.label
        }.joined(separator: ", ")
        switch self {
        case .daily: return "Daily · \(times)"
        case .weekdays(let days, _):
            let names = days.sorted().map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
            return "\(names) · \(times)"
        case .asNeeded: return "As needed"
        }
    }
}

// MARK: Manage

struct SupplementListView: View {
    @Query(sort: \SupplementItem.sortOrder) private var items: [SupplementItem]
    @AppStorage(SupplementPrefs.showOnHome) private var showOnHome = true
    @State private var adding = false

    var body: some View {
        let active = items.filter { $0.archivedAt == nil }
        let archived = items.filter { $0.archivedAt != nil }
        List {
            Section {
                if active.isEmpty {
                    Text("Add vitamins, minerals, supplements or medications you want to keep track of.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(active) { item in row(item) }
                Button { adding = true } label: { Label("Add item", systemImage: "plus") }
            } footer: {
                Text("Names, amounts and schedules are your own. Logging here never affects peptide doses or injection-site history.")
            }
            Section {
                Toggle("Show on Home", isOn: $showOnHome)
            }
            if !archived.isEmpty {
                Section("Archived") { ForEach(archived) { item in row(item) } }
            }
            Section {
                NavigationLink("View history") { SupplementHistoryView() }
            }
        }
        .albertList()
        .navigationTitle("Supplements & Medications")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) { NavigationStack { SupplementItemEditor(item: nil) } }
    }

    private func row(_ item: SupplementItem) -> some View {
        NavigationLink { SupplementItemEditor(item: item) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).foregroundStyle(.primary)
                Text([item.amountLine.isEmpty ? nil : item.amountLine, item.category?.title, item.schedule.summary]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: History

struct SupplementHistoryView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Query(sort: \SupplementLog.takenAt, order: .reverse) private var logs: [SupplementLog]
    @Query(sort: \SupplementItem.sortOrder) private var items: [SupplementItem]
    @SceneStorage("supplementHistory.item") private var itemKey = ""
    @SceneStorage("supplementHistory.range") private var rangeKey = HistoryRange.all.rawValue
    @State private var editing: SupplementLogTarget?
    @State private var notice: SavedNotice?

    private var range: HistoryRange { HistoryRange(rawValue: rangeKey) ?? .all }

    var body: some View {
        let cutoff = range.days.map { clock.now.addingTimeInterval(-Double($0) * 86_400) }
        let shown = logs.filter { l in
            (itemKey.isEmpty || l.itemID.uuidString == itemKey) && (cutoff.map { l.takenAt >= $0 } ?? true)
        }
        let byDay = Dictionary(grouping: shown) { LocalDay($0.takenAt, in: .current) }.sorted { $0.key > $1.key }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        List {
            Section {
                HStack(spacing: 8) {
                    Menu {
                        Button("All items") { itemKey = "" }
                        ForEach(items) { i in Button(i.name) { itemKey = i.id.uuidString } }
                    } label: {
                        chip(items.first { $0.id.uuidString == itemKey }?.name ?? "All items", on: !itemKey.isEmpty)
                    }
                    Menu {
                        Picker("Date range", selection: Binding(get: { range }, set: { rangeKey = $0.rawValue })) {
                            ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: { chip(range.rawValue, on: range != .all) }
                }
                .buttonStyle(.borderless)
                Text("\(shown.count) records").font(.caption).foregroundStyle(.secondary)
            }
            if shown.isEmpty {
                Text(logs.isEmpty ? "Nothing logged yet." : "No records match these filters.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(byDay, id: \.key) { day, dayLogs in
                Section(day.display) {
                    ForEach(dayLogs) { log in
                        Button {
                            if let item = byID[log.itemID] { editing = SupplementLogTarget(item: item, editing: log) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(log.itemName).font(.body.weight(.medium)).foregroundStyle(.primary)
                                Text([SupplementRecords.line(log), log.occurrenceID != nil ? "scheduled" : (byID[log.itemID]?.schedule == .asNeeded ? "as needed" : "extra"),
                                      log.note.isEmpty ? nil : log.note].compactMap { $0 }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit entry")
                    }
                }
            }
        }
        .albertList()
        .navigationTitle("Supplement History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            let active = items.filter { $0.archivedAt == nil }
            if !active.isEmpty {
                Menu {
                    ForEach(active) { i in Button(i.name) { editing = SupplementLogTarget(item: i) } }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add past entry")
            }
        }
        .sheet(item: $editing) { target in
            SupplementLogSheet(target: target, onSaved: { log, before in
                notice = SupplementRecords.saved(log, before: before, context: context, now: clock.now)
            }, onRemoved: { notice = $0 })
        }
        .receiptBanner($notice)
    }

    private func chip(_ text: String, on: Bool) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(on ? Theme.onAccent : Theme.accent)
            .background(on ? Theme.accent : Theme.well, in: Capsule())
    }
}
