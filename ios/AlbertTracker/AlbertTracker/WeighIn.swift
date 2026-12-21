import AlbertCore
import PhotosUI
import SwiftData
import SwiftUI

struct WeightTarget: Identifiable {
    let id = UUID()
    let editing: WeightEntry?
}

/// One weigh-in in a list: weight, date and time, and a thumbnail if it has a photo.
struct WeighInRow: View {
    let entry: WeightEntry
    /// Added from an attached document: a small paperclip, nothing louder.
    var fromDocument = false
    private var photos = PhotoStore.shared

    init(entry: WeightEntry, fromDocument: Bool = false) { self.entry = entry; self.fromDocument = fromDocument }

    var body: some View {
        HStack(spacing: 12) {
            if let thumb = photos.thumbnail(entry.id, maxPixel: 180) {
                Image(uiImage: thumb)
                    .resizable().scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityLabel("Has progress photo")
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(entry.value.plain) \(entry.unit)")
                        .font(.body.weight(.semibold)).monospacedDigit()
                    if fromDocument {
                        Image(systemName: "paperclip").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                            .accessibilityLabel("From a document")
                    }
                }
                Text(entry.takenAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline).foregroundStyle(.secondary)
                if !entry.note.isEmpty {
                    Text(entry.note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

/// One weigh-in on its own screen: the photo large, the weight, and when.
struct WeighInDetailView: View {
    let entry: WeightEntry

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing: WeightTarget?
    @State private var gone = false
    @State private var comparing = false
    @Environment(AppClock.self) private var clock
    private var photos = PhotoStore.shared
    /// Given, removing happens at once and the previous screen shows a
    /// receipt with Put back. Without it, the edit sheet asks first.
    private var onRemoved: ((SavedNotice) -> Void)?

    init(entry: WeightEntry, onRemoved: ((SavedNotice) -> Void)? = nil) {
        self.entry = entry
        self.onRemoved = onRemoved
    }

    var body: some View {
        ScrollView {
            if !gone {
                VStack(alignment: .leading, spacing: 16) {
                    if let image = photos.image(entry.id) {
                        Image(uiImage: image)
                            .resizable().scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                            .accessibilityLabel("Progress photo")
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Progress photo").eyebrow()
                            Text("No photo with this weigh-in")
                                .font(Theme.display(.title3))
                            Button("Add photo") { editing = WeightTarget(editing: entry) }
                                .buttonStyle(QuietCapsule())
                        }
                        .albertCard()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Weigh-in").eyebrow()
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(entry.value.plain)
                                .font(Theme.display(.largeTitle, weight: .bold)).monospacedDigit()
                            Text(entry.unit).font(.title3).foregroundStyle(.secondary)
                        }
                        Text(entry.takenAt.formatted(date: .complete, time: .shortened))
                            .font(.subheadline)
                        if let photoDay = differentPhotoDay {
                            Label("Photo taken \(photoDay)", systemImage: "camera")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if !entry.note.isEmpty {
                            Text(entry.note).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .albertCard()

                    WeighInSourceCard(entry: entry)

                    if photos.has(entry.id) {
                        Button { comparing = true } label: {
                            Label("Compare with another photo", systemImage: "rectangle.split.2x1")
                        }
                        .buttonStyle(QuietCapsule())
                    }
                }
                .padding(16)
            }
        }
        .background(Theme.canvas)
        .navigationTitle("Weigh-in")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { editing = WeightTarget(editing: entry) }
        }
        .navigationDestination(isPresented: $comparing) { CompareView(preselect: entry) }
        .sheet(item: $editing) {
            WeightSheet(target: $0, defaultUnit: entry.unit, onDelete: delete, removesAtOnce: onRemoved != nil)
        }
    }

    /// Shown only when the photo's own date is a different day from the weigh-in.
    private var differentPhotoDay: String? {
        guard let taken = photos.takenAt(entry.id) else { return nil }
        let zone = TimeZone.current
        guard LocalDay(taken, in: zone) != LocalDay(entry.takenAt, in: zone) else { return nil }
        return taken.formatted(date: .abbreviated, time: .omitted)
    }

    /// Removing keeps the weigh-in and its photo in Data › Removed entries.
    private func delete() {
        gone = true
        dismiss()
        if let onRemoved {
            if let n = Receipts.removed(entry, context: context, now: clock.now) { onRemoved(n) }
        } else {
            try? RecordTrail.remove(entry, context: context, now: clock.now)
        }
    }
}

/// Add or edit a weigh-in. The number is all that is required; a photo is
/// optional and can be attached, replaced or removed later on the same entry.
struct WeightSheet: View {
    let target: WeightTarget
    let defaultUnit: String
    /// When set, the caller performs the delete (so it can leave the screen first).
    var onDelete: (() -> Void)? = nil
    /// Reversible removal with a receipt afterwards, so no question first.
    var removesAtOnce = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock

    @State private var valueText = ""
    @State private var unit = WeightEntry.units[0]
    @State private var takenAt = Date()
    @State private var note = ""
    @State private var loaded = false

    @State private var pickerItem: PhotosPickerItem?
    @State private var pending: PreparedPhoto?
    @State private var removeExisting = false
    @State private var photoFailed = false
    @State private var confirmRemove = false
    private var photos = PhotoStore.shared

    init(target: WeightTarget, defaultUnit: String, onDelete: (() -> Void)? = nil, removesAtOnce: Bool = false) {
        self.target = target
        self.defaultUnit = defaultUnit
        self.onDelete = onDelete
        self.removesAtOnce = removesAtOnce
    }

    private var shownPhoto: UIImage? {
        if let pending { return pending.preview }
        guard !removeExisting, let editing = target.editing else { return nil }
        return photos.thumbnail(editing.id, maxPixel: 900)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Weight")
                        Spacer()
                        TextField("Weight", text: $valueText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 120)
                    }
                    Picker("Unit", selection: $unit) {
                        ForEach(WeightEntry.units, id: \.self) { Text($0) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("When", selection: $takenAt)
                }

                Section {
                    if let shown = shownPhoto {
                        Image(uiImage: shown)
                            .resizable().scaledToFill()
                            .frame(maxWidth: .infinity).frame(height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .accessibilityLabel("Progress photo")
                    }
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(shownPhoto == nil ? "Add photo" : "Replace photo", systemImage: "photo")
                    }
                    if shownPhoto != nil {
                        Button("Remove photo", role: .destructive) {
                            pending = nil
                            pickerItem = nil
                            removeExisting = true
                        }
                    }
                } header: {
                    Text("Progress photo (optional)")
                } footer: {
                    Text(photoFailed ? "That photo could not be read. Try another."
                                     : "Kept on this device only, with this weigh-in.")
                }

                Section("Note (optional)") {
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }

                if let editing = target.editing {
                    Section {
                        Button(removesAtOnce ? "Remove from record" : "Remove from record…", role: .destructive) {
                            if removesAtOnce, let onDelete {
                                dismiss()
                                onDelete()
                            } else {
                                confirmRemove = true
                            }
                        }
                    } footer: {
                        Text("A removed weigh-in is kept, with its photo, in Data › Removed entries and can be put back.")
                    }
                    .confirmationDialog("Remove this weigh-in from your record?", isPresented: $confirmRemove,
                                        titleVisibility: .visible) {
                        Button("Remove from record", role: .destructive) {
                            dismiss()
                            if let onDelete {
                                onDelete()
                            } else {
                                try? RecordTrail.remove(editing, context: context, now: clock.now)
                            }
                        }
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("It leaves your weigh-ins and trend, and is kept exactly as it is, with its photo, in Data › Removed entries, where you can put it back.")
                    }
                }
            }
            .albertList()
            .navigationTitle(target.editing == nil ? "Add weigh-in" : "Edit weigh-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(target.editing == nil ? "Log it" : "Save") { save() }
                        .sheetPrimaryAction()
                        .disabled(parsed == nil)
                }
            }
            .onAppear(perform: load)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let prepared = PhotoStore.prepare(data) {
                        pending = prepared
                        removeExisting = false
                        photoFailed = false
                    } else {
                        photoFailed = true
                    }
                }
            }
        }
    }

    private var parsed: Decimal? {
        let d = try? Decimal(valueText, format: .number)
        return (d ?? 0) > 0 ? d : nil
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let e = target.editing {
            valueText = e.value.plain
            unit = e.unit
            takenAt = e.takenAt
            note = e.note
        } else {
            unit = defaultUnit
            takenAt = clock.now
        }
    }

    private func save() {
        guard let value = parsed else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry: WeightEntry
        if let e = target.editing {
            entry = e
            // Only write fields that changed, so a photo-only edit leaves the record alone.
            if e.value != value { e.value = value }
            if e.unit != unit { e.unit = unit }
            if e.takenAt != takenAt { e.takenAt = takenAt }
            if e.note != trimmed { e.note = trimmed }
        } else {
            entry = WeightEntry(value: value, unit: unit, takenAt: takenAt,
                                zoneID: TimeZone.current.identifier,
                                recordedAt: Date(), note: trimmed)
            context.insert(entry)
        }
        try? context.save()

        if let pending {
            photos.commit(pending, for: entry.id)
        } else if removeExisting {
            photos.remove(entry.id)
        }
        dismiss()
    }
}

/// On a weigh-in that came from a document: where it came from, the exact
/// text read, and a way back to the file. Absent for weigh-ins typed by hand.
struct WeighInSourceCard: View {
    let entry: WeightEntry
    @Query private var sources: [WeightSource]
    @Query private var attachments: [RecordAttachment]

    var body: some View {
        if let link = sources.first(where: { $0.weightID == entry.id }) {
            let file = attachments.first { $0.id == link.attachmentID }
            VStack(alignment: .leading, spacing: 8) {
                Label("From a document", systemImage: "paperclip").eyebrow()
                if let file {
                    NavigationLink { AttachmentDetailView(attachment: file) } label: {
                        HStack {
                            Text(file.title).font(.headline).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the attached file")
                } else {
                    Text("The file it came from was deleted. The value stays in your history.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if !link.sourceText.isEmpty {
                    Text("Read from: “\(link.sourceText)”").font(.caption).foregroundStyle(.secondary)
                }
                if link.editedSinceAdded(entry) {
                    Text("Edited since added (was \(link.addedValue) \(link.addedUnit))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .albertCard()
        }
    }
}
