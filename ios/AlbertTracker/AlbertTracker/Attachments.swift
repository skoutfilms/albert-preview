import AlbertCore
import PhotosUI
import QuickLook
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// Records: documents and photos the person chooses to keep (a lab PDF, a
// photo of a body-scan printout, a doctor's note). ALBERT stores each file as
// given and never reads, extracts from or interprets it. Nothing leaves the
// device unless the person shares or exports it.

/// One attached file. The bytes live in `AttachmentStore`; this is what the
/// person said about it.
@Model
final class RecordAttachment {
    @Attribute(.unique) var id: UUID
    var title: String
    var originalName: String
    /// Uniform type identifier, e.g. "com.adobe.pdf".
    var contentType: String
    var addedAt: Date
    /// The local day it belongs to ("2026-07-16"), if chosen.
    var dayKey: String?
    /// The entry (peptide) it belongs to, if chosen.
    var compoundID: UUID?
    var note: String
    var byteCount: Int

    init(id: UUID = UUID(), title: String, originalName: String, contentType: String, addedAt: Date,
         dayKey: String? = nil, compoundID: UUID? = nil, note: String = "", byteCount: Int) {
        self.id = id; self.title = title; self.originalName = originalName; self.contentType = contentType
        self.addedAt = addedAt; self.dayKey = dayKey; self.compoundID = compoundID; self.note = note
        self.byteCount = byteCount
    }

    var day: LocalDay? { dayKey.flatMap { LocalDay(key: $0) } }
    var type: UTType { UTType(contentType) ?? .data }
    var isImage: Bool { type.conforms(to: .image) }
    var fileExtension: String { type.preferredFilenameExtension ?? (originalName as NSString).pathExtension }
    var icon: String {
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if isImage { return "photo" }
        return "doc"
    }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file) }
}

/// The files themselves, in the app's own Application Support folder, with
/// complete file protection. One file per attachment, named by its ID.
@MainActor
enum AttachmentStore {
    /// Large files would make every backup large; this keeps backups usable.
    static let maxBytes = 25 * 1024 * 1024

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Attachments", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for a: RecordAttachment) -> URL {
        let ext = a.fileExtension
        return directory.appendingPathComponent(ext.isEmpty ? a.id.uuidString : "\(a.id.uuidString).\(ext)")
    }

    static func write(_ data: Data, for a: RecordAttachment) throws {
        try data.write(to: url(for: a), options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    static func data(for a: RecordAttachment) -> Data? { try? Data(contentsOf: url(for: a)) }

    static func remove(_ a: RecordAttachment) { try? FileManager.default.removeItem(at: url(for: a)) }

    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A copy under the person's own title, for Share. The stored file keeps its ID name.
    static func shareURL(for a: RecordAttachment) -> URL? {
        guard let data = data(for: a) else { return nil }
        let safe = a.title.replacingOccurrences(of: "/", with: "-")
        let name = a.fileExtension.isEmpty ? safe : "\(safe).\(a.fileExtension)"
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? data.write(to: out, options: .atomic)
        return out
    }
}

/// A file picked but not yet saved: shown in the details sheet first.
struct PendingAttachment: Identifiable {
    let id = UUID()
    let data: Data
    let originalName: String
    let type: UTType
    var defaultDay: LocalDay?
    var compoundID: UUID?
    /// Set when the person chose "Attach a COA".
    var kind: DocumentKind? = nil
}

// MARK: Plain-language notice

struct NotInterpretedNotice: View {
    var body: some View {
        Label("Attached by you. ALBERT keeps this file on your iPhone and does not interpret it. It reads numbers from it only when you ask, and adds them only when you confirm.",
              systemImage: "lock.doc")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

// MARK: Add

/// Photo or file, then the details sheet. Used by Records, Home and entry detail.
struct AttachmentAddMenu<Label: View>: View {
    var day: LocalDay? = nil
    var compoundID: UUID? = nil
    var kind: DocumentKind? = nil
    @ViewBuilder var label: () -> Label

    @State private var pickingPhoto = false
    @State private var photoItem: PhotosPickerItem?
    @State private var pickingFile = false
    @State private var scanning = false
    @State private var pending: PendingAttachment?
    @State private var problem: String?

    var body: some View {
        Menu {
            Button { pickingPhoto = true } label: { SwiftUI.Label("Photo", systemImage: "photo") }
            Button { pickingFile = true } label: { SwiftUI.Label("File (PDF or document)", systemImage: "doc") }
            if DocumentScanner.isSupported {
                Button { scanning = true } label: { SwiftUI.Label("Scan a printout", systemImage: "doc.viewfinder") }
            }
        } label: { label() }
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { data in
                scanning = false
                if let data { accept(data, name: "Scan.pdf", type: .pdf) }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.pdf, .image, .plainText, .rtf, .data]) { result in
            load(result)
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                photoItem = nil
                guard let data else { problem = "That photo could not be read."; return }
                let type = item.supportedContentTypes.first(where: { $0.conforms(to: .image) }) ?? .jpeg
                accept(data, name: "Photo.\(type.preferredFilenameExtension ?? "jpg")", type: type)
            }
        }
        .sheet(item: $pending) { p in NavigationStack { AttachmentDetailsSheet(pending: p) } }
        .alert("Not attached", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    private func load(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { problem = "That file could not be read."; return }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: url.pathExtension) ?? .data
        accept(data, name: url.lastPathComponent, type: type)
    }

    private func accept(_ data: Data, name: String, type: UTType) {
        guard !data.isEmpty else { problem = "That file is empty."; return }
        guard data.count <= AttachmentStore.maxBytes else {
            problem = "That file is \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)). Files up to 25 MB can be attached, so backups stay a manageable size."
            return
        }
        pending = PendingAttachment(data: data, originalName: name, type: type, defaultDay: day, compoundID: compoundID, kind: kind)
    }
}

/// Name it, optionally give it a date and an entry, then save.
struct AttachmentDetailsSheet: View {
    var pending: PendingAttachment? = nil
    var editing: RecordAttachment? = nil
    /// Called with the new attachment once it is stored (a file opened from another app goes on to "Find values").
    var onSaved: ((RecordAttachment) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query(sort: \Compound.createdAt) private var compounds: [Compound]

    @State private var title = ""
    @State private var hasDate = true
    @State private var date = Date()
    @State private var compoundID: UUID?
    @State private var note = ""
    @State private var loaded = false
    @State private var failed = false
    @Query private var tags: [AttachmentTag]
    @State private var isCOA = false
    @State private var lot = ""

    var body: some View {
        Form {
            Section {
                TextField("Title", text: $title)
                Toggle("For a specific date", isOn: $hasDate)
                if hasDate {
                    DatePicker("Date", selection: $date, in: ...clock.now, displayedComponents: .date)
                }
                Picker("Entry", selection: $compoundID) {
                    Text("None").tag(UUID?.none)
                    ForEach(compounds) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            } footer: {
                Text("Use the date on the document, such as the day of the blood draw or the scan.")
            }
            Section {
                Toggle("Certificate of analysis (COA)", isOn: $isCOA)
                if isCOA {
                    TextField("Vial or lot, as labelled (optional)", text: $lot)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
            } footer: {
                Text(isCOA ? "Pick the entry above and it's listed on that entry's screen under its certificates. ALBERT stores the certificate as given and says nothing about what it shows."
                     : "Switch on for a lab's certificate for a vial or batch.")
            }
            Section("Note") {
                TextField("Optional", text: $note, axis: .vertical).lineLimit(1...4)
            }
            Section { NotInterpretedNotice() }
        }
        .albertList()
        .navigationTitle(editing == nil ? (isCOA ? "Attach a COA" : "Attach") : "Edit details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(editing == nil ? "Attach" : "Save") { save() }
                    .sheetPrimaryAction()
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .alert("Not saved", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: { Text("ALBERT could not store this file, so nothing was added. Try again.") }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let e = editing {
            title = e.title; note = e.note; compoundID = e.compoundID
            hasDate = e.day != nil
            date = e.day?.date(hour: 12, minute: 0, in: .current) ?? e.addedAt
            if let t = tags.first(where: { $0.attachmentID == e.id }), t.kind == .coa { isCOA = true; lot = t.lot }
        } else if let p = pending {
            isCOA = p.kind == .coa
            title = (p.originalName as NSString).deletingPathExtension
            if title.hasPrefix("Photo") || title.hasPrefix("IMG_") { title = p.type.conforms(to: .image) ? "Photo" : "Document" }
            compoundID = p.compoundID
            if isCOA, let name = compounds.first(where: { $0.id == p.compoundID })?.name { title = "COA · \(name)" }
            date = p.defaultDay?.date(hour: 12, minute: 0, in: .current) ?? clock.now
        }
    }

    private func save() {
        let day = hasDate ? LocalDay(date, in: .current).description : nil
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if let e = editing {
            e.title = trimmed; e.note = note; e.compoundID = compoundID; e.dayKey = day
            setTag(for: e.id)
            try? context.save()
            dismiss()
            return
        }
        guard let p = pending else { return }
        let a = RecordAttachment(title: trimmed, originalName: p.originalName, contentType: p.type.identifier,
                                 addedAt: Date(), dayKey: day, compoundID: compoundID, note: note, byteCount: p.data.count)
        do {
            // File first, then the record; if either fails nothing is left behind.
            try AttachmentStore.write(p.data, for: a)
            context.insert(a)
            setTag(for: a.id)
            try context.save()
            onSaved?(a)
            dismiss()
        } catch {
            AttachmentStore.remove(a)
            context.rollback()
            failed = true
        }
    }
}

extension AttachmentDetailsSheet {
    /// Writes, updates or clears the document kind beside the attachment.
    fileprivate func setTag(for id: UUID) {
        let existing = tags.first { $0.attachmentID == id }
        let cleanLot = lot.trimmingCharacters(in: .whitespacesAndNewlines)
        if isCOA {
            if let existing { existing.kindRaw = DocumentKind.coa.rawValue; existing.lot = cleanLot }
            else { context.insert(AttachmentTag(attachmentID: id, kind: .coa, lot: cleanLot)) }
        } else if let existing {
            context.delete(existing)
        }
    }
}

// MARK: Browse

struct AttachmentRow: View {
    let attachment: RecordAttachment
    var entryName: String?
    /// "COA · Lot A-1024", when the person filed it as one.
    var kindLabel: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if attachment.isImage, let data = AttachmentStore.data(for: attachment), let ui = UIImage(data: data) {
                    Image(uiImage: ui).resizable().scaledToFill()
                } else {
                    Image(systemName: attachment.icon).font(.title2).foregroundStyle(Theme.accent)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            }
            .frame(width: 44, height: 44)
            .background(Theme.well)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.title).foregroundStyle(.primary)
                if let kindLabel, !kindLabel.isEmpty {
                    Label(kindLabel, systemImage: "checkmark.seal")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text([attachment.day?.display ?? "No date", entryName, attachment.sizeText].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Data → Records: everything attached, newest date first.
struct RecordsView: View {
    @Query(sort: \RecordAttachment.addedAt, order: .reverse) private var attachments: [RecordAttachment]
    @Query private var compounds: [Compound]
    @Query private var tags: [AttachmentTag]

    var body: some View {
        let names = Dictionary(compounds.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let labels = Dictionary(tags.map { ($0.attachmentID, $0.label) }, uniquingKeysWith: { a, _ in a })
        let sorted = attachments.sorted { ($0.day?.dayNumber ?? Int.min, $0.addedAt) > ($1.day?.dayNumber ?? Int.min, $1.addedAt) }
        List {
            Section {
                NotInterpretedNotice()
                NavigationLink("Body measurements") { BodyMeasurementsView() }
                NavigationLink("Lab values & readings") { LabValuesView() }
            }
            if attachments.isEmpty {
                Section {
                    Text("Keep lab results, scan printouts and notes from appointments here, next to your own records. Add a photo or a PDF.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(sorted) { a in
                    NavigationLink { AttachmentDetailView(attachment: a) } label: {
                        AttachmentRow(attachment: a, entryName: a.compoundID.flatMap { names[$0] }, kindLabel: labels[a.id])
                    }
                }
            }
        }
        .albertList()
        .navigationTitle("Records")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            AttachmentAddMenu { Image(systemName: "plus") }
                .accessibilityLabel("Attach a photo or file")
        }
    }
}

/// One attachment: preview, open full screen, share, edit details, delete.
struct AttachmentDetailView: View {
    let attachment: RecordAttachment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var compounds: [Compound]
    @Query private var tags: [AttachmentTag]
    @State private var previewURL: URL?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var finding = false

    var body: some View {
        List {
            Section {
                if attachment.isImage, let data = AttachmentStore.data(for: attachment), let ui = UIImage(data: data) {
                    Image(uiImage: ui).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityLabel("Attached photo, \(attachment.title)")
                }
                Button {
                    // A copy under the person's title: the viewer shows a readable
                    // name, and markup there can never alter the stored original.
                    previewURL = AttachmentStore.shareURL(for: attachment)
                } label: {
                    Label("Open", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                if let share = AttachmentStore.shareURL(for: attachment) {
                    ShareLink(item: share) { Label("Share or save a copy", systemImage: "square.and.arrow.up") }
                }
            }
            if attachment.isImage || attachment.type.conforms(to: .pdf) {
                Section {
                    Button { finding = true } label: {
                        Label("Find values in this file", systemImage: "text.viewfinder")
                    }
                } footer: {
                    Text("Reads weight, body composition and common lab values on this iPhone and shows them to you. Nothing is added until you choose.")
                }
            }
            ConfirmedFromFileSection(attachment: attachment)
            Section("Details") {
                if let tag = tags.first(where: { $0.attachmentID == attachment.id }), let kind = tag.kind {
                    LabeledContent("Kind", value: kind.title)
                    if !tag.lot.isEmpty { LabeledContent("Vial or lot", value: tag.lot) }
                }
                LabeledContent("Date", value: attachment.day?.display ?? "None")
                LabeledContent("Entry", value: attachment.compoundID.flatMap { id in compounds.first { $0.id == id }?.name } ?? "None")
                LabeledContent("File", value: "\(attachment.originalName) · \(attachment.sizeText)")
                LabeledContent("Attached", value: attachment.addedAt.formatted(date: .abbreviated, time: .shortened))
                if !attachment.note.isEmpty { Text(attachment.note) }
            }
            Section { NotInterpretedNotice() }
            Section {
                Button("Delete attachment", role: .destructive) { confirmDelete = true }
            }
        }
        .albertList()
        .navigationTitle(attachment.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editing = true } }
        .quickLookPreview($previewURL)
        .sheet(isPresented: $editing) { NavigationStack { AttachmentDetailsSheet(editing: attachment) } }
        .sheet(isPresented: $finding) { NavigationStack { ExtractionReviewView(attachment: attachment) } }
        .confirmationDialog("Delete \(attachment.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete from this iPhone", role: .destructive) {
                AttachmentStore.remove(attachment)
                for t in tags where t.attachmentID == attachment.id { context.delete(t) }
                context.delete(attachment)
                try? context.save()
                dismiss()
            }
        } message: {
            Text("The file is removed from ALBERT. Values you added from it stay in your history and will say their file was deleted. Copies you shared or exported are not affected. This cannot be undone.")
        }
    }
}

/// On an entry's detail screen: what is attached to it.
struct EntryAttachmentsCard: View {
    let compound: Compound
    @Query(sort: \RecordAttachment.addedAt, order: .reverse) private var all: [RecordAttachment]
    @Query private var tags: [AttachmentTag]

    var body: some View {
        let mine = all.filter { $0.compoundID == compound.id }
        let labels = Dictionary(tags.map { ($0.attachmentID, $0.label) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Records").eyebrow()
                Spacer()
                AttachmentAddMenu(compoundID: compound.id) {
                    Label("Attach", systemImage: "paperclip").font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Theme.accent)
            }
            if mine.isEmpty {
                Text("Attach a certificate of analysis, a lab result or a note from your provider for \(compound.name).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            AttachmentAddMenu(compoundID: compound.id, kind: .coa) {
                Label("Attach a COA for a vial", systemImage: "checkmark.seal")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .foregroundStyle(Theme.accent)
            ForEach(mine) { a in
                NavigationLink { AttachmentDetailView(attachment: a) } label: {
                    HStack {
                        AttachmentRow(attachment: a, kindLabel: labels[a.id])
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .albertCard()
    }
}
