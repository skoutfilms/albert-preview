import AlbertCore
import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Moves records between SwiftData and the backup format in AlbertCore.
@MainActor
enum BackupService {

    static func snapshot(_ context: ModelContext, now: Date) throws -> BackupFile {
        let compounds = try context.fetch(FetchDescriptor<Compound>(sortBy: [SortDescriptor(\.createdAt)]))
        let sites = try context.fetch(FetchDescriptor<Site>(sortBy: [SortDescriptor(\.sortOrder)]))
        // Ties are broken by ID so two exports of the same data are identical.
        let versions = try context.fetch(FetchDescriptor<PlanVersion>())
            .sorted { ($0.effectiveFrom, $0.id.uuidString) < ($1.effectiveFrom, $1.id.uuidString) }
        let logs = try context.fetch(FetchDescriptor<LogEvent>())
            .sorted { ($0.eventTime, $0.id.uuidString) < ($1.eventTime, $1.id.uuidString) }

        let weightSources = Dictionary(try context.fetch(FetchDescriptor<WeightSource>()).map { ($0.weightID, $0) },
                                       uniquingKeysWith: { a, _ in a })
        let weights = try context.fetch(FetchDescriptor<WeightEntry>())
            .sorted { ($0.takenAt, $0.id.uuidString) < ($1.takenAt, $1.id.uuidString) }

        var file = BackupFile(
            exportedAt: now,
            compounds: compounds.map {
                .init(id: $0.id, name: $0.name, unit: $0.unit,
                      usualAmount: BackupCodec.formatAmount($0.usualAmount),
                      colorIndex: $0.colorIndex, isCustom: $0.isCustom, createdAt: $0.createdAt,
                      components: $0.isBlend ? $0.components : nil)
            },
            sites: sites.map { .init(id: $0.id, name: $0.name, sortOrder: $0.sortOrder) },
            plans: versions.compactMap { v in
                guard let plan = v.plan, let cid = v.compound?.id else { return nil }
                return .init(id: v.id, compoundID: cid, effectiveFrom: v.effectiveFrom, plan: plan)
            },
            logs: logs.compactMap { l in
                guard let cid = l.compound?.id else { return nil }
                return .init(id: l.id, compoundID: cid, siteID: l.site?.id, occurrenceID: l.occurrenceID,
                             amount: BackupCodec.formatAmount(l.amount), unit: l.unit,
                             eventTime: l.eventTime, zoneID: l.zoneID, recordedAt: l.recordedAt,
                             note: l.note, isSkip: l.isSkip,
                             components: l.components.isEmpty ? nil : l.components)
            },
            weights: weights.isEmpty ? nil : weights.map {
                .init(id: $0.id, value: BackupCodec.formatAmount($0.value), unit: $0.unit,
                      takenAt: $0.takenAt, zoneID: $0.zoneID, recordedAt: $0.recordedAt, note: $0.note,
                      sourceAttachmentID: weightSources[$0.id]?.attachmentID,
                      sourceText: weightSources[$0.id]?.sourceText,
                      addedValue: weightSources[$0.id].flatMap { $0.addedValue.isEmpty ? nil : $0.addedValue },
                      addedUnit: weightSources[$0.id].flatMap { $0.addedUnit.isEmpty ? nil : $0.addedUnit })
            })
        // Photos travel inside the backup, keyed by their weigh-in.
        let store = PhotoStore.shared
        let photos = weights.compactMap { w in
            store.data(w.id).map { BackupFile.Photo(weightID: w.id, jpeg: $0, takenAt: store.takenAt(w.id)) }
        }
        file.photos = photos.isEmpty ? nil : photos
        let checkIns = try context.fetch(FetchDescriptor<CheckIn>(sortBy: [SortDescriptor(\.dayKey)]))
            .compactMap { c -> BackupFile.CheckIn? in
                guard let day = c.day else { return nil }
                return .init(id: c.id, day: day, feeling: c.feeling, energy: c.energy, appetite: c.appetite,
                             note: c.note, recordedAt: c.recordedAt, updatedAt: c.updatedAt)
            }
        file.checkIns = checkIns.isEmpty ? nil : checkIns
        // Correction notes travel with their doses. A note whose dose is gone
        // is left out, so every exported note has its dose in the file.
        // Removed doses travel too, so the record's history survives a restore.
        // Each needs its peptide in the file, and an open removal never
        // duplicates a dose that is in the record.
        let liveIDs = Set(file.logs.map(\.id))
        let fileCompounds = Set(file.compounds.map(\.id))
        let removals = try context.fetch(FetchDescriptor<RemovedDose>())
            .compactMap(\.removal)
            .filter { fileCompounds.contains($0.log.compoundID) && !($0.isOpen && liveIDs.contains($0.log.id)) }
            .sorted { ($0.removedAt, $0.id.uuidString) < ($1.removedAt, $1.id.uuidString) }
        file.removals = removals.isEmpty ? nil : removals
        // Removed weigh-ins (with their photo) and supplement entries travel too.
        let liveWeights = Set(weights.map(\.id))
        let others = try context.fetch(FetchDescriptor<RemovedRecord>())
            .sorted { ($0.removedAt, $0.id.uuidString) < ($1.removedAt, $1.id.uuidString) }
        let removedWeights = others.compactMap { r -> BackupFile.RemovedWeight? in
            guard let w = r.weight, !(r.isOpen && liveWeights.contains(w.id)) else { return nil }
            let photo = r.isOpen ? store.data(w.id).map { BackupFile.Photo(weightID: w.id, jpeg: $0, takenAt: store.takenAt(w.id)) } : nil
            return .init(id: r.id, weight: w, photo: photo, removedAt: r.removedAt, restoredAt: r.restoredAt)
        }
        file.removedWeights = removedWeights.isEmpty ? nil : removedWeights
        let exported = liveIDs.union(removals.map(\.log.id))
        let siteIDs = Set(sites.map(\.id))
        let corrections = try context.fetch(FetchDescriptor<LogRevision>())
            .filter { exported.contains($0.logID) }
            .sorted { ($0.changedAt, $0.id.uuidString) < ($1.changedAt, $1.id.uuidString) }
            .map { r in
                BackupFile.Correction(id: r.id, logID: r.logID, changedAt: r.changedAt,
                                      amount: BackupCodec.formatAmount(r.amount), unit: r.unit, eventTime: r.eventTime,
                                      siteID: r.siteID.flatMap { siteIDs.contains($0) ? $0 : nil },
                                      siteName: r.siteName)
            }
        file.corrections = corrections.isEmpty ? nil : corrections
        let suppItems = try context.fetch(FetchDescriptor<SupplementItem>(sortBy: [SortDescriptor(\.sortOrder)]))
            .map { i in
                BackupFile.SupplementItem(id: i.id, name: i.name, category: i.category, amount: i.amountText, unit: i.unit,
                                          schedule: i.schedule, notes: i.notes, createdAt: i.createdAt,
                                          archivedAt: i.archivedAt, sortOrder: i.sortOrder)
            }
        let suppIDs = Set(suppItems.map(\.id))
        let suppLogs = try context.fetch(FetchDescriptor<SupplementLog>())
            .filter { suppIDs.contains($0.itemID) }
            .sorted { ($0.takenAt, $0.id.uuidString) < ($1.takenAt, $1.id.uuidString) }
            .map { l in
                BackupFile.SupplementLog(id: l.id, itemID: l.itemID, itemName: l.itemName, occurrenceID: l.occurrenceID,
                                         amount: l.amountText, unit: l.unit, takenAt: l.takenAt, zoneID: l.zoneID,
                                         recordedAt: l.recordedAt, note: l.note)
            }
        let liveSupp = Set(suppLogs.map(\.id))
        let removedSupp = others.compactMap { r -> BackupFile.RemovedSupplementLog? in
            guard let l = r.supplementLog, suppIDs.contains(l.itemID), !(r.isOpen && liveSupp.contains(l.id)) else { return nil }
            return .init(id: r.id, log: l, removedAt: r.removedAt, restoredAt: r.restoredAt)
        }
        file.removedSupplementLogs = removedSupp.isEmpty ? nil : removedSupp
        file.supplementItems = suppItems.isEmpty ? nil : suppItems
        file.supplementLogs = suppLogs.isEmpty ? nil : suppLogs
        // Attached files travel inside the backup, byte for byte.
        let compoundIDs = Set(compounds.map(\.id))
        let attached = try context.fetch(FetchDescriptor<RecordAttachment>(sortBy: [SortDescriptor(\.addedAt)]))
            .compactMap { a -> BackupFile.Attachment? in
                guard let data = AttachmentStore.data(for: a) else { return nil }
                return BackupFile.Attachment(id: a.id, title: a.title, originalName: a.originalName, contentType: a.contentType,
                                             addedAt: a.addedAt, day: a.day,
                                             compoundID: a.compoundID.flatMap { compoundIDs.contains($0) ? $0 : nil },
                                             note: a.note, data: data)
            }
        file.attachments = attached.isEmpty ? nil : attached
        let measures = try context.fetch(FetchDescriptor<BodyMeasurement>(sortBy: [SortDescriptor(\.takenAt)])).map {
            BackupFile.Measurement(id: $0.id, kind: $0.kind, value: BackupCodec.formatAmount($0.value), unit: $0.unit,
                                   takenAt: $0.takenAt, recordedAt: $0.recordedAt, sourceAttachmentID: $0.sourceAttachmentID,
                                   sourceText: $0.sourceText.isEmpty ? nil : $0.sourceText)
        }
        file.measurements = measures.isEmpty ? nil : measures
        let labs = try context.fetch(FetchDescriptor<LabValue>(sortBy: [SortDescriptor(\.collectedAt)])).map(\.backup)
        file.labValues = labs.isEmpty ? nil : labs
        let liveLabs = Set(labs.map(\.id))
        let removedLabs = others.compactMap { r -> BackupFile.RemovedLabValue? in
            guard let v = r.labValue, !(r.isOpen && liveLabs.contains(v.id)) else { return nil }
            return .init(id: r.id, value: v, removedAt: r.removedAt, restoredAt: r.restoredAt)
        }
        file.removedLabValues = removedLabs.isEmpty ? nil : removedLabs
        // Extras: each travels only with the record it describes.
        let attachedIDs = Set(attached.map(\.id))
        let kinds = try context.fetch(FetchDescriptor<EntryKindTag>())
            .filter { compoundIDs.contains($0.compoundID) && $0.kind != .peptide }
            .sorted { $0.compoundID.uuidString < $1.compoundID.uuidString }
            .map { BackupFile.EntryKindTag(compoundID: $0.compoundID, kind: $0.kind) }
        let outcomes = try context.fetch(FetchDescriptor<OutcomeDetail>(sortBy: [SortDescriptor(\.dayKey)]))
            .compactMap { d -> BackupFile.Outcome? in
                guard let day = LocalDay(key: d.dayKey), !d.isEmpty else { return nil }
                return .init(day: day, sleepHours: d.sleepHours, sleepQuality: d.sleepQuality, noted: d.noted, updatedAt: d.updatedAt)
            }
        let girths = try context.fetch(FetchDescriptor<GirthEntry>())
            .sorted { ($0.takenAt, $0.id.uuidString) < ($1.takenAt, $1.id.uuidString) }
            .map { BackupFile.Girth(id: $0.id, part: $0.part, value: BackupCodec.formatAmount($0.value), unit: $0.unit,
                                    takenAt: $0.takenAt, recordedAt: $0.recordedAt, note: $0.note) }
        let docTags = try context.fetch(FetchDescriptor<AttachmentTag>())
            .filter { attachedIDs.contains($0.attachmentID) }
            .sorted { $0.attachmentID.uuidString < $1.attachmentID.uuidString }
            .compactMap { t in t.kind.map { BackupFile.DocumentTag(attachmentID: t.attachmentID, kind: $0, lot: t.lot) } }
        let body = BackupFile.BodyNotesData(
            water: try context.fetch(FetchDescriptor<WaterEntry>(sortBy: [SortDescriptor(\.takenAt)]))
                .map { .init(id: $0.id, amount: BackupCodec.formatAmount($0.amount), unit: $0.unit,
                             takenAt: $0.takenAt, recordedAt: $0.recordedAt) },
            bowel: try context.fetch(FetchDescriptor<BowelEntry>(sortBy: [SortDescriptor(\.takenAt)]))
                .map { .init(id: $0.id, takenAt: $0.takenAt, timeSet: $0.timeSet, type: $0.type, ease: $0.ease,
                             isNone: $0.isNone, note: $0.note, recordedAt: $0.recordedAt) },
            areas: try context.fetch(FetchDescriptor<BodyArea>(sortBy: [SortDescriptor(\.createdAt)]))
                .map { .init(id: $0.id, name: $0.name, createdAt: $0.createdAt) },
            areaNotes: try context.fetch(FetchDescriptor<BodyAreaNote>(sortBy: [SortDescriptor(\.recordedAt)]))
                .map { .init(id: $0.id, areaID: $0.areaID, start: $0.start, end: $0.end, ongoing: $0.ongoing, time: $0.time,
                             severity: $0.severity, note: $0.note, recordedAt: $0.recordedAt) })
        let skips = try context.fetch(FetchDescriptor<SupplementSkip>(sortBy: [SortDescriptor(\.recordedAt)]))
            .map { BackupFile.SupplementSkip(id: $0.id, itemID: $0.itemID, itemName: $0.itemName,
                                             occurrenceID: $0.occurrenceID, recordedAt: $0.recordedAt) }
        let entryNotes = try context.fetch(FetchDescriptor<EntryNote>(sortBy: [SortDescriptor(\.createdAt)]))
            .filter { compoundIDs.contains($0.compoundID) }
            .map { BackupFile.EntryNote(id: $0.id, compoundID: $0.compoundID, text: $0.text,
                                        createdAt: $0.createdAt, updatedAt: $0.updatedAt) }
        let pauses = try context.fetch(FetchDescriptor<SupplementPause>(sortBy: [SortDescriptor(\.recordedAt)])).map(\.backup)
        let supplies = try context.fetch(FetchDescriptor<SupplementSupply>(sortBy: [SortDescriptor(\.openedAt)])).map(\.backup)
        let vials = try context.fetch(FetchDescriptor<Vial>(sortBy: [SortDescriptor(\.mixedAt)]))
            .filter { compoundIDs.contains($0.compoundID) }.map(\.backup)
        let links = try context.fetch(FetchDescriptor<SupplementLink>(sortBy: [SortDescriptor(\.updatedAt)])).map(\.backup)
        let extras = BackupFile.Extras(entryKinds: kinds.isEmpty ? nil : kinds, outcomes: outcomes.isEmpty ? nil : outcomes,
                                       girths: girths.isEmpty ? nil : girths, documentTags: docTags.isEmpty ? nil : docTags,
                                       bodyNotes: body.isEmpty ? nil : body,
                                       supplementSkips: skips.isEmpty ? nil : skips,
                                       entryNotes: entryNotes.isEmpty ? nil : entryNotes,
                                       supplementPauses: pauses.isEmpty ? nil : pauses,
                                       supplementSupplies: supplies.isEmpty ? nil : supplies,
                                       vials: vials.isEmpty ? nil : vials,
                                       supplementLinks: links.isEmpty ? nil : links)
        file.extras = extras.isEmpty ? nil : extras
        return file
    }

    static func existing(_ context: ModelContext) throws -> ExistingRecords {
        let sites = try context.fetch(FetchDescriptor<Site>())
        let logs = try context.fetch(FetchDescriptor<LogEvent>())
        var records = ExistingRecords(
            compounds: Set(try context.fetch(FetchDescriptor<Compound>()).map(\.id)),
            plans: Set(try context.fetch(FetchDescriptor<PlanVersion>()).map(\.id)),
            logs: Set(logs.map(\.id)),
            sitesByID: Set(sites.map(\.id)),
            sitesByName: Dictionary(sites.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { a, _ in a }),
            occurrenceIDs: Set(logs.compactMap(\.occurrenceID)),
            weights: Set(try context.fetch(FetchDescriptor<WeightEntry>()).map(\.id)),
            photos: PhotoStore.shared.ids,
            checkInDays: Set(try context.fetch(FetchDescriptor<CheckIn>()).compactMap(\.day)),
            corrections: Set(try context.fetch(FetchDescriptor<LogRevision>()).map(\.id)))
        let suppLogs = try context.fetch(FetchDescriptor<SupplementLog>())
        records.supplementItems = Set(try context.fetch(FetchDescriptor<SupplementItem>()).map(\.id))
        records.supplementLogs = Set(suppLogs.map(\.id))
        records.supplementOccurrences = Set(suppLogs.compactMap(\.occurrenceID))
        records.attachments = Set(try context.fetch(FetchDescriptor<RecordAttachment>()).map(\.id))
        records.measurements = Set(try context.fetch(FetchDescriptor<BodyMeasurement>()).map(\.id))
        let removed = try context.fetch(FetchDescriptor<RemovedDose>())
        records.removals = Set(removed.map(\.id))
        records.removedLogs = Set(removed.filter(\.isOpen).map(\.logID))
        let others = try context.fetch(FetchDescriptor<RemovedRecord>())
        records.removedWeightRecords = Set(others.filter { $0.kind == .weighIn }.map(\.id))
        records.removedWeights = Set(others.filter { $0.kind == .weighIn && $0.isOpen }.map(\.recordID))
        records.removedSupplementRecords = Set(others.filter { $0.kind == .supplementEntry }.map(\.id))
        records.removedSupplementLogs = Set(others.filter { $0.kind == .supplementEntry && $0.isOpen }.map(\.recordID))
        records.labValues = Set(try context.fetch(FetchDescriptor<LabValue>()).map(\.id))
        records.removedLabRecords = Set(others.filter { $0.kind == .labValue }.map(\.id))
        records.removedLabValues = Set(others.filter { $0.kind == .labValue && $0.isOpen }.map(\.recordID))
        records.entryKinds = Set(try context.fetch(FetchDescriptor<EntryKindTag>()).map(\.compoundID))
        records.outcomeDays = Set(try context.fetch(FetchDescriptor<OutcomeDetail>()).compactMap { LocalDay(key: $0.dayKey) })
        records.girths = Set(try context.fetch(FetchDescriptor<GirthEntry>()).map(\.id))
        records.documentTags = Set(try context.fetch(FetchDescriptor<AttachmentTag>()).map(\.attachmentID))
        records.bodyNotes = Set(try context.fetch(FetchDescriptor<WaterEntry>()).map(\.id))
            .union(try context.fetch(FetchDescriptor<BowelEntry>()).map(\.id))
            .union(try context.fetch(FetchDescriptor<BodyArea>()).map(\.id))
            .union(try context.fetch(FetchDescriptor<BodyAreaNote>()).map(\.id))
        records.entryNotes = Set(try context.fetch(FetchDescriptor<EntryNote>()).map(\.id))
        records.supplementSkipOccurrences = Set(try context.fetch(FetchDescriptor<SupplementSkip>()).map(\.occurrenceID))
        records.supplementPauses = Set(try context.fetch(FetchDescriptor<SupplementPause>()).map(\.id))
        records.supplementSupplies = Set(try context.fetch(FetchDescriptor<SupplementSupply>()).map(\.id))
        records.vials = Set(try context.fetch(FetchDescriptor<Vial>()).map(\.id))
        let links = try context.fetch(FetchDescriptor<SupplementLink>())
        records.supplementLinks = Set(links.map(\.id))
        records.itemsWithLinks = Set(links.map(\.itemID))
        return records
    }

    /// Reads and validates a file and works out what it would add. Changes nothing.
    static func preview(_ data: Data, context: ModelContext) throws -> ImportPlan {
        try previewVerified(data, context: context).plan
    }

    /// The plan plus the file's own manifest, already checked against its
    /// contents (a damaged or altered file throws before anything changes).
    static func previewVerified(_ data: Data, context: ModelContext) throws
        -> (plan: ImportPlan, manifest: BackupFile.Manifest?) {
        let (file, manifest) = try BackupCodec.decodeVerified(data)
        return (BackupMerge.plan(file, existing: try existing(context)), manifest)
    }

    /// Adds the planned records in one save. If anything fails, every pending
    /// change is rolled back and the data already on the device is untouched.
    static func apply(_ plan: ImportPlan, context: ModelContext) throws {
        do {
            try context.save() // settle anything pending first, so a rollback only undoes this import
            var compounds = Dictionary(
                try context.fetch(FetchDescriptor<Compound>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var sites = Dictionary(
                try context.fetch(FetchDescriptor<Site>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

            for c in plan.compounds {
                guard let amount = BackupCodec.parseAmount(c.usualAmount) else { throw BackupError.badAmount(c.name) }
                let model = Compound(id: c.id, name: c.name, unit: c.unit, usualAmount: amount,
                                     colorIndex: c.colorIndex, isCustom: c.isCustom, createdAt: c.createdAt)
                model.components = c.components ?? []
                context.insert(model)
                compounds[c.id] = model
            }
            for s in plan.sites {
                let model = Site(id: s.id, name: s.name, sortOrder: s.sortOrder)
                context.insert(model)
                sites[s.id] = model
            }
            for p in plan.plans {
                guard let owner = compounds[p.compoundID] else { throw BackupError.missingCompound(p.id.uuidString) }
                let model = PlanVersion(id: p.id, effectiveFrom: p.effectiveFrom, plan: p.plan)
                context.insert(model)
                model.compound = owner
            }
            for l in plan.logs {
                guard let owner = compounds[l.compoundID] else { throw BackupError.missingCompound(l.id.uuidString) }
                guard let amount = BackupCodec.parseAmount(l.amount) else { throw BackupError.badAmount(l.id.uuidString) }
                let model = LogEvent(id: l.id, occurrenceID: l.occurrenceID, amount: amount, unit: l.unit,
                                     eventTime: l.eventTime, zoneID: l.zoneID, recordedAt: l.recordedAt,
                                     note: l.note, isSkip: l.isSkip)
                model.components = l.components ?? []
                context.insert(model)
                model.compound = owner
                if let siteID = l.siteID {
                    model.site = sites[plan.siteRemap[siteID] ?? siteID]
                }
            }
            for w in plan.weights {
                guard let value = BackupCodec.parseAmount(w.value) else { throw BackupError.badAmount(w.id.uuidString) }
                if let source = w.sourceAttachmentID {
                    context.insert(WeightSource(weightID: w.id, attachmentID: source, sourceText: w.sourceText ?? "",
                                                addedValue: w.addedValue ?? "", addedUnit: w.addedUnit ?? ""))
                }
                context.insert(WeightEntry(id: w.id, value: value, unit: w.unit, takenAt: w.takenAt,
                                           zoneID: w.zoneID, recordedAt: w.recordedAt, note: w.note))
            }
            for c in plan.checkIns {
                context.insert(CheckIn(id: c.id, dayKey: c.day.description, feeling: c.feeling, energy: c.energy,
                                       appetite: c.appetite, note: c.note, recordedAt: c.recordedAt,
                                       updatedAt: c.updatedAt))
            }
            for c in plan.corrections {
                guard let amount = BackupCodec.parseAmount(c.amount) else { throw BackupError.badAmount(c.id.uuidString) }
                // A site matched by name on this device keeps that local ID.
                let siteID = c.siteID.map { plan.siteRemap[$0] ?? $0 }
                context.insert(LogRevision(id: c.id, logID: c.logID, changedAt: c.changedAt, amount: amount,
                                           unit: c.unit, eventTime: c.eventTime, siteName: c.siteName, siteID: siteID))
            }
            for i in plan.supplementItems {
                context.insert(SupplementItem(id: i.id, name: i.name, category: i.category, amountText: i.amount,
                                              unit: i.unit, schedule: i.schedule, notes: i.notes,
                                              createdAt: i.createdAt, sortOrder: i.sortOrder))
                if let archived = i.archivedAt {
                    let id = i.id
                    var d = FetchDescriptor<SupplementItem>(predicate: #Predicate { $0.id == id }); d.fetchLimit = 1
                    try context.fetch(d).first?.archivedAt = archived
                }
            }
            for a in plan.attachments {
                let model = RecordAttachment(id: a.id, title: a.title, originalName: a.originalName, contentType: a.contentType,
                                             addedAt: a.addedAt, dayKey: a.day?.description, compoundID: a.compoundID,
                                             note: a.note, byteCount: a.data.count)
                try AttachmentStore.write(a.data, for: model)
                context.insert(model)
            }
            for m in plan.measurements {
                guard let value = BackupCodec.parseAmount(m.value) else { throw BackupError.badAmount(m.id.uuidString) }
                context.insert(BodyMeasurement(id: m.id, kind: m.kind, value: value, unit: m.unit, takenAt: m.takenAt,
                                               recordedAt: m.recordedAt, sourceAttachmentID: m.sourceAttachmentID,
                                               sourceText: m.sourceText ?? ""))
            }
            for k in plan.entryKinds where k.kind != .peptide {
                context.insert(EntryKindTag(compoundID: k.compoundID, kind: k.kind))
            }
            for o in plan.outcomes {
                context.insert(OutcomeDetail(dayKey: o.day.description, sleepHours: o.sleepHours, sleepQuality: o.sleepQuality,
                                             noted: o.noted, updatedAt: o.updatedAt))
            }
            for g in plan.girths {
                guard let value = BackupCodec.parseAmount(g.value) else { throw BackupError.badAmount(g.id.uuidString) }
                context.insert(GirthEntry(id: g.id, part: g.part, value: value, unit: g.unit, takenAt: g.takenAt,
                                          recordedAt: g.recordedAt, note: g.note))
            }
            for n in plan.entryNotes {
                context.insert(EntryNote(id: n.id, compoundID: n.compoundID, text: n.text,
                                         createdAt: n.createdAt, updatedAt: n.updatedAt))
            }
            for p in plan.supplementPauses {
                context.insert(SupplementPause(id: p.id, itemID: p.itemID, fromDay: p.fromDay, untilDay: p.untilDay,
                                               note: p.note, recordedAt: p.recordedAt))
            }
            for b in plan.supplementSupplies {
                context.insert(SupplementSupply(id: b.id, itemID: b.itemID, held: b.held, unit: b.unit, openedAt: b.openedAt,
                                                noticeAtDays: b.noticeAtDays, finishedAt: b.finishedAt))
            }
            for v in plan.vials {
                context.insert(Vial(id: v.id, compoundID: v.compoundID, amount: v.amount, unit: v.unit, volumeML: v.volumeML,
                                    readyMade: v.readyMade, mixedAt: v.mixedAt, lot: v.lot, noticeAtDoses: v.noticeAtDoses,
                                    finishedAt: v.finishedAt, recordedAt: v.recordedAt))
            }
            for l in plan.supplementLinks {
                context.insert(SupplementLink(id: l.id, itemID: l.itemID, url: l.url, label: l.label, updatedAt: l.updatedAt))
            }
            for k in plan.supplementSkips {
                context.insert(SupplementSkip(id: k.id, itemID: k.itemID, itemName: k.itemName,
                                              occurrenceID: k.occurrenceID, recordedAt: k.recordedAt))
            }
            for w in plan.bodyNotes.water {
                guard let amount = BackupCodec.parseAmount(w.amount) else { throw BackupError.badAmount(w.id.uuidString) }
                context.insert(WaterEntry(id: w.id, amount: amount, unit: w.unit, takenAt: w.takenAt, recordedAt: w.recordedAt))
            }
            for b in plan.bodyNotes.bowel {
                context.insert(BowelEntry(id: b.id, takenAt: b.takenAt, timeSet: b.timeSet, type: b.type, ease: b.ease,
                                          isNone: b.isNone, note: b.note, recordedAt: b.recordedAt))
            }
            for a in plan.bodyNotes.areas {
                context.insert(BodyArea(id: a.id, name: a.name, createdAt: a.createdAt))
            }
            for n in plan.bodyNotes.areaNotes {
                context.insert(BodyAreaNote(id: n.id, areaID: n.areaID, start: n.start, end: n.end, ongoing: n.ongoing,
                                            time: n.time, severity: n.severity, note: n.note, recordedAt: n.recordedAt))
            }
            for t in plan.documentTags {
                context.insert(AttachmentTag(attachmentID: t.attachmentID, kind: t.kind, lot: t.lot))
            }
            for r in plan.removals {
                guard compounds[r.log.compoundID] != nil else { throw BackupError.missingCompound(r.id.uuidString) }
                context.insert(RemovedDose(id: r.id, log: r.log, compoundName: r.compoundName, siteName: r.siteName,
                                           removedAt: r.removedAt, restoredAt: r.restoredAt))
            }
            for r in plan.removedWeights {
                context.insert(RemovedRecord(id: r.id, kind: .weighIn, recordID: r.weight.id, name: "Weigh-in",
                                             snapshotData: try JSONEncoder().encode(r.weight),
                                             removedAt: r.removedAt, restoredAt: r.restoredAt))
            }
            for r in plan.removedSupplementLogs {
                context.insert(RemovedRecord(id: r.id, kind: .supplementEntry, recordID: r.log.id, name: r.log.itemName,
                                             snapshotData: try JSONEncoder().encode(r.log),
                                             removedAt: r.removedAt, restoredAt: r.restoredAt))
            }
            for v in plan.labValues {
                guard let model = LabValue(v) else { throw BackupError.badAmount(v.id.uuidString) }
                context.insert(model)
            }
            for r in plan.removedLabValues {
                context.insert(RemovedRecord(id: r.id, kind: .labValue, recordID: r.value.id, name: r.value.name,
                                             snapshotData: try JSONEncoder().encode(r.value),
                                             removedAt: r.removedAt, restoredAt: r.restoredAt))
            }
            for l in plan.supplementLogs {
                context.insert(SupplementLog(id: l.id, itemID: l.itemID, itemName: l.itemName, occurrenceID: l.occurrenceID,
                                             amountText: l.amount, unit: l.unit, takenAt: l.takenAt, zoneID: l.zoneID,
                                             recordedAt: l.recordedAt, note: l.note))
            }
            try context.save()
            // Records are saved first; a photo that fails to write is reported
            // and can be restored by importing the same backup again.
            try PhotoStore.shared.restore(plan.photos.map { (id: $0.weightID, jpeg: $0.jpeg, takenAt: $0.takenAt) }
                + plan.removedWeights.compactMap { r in r.photo.map { (id: $0.weightID, jpeg: $0.jpeg, takenAt: $0.takenAt) } })
        } catch {
            context.rollback()
            throw error
        }
    }

    /// History as a spreadsheet-readable table, oldest first.
    static func csv(_ context: ModelContext) throws -> String {
        let logs = try context.fetch(FetchDescriptor<LogEvent>(sortBy: [SortDescriptor(\.eventTime)]))
        var corrected: [UUID: Int] = [:]
        for r in try context.fetch(FetchDescriptor<LogRevision>()) { corrected[r.logID, default: 0] += 1 }
        let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        let rows = logs.map { l -> [String] in
            let zone = TimeZone(identifier: l.zoneID) ?? .current
            let local = Date.VerbatimFormatStyle(
                format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                timeZone: zone, calendar: Calendar(identifier: .gregorian))
            return [
                l.eventTime.formatted(local),
                l.zoneID,
                CSV.text(l.compound?.name ?? ""),
                l.isSkip ? "skipped" : "logged",
                l.isSkip ? "" : BackupCodec.formatAmount(l.amount),
                l.isSkip ? "" : l.unit,
                CSV.text(l.site?.name ?? ""),
                CSV.text(l.components.summary),
                CSV.text(l.note),
                l.recordedAt.formatted(stamp),
                "\(corrected[l.id] ?? 0)",
            ]
        }
        // Current values only. The JSON backup carries each correction in full.
        return CSV.table(
            header: ["When (local)", "Time zone", "Entry", "Status", "Amount", "Unit", "Site", "Contains", "Note", "Recorded at (UTC)",
                     "Corrections (details in JSON backup)"],
            rows: rows)
    }
}

extension BackupService {
    /// Weight entries as a spreadsheet-readable table, oldest first.
    static func weightsCSV(_ context: ModelContext) throws -> String {
        let entries = try context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.takenAt)]))
        let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        let rows = entries.map { e -> [String] in
            let zone = TimeZone(identifier: e.zoneID) ?? .current
            let local = Date.VerbatimFormatStyle(
                format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                timeZone: zone, calendar: Calendar(identifier: .gregorian))
            return [e.takenAt.formatted(local), e.zoneID, BackupCodec.formatAmount(e.value), e.unit,
                    CSV.text(e.note), e.recordedAt.formatted(stamp)]
        }
        return CSV.table(header: ["When (local)", "Time zone", "Weight", "Unit", "Note", "Recorded at (UTC)"],
                         rows: rows)
    }
}

/// A file handed to the system exporter.
struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
