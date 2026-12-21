import AlbertCore
import Foundation
import SwiftData

/// Something the user tracks. Catalog and custom entries are the same type
/// and get the same tools.
@Model
final class Compound {
    @Attribute(.unique) var id: UUID
    var name: String
    var unit: String
    var usualAmount: Decimal
    var colorIndex: Int
    var isCustom: Bool
    var createdAt: Date
    /// Set when this entry is a blend: its components as entered.
    var componentsData: Data? = nil

    @Relationship(deleteRule: .cascade, inverse: \PlanVersion.compound)
    var planVersions: [PlanVersion] = []

    @Relationship(deleteRule: .cascade, inverse: \LogEvent.compound)
    var logs: [LogEvent] = []

    init(id: UUID = UUID(), name: String, unit: String, usualAmount: Decimal,
         colorIndex: Int = 0, isCustom: Bool = true, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.unit = unit
        self.usualAmount = usualAmount
        self.colorIndex = colorIndex
        self.isCustom = isCustom
        self.createdAt = createdAt
    }

    /// A blend is one entry with a list of components. It is scheduled and
    /// logged exactly like any other entry: one record, one site.
    var components: [BlendComponent] {
        get { ComponentCoding.decode(componentsData) }
        set { componentsData = ComponentCoding.encode(newValue) }
    }

    var isBlend: Bool { !components.isEmpty }

    /// The plan revision that applied at a given moment. Past entries are
    /// judged by the plan in force when they happened, not by today's plan.
    func plan(at date: Date) -> Plan? {
        PlanTimeline.plan(at: date, revisions: planVersions.compactMap { v in
            v.plan.map { (effectiveFrom: v.effectiveFrom, plan: $0) }
        })
    }

    /// The day this entry was added to ALBERT (its first plan revision), in
    /// its plan's zone. Scheduled days before it are history ALBERT never
    /// saw, so they are never shown as "not logged" or as gaps.
    var trackedFrom: LocalDay? {
        guard let first = planVersions.min(by: { $0.effectiveFrom < $1.effectiveFrom }) else { return nil }
        return LocalDay(first.effectiveFrom, in: currentPlan?.timeZone ?? .current)
    }

    /// Every revision, so past days are judged by the plan in force then.
    var history: PlanHistory? {
        currentPlan.map { current in
            PlanHistory(current: current, revisions: planVersions.compactMap { v in
                v.plan.map { PlanHistory.Revision(effectiveFrom: v.effectiveFrom, plan: $0) }
            })
        }
    }

    /// Archived: stopped and set aside, every dose kept. Left out of Home
    /// and Protocols' active lists.
    var isArchived: Bool { currentPlan?.archivedOn != nil }

    /// The plan in force now: the most recent revision.
    var currentPlan: Plan? {
        planVersions.max { $0.effectiveFrom < $1.effectiveFrom }?.plan
    }
}

/// One revision of a compound's plan. Editing a plan adds a revision and never
/// rewrites an earlier one, so past logs keep their meaning.
@Model
final class PlanVersion {
    @Attribute(.unique) var id: UUID
    var effectiveFrom: Date
    var planData: Data
    var compound: Compound?

    init(id: UUID = UUID(), effectiveFrom: Date, plan: Plan) {
        self.id = id
        self.effectiveFrom = effectiveFrom
        self.planData = (try? JSONEncoder().encode(plan)) ?? Data()
    }

    var plan: Plan? {
        try? JSONDecoder().decode(Plan.self, from: planData)
    }
}

@Model
final class Site {
    @Attribute(.unique) var id: UUID
    var name: String
    var sortOrder: Int

    init(id: UUID = UUID(), name: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }
}

/// A confirmed entry. Only these change history; a reminder or a scheduled
/// day never does.
@Model
final class LogEvent {
    @Attribute(.unique) var id: UUID
    /// Set when the log confirms a scheduled occurrence. Used to make
    /// confirmation idempotent.
    var occurrenceID: String?
    var amount: Decimal
    var unit: String
    /// When it actually happened (user-settable, can be backdated).
    var eventTime: Date
    /// The zone the user was in when it happened.
    var zoneID: String
    /// When the record was entered.
    var recordedAt: Date
    var note: String
    /// True when the user marked a scheduled occurrence as skipped. A skip
    /// answers "what happened that day" but is never site use.
    var isSkip: Bool = false
    /// What the blend contained when this was logged. Not changed by later
    /// edits to the blend.
    var componentsData: Data? = nil
    var compound: Compound?
    var site: Site?

    var components: [BlendComponent] {
        get { ComponentCoding.decode(componentsData) }
        set { componentsData = ComponentCoding.encode(newValue) }
    }

    init(id: UUID = UUID(), occurrenceID: String?, amount: Decimal, unit: String,
         eventTime: Date, zoneID: String, recordedAt: Date, note: String = "",
         isSkip: Bool = false) {
        self.id = id
        self.occurrenceID = occurrenceID
        self.amount = amount
        self.unit = unit
        self.eventTime = eventTime
        self.zoneID = zoneID
        self.recordedAt = recordedAt
        self.note = note
        self.isSkip = isSkip
    }
}

/// The on-device store's schema, versioned so that a later change to the
/// models is a declared migration step and never a surprise at launch.
enum AlbertSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Compound.self, PlanVersion.self, LogEvent.self, Site.self]
    }
}

/// V2 adds weight entries for the Progress tab. Nothing existing changes.
enum AlbertSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV1.models + [WeightEntry.self]
    }
}

/// V3 adds daily check-ins. Nothing existing changes.
enum AlbertSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV2.models + [CheckIn.self]
    }
}

/// V4 adds the correction trail. Nothing existing changes. Its correction
/// note is frozen here exactly as V4 shipped it, so a V4 store on a device is
/// still recognised and can be migrated.
enum AlbertSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV3.models + [LogRevision.self]
    }

    @Model
    final class LogRevision {
        @Attribute(.unique) var id: UUID
        var logID: UUID
        var changedAt: Date
        var amount: Decimal
        var unit: String
        var eventTime: Date
        var siteName: String

        init(id: UUID, logID: UUID, changedAt: Date, amount: Decimal, unit: String, eventTime: Date, siteName: String) {
            self.id = id; self.logID = logID; self.changedAt = changedAt; self.amount = amount
            self.unit = unit; self.eventTime = eventTime; self.siteName = siteName
        }
    }
}

/// V5 keeps the prior site's ID on each correction note, so a renamed site
/// stays attached. Existing notes migrate with no ID and keep their name.
enum AlbertSchemaV5: VersionedSchema {
    static let versionIdentifier = Schema.Version(5, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV3.models + [LogRevision.self]
    }
}

/// V6 adds Supplements & Medications: the person's items and what they
/// recorded. Peptide records are untouched.
enum AlbertSchemaV6: VersionedSchema {
    static let versionIdentifier = Schema.Version(6, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV5.models + [SupplementItem.self, SupplementLog.self]
    }
}

/// V7 adds Records: files the person attached. Nothing existing changes.
enum AlbertSchemaV7: VersionedSchema {
    static let versionIdentifier = Schema.Version(7, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV6.models + [RecordAttachment.self]
    }
}

/// V8 adds confirmed body-composition values and the link from a weigh-in to
/// the document it was confirmed from. Nothing existing changes.
enum AlbertSchemaV8: VersionedSchema {
    static let versionIdentifier = Schema.Version(8, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV7.models + [BodyMeasurement.self, WeightSource.self]
    }

    /// Frozen exactly as V8 shipped, so a V8 store is recognised and migrated.
    @Model
    final class WeightSource {
        @Attribute(.unique) var weightID: UUID
        var attachmentID: UUID
        var sourceText: String
        init(weightID: UUID, attachmentID: UUID, sourceText: String) {
            self.weightID = weightID; self.attachmentID = attachmentID; self.sourceText = sourceText
        }
    }
}

/// V9 records, on each document link, the value and unit as they were added,
/// so a later edit of the weigh-in shows honestly as "edited since added".
enum AlbertSchemaV9: VersionedSchema {
    static let versionIdentifier = Schema.Version(9, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV7.models + [BodyMeasurement.self, WeightSource.self]
    }
}

/// V10 keeps removed doses, so removing an entry never destroys it.
/// Nothing existing changes.
enum AlbertSchemaV10: VersionedSchema {
    static let versionIdentifier = Schema.Version(10, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV9.models + [RemovedDose.self]
    }
}

/// V11 keeps removed weigh-ins and supplement entries the same way.
enum AlbertSchemaV11: VersionedSchema {
    static let versionIdentifier = Schema.Version(11, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV10.models + [RemovedRecord.self]
    }
}

/// V12 adds confirmed lab values. Nothing existing changes.
enum AlbertSchemaV12: VersionedSchema {
    static let versionIdentifier = Schema.Version(12, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV11.models + [LabValue.self]
    }
}

/// V13 adds entry kinds (hormone), sleep and noted details beside a check-in,
/// tape measurements and document kinds (COA). Each is its own small table
/// beside the record it describes, so nothing existing changes.
enum AlbertSchemaV13: VersionedSchema {
    static let versionIdentifier = Schema.Version(13, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV12.models + [EntryKindTag.self, OutcomeDetail.self, GirthEntry.self, AttachmentTag.self]
    }
}

/// V14 adds Body notes: water, bowel movements, and the body areas the
/// person names with their notes. Each is its own table; nothing existing changes.
enum AlbertSchemaV14: VersionedSchema {
    static let versionIdentifier = Schema.Version(14, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV13.models + [WaterEntry.self, BowelEntry.self, BodyArea.self, BodyAreaNote.self]
    }
}

/// V15 adds supplement skips: "Skip for today" on a scheduled slot, kept
/// beside the logs. Nothing existing changes.
enum AlbertSchemaV15: VersionedSchema {
    static let versionIdentifier = Schema.Version(15, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV14.models + [SupplementSkip.self]
    }
}

/// V16 adds notes on an entry. Nothing existing changes.
enum AlbertSchemaV16: VersionedSchema {
    static let versionIdentifier = Schema.Version(16, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV15.models + [EntryNote.self]
    }
}

/// V17 adds pausing one supplement and counting a bottle down from entries.
/// Each is its own table; nothing existing changes.
enum AlbertSchemaV17: VersionedSchema {
    static let versionIdentifier = Schema.Version(17, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV16.models + [SupplementPause.self, SupplementSupply.self]
    }
}

/// V18 adds vials of a peptide or hormone, counted down from doses. Its own
/// table; nothing existing changes.
enum AlbertSchemaV18: VersionedSchema {
    static let versionIdentifier = Schema.Version(18, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV17.models + [Vial.self]
    }
}

/// V19 adds the person's own link to where they buy a supplement or
/// medication. Its own table; nothing existing changes.
enum AlbertSchemaV19: VersionedSchema {
    static let versionIdentifier = Schema.Version(19, 0, 0)
    static var models: [any PersistentModel.Type] {
        AlbertSchemaV18.models + [SupplementLink.self]
    }
}

enum AlbertSchema {
    static let current = AlbertSchemaV19.self
}

enum AlbertMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [AlbertSchemaV1.self, AlbertSchemaV2.self, AlbertSchemaV3.self, AlbertSchemaV4.self, AlbertSchemaV5.self, AlbertSchemaV6.self, AlbertSchemaV7.self, AlbertSchemaV8.self, AlbertSchemaV9.self, AlbertSchemaV10.self, AlbertSchemaV11.self, AlbertSchemaV12.self, AlbertSchemaV13.self, AlbertSchemaV14.self, AlbertSchemaV15.self, AlbertSchemaV16.self, AlbertSchemaV17.self, AlbertSchemaV18.self, AlbertSchemaV19.self] }
    /// One stage per schema version after V1.
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: AlbertSchemaV1.self, toVersion: AlbertSchemaV2.self),
         .lightweight(fromVersion: AlbertSchemaV2.self, toVersion: AlbertSchemaV3.self),
         .lightweight(fromVersion: AlbertSchemaV3.self, toVersion: AlbertSchemaV4.self),
         .lightweight(fromVersion: AlbertSchemaV4.self, toVersion: AlbertSchemaV5.self),
         .lightweight(fromVersion: AlbertSchemaV5.self, toVersion: AlbertSchemaV6.self),
         .lightweight(fromVersion: AlbertSchemaV6.self, toVersion: AlbertSchemaV7.self),
         .lightweight(fromVersion: AlbertSchemaV7.self, toVersion: AlbertSchemaV8.self),
         .lightweight(fromVersion: AlbertSchemaV8.self, toVersion: AlbertSchemaV9.self),
         .lightweight(fromVersion: AlbertSchemaV9.self, toVersion: AlbertSchemaV10.self),
         .lightweight(fromVersion: AlbertSchemaV10.self, toVersion: AlbertSchemaV11.self),
         .lightweight(fromVersion: AlbertSchemaV11.self, toVersion: AlbertSchemaV12.self),
         .lightweight(fromVersion: AlbertSchemaV12.self, toVersion: AlbertSchemaV13.self),
         .lightweight(fromVersion: AlbertSchemaV13.self, toVersion: AlbertSchemaV14.self),
         .lightweight(fromVersion: AlbertSchemaV14.self, toVersion: AlbertSchemaV15.self),
         .lightweight(fromVersion: AlbertSchemaV15.self, toVersion: AlbertSchemaV16.self),
         .lightweight(fromVersion: AlbertSchemaV16.self, toVersion: AlbertSchemaV17.self),
         .lightweight(fromVersion: AlbertSchemaV17.self, toVersion: AlbertSchemaV18.self),
         .lightweight(fromVersion: AlbertSchemaV18.self, toVersion: AlbertSchemaV19.self)]
    }
}

enum ComponentCoding {
    static func encode(_ parts: [BlendComponent]) -> Data? {
        parts.isEmpty ? nil : try? JSONEncoder().encode(parts)
    }
    static func decode(_ data: Data?) -> [BlendComponent] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([BlendComponent].self, from: data)) ?? []
    }
}

/// What a dose record said before it was corrected. One is kept per
/// correction, so the entry's detail can show that it changed and from what.
@Model
final class LogRevision {
    @Attribute(.unique) var id: UUID
    var logID: UUID
    var changedAt: Date
    var amount: Decimal
    var unit: String
    var eventTime: Date
    /// Empty when no site was recorded.
    var siteName: String
    /// The prior site's ID (V5). Nil when none was recorded, or for notes
    /// made before V5, which have only the name.
    var siteID: UUID?

    init(id: UUID = UUID(), logID: UUID, changedAt: Date, amount: Decimal, unit: String,
         eventTime: Date, siteName: String, siteID: UUID? = nil) {
        self.siteID = siteID
        self.id = id
        self.logID = logID
        self.changedAt = changedAt
        self.amount = amount
        self.unit = unit
        self.eventTime = eventTime
        self.siteName = siteName
    }
}

/// How a day went, as the person logged it. One per local day.
@Model
final class CheckIn {
    @Attribute(.unique) var id: UUID
    /// The local day, as "2026-11-21". One check-in per day.
    @Attribute(.unique) var dayKey: String
    var feeling: String
    /// Empty when not set.
    var energy: String
    var appetite: String
    var note: String
    var recordedAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), dayKey: String, feeling: String, energy: String = "", appetite: String = "",
         note: String = "", recordedAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.dayKey = dayKey
        self.feeling = feeling
        self.energy = energy
        self.appetite = appetite
        self.note = note
        self.recordedAt = recordedAt
        self.updatedAt = updatedAt
    }
}

/// A dated weight with an optional note.
@Model
final class WeightEntry {
    static let units = ["lb", "kg"]

    @Attribute(.unique) var id: UUID
    var value: Decimal
    var unit: String
    /// When it was measured (user-settable).
    var takenAt: Date
    var zoneID: String
    /// When the record was entered.
    var recordedAt: Date
    var note: String

    init(id: UUID = UUID(), value: Decimal, unit: String, takenAt: Date,
         zoneID: String, recordedAt: Date, note: String = "") {
        self.id = id
        self.value = value
        self.unit = unit
        self.takenAt = takenAt
        self.zoneID = zoneID
        self.recordedAt = recordedAt
        self.note = note
    }
}

enum Units {
    static let all = ["mg", "mcg", "IU", "units", "mL"]
}

enum DefaultSites {
    static let names = [
        "Left abdomen", "Right abdomen",
        "Left thigh", "Right thigh",
        "Left upper arm", "Right upper arm",
        "Left glute", "Right glute",
    ]

    /// Adds the standard site list once. Site names are not personal data.
    static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Site>())) ?? 0
        guard count == 0 else { return }
        for (i, name) in names.enumerated() {
            context.insert(Site(name: name, sortOrder: i))
        }
    }
}

/// Something the person takes alongside their peptides. Never deleted by
/// archiving, so its history stays readable.
@Model
final class SupplementItem {
    @Attribute(.unique) var id: UUID
    var name: String
    var categoryRaw: String?
    /// Decimal string, or empty when no amount was set.
    var amountText: String
    var unit: String
    var scheduleData: Data?
    var notes: String
    var createdAt: Date
    var archivedAt: Date?
    var sortOrder: Int

    init(id: UUID = UUID(), name: String, category: SupplementCategory? = nil, amountText: String = "",
         unit: String = "", schedule: SupplementSchedule, notes: String = "", createdAt: Date, sortOrder: Int = 0) {
        self.id = id; self.name = name; self.categoryRaw = category?.rawValue; self.amountText = amountText
        self.unit = unit; self.notes = notes; self.createdAt = createdAt; self.sortOrder = sortOrder
        self.scheduleData = try? JSONEncoder().encode(schedule)
    }

    var category: SupplementCategory? {
        get { categoryRaw.flatMap(SupplementCategory.init(rawValue:)) }
        set { categoryRaw = newValue?.rawValue }
    }

    var schedule: SupplementSchedule {
        get { scheduleData.flatMap { try? JSONDecoder().decode(SupplementSchedule.self, from: $0) } ?? .asNeeded }
        set { scheduleData = try? JSONEncoder().encode(newValue) }
    }

    /// "1000 IU", or empty.
    /// "25 mg": the amount as typed, the unit in one spelling (stored as typed).
    var amountLine: String {
        [amountText, UnitText.display(unit)].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// One time the person recorded taking an item. Holds the item's name as it
/// was, so renaming or archiving the item never rewrites history.
@Model
final class SupplementLog {
    @Attribute(.unique) var id: UUID
    var itemID: UUID
    var itemName: String
    /// The scheduled occurrence this confirms, or nil for as-needed and extra logs.
    var occurrenceID: String?
    var amountText: String
    var unit: String
    var takenAt: Date
    var zoneID: String
    var recordedAt: Date
    var note: String

    init(id: UUID = UUID(), itemID: UUID, itemName: String, occurrenceID: String?, amountText: String,
         unit: String, takenAt: Date, zoneID: String, recordedAt: Date, note: String = "") {
        self.id = id; self.itemID = itemID; self.itemName = itemName; self.occurrenceID = occurrenceID
        self.amountText = amountText; self.unit = unit; self.takenAt = takenAt; self.zoneID = zoneID
        self.recordedAt = recordedAt; self.note = note
    }

    var snapshot: LogSnapshot {
        LogSnapshot(amount: amountText, unit: unit, eventTime: takenAt, siteID: nil,
                    occurrenceID: occurrenceID, isSkip: false)
    }

    /// "25 mg": the amount as typed, the unit in one spelling (stored as typed).
    var amountLine: String {
        [amountText, UnitText.display(unit)].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// A body-composition value the person confirmed, e.g. from a scan printout.
@Model
final class BodyMeasurement {
    @Attribute(.unique) var id: UUID
    var kindRaw: String
    var value: Decimal
    var unit: String
    var takenAt: Date
    var recordedAt: Date
    /// The attached document it was read from, if any.
    var sourceAttachmentID: UUID?
    /// The exact recognised text it was read from, for "where did this come from?".
    var sourceText: String

    init(id: UUID = UUID(), kind: ExtractedKind, value: Decimal, unit: String, takenAt: Date,
         recordedAt: Date, sourceAttachmentID: UUID?, sourceText: String = "") {
        self.id = id; self.kindRaw = kind.rawValue; self.value = value; self.unit = unit; self.takenAt = takenAt
        self.recordedAt = recordedAt; self.sourceAttachmentID = sourceAttachmentID; self.sourceText = sourceText
    }

    var kind: ExtractedKind { ExtractedKind(rawValue: kindRaw) ?? .weight }
}

/// A lab value the person confirmed from a document: what was printed, as
/// they confirmed it, with the exact text it was read from. No reference
/// range and no flag are kept; ALBERT does not judge results.
@Model
final class LabValue {
    @Attribute(.unique) var id: UUID
    /// A `LabCatalog` marker ID.
    var markerID: String
    /// The name ALBERT showed when it was added.
    var name: String
    var printedName: String
    var value: Decimal
    var comparator: String
    var unit: String
    var collectedAt: Date
    var recordedAt: Date
    var sourceAttachmentID: UUID?
    var sourceText: String
    var provider: String

    init(id: UUID = UUID(), markerID: String, name: String, printedName: String, value: Decimal, comparator: String,
         unit: String, collectedAt: Date, recordedAt: Date, sourceAttachmentID: UUID?, sourceText: String, provider: String) {
        self.id = id; self.markerID = markerID; self.name = name; self.printedName = printedName; self.value = value
        self.comparator = comparator; self.unit = unit; self.collectedAt = collectedAt; self.recordedAt = recordedAt
        self.sourceAttachmentID = sourceAttachmentID; self.sourceText = sourceText; self.provider = provider
    }

    var marker: LabMarker? { LabCatalog.marker(markerID) }
    /// The source text of a value the person typed in themselves.
    static let enteredByHand = "Entered by hand"
    var display: String { LabValueText.display(value: value.plain, comparator: comparator, unit: unit) }

    var backup: BackupFile.LabValue {
        .init(id: id, markerID: markerID, name: name, printedName: printedName, value: BackupCodec.formatAmount(value),
              comparator: comparator, unit: unit, collectedAt: collectedAt, recordedAt: recordedAt,
              sourceAttachmentID: sourceAttachmentID, sourceText: sourceText, provider: provider)
    }

    convenience init?(_ b: BackupFile.LabValue) {
        guard let v = BackupCodec.parseAmount(b.value) else { return nil }
        self.init(id: b.id, markerID: b.markerID, name: b.name, printedName: b.printedName, value: v,
                  comparator: b.comparator, unit: b.unit, collectedAt: b.collectedAt, recordedAt: b.recordedAt,
                  sourceAttachmentID: b.sourceAttachmentID, sourceText: b.sourceText, provider: b.provider)
    }
}

/// Which attached document a weigh-in was confirmed from. Kept beside the
/// weigh-in rather than inside it, so older stores migrate untouched.
@Model
final class WeightSource {
    @Attribute(.unique) var weightID: UUID
    var attachmentID: UUID
    var sourceText: String
    /// The value and unit exactly as added from the document (V9). Empty for
    /// links made before V9 or restored from older backups.
    var addedValue: String = ""
    var addedUnit: String = ""

    init(weightID: UUID, attachmentID: UUID, sourceText: String, addedValue: String = "", addedUnit: String = "") {
        self.weightID = weightID; self.attachmentID = attachmentID; self.sourceText = sourceText
        self.addedValue = addedValue; self.addedUnit = addedUnit
    }

    /// The weigh-in no longer says what was added from the document.
    func editedSinceAdded(_ w: WeightEntry) -> Bool {
        guard !addedValue.isEmpty, let added = Decimal(string: addedValue, locale: Locale(identifier: "en_US_POSIX")) else { return false }
        return added != w.value || addedUnit != w.unit
    }

    /// Removes the link when its weigh-in is deleted, wherever that happens.
    @MainActor static func removeLinks(to weightID: UUID, in context: ModelContext) {
        let id = weightID
        for s in (try? context.fetch(FetchDescriptor<WeightSource>(predicate: #Predicate { $0.weightID == id }))) ?? [] {
            context.delete(s)
        }
    }
}

extension Array where Element == Compound {
    /// Each entry's first tracked day, keyed by plan ID (which is the entry ID).
    var trackedFrom: [UUID: LocalDay] {
        Dictionary(compactMap { c in c.trackedFrom.map { (c.id, $0) } }, uniquingKeysWith: { a, _ in a })
    }
}

/// A dose the person removed from their record. It is kept exactly as it was,
/// with when it was removed, so the record never loses anything silently and
/// the dose can be put back. Only "Erase permanently" destroys it.
@Model
final class RemovedDose {
    @Attribute(.unique) var id: UUID
    var logID: UUID
    var compoundID: UUID
    var compoundName: String
    var siteName: String
    /// The dose as it was, in the backup format (JSON).
    var snapshotData: Data
    var removedAt: Date
    /// Set when it was put back; the removal stays in the record's history.
    var restoredAt: Date?

    init(id: UUID = UUID(), log: BackupFile.Log, compoundName: String, siteName: String,
         removedAt: Date, restoredAt: Date? = nil) {
        self.id = id
        self.logID = log.id
        self.compoundID = log.compoundID
        self.compoundName = compoundName
        self.siteName = siteName
        self.snapshotData = (try? JSONEncoder().encode(log)) ?? Data()
        self.removedAt = removedAt
        self.restoredAt = restoredAt
    }

    var snapshot: BackupFile.Log? { try? JSONDecoder().decode(BackupFile.Log.self, from: snapshotData) }
    var isOpen: Bool { restoredAt == nil }

    var removal: BackupFile.Removal? {
        snapshot.map { .init(id: id, log: $0, compoundName: compoundName, siteName: siteName,
                             removedAt: removedAt, restoredAt: restoredAt) }
    }
}

/// A removed weigh-in or supplement entry, kept exactly as it was (in the
/// backup format) so it can be shown and put back. A weigh-in's photo stays
/// in the photo store until the record is erased permanently.
@Model
final class RemovedRecord {
    enum Kind: String { case weighIn, supplementEntry, labValue }

    @Attribute(.unique) var id: UUID
    var kindRaw: String
    /// The removed record's own ID.
    var recordID: UUID
    /// "Weigh-in", or the supplement's name as it was.
    var name: String
    var snapshotData: Data
    var removedAt: Date
    var restoredAt: Date?

    init(id: UUID = UUID(), kind: Kind, recordID: UUID, name: String, snapshotData: Data,
         removedAt: Date, restoredAt: Date? = nil) {
        self.id = id; self.kindRaw = kind.rawValue; self.recordID = recordID; self.name = name
        self.snapshotData = snapshotData; self.removedAt = removedAt; self.restoredAt = restoredAt
    }

    var kind: Kind { Kind(rawValue: kindRaw) ?? .weighIn }
    var isOpen: Bool { restoredAt == nil }
    var weight: BackupFile.Weight? {
        kind == .weighIn ? try? JSONDecoder().decode(BackupFile.Weight.self, from: snapshotData) : nil
    }
    var supplementLog: BackupFile.SupplementLog? {
        kind == .supplementEntry ? try? JSONDecoder().decode(BackupFile.SupplementLog.self, from: snapshotData) : nil
    }
    var labValue: BackupFile.LabValue? {
        kind == .labValue ? try? JSONDecoder().decode(BackupFile.LabValue.self, from: snapshotData) : nil
    }
    /// When the removed thing itself happened.
    var eventTime: Date? { weight?.takenAt ?? supplementLog?.takenAt ?? labValue?.collectedAt }
    var recordedAt: Date? { weight?.recordedAt ?? supplementLog?.recordedAt ?? labValue?.recordedAt }
}

/// What kind of entry a compound is, when it is not a peptide. Kept beside
/// the entry rather than inside it, so older stores migrate untouched.
@Model
final class EntryKindTag {
    @Attribute(.unique) var compoundID: UUID
    var kindRaw: String

    init(compoundID: UUID, kind: EntryKind) {
        self.compoundID = compoundID; self.kindRaw = kind.rawValue
    }

    var kind: EntryKind { EntryKind(rawValue: kindRaw) ?? .peptide }

    /// Sets an entry's kind. A peptide needs no tag.
    @MainActor static func set(_ kind: EntryKind, for compoundID: UUID, in context: ModelContext) {
        let id = compoundID
        let existing = (try? context.fetch(FetchDescriptor<EntryKindTag>(predicate: #Predicate { $0.compoundID == id }))) ?? []
        if kind == .peptide {
            for t in existing { context.delete(t) }
        } else if let t = existing.first {
            t.kindRaw = kind.rawValue
        } else {
            context.insert(EntryKindTag(compoundID: compoundID, kind: kind))
        }
    }
}

extension Array where Element == EntryKindTag {
    func kind(of compound: Compound) -> EntryKind {
        first { $0.compoundID == compound.id }?.kind ?? .peptide
    }
}

/// Sleep and anything the person noted for a day, beside that day's check-in.
/// All optional; one per local day.
@Model
final class OutcomeDetail {
    @Attribute(.unique) var dayKey: String
    /// Decimal text ("7.5"), or empty.
    var sleepHours: String
    /// One of the person's own words for the night, or empty.
    var sleepQuality: String
    /// What they noticed, in their words: "Nausea, mild headache".
    var noted: String
    var updatedAt: Date

    init(dayKey: String, sleepHours: String = "", sleepQuality: String = "", noted: String = "", updatedAt: Date = Date()) {
        self.dayKey = dayKey; self.sleepHours = sleepHours; self.sleepQuality = sleepQuality
        self.noted = noted; self.updatedAt = updatedAt
    }

    var isEmpty: Bool { sleepHours.isEmpty && sleepQuality.isEmpty && noted.isEmpty }
    var summary: String { Outcomes.summary(sleepHours: sleepHours, sleepQuality: sleepQuality, noted: noted) }
}

/// A tape measurement the person entered: the distance around a body part.
@Model
final class GirthEntry {
    @Attribute(.unique) var id: UUID
    var part: String
    var value: Decimal
    var unit: String
    /// When it was measured (user-settable).
    var takenAt: Date
    /// When the record was entered.
    var recordedAt: Date
    var note: String

    init(id: UUID = UUID(), part: String, value: Decimal, unit: String, takenAt: Date, recordedAt: Date, note: String = "") {
        self.id = id; self.part = part; self.value = value; self.unit = unit
        self.takenAt = takenAt; self.recordedAt = recordedAt; self.note = note
    }

    var reading: GirthReading { GirthReading(id: id, part: part, value: value, unit: unit, date: takenAt, note: note) }
}

/// What kind of document an attachment is (a COA) and the vial or lot it is
/// for, as the person labelled it. Kept beside the attachment.
@Model
final class AttachmentTag {
    @Attribute(.unique) var attachmentID: UUID
    var kindRaw: String
    var lot: String

    init(attachmentID: UUID, kind: DocumentKind, lot: String = "") {
        self.attachmentID = attachmentID; self.kindRaw = kind.rawValue; self.lot = lot
    }

    var kind: DocumentKind? { DocumentKind(rawValue: kindRaw) }
    var label: String { kind?.label(lot: lot) ?? "" }
}
