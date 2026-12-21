import AlbertCore
import SwiftData
import SwiftUI

/// Removing, putting back and erasing doses, and the record's own history.
/// Removing never destroys: the dose is kept as it was until the person
/// chooses to erase it permanently.
@MainActor
enum RecordTrail {
    /// When this iPhone last saved a backup file (seconds since 1970). 0 = never.
    static let lastBackupKey = "record.lastBackupAt"

    static func snapshot(_ log: LogEvent) -> BackupFile.Log? {
        guard let cid = log.compound?.id else { return nil }
        return .init(id: log.id, compoundID: cid, siteID: log.site?.id, occurrenceID: log.occurrenceID,
                     amount: BackupCodec.formatAmount(log.amount), unit: log.unit, eventTime: log.eventTime,
                     zoneID: log.zoneID, recordedAt: log.recordedAt, note: log.note, isSkip: log.isSkip,
                     components: log.components.isEmpty ? nil : log.components)
    }

    /// Takes a dose out of the record and keeps it, with when, among the
    /// removed. Returns the kept copy's ID.
    @discardableResult
    static func remove(_ log: LogEvent, context: ModelContext, now: Date) throws -> UUID {
        guard let snap = snapshot(log) else { throw TrailError.noEntry }
        let kept = RemovedDose(log: snap, compoundName: log.compound?.name ?? "",
                               siteName: log.site?.name ?? "", removedAt: now)
        context.insert(kept)
        context.delete(log)
        do { try context.save() } catch { context.rollback(); throw error }
        return kept.id
    }

    /// Puts a removed dose back exactly as it was: same record, same times,
    /// same correction notes. If its scheduled dose has been answered since,
    /// it returns as an extra entry and nothing else changes.
    @discardableResult
    static func putBack(_ removed: RemovedDose, context: ModelContext, now: Date) throws -> LogEvent {
        guard let snap = removed.snapshot else { throw TrailError.unreadable }
        let cid = snap.compoundID
        var byID = FetchDescriptor<Compound>(predicate: #Predicate { $0.id == cid }); byID.fetchLimit = 1
        guard let compound = try context.fetch(byID).first else { throw TrailError.noEntry }
        let logID = snap.id
        var live = FetchDescriptor<LogEvent>(predicate: #Predicate { $0.id == logID }); live.fetchLimit = 1
        guard try context.fetch(live).isEmpty else { throw TrailError.alreadyInRecord }
        guard let amount = BackupCodec.parseAmount(snap.amount) else { throw TrailError.unreadable }
        let answered = Set(try context.fetch(FetchDescriptor<LogEvent>()).compactMap(\.occurrenceID))
        let event = LogEvent(id: snap.id,
                             occurrenceID: RemovalPolicy.restoredOccurrence(snap.occurrenceID, answered: answered),
                             amount: amount, unit: snap.unit, eventTime: snap.eventTime, zoneID: snap.zoneID,
                             recordedAt: snap.recordedAt, note: snap.note, isSkip: snap.isSkip)
        event.components = snap.components ?? []
        context.insert(event)
        event.compound = compound
        if let sid = snap.siteID {
            var site = FetchDescriptor<Site>(predicate: #Predicate { $0.id == sid }); site.fetchLimit = 1
            event.site = try context.fetch(site).first
        }
        removed.restoredAt = now
        do { try context.save() } catch { context.rollback(); throw error }
        return event
    }

    /// Destroys a removed dose and its correction notes. The only path that
    /// does; it asks first.
    static func erase(_ removed: RemovedDose, context: ModelContext) throws {
        let logID = removed.logID
        for r in try context.fetch(FetchDescriptor<LogRevision>(predicate: #Predicate { $0.logID == logID })) {
            context.delete(r)
        }
        // Earlier removals of the same dose go too: it no longer exists anywhere.
        for r in try context.fetch(FetchDescriptor<RemovedDose>(predicate: #Predicate { $0.logID == logID })) {
            context.delete(r)
        }
        do { try context.save() } catch { context.rollback(); throw error }
    }

    /// Erasing a whole peptide takes its removed doses and notes with it.
    static func eraseTrail(of compound: Compound, context: ModelContext) {
        let cid = compound.id
        let logIDs = Set(compound.logs.map(\.id))
        let removed = (try? context.fetch(FetchDescriptor<RemovedDose>(predicate: #Predicate { $0.compoundID == cid }))) ?? []
        let all = logIDs.union(removed.map(\.logID))
        for r in removed { context.delete(r) }
        for r in (try? context.fetch(FetchDescriptor<LogRevision>())) ?? [] where all.contains(r.logID) {
            context.delete(r)
        }
    }

    // MARK: Weigh-ins and supplement entries

    static func snapshot(_ w: WeightEntry, context: ModelContext) -> BackupFile.Weight {
        let id = w.id
        var d = FetchDescriptor<WeightSource>(predicate: #Predicate { $0.weightID == id }); d.fetchLimit = 1
        let src = try? context.fetch(d).first
        return .init(id: w.id, value: BackupCodec.formatAmount(w.value), unit: w.unit, takenAt: w.takenAt,
                     zoneID: w.zoneID, recordedAt: w.recordedAt, note: w.note,
                     sourceAttachmentID: src?.attachmentID, sourceText: src?.sourceText,
                     addedValue: src.flatMap { $0.addedValue.isEmpty ? nil : $0.addedValue },
                     addedUnit: src.flatMap { $0.addedUnit.isEmpty ? nil : $0.addedUnit })
    }

    static func snapshot(_ l: SupplementLog) -> BackupFile.SupplementLog {
        .init(id: l.id, itemID: l.itemID, itemName: l.itemName, occurrenceID: l.occurrenceID, amount: l.amountText,
              unit: l.unit, takenAt: l.takenAt, zoneID: l.zoneID, recordedAt: l.recordedAt, note: l.note)
    }

    /// Takes a weigh-in out of the record and keeps it, photo included.
    /// Returns the kept copy's ID.
    @discardableResult
    static func remove(_ w: WeightEntry, context: ModelContext, now: Date) throws -> UUID {
        let snap = snapshot(w, context: context)
        let kept = RemovedRecord(kind: .weighIn, recordID: w.id, name: "Weigh-in",
                                 snapshotData: try JSONEncoder().encode(snap), removedAt: now)
        context.insert(kept)
        WeightSource.removeLinks(to: w.id, in: context)
        context.delete(w)
        do { try context.save() } catch { context.rollback(); throw error }
        return kept.id
    }

    /// Takes a supplement or medication entry out of the record and keeps it.
    @discardableResult
    static func remove(_ l: SupplementLog, context: ModelContext, now: Date) throws -> UUID {
        let kept = RemovedRecord(kind: .supplementEntry, recordID: l.id, name: l.itemName,
                                 snapshotData: try JSONEncoder().encode(snapshot(l)), removedAt: now)
        context.insert(kept)
        context.delete(l)
        do { try context.save() } catch { context.rollback(); throw error }
        return kept.id
    }

    /// Takes a lab value out of the record and keeps it.
    @discardableResult
    static func remove(_ v: LabValue, context: ModelContext, now: Date) throws -> UUID {
        let kept = RemovedRecord(kind: .labValue, recordID: v.id, name: v.name,
                                 snapshotData: try JSONEncoder().encode(v.backup), removedAt: now)
        context.insert(kept)
        context.delete(v)
        do { try context.save() } catch { context.rollback(); throw error }
        return kept.id
    }

    static func putBack(_ r: RemovedRecord, context: ModelContext, now: Date) throws {
        let rid = r.recordID
        switch r.kind {
        case .weighIn:
            guard let w = r.weight, let value = BackupCodec.parseAmount(w.value) else { throw TrailError.unreadable }
            var live = FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.id == rid }); live.fetchLimit = 1
            guard try context.fetch(live).isEmpty else { throw TrailError.alreadyInRecord }
            context.insert(WeightEntry(id: w.id, value: value, unit: w.unit, takenAt: w.takenAt, zoneID: w.zoneID,
                                       recordedAt: w.recordedAt, note: w.note))
            if let source = w.sourceAttachmentID {
                context.insert(WeightSource(weightID: w.id, attachmentID: source, sourceText: w.sourceText ?? "",
                                            addedValue: w.addedValue ?? "", addedUnit: w.addedUnit ?? ""))
            }
        case .supplementEntry:
            guard let l = r.supplementLog else { throw TrailError.unreadable }
            let item = l.itemID
            var owner = FetchDescriptor<SupplementItem>(predicate: #Predicate { $0.id == item }); owner.fetchLimit = 1
            guard try !context.fetch(owner).isEmpty else { throw TrailError.noItem }
            var live = FetchDescriptor<SupplementLog>(predicate: #Predicate { $0.id == rid }); live.fetchLimit = 1
            guard try context.fetch(live).isEmpty else { throw TrailError.alreadyInRecord }
            let answered = Set(try context.fetch(FetchDescriptor<SupplementLog>()).compactMap(\.occurrenceID))
            context.insert(SupplementLog(id: l.id, itemID: l.itemID, itemName: l.itemName,
                                         occurrenceID: RemovalPolicy.restoredOccurrence(l.occurrenceID, answered: answered),
                                         amountText: l.amount, unit: l.unit, takenAt: l.takenAt, zoneID: l.zoneID,
                                         recordedAt: l.recordedAt, note: l.note))
        case .labValue:
            guard let b = r.labValue, let value = LabValue(b) else { throw TrailError.unreadable }
            var live = FetchDescriptor<LabValue>(predicate: #Predicate { $0.id == rid }); live.fetchLimit = 1
            guard try context.fetch(live).isEmpty else { throw TrailError.alreadyInRecord }
            context.insert(value)
        }
        r.restoredAt = now
        do { try context.save() } catch { context.rollback(); throw error }
    }

    /// Destroys a removed weigh-in (and its photo) or supplement entry.
    static func erase(_ r: RemovedRecord, context: ModelContext) throws {
        let rid = r.recordID
        let kind = r.kindRaw
        for other in try context.fetch(FetchDescriptor<RemovedRecord>(predicate: #Predicate { $0.recordID == rid && $0.kindRaw == kind })) {
            context.delete(other)
        }
        do { try context.save() } catch { context.rollback(); throw error }
        if r.kind == .weighIn { PhotoStore.shared.remove(rid) }
    }

    enum TrailError: LocalizedError {
        case noEntry, noItem, unreadable, alreadyInRecord
        var errorDescription: String? {
            switch self {
            case .noItem: "Its supplement or medication is no longer in your record, so it can't be put back. It stays here."
            case .noEntry: "Its peptide is no longer in your record, so it can't be put back. It stays here."
            case .unreadable: "This removed entry can't be read, so it was left as it is."
            case .alreadyInRecord: "This entry is already in your record."
            }
        }
    }

    static func ledger(logs: [LogEvent], removed: [RemovedDose], revisions: [LogRevision],
                       versions: [PlanVersion], weights: [WeightEntry] = [], supplementLogs: [SupplementLog] = [],
                       removedRecords: [RemovedRecord] = [], labValues: [LabValue] = []) -> [LedgerEntry] {
        let doses = doseLedger(logs: logs, removed: removed, revisions: revisions, versions: versions)
        var others: [LedgerEntry] = []
        let removalsByRecord = Dictionary(grouping: removedRecords, by: \.recordID)
        var seen = Set<UUID>()
        for w in weights {
            seen.insert(w.id)
            others += RecordLedger.otherEntries(recordID: w.id, name: "Weigh-in", noun: "weigh-in", eventTime: w.takenAt,
                                                recordedAt: w.recordedAt,
                                                removals: (removalsByRecord[w.id] ?? []).map { ($0.id, $0.removedAt, $0.restoredAt) })
        }
        for l in supplementLogs {
            seen.insert(l.id)
            others += RecordLedger.otherEntries(recordID: l.id, name: l.itemName, noun: "entry", eventTime: l.takenAt,
                                                recordedAt: l.recordedAt,
                                                removals: (removalsByRecord[l.id] ?? []).map { ($0.id, $0.removedAt, $0.restoredAt) })
        }
        for v in labValues {
            seen.insert(v.id)
            others += RecordLedger.otherEntries(recordID: v.id, name: v.name, noun: "lab value", eventTime: v.collectedAt,
                                                recordedAt: v.recordedAt,
                                                removals: (removalsByRecord[v.id] ?? []).map { ($0.id, $0.removedAt, $0.restoredAt) })
        }
        for (rid, rs) in removalsByRecord where !seen.contains(rid) {
            guard let first = rs.first, let time = first.eventTime, let recorded = first.recordedAt else { continue }
            others += RecordLedger.otherEntries(recordID: rid, name: first.name,
                                                noun: first.kind == .weighIn ? "weigh-in" : first.kind == .labValue ? "lab value" : "entry",
                                                eventTime: time, recordedAt: recorded,
                                                removals: rs.map { ($0.id, $0.removedAt, $0.restoredAt) })
        }
        return RecordLedger.sorted(doses + others)
    }

    private static func doseLedger(logs: [LogEvent], removed: [RemovedDose], revisions: [LogRevision],
                                   versions: [PlanVersion]) -> [LedgerEntry] {
        let removals = removed.compactMap(\.removal)
        var current: [UUID: CorrectionValues] = [:]
        for r in removals {
            current[r.log.id] = CorrectionValues(amount: r.log.amount, unit: r.log.unit, eventTime: r.log.eventTime, site: r.siteName)
        }
        for l in logs {
            current[l.id] = CorrectionValues(amount: BackupCodec.formatAmount(l.amount), unit: l.unit,
                                             eventTime: l.eventTime, site: l.site?.name ?? "")
        }
        var corrections: [RecordLedger.Correction] = []
        for (logID, notes) in Dictionary(grouping: revisions, by: \.logID) {
            guard let now = current[logID] else { continue }
            let ordered = notes.sorted { $0.changedAt < $1.changedAt }
            let steps = CorrectionChain.steps(current: now, priors: ordered.map {
                (changedAt: $0.changedAt,
                 values: CorrectionValues(amount: BackupCodec.formatAmount($0.amount), unit: $0.unit,
                                          eventTime: $0.eventTime, site: $0.siteName))
            }).reversed()
            for (note, step) in zip(ordered, steps) {
                corrections.append(.init(id: note.id, logID: logID, changedAt: note.changedAt, fields: step.changed))
            }
        }
        return RecordLedger.entries(
            doses: logs.compactMap { l in
                l.compound.map { .init(id: l.id, compoundName: $0.name, eventTime: l.eventTime, recordedAt: l.recordedAt) }
            },
            removals: removals, corrections: corrections,
            plans: versions.compactMap { v in v.compound.map { .init(id: v.id, compoundName: $0.name, savedAt: v.effectiveFrom) } })
    }
}

// MARK: - Removed doses

struct RemovedDosesView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Query(sort: \RemovedDose.removedAt, order: .reverse) private var removed: [RemovedDose]
    @Query(sort: \RemovedRecord.removedAt, order: .reverse) private var others: [RemovedRecord]
    @State private var acting: Item?
    @State private var confirmErase: Item?
    @State private var message: String?

    /// Either kind of removed record, so one sheet of actions serves both.
    enum Item: Identifiable {
        case dose(RemovedDose), other(RemovedRecord)
        var id: UUID { switch self { case .dose(let d): d.id; case .other(let o): o.id } }
        var isWeighIn: Bool { if case .other(let o) = self { o.kind == .weighIn } else { false } }
    }

    private var openDoses: [RemovedDose] { removed.filter(\.isOpen) }
    private var openWeights: [RemovedRecord] { others.filter { $0.isOpen && $0.kind == .weighIn } }
    private var openSupplements: [RemovedRecord] { others.filter { $0.isOpen && $0.kind == .supplementEntry } }
    private var openLabs: [RemovedRecord] { others.filter { $0.isOpen && $0.kind == .labValue } }

    var body: some View {
        List {
            if openDoses.isEmpty && openWeights.isEmpty && openSupplements.isEmpty && openLabs.isEmpty {
                Section {
                    Text("Nothing has been removed from your record.").foregroundStyle(.secondary)
                } footer: { footer }
            }
            if !openDoses.isEmpty {
                Section("Doses") {
                    ForEach(openDoses) { r in actionRow(.dose(r)) { doseRow(r) } }
                }
            }
            if !openWeights.isEmpty {
                Section("Weigh-ins") {
                    ForEach(openWeights) { r in actionRow(.other(r)) { otherRow(r) } }
                }
            }
            if !openSupplements.isEmpty {
                Section("Supplements & medications") {
                    ForEach(openSupplements) { r in actionRow(.other(r)) { otherRow(r) } }
                }
            }
            if !openLabs.isEmpty {
                Section("Lab values") {
                    ForEach(openLabs) { r in actionRow(.other(r)) { otherRow(r) } }
                }
            }
            if !(openDoses.isEmpty && openWeights.isEmpty && openSupplements.isEmpty && openLabs.isEmpty) {
                Section {} footer: { footer }
            }
        }
        .albertList()
        .navigationTitle("Removed entries")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Removed entry", isPresented: Binding(get: { acting != nil }, set: { if !$0 { acting = nil } }),
                            titleVisibility: .hidden, presenting: acting) { item in
            Button("Put back in my record") {
                do {
                    switch item {
                    case .dose(let d): try RecordTrail.putBack(d, context: context, now: clock.now)
                    case .other(let o): try RecordTrail.putBack(o, context: context, now: clock.now)
                    }
                    message = "Put back. It is in your record again, as it was, and the removal stays in Record activity."
                } catch { message = error.localizedDescription }
                acting = nil
            }
            Button("Erase permanently…", role: .destructive) { confirmErase = item; acting = nil }
            Button("Cancel", role: .cancel) { acting = nil }
        }
        .confirmationDialog("Erase this permanently?",
                            isPresented: Binding(get: { confirmErase != nil }, set: { if !$0 { confirmErase = nil } }),
                            titleVisibility: .visible, presenting: confirmErase) { item in
            Button("Erase permanently", role: .destructive) {
                do {
                    switch item {
                    case .dose(let d): try RecordTrail.erase(d, context: context)
                    case .other(let o): try RecordTrail.erase(o, context: context)
                    }
                } catch { message = error.localizedDescription }
                confirmErase = nil
            }
            Button("Keep it", role: .cancel) { confirmErase = nil }
        } message: { item in
            switch item {
            case .dose: Text("It and its correction notes are destroyed on this iPhone and can't be put back. Backups you already saved still contain it.")
            case .other: Text(item.isWeighIn
                              ? "It and its photo are destroyed on this iPhone and can't be put back. Backups you already saved still contain it."
                              : "It is destroyed on this iPhone and can't be put back. Backups you already saved still contain it.")
            }
        }
        .alert("ALBERT", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
    }

    private var footer: some View {
        Text("Anything you remove leaves your record but is kept here exactly as it was, a dose with its corrections and a weigh-in with its photo, and travels in your backups. Put it back and it returns unchanged. Only Erase permanently destroys it.")
    }

    private func actionRow(_ item: Item, @ViewBuilder label: () -> some View) -> some View {
        Button { acting = item } label: { label() }
            .foregroundStyle(.primary)
            .accessibilityHint("Put back or erase")
    }

    private static let when = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().year().hour().minute()

    private func doseRow(_ r: RemovedDose) -> some View {
        let snap = r.snapshot
        return VStack(alignment: .leading, spacing: 3) {
            Text(r.compoundName).font(.body.weight(.semibold))
            if let snap {
                Text(snap.isSkip ? "Skipped" : [ "\(snap.amount) \(snap.unit)", r.siteName ].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                Text("Dose of \(snap.eventTime.formatted(Self.when))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text("Removed \(r.removedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func otherRow(_ r: RemovedRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(r.name).font(.body.weight(.semibold))
            if let w = r.weight {
                Text("\(w.value) \(w.unit)" + (PhotoStore.shared.has(r.recordID) ? " · with photo" : "")).font(.subheadline)
                Text("Weighed \(w.takenAt.formatted(Self.when))").font(.footnote).foregroundStyle(.secondary)
            } else if let l = r.supplementLog {
                Text([l.amount, UnitText.display(l.unit)].filter { !$0.isEmpty }.joined(separator: " ")).font(.subheadline)
                Text("Taken \(l.takenAt.formatted(Self.when))").font(.footnote).foregroundStyle(.secondary)
            } else if let v = r.labValue {
                Text(LabValueText.display(value: v.value, comparator: v.comparator, unit: v.unit)).font(.subheadline)
                Text("Collected \(v.collectedAt.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(.secondary)
            }
            Text("Removed \(r.removedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Record activity

/// Every change ever made to the record, newest first, from timestamps the
/// app wrote at the time. This is how the record can show its own history.
struct RecordActivityView: View {
    @Environment(AppClock.self) private var clock
    @Query private var logs: [LogEvent]
    @Query private var removed: [RemovedDose]
    @Query private var revisions: [LogRevision]
    @Query private var versions: [PlanVersion]
    @Query private var weights: [WeightEntry]
    @Query private var supplementLogs: [SupplementLog]
    @Query private var removedRecords: [RemovedRecord]
    @Query private var labValues: [LabValue]
    @AppStorage(RecordTrail.lastBackupKey) private var lastBackup: Double = 0

    private static let shown = 300

    var body: some View {
        let entries = RecordTrail.ledger(logs: logs, removed: removed, revisions: revisions, versions: versions,
                                         weights: weights, supplementLogs: supplementLogs, removedRecords: removedRecords,
                                         labValues: labValues)
        let backupDate = lastBackup > 0 ? Date(timeIntervalSince1970: lastBackup) : nil
        let since = RecordLedger.summary(entries, after: backupDate)
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(statement).font(.subheadline)
                    if let first = entries.last?.at {
                        Text("Kept on this iPhone since \(first.formatted(date: .long, time: .omitted)).")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let backupDate {
                        Text("Since your last backup, \(backupDate.formatted(date: .abbreviated, time: .shortened))")
                            .font(.subheadline.weight(.semibold))
                        Text(since.total == 0 ? "Nothing has changed. That backup holds your record as it is now."
                                              : since.line + ". These are on this iPhone only until you save another backup.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("No backup saved from this iPhone yet").font(.subheadline.weight(.semibold))
                        Text("Your whole record exists only on this iPhone. Data › Save a backup keeps a copy you control.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Your record")
            }

            if !entries.isEmpty {
                Section {
                    ForEach(entries.prefix(Self.shown)) { e in row(e) }
                } header: {
                    Text("Every change, newest first")
                } footer: {
                    Text(entries.count > Self.shown
                         ? "Showing the latest \(Self.shown) of \(entries.count) changes. A backup holds all of them."
                         : "Each line comes from a time ALBERT wrote down when it happened. Nothing here is estimated, and nothing can be edited.")
                }
            }
        }
        .albertList()
        .navigationTitle("Record activity")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statement: String {
        let open = removed.filter(\.isOpen).count + removedRecords.filter(\.isOpen).count
        var parts = ["\(logs.count) \(logs.count == 1 ? "dose" : "doses")",
                     "\(weights.count) \(weights.count == 1 ? "weigh-in" : "weigh-ins")",
                     "\(supplementLogs.count) supplement \(supplementLogs.count == 1 ? "entry" : "entries")",
                     "\(revisions.count) \(revisions.count == 1 ? "correction" : "corrections")"]
        if open > 0 { parts.append("\(open) removed and kept") }
        return parts.joined(separator: " · ")
    }

    private func row(_ e: LedgerEntry) -> some View {
        let (title, icon): (String, String) = switch e.kind {
        case .recorded: ("Written down", "square.and.pencil")
        case .corrected: ("Corrected" + (e.fields.isEmpty ? "" : ": " + e.fields.joined(separator: ", ")), "arrow.uturn.backward")
        case .removed: ("Removed", "tray.and.arrow.down")
        case .restored: ("Put back", "tray.and.arrow.up")
        case .planSaved: ("Plan saved", "calendar")
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text([e.compoundName,
                      e.eventTime.map { "\(e.noun) of " + $0.formatted(.dateTime.month(.abbreviated).day().hour().minute()) } ?? "applies from that day"]
                    .joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(e.at.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - What the record shows

/// Plain facts from one peptide's own entries. Never a judgement or suggestion.
struct RecordFactsCard: View {
    let compound: Compound
    let logs: [LogEvent]

    var body: some View {
        let mine = logs.filter { $0.compound?.id == compound.id }
        let facts = RecordFacts(doses: mine.map {
            .init(eventTime: $0.eventTime, amount: $0.amount, unit: $0.unit, site: $0.site?.name ?? "", isSkip: $0.isSkip)
        }, zone: .current)
        if facts.logged >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                Text("What your record shows").eyebrow()
                fact("\(facts.logged) doses logged" + (facts.skipped > 0 ? " · \(facts.skipped) skipped" : "")
                     + (facts.first.map { " · first \($0.display)" } ?? ""))
                if let gap = facts.medianDaysBetween {
                    fact("Typically \(gap) \(gap == 1 ? "day" : "days") between doses (the middle of all your gaps).")
                }
                if let hours = facts.usualHours {
                    fact("Half your doses were taken between \(Self.hour(hours.lowerBound)) and \(Self.hour(hours.upperBound + 1)).")
                }
                if !facts.amountRuns.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Amounts, as you logged them").font(.subheadline.weight(.semibold))
                        ForEach(Array(facts.amountRuns.enumerated()), id: \.offset) { _, run in
                            Text("\(run.amount.plain) \(run.unit) · \(run.count) \(run.count == 1 ? "dose" : "doses") · \(run.first == run.last ? run.first.display : "\(run.first.display) – \(run.last.display)")")
                                .font(.subheadline).monospacedDigit()
                        }
                    }
                }
                if !facts.recentSites.isEmpty {
                    let total = facts.recentSites.reduce(0) { $0 + $1.count }
                    fact("Sites, last \(min(total, RecordFacts.recentSiteWindow)) with a site: "
                         + facts.recentSites.map { "\($0.name) \($0.count)" }.joined(separator: " · "))
                }
                Text("Counted from your own entries. ALBERT describes what you recorded; it never judges it or suggests a change.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .albertCard()
        }
    }

    private func fact(_ s: String) -> some View {
        Text(s).font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }

    static func hour(_ h: Int) -> String {
        var c = DateComponents(); c.hour = h % 24; c.minute = 0
        let date = Calendar.current.date(from: c) ?? .now
        return date.formatted(.dateTime.hour())
    }
}
