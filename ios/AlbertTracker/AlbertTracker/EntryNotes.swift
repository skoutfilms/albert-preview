import AlbertCore
import SwiftData
import SwiftUI

// Notes on an entry: whatever the person wants to remember about a peptide or
// hormone ("Reconstituted with 2 mL BAC water", "Running low, reorder").
// Kept exactly as written, dated, editable and deletable. Ask ALBERT reads
// them back word for word. See docs/decisions.md, "Entry notes".

@Model
final class EntryNote {
    @Attribute(.unique) var id: UUID
    var compoundID: UUID
    var text: String
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), compoundID: UUID, text: String, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.compoundID = compoundID; self.text = text; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

/// On an entry's screen: its notes, newest first, and Add a note.
struct EntryNotesCard: View {
    let compound: Compound
    @Query(sort: \EntryNote.updatedAt, order: .reverse) private var allNotes: [EntryNote]
    @State private var editing: EntryNote?
    @State private var adding = false

    private var notes: [EntryNote] { allNotes.filter { $0.compoundID == compound.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Notes").eyebrow()
                Spacer()
                Button { adding = true } label: { Label("Add a note", systemImage: "plus") }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            if notes.isEmpty {
                Text("Anything you want to remember: how you reconstituted a vial, that you're running low, what you noticed. Ask ALBERT can find it later.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                if index > 0 { Divider().overlay(Theme.hairline) }
                Button { editing = note } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.updatedAt.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(note.text)
                            .font(.body).foregroundStyle(Theme.primaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit note")
            }
        }
        .albertCard()
        .sheet(isPresented: $adding) { EntryNoteSheet(compound: compound, editing: nil) }
        .sheet(item: $editing) { EntryNoteSheet(compound: compound, editing: $0) }
    }
}

struct EntryNoteSheet: View {
    let compound: Compound
    let editing: EntryNote?
    /// Set when opened from a spoken draft (Ask ALBERT): the words as heard,
    /// for the person to check before Save.
    var prefillText = ""
    /// Called only after a new note is saved, with its text.
    var onSaved: ((String) -> Void)? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var loaded = false
    @State private var saved = false
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Reconstituted with 2 mL BAC water", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                        .focused($focused)
                } header: {
                    Text(compound.name)
                } footer: {
                    Text("Kept exactly as you write it, with today's date. Ask ALBERT reads it back word for word, for example: “How much BAC water did I use last time?”")
                }
                if let editing {
                    Section {
                        Button("Delete note", role: .destructive) {
                            context.delete(editing)
                            try? context.save()
                            dismiss()
                        }
                    } footer: {
                        Text("Written \(editing.createdAt.formatted(date: .abbreviated, time: .shortened))"
                             + (editing.updatedAt.timeIntervalSince(editing.createdAt) > 60
                                ? " · edited \(editing.updatedAt.formatted(date: .abbreviated, time: .shortened))." : "."))
                    }
                }
            }
            .albertList()
            .navigationTitle(editing == nil ? "New note" : "Edit note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.sheetPrimaryAction().disabled(trimmed.isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                text = editing?.text ?? prefillText
                focused = true
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard !saved, !trimmed.isEmpty else { return }
        saved = true
        if let editing {
            if editing.text != trimmed { editing.text = trimmed; editing.updatedAt = Date() }
        } else {
            context.insert(EntryNote(compoundID: compound.id, text: trimmed))
            try? context.save()
            onSaved?(trimmed)
            dismiss()
            return
        }
        try? context.save()
        dismiss()
    }
}
