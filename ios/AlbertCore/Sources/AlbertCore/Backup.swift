import CryptoKit
import Foundation

/// The versioned backup format. Every record carries its stable ID, original
/// unit and both timestamps, so a restore can be compared row for row.
/// Amounts are stored as decimal strings so no precision is lost.
public struct BackupFile: Codable, Equatable, Sendable {
    public static let currentSchema = 1

    public var schemaVersion: Int
    public var app: String
    public var exportedAt: Date
    public var compounds: [Compound]
    public var sites: [Site]
    public var plans: [PlanRevision]
    public var logs: [Log]
    /// Weight entries. Absent in backups made before the Progress tab existed.
    public var weights: [Weight]?
    /// Progress photos, one per weigh-in at most, embedded as JPEG data.
    /// Absent in backups made before photos were included.
    public var photos: [Photo]?
    /// Daily check-ins, one per local day. Absent in older backups.
    public var checkIns: [CheckIn]?
    /// What each corrected dose said before each correction. Absent in
    /// backups made before corrections were included; that means "none
    /// known", not "never corrected".
    public var corrections: [Correction]?
    /// Supplements & Medications. Absent in older backups.
    public var supplementItems: [SupplementItem]?
    public var supplementLogs: [SupplementLog]?
    /// What the file holds and a fingerprint of its contents, so a person can
    /// check that a restore matches what they exported. Absent in older files.
    public var manifest: Manifest?
    /// Documents and photos the person attached (lab PDFs, scan photos…),
    /// stored as they were given. Absent in older backups.
    public var attachments: [Attachment]?
    /// Confirmed body-composition values. Absent in older backups.
    public var measurements: [Measurement]?
    /// Doses the person removed, each with what it said and when it was
    /// removed (and put back, if it was). Absent in older backups.
    public var removals: [Removal]?
    /// Weigh-ins the person removed, with their photo. Absent in older backups.
    public var removedWeights: [RemovedWeight]?
    /// Supplement entries the person removed. Absent in older backups.
    public var removedSupplementLogs: [RemovedSupplementLog]?
    /// Confirmed lab values. Absent in older backups.
    public var labValues: [LabValue]?
    /// Lab values the person removed. Absent in older backups.
    public var removedLabValues: [RemovedLabValue]?
    /// Entry kinds, sleep and noted details, tape measurements and document
    /// kinds. Absent in older backups.
    public var extras: Extras?

    public struct Extras: Codable, Equatable, Sendable {
        /// Entries filed as something other than a peptide.
        public var entryKinds: [EntryKindTag]?
        public var outcomes: [Outcome]?
        public var girths: [Girth]?
        public var documentTags: [DocumentTag]?
        /// Water, bowel movements and discomfort notes. Absent in older backups.
        public var bodyNotes: BodyNotesData?
        /// Scheduled supplement slots the person skipped. Absent in older backups.
        public var supplementSkips: [SupplementSkip]?
        /// Free-text notes on an entry. Absent in older backups.
        public var entryNotes: [EntryNote]?
        /// Pauses on one supplement or medication. Absent in older backups.
        public var supplementPauses: [SupplementPause]?
        /// Bottles counted down from entries. Absent in older backups.
        public var supplementSupplies: [SupplementSupply]?
        /// Vials mixed or opened, counted down from doses. Absent in older backups.
        public var vials: [Vial]?
        /// The person's own links to where they buy an item. Absent in older backups.
        public var supplementLinks: [SupplementLink]?
        public init(entryKinds: [EntryKindTag]? = nil, outcomes: [Outcome]? = nil, girths: [Girth]? = nil,
                    documentTags: [DocumentTag]? = nil, bodyNotes: BodyNotesData? = nil,
                    supplementSkips: [SupplementSkip]? = nil, entryNotes: [EntryNote]? = nil,
                    supplementPauses: [SupplementPause]? = nil, supplementSupplies: [SupplementSupply]? = nil,
                    vials: [Vial]? = nil, supplementLinks: [SupplementLink]? = nil) {
            self.entryKinds = entryKinds; self.outcomes = outcomes; self.girths = girths; self.documentTags = documentTags
            self.bodyNotes = bodyNotes; self.supplementSkips = supplementSkips; self.entryNotes = entryNotes
            self.supplementPauses = supplementPauses; self.supplementSupplies = supplementSupplies
            self.vials = vials; self.supplementLinks = supplementLinks
        }
        public var isEmpty: Bool {
            (entryKinds ?? []).isEmpty && (outcomes ?? []).isEmpty && (girths ?? []).isEmpty && (documentTags ?? []).isEmpty
                && (bodyNotes?.isEmpty ?? true) && (supplementSkips ?? []).isEmpty && (entryNotes ?? []).isEmpty
                && (supplementPauses ?? []).isEmpty && (supplementSupplies ?? []).isEmpty && (vials ?? []).isEmpty
                && (supplementLinks ?? []).isEmpty
        }
    }

    /// A pause on one supplement or medication: from a day until resumed.
    public struct SupplementPause: Codable, Equatable, Sendable {
        public var id: UUID
        public var itemID: UUID
        public var fromDay: String
        public var untilDay: String?
        public var note: String
        public var recordedAt: Date
        public init(id: UUID, itemID: UUID, fromDay: String, untilDay: String?, note: String, recordedAt: Date) {
            self.id = id; self.itemID = itemID; self.fromDay = fromDay; self.untilDay = untilDay
            self.note = note; self.recordedAt = recordedAt
        }
    }

    /// A bottle the person opened: what it held, counted down from entries.
    public struct SupplementSupply: Codable, Equatable, Sendable {
        public var id: UUID
        public var itemID: UUID
        public var held: String
        public var unit: String
        public var openedAt: Date
        public var noticeAtDays: Int
        public var finishedAt: Date?
        public init(id: UUID, itemID: UUID, held: String, unit: String, openedAt: Date, noticeAtDays: Int, finishedAt: Date?) {
            self.id = id; self.itemID = itemID; self.held = held; self.unit = unit; self.openedAt = openedAt
            self.noticeAtDays = noticeAtDays; self.finishedAt = finishedAt
        }
    }

    /// A vial of a peptide or hormone: what's in it and in how much liquid,
    /// as the person entered it, counted down from their doses.
    public struct Vial: Codable, Equatable, Sendable {
        public var id: UUID
        public var compoundID: UUID
        /// The total in the vial, as a decimal string, in `unit`.
        public var amount: String
        public var unit: String
        /// The liquid it's in, in mL, as a decimal string.
        public var volumeML: String
        public var readyMade: Bool
        public var mixedAt: Date
        public var lot: String
        public var noticeAtDoses: Int
        public var finishedAt: Date?
        public var recordedAt: Date
        public init(id: UUID, compoundID: UUID, amount: String, unit: String, volumeML: String, readyMade: Bool,
                    mixedAt: Date, lot: String, noticeAtDoses: Int, finishedAt: Date?, recordedAt: Date) {
            self.id = id; self.compoundID = compoundID; self.amount = amount; self.unit = unit; self.volumeML = volumeML
            self.readyMade = readyMade; self.mixedAt = mixedAt; self.lot = lot; self.noticeAtDoses = noticeAtDoses
            self.finishedAt = finishedAt; self.recordedAt = recordedAt
        }
    }

    /// The person's own link to where they buy a supplement or medication.
    public struct SupplementLink: Codable, Equatable, Sendable {
        public var id: UUID
        public var itemID: UUID
        public var url: String
        public var label: String
        public var updatedAt: Date
        public init(id: UUID, itemID: UUID, url: String, label: String, updatedAt: Date) {
            self.id = id; self.itemID = itemID; self.url = url; self.label = label; self.updatedAt = updatedAt
        }
    }

    /// A note the person wrote on a peptide or hormone, as written.
    public struct EntryNote: Codable, Equatable, Sendable {
        public var id: UUID
        public var compoundID: UUID
        public var text: String
        public var createdAt: Date
        public var updatedAt: Date
        public init(id: UUID, compoundID: UUID, text: String, createdAt: Date, updatedAt: Date) {
            self.id = id; self.compoundID = compoundID; self.text = text; self.createdAt = createdAt; self.updatedAt = updatedAt
        }
    }

    /// "Skip for today" on a scheduled supplement slot.
    public struct SupplementSkip: Codable, Equatable, Sendable {
        public var id: UUID
        public var itemID: UUID
        public var itemName: String
        public var occurrenceID: String
        public var recordedAt: Date
        public init(id: UUID, itemID: UUID, itemName: String, occurrenceID: String, recordedAt: Date) {
            self.id = id; self.itemID = itemID; self.itemName = itemName
            self.occurrenceID = occurrenceID; self.recordedAt = recordedAt
        }
    }

    /// Body notes, exactly as entered.
    public struct BodyNotesData: Codable, Equatable, Sendable {
        public var water: [Water]
        public var bowel: [Bowel]
        public var areas: [Area]
        public var areaNotes: [AreaNote]
        public init(water: [Water] = [], bowel: [Bowel] = [], areas: [Area] = [], areaNotes: [AreaNote] = []) {
            self.water = water; self.bowel = bowel; self.areas = areas; self.areaNotes = areaNotes
        }
        public var isEmpty: Bool { water.isEmpty && bowel.isEmpty && areas.isEmpty && areaNotes.isEmpty }

        public struct Water: Codable, Equatable, Sendable {
            public var id: UUID
            public var amount: String
            public var unit: String
            public var takenAt: Date
            public var recordedAt: Date
            public init(id: UUID, amount: String, unit: String, takenAt: Date, recordedAt: Date) {
                self.id = id; self.amount = amount; self.unit = unit; self.takenAt = takenAt; self.recordedAt = recordedAt
            }
        }
        public struct Bowel: Codable, Equatable, Sendable {
            public var id: UUID
            public var takenAt: Date
            public var timeSet: Bool
            /// 1–7, or 0 when not chosen.
            public var type: Int
            public var ease: String
            public var isNone: Bool
            public var note: String
            public var recordedAt: Date
            public init(id: UUID, takenAt: Date, timeSet: Bool, type: Int, ease: String, isNone: Bool, note: String, recordedAt: Date) {
                self.id = id; self.takenAt = takenAt; self.timeSet = timeSet; self.type = type
                self.ease = ease; self.isNone = isNone; self.note = note; self.recordedAt = recordedAt
            }
        }
        /// A body area the person named: "Right knee".
        public struct Area: Codable, Equatable, Sendable {
            public var id: UUID
            public var name: String
            public var createdAt: Date
            public init(id: UUID, name: String, createdAt: Date) { self.id = id; self.name = name; self.createdAt = createdAt }
        }
        public struct AreaNote: Codable, Equatable, Sendable {
            public var id: UUID
            public var areaID: UUID
            public var start: LocalDay
            /// The last day of a stretch, or nil for a single day.
            public var end: LocalDay?
            public var ongoing: Bool
            public var time: Date?
            public var severity: String
            public var note: String
            public var recordedAt: Date
            public init(id: UUID, areaID: UUID, start: LocalDay, end: LocalDay?, ongoing: Bool, time: Date?,
                        severity: String, note: String, recordedAt: Date) {
                self.id = id; self.areaID = areaID; self.start = start; self.end = end; self.ongoing = ongoing
                self.time = time; self.severity = severity; self.note = note; self.recordedAt = recordedAt
            }
        }
    }

    public struct EntryKindTag: Codable, Equatable, Sendable {
        public var compoundID: UUID
        public var kind: EntryKind
        public init(compoundID: UUID, kind: EntryKind) { self.compoundID = compoundID; self.kind = kind }
    }

    /// Sleep and anything noted for a day, beside that day's check-in.
    public struct Outcome: Codable, Equatable, Sendable {
        public var day: LocalDay
        public var sleepHours: String
        public var sleepQuality: String
        public var noted: String
        public var updatedAt: Date
        public init(day: LocalDay, sleepHours: String, sleepQuality: String, noted: String, updatedAt: Date) {
            self.day = day; self.sleepHours = sleepHours; self.sleepQuality = sleepQuality
            self.noted = noted; self.updatedAt = updatedAt
        }
    }

    /// A tape measurement, as entered.
    public struct Girth: Codable, Equatable, Sendable {
        public var id: UUID
        public var part: String
        public var value: String
        public var unit: String
        public var takenAt: Date
        public var recordedAt: Date
        public var note: String
        public init(id: UUID, part: String, value: String, unit: String, takenAt: Date, recordedAt: Date, note: String) {
            self.id = id; self.part = part; self.value = value; self.unit = unit
            self.takenAt = takenAt; self.recordedAt = recordedAt; self.note = note
        }
    }

    public struct DocumentTag: Codable, Equatable, Sendable {
        public var attachmentID: UUID
        public var kind: DocumentKind
        /// The vial or lot, as labelled. Empty when not given.
        public var lot: String
        public init(attachmentID: UUID, kind: DocumentKind, lot: String) {
            self.attachmentID = attachmentID; self.kind = kind; self.lot = lot
        }
    }

    /// A lab value the person confirmed from a document. Only what was
    /// printed and confirmed: no reference range, no flag.
    public struct LabValue: Codable, Equatable, Sendable {
        public var id: UUID
        /// A `LabCatalog` marker ID, e.g. "testosteroneTotal".
        public var markerID: String
        /// The name ALBERT showed when it was added.
        public var name: String
        /// The name as printed on the document.
        public var printedName: String
        public var value: String
        /// "<", ">", "≤", "≥" for a reported limit; otherwise "".
        public var comparator: String
        public var unit: String
        /// When the sample was collected.
        public var collectedAt: Date
        public var recordedAt: Date
        public var sourceAttachmentID: UUID?
        public var sourceText: String
        /// "Quest Diagnostics", when the document named the lab; otherwise "".
        public var provider: String
        public init(id: UUID, markerID: String, name: String, printedName: String, value: String, comparator: String,
                    unit: String, collectedAt: Date, recordedAt: Date, sourceAttachmentID: UUID?, sourceText: String,
                    provider: String) {
            self.id = id; self.markerID = markerID; self.name = name; self.printedName = printedName
            self.value = value; self.comparator = comparator; self.unit = unit; self.collectedAt = collectedAt
            self.recordedAt = recordedAt; self.sourceAttachmentID = sourceAttachmentID; self.sourceText = sourceText
            self.provider = provider
        }
    }

    /// A removed lab value, kept exactly as it was.
    public struct RemovedLabValue: Codable, Equatable, Sendable {
        public var id: UUID
        public var value: LabValue
        public var removedAt: Date
        public var restoredAt: Date?
        public init(id: UUID, value: LabValue, removedAt: Date, restoredAt: Date? = nil) {
            self.id = id; self.value = value; self.removedAt = removedAt; self.restoredAt = restoredAt
        }
        public var isOpen: Bool { restoredAt == nil }
    }

    /// A removed weigh-in, kept exactly as it was, with its photo if it had one.
    public struct RemovedWeight: Codable, Equatable, Sendable {
        public var id: UUID
        public var weight: Weight
        public var photo: Photo?
        public var removedAt: Date
        public var restoredAt: Date?
        public init(id: UUID, weight: Weight, photo: Photo? = nil, removedAt: Date, restoredAt: Date? = nil) {
            self.id = id; self.weight = weight; self.photo = photo; self.removedAt = removedAt; self.restoredAt = restoredAt
        }
        public var isOpen: Bool { restoredAt == nil }
    }

    /// A removed supplement or medication entry, kept exactly as it was.
    public struct RemovedSupplementLog: Codable, Equatable, Sendable {
        public var id: UUID
        public var log: SupplementLog
        public var removedAt: Date
        public var restoredAt: Date?
        public init(id: UUID, log: SupplementLog, removedAt: Date, restoredAt: Date? = nil) {
            self.id = id; self.log = log; self.removedAt = removedAt; self.restoredAt = restoredAt
        }
        public var isOpen: Bool { restoredAt == nil }
    }

    /// A removed dose. Removing never erases: the dose is kept here exactly
    /// as it was, so it can be shown, exported and put back.
    public struct Removal: Codable, Equatable, Sendable {
        public var id: UUID
        /// The dose as it was at the moment it was removed.
        public var log: Log
        /// Names as they were then, so a later rename cannot change the trail.
        public var compoundName: String
        public var siteName: String
        public var removedAt: Date
        /// Set when the person put it back. The removal stays in the trail.
        public var restoredAt: Date?
        public init(id: UUID, log: Log, compoundName: String, siteName: String, removedAt: Date, restoredAt: Date? = nil) {
            self.id = id; self.log = log; self.compoundName = compoundName; self.siteName = siteName
            self.removedAt = removedAt; self.restoredAt = restoredAt
        }
        public var isOpen: Bool { restoredAt == nil }
    }

    /// A file the person attached. ALBERT stores it and never reads it.
    public struct Attachment: Codable, Equatable, Sendable {
        public var id: UUID
        public var title: String
        /// The name the file had when it was attached, e.g. "panel.pdf".
        public var originalName: String
        /// Uniform type identifier, e.g. "com.adobe.pdf".
        public var contentType: String
        public var addedAt: Date
        /// The local day it belongs to, if the person chose one.
        public var day: LocalDay?
        /// The entry it belongs to, if the person chose one.
        public var compoundID: UUID?
        public var note: String
        public var data: Data
        public init(id: UUID, title: String, originalName: String, contentType: String, addedAt: Date,
                    day: LocalDay?, compoundID: UUID?, note: String, data: Data) {
            self.id = id; self.title = title; self.originalName = originalName; self.contentType = contentType
            self.addedAt = addedAt; self.day = day; self.compoundID = compoundID; self.note = note; self.data = data
        }
    }

    public struct Manifest: Codable, Equatable, Sendable {
        public var doseCount: Int
        public var correctionCount: Int
        public var entryCount: Int
        public var weighInCount: Int
        public var photoCount: Int
        public var checkInCount: Int
        public var supplementItemCount: Int
        public var supplementEntryCount: Int
        /// Optional so manifests written before attachments still verify.
        public var attachmentCount: Int?
        public var measurementCount: Int?
        public var removalCount: Int?
        public var removedWeighInCount: Int?
        public var removedSupplementEntryCount: Int?
        public var labValueCount: Int?
        public var removedLabValueCount: Int?
        /// SHA-256 of the file's contents without this manifest. It detects a
        /// damaged or altered file; it is not a signature and proves no author.
        public var fingerprint: String

        /// "3F2A·91C0", for people to compare by eye.
        public var shortFingerprint: String {
            let s = fingerprint.uppercased()
            return "\(s.prefix(4))·\(s.dropFirst(4).prefix(4))"
        }
    }

    public init(exportedAt: Date, compounds: [Compound], sites: [Site],
                plans: [PlanRevision], logs: [Log], weights: [Weight]? = nil) {
        self.weights = weights
        self.schemaVersion = Self.currentSchema
        self.app = "ALBERT"
        self.exportedAt = exportedAt
        self.compounds = compounds
        self.sites = sites
        self.plans = plans
        self.logs = logs
    }

    public struct Compound: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var unit: String
        public var usualAmount: String
        public var colorIndex: Int
        public var isCustom: Bool
        public var createdAt: Date
        /// Present only for a blend. Absent in backups made before blends existed.
        public var components: [BlendComponent]?
        public init(id: UUID, name: String, unit: String, usualAmount: String,
                    colorIndex: Int, isCustom: Bool, createdAt: Date,
                    components: [BlendComponent]? = nil) {
            self.id = id; self.name = name; self.unit = unit; self.usualAmount = usualAmount
            self.colorIndex = colorIndex; self.isCustom = isCustom; self.createdAt = createdAt
            self.components = components
        }
    }

    public struct SupplementItem: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var category: SupplementCategory?
        /// Decimal string; empty when no amount was set.
        public var amount: String
        public var unit: String
        public var schedule: SupplementSchedule
        public var notes: String
        public var createdAt: Date
        public var archivedAt: Date?
        public var sortOrder: Int
        public init(id: UUID, name: String, category: SupplementCategory?, amount: String, unit: String,
                    schedule: SupplementSchedule, notes: String, createdAt: Date, archivedAt: Date?, sortOrder: Int) {
            self.id = id; self.name = name; self.category = category; self.amount = amount; self.unit = unit
            self.schedule = schedule; self.notes = notes; self.createdAt = createdAt; self.archivedAt = archivedAt
            self.sortOrder = sortOrder
        }
    }

    public struct SupplementLog: Codable, Equatable, Sendable {
        public var id: UUID
        public var itemID: UUID
        /// The item's name when this was recorded, so a rename never rewrites history.
        public var itemName: String
        public var occurrenceID: String?
        public var amount: String
        public var unit: String
        public var takenAt: Date
        public var zoneID: String
        public var recordedAt: Date
        public var note: String
        public init(id: UUID, itemID: UUID, itemName: String, occurrenceID: String?, amount: String, unit: String,
                    takenAt: Date, zoneID: String, recordedAt: Date, note: String) {
            self.id = id; self.itemID = itemID; self.itemName = itemName; self.occurrenceID = occurrenceID
            self.amount = amount; self.unit = unit; self.takenAt = takenAt; self.zoneID = zoneID
            self.recordedAt = recordedAt; self.note = note
        }
    }

    /// One correction note: the dose's values immediately before it changed.
    public struct Correction: Codable, Equatable, Sendable {
        public var id: UUID
        public var logID: UUID
        public var changedAt: Date
        public var amount: String
        public var unit: String
        public var eventTime: Date
        /// The prior site, by ID so a later rename cannot detach it. Nil when
        /// no site was recorded, or for notes made before IDs were kept.
        public var siteID: UUID?
        /// The prior site's name as it was then. Empty when none.
        public var siteName: String

        public init(id: UUID, logID: UUID, changedAt: Date, amount: String, unit: String,
                    eventTime: Date, siteID: UUID?, siteName: String) {
            self.id = id; self.logID = logID; self.changedAt = changedAt; self.amount = amount
            self.unit = unit; self.eventTime = eventTime; self.siteID = siteID; self.siteName = siteName
        }
    }

    public struct CheckIn: Codable, Equatable, Sendable {
        public var id: UUID
        public var day: LocalDay
        public var feeling: String
        public var energy: String
        public var appetite: String
        public var note: String
        public var recordedAt: Date
        public var updatedAt: Date
        public init(id: UUID, day: LocalDay, feeling: String, energy: String, appetite: String,
                    note: String, recordedAt: Date, updatedAt: Date) {
            self.id = id; self.day = day; self.feeling = feeling; self.energy = energy
            self.appetite = appetite; self.note = note; self.recordedAt = recordedAt; self.updatedAt = updatedAt
        }
    }

    public struct Photo: Codable, Equatable, Sendable {
        public var weightID: UUID
        public var jpeg: Data
        /// The photo's own capture date, when it had one.
        public var takenAt: Date?
        public init(weightID: UUID, jpeg: Data, takenAt: Date?) {
            self.weightID = weightID; self.jpeg = jpeg; self.takenAt = takenAt
        }
    }

    public struct Weight: Codable, Equatable, Sendable {
        public var id: UUID
        public var value: String
        public var unit: String
        public var takenAt: Date
        public var zoneID: String
        public var recordedAt: Date
        public var note: String
        /// The attached document this weigh-in was confirmed from, if any.
        public var sourceAttachmentID: UUID?
        /// What was read and added from that document. Absent in older backups.
        public var sourceText: String?
        public var addedValue: String?
        public var addedUnit: String?
        public init(id: UUID, value: String, unit: String, takenAt: Date,
                    zoneID: String, recordedAt: Date, note: String, sourceAttachmentID: UUID? = nil,
                    sourceText: String? = nil, addedValue: String? = nil, addedUnit: String? = nil) {
            self.sourceText = sourceText; self.addedValue = addedValue; self.addedUnit = addedUnit
            self.id = id; self.value = value; self.unit = unit; self.takenAt = takenAt
            self.zoneID = zoneID; self.recordedAt = recordedAt; self.note = note
            self.sourceAttachmentID = sourceAttachmentID
        }
    }

    /// A body-composition value the person confirmed (from a document or by hand).
    public struct Measurement: Codable, Equatable, Sendable {
        public var id: UUID
        public var kind: ExtractedKind
        public var value: String
        public var unit: String
        public var takenAt: Date
        public var recordedAt: Date
        public var sourceAttachmentID: UUID?
        /// The recognised text it was read from. Absent in older backups.
        public var sourceText: String?
        public init(id: UUID, kind: ExtractedKind, value: String, unit: String, takenAt: Date,
                    recordedAt: Date, sourceAttachmentID: UUID?, sourceText: String? = nil) {
            self.sourceText = sourceText
            self.id = id; self.kind = kind; self.value = value; self.unit = unit; self.takenAt = takenAt
            self.recordedAt = recordedAt; self.sourceAttachmentID = sourceAttachmentID
        }
    }

    public struct Site: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var sortOrder: Int
        public init(id: UUID, name: String, sortOrder: Int) {
            self.id = id; self.name = name; self.sortOrder = sortOrder
        }
    }

    public struct PlanRevision: Codable, Equatable, Sendable {
        public var id: UUID
        public var compoundID: UUID
        public var effectiveFrom: Date
        public var plan: Plan
        public init(id: UUID, compoundID: UUID, effectiveFrom: Date, plan: Plan) {
            self.id = id; self.compoundID = compoundID; self.effectiveFrom = effectiveFrom; self.plan = plan
        }
    }

    public struct Log: Codable, Equatable, Sendable {
        public var id: UUID
        public var compoundID: UUID
        public var siteID: UUID?
        public var occurrenceID: String?
        public var amount: String
        public var unit: String
        public var eventTime: Date
        public var zoneID: String
        public var recordedAt: Date
        public var note: String
        public var isSkip: Bool
        /// What the blend contained when this was logged. Editing the blend
        /// later does not change it.
        public var components: [BlendComponent]?
        public init(id: UUID, compoundID: UUID, siteID: UUID?, occurrenceID: String?, amount: String,
                    unit: String, eventTime: Date, zoneID: String, recordedAt: Date, note: String, isSkip: Bool,
                    components: [BlendComponent]? = nil) {
            self.components = components
            self.id = id; self.compoundID = compoundID; self.siteID = siteID
            self.occurrenceID = occurrenceID; self.amount = amount; self.unit = unit
            self.eventTime = eventTime; self.zoneID = zoneID; self.recordedAt = recordedAt
            self.note = note; self.isSkip = isSkip
        }
    }
}

public enum BackupError: Error, Equatable, LocalizedError {
    case unreadable
    case unsupportedVersion(Int)
    case duplicateID(String)
    case badAmount(String)
    case missingCompound(String)
    case missingSite(String)
    case orphanPhoto(String)
    case emptyPhoto(String)
    case missingLog(String)
    case fingerprintMismatch

    public var errorDescription: String? {
        switch self {
        case .unreadable:
            return "This file is not a complete ALBERT backup. It may be damaged or cut short. Nothing was changed."
        case .unsupportedVersion(let v):
            return "This backup uses format version \(v), which this version of ALBERT cannot read. Nothing was changed."
        case .duplicateID(let id):
            return "The backup lists the same record twice (\(id)). Nothing was changed."
        case .badAmount(let row):
            return "The backup has an amount that is not a number (\(row)). Nothing was changed."
        case .missingCompound(let row):
            return "The backup has a record for an entry it does not include (\(row)). Nothing was changed."
        case .orphanPhoto(let row):
            return "The backup has a photo for a weigh-in it does not include (\(row)). Nothing was changed."
        case .emptyPhoto(let row):
            return "The backup has a photo with no image data (\(row)). Nothing was changed."
        case .missingSite(let row):
            return "The backup has a record at a site it does not include (\(row)). Nothing was changed."
        case .fingerprintMismatch:
            return "This backup does not match its own fingerprint, so part of it was damaged or changed after export. Nothing was changed."
        case .missingLog(let row):
            return "The backup has a correction note for a dose it does not include (\(row)). Nothing was changed."
        }
    }
}

public enum BackupCodec {
    public static func parseAmount(_ s: String) -> Decimal? {
        Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func formatAmount(_ d: Decimal) -> String {
        NSDecimalNumber(decimal: d).description(withLocale: Locale(identifier: "en_US_POSIX"))
    }

    static func rawEncode(_ file: BackupFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    static func rawDecode(_ data: Data) throws -> BackupFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(BackupFile.self, from: data)
    }

    /// The counts and fingerprint for a file. Contents are put through one
    /// encode/decode first, so the fingerprint is of exactly what a reader sees.
    public static func manifest(for file: BackupFile) throws -> BackupFile.Manifest {
        var body = file
        body.manifest = nil
        let stable = try rawEncode(try rawDecode(try rawEncode(body)))
        let digest = SHA256.hash(data: stable).map { String(format: "%02x", $0) }.joined()
        return BackupFile.Manifest(
            doseCount: file.logs.count, correctionCount: file.corrections?.count ?? 0, entryCount: file.compounds.count,
            weighInCount: file.weights?.count ?? 0, photoCount: file.photos?.count ?? 0, checkInCount: file.checkIns?.count ?? 0,
            supplementItemCount: file.supplementItems?.count ?? 0, supplementEntryCount: file.supplementLogs?.count ?? 0,
            attachmentCount: file.attachments.map(\.count), measurementCount: file.measurements.map(\.count),
            removalCount: file.removals.map(\.count),
            removedWeighInCount: file.removedWeights.map(\.count),
            removedSupplementEntryCount: file.removedSupplementLogs.map(\.count),
            labValueCount: file.labValues.map(\.count),
            removedLabValueCount: file.removedLabValues.map(\.count),
            fingerprint: digest)
    }

    /// Writes the file with its manifest.
    public static func encode(_ file: BackupFile) throws -> Data {
        var sealed = file
        sealed.manifest = try manifest(for: file)
        return try rawEncode(sealed)
    }

    /// Decodes, validates and, when the file carries a manifest, checks every
    /// count and the fingerprint. Returns the manifest for display.
    public static func decodeVerified(_ data: Data) throws -> (file: BackupFile, manifest: BackupFile.Manifest?) {
        var file = try decode(data, keepManifest: true)
        let stated = file.manifest
        if let stated {
            guard try manifest(for: file) == stated else { throw BackupError.fingerprintMismatch }
        }
        file.manifest = nil
        return (file, stated)
    }

    /// Decodes and fully validates a backup. Either the whole file is sound or
    /// this throws; a caller never sees a half-usable file.
    public static func decode(_ data: Data) throws -> BackupFile {
        try decodeVerified(data).file
    }

    static func decode(_ data: Data, keepManifest: Bool) throws -> BackupFile {
        struct Header: Decodable { let schemaVersion: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        guard let header = try? decoder.decode(Header.self, from: data) else {
            throw BackupError.unreadable
        }
        guard header.schemaVersion == BackupFile.currentSchema else {
            throw BackupError.unsupportedVersion(header.schemaVersion)
        }
        guard let file = try? decoder.decode(BackupFile.self, from: data) else {
            throw BackupError.unreadable
        }
        try validate(file)
        return file
    }

    static func validate(_ file: BackupFile) throws {
        func unique(_ ids: [UUID]) throws {
            var seen = Set<UUID>()
            for id in ids where !seen.insert(id).inserted {
                throw BackupError.duplicateID(id.uuidString)
            }
        }
        try unique(file.compounds.map(\.id))
        try unique(file.sites.map(\.id))
        try unique(file.plans.map(\.id))
        try unique(file.logs.map(\.id))
        try unique((file.weights ?? []).map(\.id))
        for w in file.weights ?? [] where parseAmount(w.value) == nil {
            throw BackupError.badAmount("weight \(w.id.uuidString)")
        }
        let weightIDs = Set((file.weights ?? []).map(\.id))
        try unique((file.photos ?? []).map(\.weightID))
        for photo in file.photos ?? [] {
            guard weightIDs.contains(photo.weightID) else {
                throw BackupError.orphanPhoto(photo.weightID.uuidString)
            }
            guard !photo.jpeg.isEmpty else {
                throw BackupError.emptyPhoto(photo.weightID.uuidString)
            }
        }
        try unique((file.checkIns ?? []).map(\.id))
        var seenDays = Set<LocalDay>()
        for checkIn in file.checkIns ?? [] where !seenDays.insert(checkIn.day).inserted {
            throw BackupError.duplicateID("check-in \(checkIn.day)")
        }

        let compoundIDs = Set(file.compounds.map(\.id))
        let siteIDs = Set(file.sites.map(\.id))
        let liveLogIDs = Set(file.logs.map(\.id))
        try unique((file.removals ?? []).map(\.id))
        for r in file.removals ?? [] {
            guard compoundIDs.contains(r.log.compoundID) else { throw BackupError.missingCompound("removal \(r.id.uuidString)") }
            guard parseAmount(r.log.amount) != nil else { throw BackupError.badAmount("removal \(r.id.uuidString)") }
            // A dose cannot be both in the record and removed from it.
            if r.isOpen, liveLogIDs.contains(r.log.id) { throw BackupError.duplicateID("removed dose \(r.log.id.uuidString)") }
        }
        try unique((file.removals ?? []).filter(\.isOpen).map(\.log.id))
        // Correction notes travel with their dose, which is either in the
        // record or among the removed.
        let logIDs = liveLogIDs.union((file.removals ?? []).map(\.log.id))
        try unique((file.corrections ?? []).map(\.id))
        try unique((file.attachments ?? []).map(\.id))
        try unique((file.measurements ?? []).map(\.id))
        for m in file.measurements ?? [] where parseAmount(m.value) == nil {
            throw BackupError.badAmount("measurement \(m.id.uuidString)")
        }
        for a in file.attachments ?? [] where a.data.isEmpty {
            throw BackupError.emptyPhoto("attachment \(a.title)")
        }
        try unique((file.supplementItems ?? []).map(\.id))
        try unique((file.supplementLogs ?? []).map(\.id))
        let itemIDs = Set((file.supplementItems ?? []).map(\.id))
        for item in file.supplementItems ?? [] where !item.amount.isEmpty && parseAmount(item.amount) == nil {
            throw BackupError.badAmount("item \(item.name)")
        }
        for log in file.supplementLogs ?? [] {
            guard itemIDs.contains(log.itemID) else { throw BackupError.missingCompound("supplement log \(log.id.uuidString)") }
            if !log.amount.isEmpty, parseAmount(log.amount) == nil { throw BackupError.badAmount("supplement log \(log.id.uuidString)") }
        }
        let liveWeights = Set((file.weights ?? []).map(\.id))
        try unique((file.removedWeights ?? []).map(\.id))
        try unique((file.removedWeights ?? []).filter(\.isOpen).map(\.weight.id))
        for r in file.removedWeights ?? [] {
            guard parseAmount(r.weight.value) != nil else { throw BackupError.badAmount("removed weigh-in \(r.id.uuidString)") }
            if r.isOpen, liveWeights.contains(r.weight.id) { throw BackupError.duplicateID("removed weigh-in \(r.weight.id.uuidString)") }
            if let p = r.photo, p.jpeg.isEmpty || p.weightID != r.weight.id { throw BackupError.emptyPhoto("removed weigh-in \(r.id.uuidString)") }
        }
        let liveSupp = Set((file.supplementLogs ?? []).map(\.id))
        try unique((file.removedSupplementLogs ?? []).map(\.id))
        try unique((file.removedSupplementLogs ?? []).filter(\.isOpen).map(\.log.id))
        for r in file.removedSupplementLogs ?? [] {
            guard itemIDs.contains(r.log.itemID) else { throw BackupError.missingCompound("removed supplement entry \(r.id.uuidString)") }
            if !r.log.amount.isEmpty, parseAmount(r.log.amount) == nil { throw BackupError.badAmount("removed supplement entry \(r.id.uuidString)") }
            if r.isOpen, liveSupp.contains(r.log.id) { throw BackupError.duplicateID("removed supplement entry \(r.log.id.uuidString)") }
        }
        let liveLabs = Set((file.labValues ?? []).map(\.id))
        try unique((file.labValues ?? []).map(\.id))
        for v in file.labValues ?? [] where parseAmount(v.value) == nil {
            throw BackupError.badAmount("lab value \(v.id.uuidString)")
        }
        try unique((file.removedLabValues ?? []).map(\.id))
        try unique((file.removedLabValues ?? []).filter(\.isOpen).map(\.value.id))
        for r in file.removedLabValues ?? [] {
            guard parseAmount(r.value.value) != nil else { throw BackupError.badAmount("removed lab value \(r.id.uuidString)") }
            if r.isOpen, liveLabs.contains(r.value.id) { throw BackupError.duplicateID("removed lab value \(r.value.id.uuidString)") }
        }
        for c in file.corrections ?? [] {
            // A note always travels with its dose.
            guard logIDs.contains(c.logID) else { throw BackupError.missingLog("correction \(c.id.uuidString)") }
            if let s = c.siteID, !siteIDs.contains(s) { throw BackupError.missingSite("correction \(c.id.uuidString)") }
            guard parseAmount(c.amount) != nil else { throw BackupError.badAmount("correction \(c.id.uuidString)") }
        }
        for c in file.compounds where parseAmount(c.usualAmount) == nil {
            throw BackupError.badAmount("entry \(c.name)")
        }
        try unique((file.extras?.girths ?? []).map(\.id))
        try unique((file.extras?.supplementSkips ?? []).map(\.id))
        try unique((file.extras?.entryNotes ?? []).map(\.id))
        try unique((file.extras?.supplementPauses ?? []).map(\.id))
        try unique((file.extras?.supplementSupplies ?? []).map(\.id))
        for b in file.extras?.supplementSupplies ?? [] where parseAmount(b.held) == nil {
            throw BackupError.badAmount("bottle \(b.id.uuidString)")
        }
        try unique((file.extras?.vials ?? []).map(\.id))
        try unique((file.extras?.supplementLinks ?? []).map(\.id))
        for v in file.extras?.vials ?? [] {
            guard let a = parseAmount(v.amount), a > 0, let ml = parseAmount(v.volumeML), ml > 0 else {
                throw BackupError.badAmount("vial \(v.id.uuidString)")
            }
        }
        if let b = file.extras?.bodyNotes {
            try unique(b.water.map(\.id)); try unique(b.bowel.map(\.id))
            try unique(b.areas.map(\.id)); try unique(b.areaNotes.map(\.id))
            for w in b.water where parseAmount(w.amount) == nil { throw BackupError.badAmount("water \(w.id.uuidString)") }
        }
        for g in file.extras?.girths ?? [] where parseAmount(g.value) == nil {
            throw BackupError.badAmount("measurement \(g.id.uuidString)")
        }
        for c in file.compounds {
            for part in c.components ?? [] where part.decimal == nil {
                throw BackupError.badAmount("component \(part.name) of \(c.name)")
            }
        }
        for p in file.plans where !compoundIDs.contains(p.compoundID) {
            throw BackupError.missingCompound("plan \(p.id.uuidString)")
        }
        for l in file.logs {
            guard compoundIDs.contains(l.compoundID) else {
                throw BackupError.missingCompound("log \(l.id.uuidString)")
            }
            if let s = l.siteID, !siteIDs.contains(s) {
                throw BackupError.missingSite("log \(l.id.uuidString)")
            }
            guard parseAmount(l.amount) != nil else {
                throw BackupError.badAmount("log \(l.id.uuidString)")
            }
            for part in l.components ?? [] where part.decimal == nil {
                throw BackupError.badAmount("component \(part.name) in log \(l.id.uuidString)")
            }
        }
    }
}

/// What is already on the device, as far as a restore needs to know.
public struct ExistingRecords: Sendable {
    public var compounds: Set<UUID>
    public var plans: Set<UUID>
    public var logs: Set<UUID>
    public var sitesByID: Set<UUID>
    /// Lowercased site name to local site ID.
    public var sitesByName: [String: UUID]
    public var occurrenceIDs: Set<String>
    public var weights: Set<UUID>
    /// Weigh-ins that already have a photo on this device.
    public var photos: Set<UUID>
    /// Local days that already have a check-in on this device.
    public var checkInDays: Set<LocalDay>
    /// Correction notes already on this device.
    public var corrections: Set<UUID>
    public var supplementItems: Set<UUID> = []
    public var supplementLogs: Set<UUID> = []
    /// Scheduled supplement occurrences already logged here.
    public var supplementOccurrences: Set<String> = []
    public var attachments: Set<UUID> = []
    public var measurements: Set<UUID> = []
    public var removals: Set<UUID> = []
    /// Doses removed on this device and not put back. A restore never brings
    /// one of them back into the record.
    public var removedLogs: Set<UUID> = []
    public var removedWeightRecords: Set<UUID> = []
    /// Weigh-ins removed on this device and not put back.
    public var removedWeights: Set<UUID> = []
    public var removedSupplementRecords: Set<UUID> = []
    /// Supplement entries removed on this device and not put back.
    public var removedSupplementLogs: Set<UUID> = []
    public var labValues: Set<UUID> = []
    public var removedLabRecords: Set<UUID> = []
    /// Lab values removed on this device and not put back.
    public var removedLabValues: Set<UUID> = []
    /// Entries that already have a kind on this device.
    public var entryKinds: Set<UUID> = []
    /// Days that already have sleep or noted details here.
    public var outcomeDays: Set<LocalDay> = []
    public var girths: Set<UUID> = []
    /// Body notes already here, by ID: water, bowel, areas and area notes.
    public var bodyNotes: Set<UUID> = []
    /// Entry notes already here.
    public var entryNotes: Set<UUID> = []
    /// Supplement pauses and bottles already here.
    public var supplementPauses: Set<UUID> = []
    public var supplementSupplies: Set<UUID> = []
    /// Vials already here.
    public var vials: Set<UUID> = []
    /// Buy links already here, and the items that already have one.
    public var supplementLinks: Set<UUID> = []
    public var itemsWithLinks: Set<UUID> = []
    /// Supplement slots already skipped here, by occurrence.
    public var supplementSkipOccurrences: Set<String> = []
    /// Attachments that already have a document kind here.
    public var documentTags: Set<UUID> = []

    public init(compounds: Set<UUID> = [], plans: Set<UUID> = [], logs: Set<UUID> = [],
                sitesByID: Set<UUID> = [], sitesByName: [String: UUID] = [:],
                occurrenceIDs: Set<String> = [], weights: Set<UUID> = [],
                photos: Set<UUID> = [], checkInDays: Set<LocalDay> = [], corrections: Set<UUID> = []) {
        self.corrections = corrections
        self.weights = weights
        self.photos = photos
        self.checkInDays = checkInDays
        self.compounds = compounds; self.plans = plans; self.logs = logs
        self.sitesByID = sitesByID; self.sitesByName = sitesByName; self.occurrenceIDs = occurrenceIDs
    }
}

/// The result of comparing a backup with what is on the device: what would be
/// added and what is already there. Shown to the user before anything changes.
public struct ImportPlan: Equatable, Sendable {
    public var compounds: [BackupFile.Compound] = []
    public var sites: [BackupFile.Site] = []
    public var plans: [BackupFile.PlanRevision] = []
    public var logs: [BackupFile.Log] = []
    public var weights: [BackupFile.Weight] = []
    public var photos: [BackupFile.Photo] = []
    public var checkIns: [BackupFile.CheckIn] = []
    public var corrections: [BackupFile.Correction] = []
    public var supplementItems: [BackupFile.SupplementItem] = []
    public var supplementLogs: [BackupFile.SupplementLog] = []
    public var attachments: [BackupFile.Attachment] = []
    public var measurements: [BackupFile.Measurement] = []
    public var removals: [BackupFile.Removal] = []
    public var removedWeights: [BackupFile.RemovedWeight] = []
    public var removedSupplementLogs: [BackupFile.RemovedSupplementLog] = []
    public var labValues: [BackupFile.LabValue] = []
    public var removedLabValues: [BackupFile.RemovedLabValue] = []
    public var entryKinds: [BackupFile.EntryKindTag] = []
    public var outcomes: [BackupFile.Outcome] = []
    public var girths: [BackupFile.Girth] = []
    public var documentTags: [BackupFile.DocumentTag] = []
    public var bodyNotes = BackupFile.BodyNotesData()
    public var supplementSkips: [BackupFile.SupplementSkip] = []
    public var entryNotes: [BackupFile.EntryNote] = []
    public var supplementPauses: [BackupFile.SupplementPause] = []
    public var supplementSupplies: [BackupFile.SupplementSupply] = []
    public var vials: [BackupFile.Vial] = []
    public var supplementLinks: [BackupFile.SupplementLink] = []
    /// Backup site ID to the local site that already has the same name.
    public var siteRemap: [UUID: UUID] = [:]
    public var alreadyPresent = 0

    public var isEmpty: Bool {
        compounds.isEmpty && sites.isEmpty && plans.isEmpty && logs.isEmpty && weights.isEmpty && photos.isEmpty && checkIns.isEmpty && corrections.isEmpty
            && supplementItems.isEmpty && supplementLogs.isEmpty && attachments.isEmpty && measurements.isEmpty
            && removals.isEmpty && removedWeights.isEmpty && removedSupplementLogs.isEmpty
            && labValues.isEmpty && removedLabValues.isEmpty
            && entryKinds.isEmpty && outcomes.isEmpty && girths.isEmpty && documentTags.isEmpty
            && bodyNotes.isEmpty && supplementSkips.isEmpty && entryNotes.isEmpty
            && supplementPauses.isEmpty && supplementSupplies.isEmpty && vials.isEmpty
            && supplementLinks.isEmpty
    }
}

public enum BackupMerge {
    /// Records are matched by stable ID, so importing the same backup twice
    /// adds nothing the second time. A site whose name already exists locally
    /// is reused rather than duplicated.
    public static func plan(_ file: BackupFile, existing: ExistingRecords) -> ImportPlan {
        var result = ImportPlan()

        for c in file.compounds {
            if existing.compounds.contains(c.id) { result.alreadyPresent += 1 } else { result.compounds.append(c) }
        }
        for s in file.sites {
            if existing.sitesByID.contains(s.id) {
                result.alreadyPresent += 1
            } else if let local = existing.sitesByName[s.name.lowercased()] {
                result.siteRemap[s.id] = local
                result.alreadyPresent += 1
            } else {
                result.sites.append(s)
            }
        }
        for p in file.plans {
            if existing.plans.contains(p.id) { result.alreadyPresent += 1 } else { result.plans.append(p) }
        }
        var taken = existing.occurrenceIDs
        for var l in file.logs {
            if existing.logs.contains(l.id) || existing.removedLogs.contains(l.id) {
                result.alreadyPresent += 1
                continue
            }
            // An occurrence can be confirmed once; a second record is kept as an extra.
            if let occ = l.occurrenceID, !taken.insert(occ).inserted {
                l.occurrenceID = nil
            }
            result.logs.append(l)
        }
        for w in file.weights ?? [] {
            if existing.weights.contains(w.id) || existing.removedWeights.contains(w.id) {
                result.alreadyPresent += 1
            } else { result.weights.append(w) }
        }
        // A photo comes in only with its weigh-in.
        let incomingWeights = Set(result.weights.map(\.id))
        // A photo already on the device is never replaced by a restore.
        for photo in file.photos ?? [] {
            if existing.photos.contains(photo.weightID) || existing.removedWeights.contains(photo.weightID)
                || (!incomingWeights.contains(photo.weightID) && !existing.weights.contains(photo.weightID)) {
                result.alreadyPresent += 1
            } else { result.photos.append(photo) }
        }
        // One check-in per day: a day that already has one keeps it.
        for checkIn in file.checkIns ?? [] {
            if existing.checkInDays.contains(checkIn.day) { result.alreadyPresent += 1 } else { result.checkIns.append(checkIn) }
        }
        // Notes merge by their own ID, so a second restore adds none. Each
        // note's dose is in this backup (validated), so it is either already
        // on the device or being added now.
        for c in file.corrections ?? [] {
            if existing.corrections.contains(c.id) { result.alreadyPresent += 1 } else { result.corrections.append(c) }
        }
        for item in file.supplementItems ?? [] {
            if existing.supplementItems.contains(item.id) { result.alreadyPresent += 1 } else { result.supplementItems.append(item) }
        }
        // An attachment whose entry is not in the file or on the device keeps
        // its file and date and simply loses the link.
        let knownCompounds = existing.compounds.union(file.compounds.map(\.id))
        for var a in file.attachments ?? [] {
            if existing.attachments.contains(a.id) { result.alreadyPresent += 1; continue }
            if let c = a.compoundID, !knownCompounds.contains(c) { a.compoundID = nil }
            result.attachments.append(a)
        }
        for m in file.measurements ?? [] {
            if existing.measurements.contains(m.id) { result.alreadyPresent += 1 } else { result.measurements.append(m) }
        }
        // A removal whose dose is in the record on this device is history
        // from elsewhere; the device's live dose wins, and nothing is removed
        // by a restore.
        let incomingLogs = Set(result.logs.map(\.id))
        for r in file.removals ?? [] {
            if existing.removals.contains(r.id) || (r.isOpen && (existing.logs.contains(r.log.id) || incomingLogs.contains(r.log.id))) {
                result.alreadyPresent += 1
            } else {
                result.removals.append(r)
            }
        }
        var takenSupp = existing.supplementOccurrences
        for var log in file.supplementLogs ?? [] {
            if existing.supplementLogs.contains(log.id) || existing.removedSupplementLogs.contains(log.id) {
                result.alreadyPresent += 1; continue
            }
            // A scheduled occurrence is logged once; a second record is kept as an extra.
            if let occ = log.occurrenceID, !takenSupp.insert(occ).inserted { log.occurrenceID = nil }
            result.supplementLogs.append(log)
        }
        // Removed weigh-ins and supplement entries follow the same rules as
        // removed doses: a restore never removes what is live here.
        for r in file.removedWeights ?? [] {
            if existing.removedWeightRecords.contains(r.id)
                || (r.isOpen && (existing.weights.contains(r.weight.id) || incomingWeights.contains(r.weight.id))) {
                result.alreadyPresent += 1
            } else { result.removedWeights.append(r) }
        }
        let incomingSupp = Set(result.supplementLogs.map(\.id))
        let knownItems = existing.supplementItems.union((file.supplementItems ?? []).map(\.id))
        for r in file.removedSupplementLogs ?? [] {
            if existing.removedSupplementRecords.contains(r.id) || !knownItems.contains(r.log.itemID)
                || (r.isOpen && (existing.supplementLogs.contains(r.log.id) || incomingSupp.contains(r.log.id))) {
                result.alreadyPresent += 1
            } else { result.removedSupplementLogs.append(r) }
        }
        // Lab values follow the same rules: matched by ID, never brought back
        // if removed here, and a restore never removes what is live here.
        for v in file.labValues ?? [] {
            if existing.labValues.contains(v.id) || existing.removedLabValues.contains(v.id) {
                result.alreadyPresent += 1
            } else { result.labValues.append(v) }
        }
        let incomingLabs = Set(result.labValues.map(\.id))
        for r in file.removedLabValues ?? [] {
            if existing.removedLabRecords.contains(r.id)
                || (r.isOpen && (existing.labValues.contains(r.value.id) || incomingLabs.contains(r.value.id))) {
                result.alreadyPresent += 1
            } else { result.removedLabValues.append(r) }
        }
        // Extras: a kind or a document tag comes in only for something this
        // device will have, and never replaces one already set here. A day
        // that already has details keeps them.
        if let x = file.extras {
            for k in x.entryKinds ?? [] where knownCompounds.contains(k.compoundID) && !existing.entryKinds.contains(k.compoundID) {
                result.entryKinds.append(k)
            }
            for o in x.outcomes ?? [] where !existing.outcomeDays.contains(o.day) { result.outcomes.append(o) }
            for g in x.girths ?? [] {
                if existing.girths.contains(g.id) { result.alreadyPresent += 1 } else { result.girths.append(g) }
            }
            if let b = x.bodyNotes {
                func fresh(_ id: UUID) -> Bool {
                    if existing.bodyNotes.contains(id) { result.alreadyPresent += 1; return false }
                    return true
                }
                result.bodyNotes.water = b.water.filter { fresh($0.id) }
                result.bodyNotes.bowel = b.bowel.filter { fresh($0.id) }
                result.bodyNotes.areas = b.areas.filter { fresh($0.id) }
                // A note comes in only with an area this device will have.
                let areas = existing.bodyNotes.union(b.areas.map(\.id))
                result.bodyNotes.areaNotes = b.areaNotes.filter { areas.contains($0.areaID) && fresh($0.id) }
            }
            // A note comes in only with an entry this device will have.
            for n in x.entryNotes ?? [] where knownCompounds.contains(n.compoundID) {
                if existing.entryNotes.contains(n.id) { result.alreadyPresent += 1 } else { result.entryNotes.append(n) }
            }
            // A skip comes in only for a slot not already answered here.
            for k in x.supplementSkips ?? [] {
                if existing.supplementSkipOccurrences.contains(k.occurrenceID)
                    || existing.supplementOccurrences.contains(k.occurrenceID) { result.alreadyPresent += 1 }
                else { result.supplementSkips.append(k) }
            }
            // Pauses and bottles come in only with an item this device will have.
            let knownItems = existing.supplementItems.union((file.supplementItems ?? []).map(\.id))
            for p in x.supplementPauses ?? [] where knownItems.contains(p.itemID) {
                if existing.supplementPauses.contains(p.id) { result.alreadyPresent += 1 } else { result.supplementPauses.append(p) }
            }
            for b in x.supplementSupplies ?? [] where knownItems.contains(b.itemID) {
                if existing.supplementSupplies.contains(b.id) { result.alreadyPresent += 1 } else { result.supplementSupplies.append(b) }
            }
            // A vial comes in only with an entry this device will have.
            for v in x.vials ?? [] where knownCompounds.contains(v.compoundID) {
                if existing.vials.contains(v.id) { result.alreadyPresent += 1 } else { result.vials.append(v) }
            }
            // A link comes in only with an item this device will have, and
            // never over a link the person already keeps for that item here.
            // A link that isn't an ordinary web address is left out, not refused.
            for l in x.supplementLinks ?? [] where knownItems.contains(l.itemID) && BuyLink.normalize(l.url) != nil {
                if existing.supplementLinks.contains(l.id) || existing.itemsWithLinks.contains(l.itemID)
                    || result.supplementLinks.contains(where: { $0.itemID == l.itemID }) { result.alreadyPresent += 1 }
                else { result.supplementLinks.append(l) }
            }
            let knownFiles = existing.attachments.union((file.attachments ?? []).map(\.id))
            for t in x.documentTags ?? [] where knownFiles.contains(t.attachmentID) && !existing.documentTags.contains(t.attachmentID) {
                result.documentTags.append(t)
            }
        }
        return result
    }
}

/// CSV for people to read in a spreadsheet.
public enum CSV {
    /// Free text typed by the user. A leading =, +, - or @ would be run as a
    /// formula by some spreadsheets, so it is neutralised with an apostrophe.
    public static func text(_ s: String) -> String {
        guard let first = s.first, "=+-@\t\r".contains(first) else { return s }
        return "'" + s
    }

    public static func field(_ s: String) -> String {
        guard s.contains(where: { ",\"\n\r".contains($0) }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func table(header: [String], rows: [[String]]) -> String {
        ([header] + rows)
            .map { $0.map(field).joined(separator: ",") }
            .joined(separator: "\r\n") + "\r\n"
    }
}
