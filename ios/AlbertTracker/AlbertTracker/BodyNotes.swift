import AlbertCore
import Charts
import SwiftData
import SwiftUI

// Body notes: symptoms and discomfort the person wants to remember (bowel
// habits go here too, through the Constipation and Diarrhea chips).
// Optional and private. Never on Home, never reminded, never scored. Reached
// from Add › Note a symptom and Progress › Body notes. Water and bowel
// entries made before 2026-12-03 stay stored and in backups; nothing shows
// or adds them now. Rules and words live in
// AlbertCore's `BodyNotes`. See docs/decisions.md, "Body notes".

// MARK: Records

@Model
final class WaterEntry {
    @Attribute(.unique) var id: UUID
    var amount: Decimal
    var unit: String
    var takenAt: Date
    var recordedAt: Date

    init(id: UUID = UUID(), amount: Decimal, unit: String, takenAt: Date, recordedAt: Date = Date()) {
        self.id = id; self.amount = amount; self.unit = unit; self.takenAt = takenAt; self.recordedAt = recordedAt
    }

    var value: Double { NSDecimalNumber(decimal: amount).doubleValue }
}

@Model
final class BowelEntry {
    @Attribute(.unique) var id: UUID
    var takenAt: Date
    /// False when only the day was given.
    var timeSet: Bool
    /// 1–7 on the Bristol scale, or 0 when not chosen.
    var type: Int
    var ease: String
    /// "None today": the absence, recorded on purpose.
    var isNone: Bool
    var note: String
    var recordedAt: Date

    init(id: UUID = UUID(), takenAt: Date, timeSet: Bool, type: Int = 0, ease: String = "", isNone: Bool = false,
         note: String = "", recordedAt: Date = Date()) {
        self.id = id; self.takenAt = takenAt; self.timeSet = timeSet; self.type = type; self.ease = ease
        self.isNone = isNone; self.note = note; self.recordedAt = recordedAt
    }

    var line: String { BodyNotes.bowelLine(type: type, ease: ease, isNone: isNone) }
}

/// A body area the person named: "Right knee", "Left eye".
@Model
final class BodyArea {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date

    init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id; self.name = name; self.createdAt = createdAt
    }
}

/// One note against an area: a day, or a stretch of days.
@Model
final class BodyAreaNote {
    @Attribute(.unique) var id: UUID
    var areaID: UUID
    /// "2026-03-03"
    var startKey: String
    /// The last day of a stretch, or empty for a single day.
    var endKey: String
    /// A stretch still going: it runs to today until the person ends it.
    var ongoing: Bool
    var time: Date?
    var severity: String
    var note: String
    var recordedAt: Date

    init(id: UUID = UUID(), areaID: UUID, start: LocalDay, end: LocalDay? = nil, ongoing: Bool = false, time: Date? = nil,
         severity: String = "", note: String = "", recordedAt: Date = Date()) {
        self.id = id; self.areaID = areaID; self.startKey = start.description; self.endKey = end?.description ?? ""
        self.ongoing = ongoing; self.time = time; self.severity = severity; self.note = note; self.recordedAt = recordedAt
    }

    var start: LocalDay { LocalDay(key: startKey) ?? LocalDay(recordedAt, in: .current) }
    var end: LocalDay? { LocalDay(key: endKey) }

    func span(today: LocalDay) -> BodyNotes.DaySpan {
        BodyNotes.DaySpan(start, ongoing ? max(today, start) : end)
    }

    func when(today: LocalDay) -> String {
        var s = BodyNotes.spanText(span(today: today), ongoing: ongoing, today: today)
        if let time, end == nil, !ongoing { s += ", " + time.formatted(date: .omitted, time: .shortened) }
        return s
    }
}

enum BodyNotesPrefs {
    /// Body notes in the Add menu and on Progress. On by default.
    static let enabledKey = "bodyNotes.enabled"
}

/// What the Add menu opened: a new symptom or discomfort note.
enum BodyNoteSheet: String, Identifiable {
    case discomfort
    var id: String { rawValue }

    @ViewBuilder var view: some View { AreaNoteSheet(area: nil, editing: nil) }
}

/// The Add menu's one entry.
struct BodyNotesMenu: View {
    @Binding var opening: BodyNoteSheet?
    @AppStorage(BodyNotesPrefs.enabledKey) private var enabled = true

    var body: some View {
        if enabled {
            Button { opening = .discomfort } label: { Label("Note a symptom", systemImage: "bandage") }
        }
    }
}

// MARK: The Body notes screen

struct BodyNotesView: View {
    @Environment(AppClock.self) private var clock
    @Query(sort: \BodyArea.createdAt) private var areas: [BodyArea]
    @Query private var areaNotes: [BodyAreaNote]
    @State private var opening: BodyNoteSheet?

    private var today: LocalDay { LocalDay(clock.now, in: .current) }

    var body: some View {
        List {
            Section {
                ForEach(areas) { area in
                    NavigationLink { BodyAreaView(area: area) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(area.name).font(.body.weight(.semibold))
                            Text(latest(area)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button { opening = .discomfort } label: {
                    Label(areas.isEmpty ? "Note a symptom or discomfort" : "Add a note", systemImage: "plus")
                }
            } header: {
                sectionHeader("bandage", Theme.popGold, "Symptoms & discomfort")
            } footer: {
                Text("Anything you want to remember, like “Nausea”, “Constipation”, “Injection site redness” or “Right knee”. Note a single day or a stretch of days, so you can look back later.")
            }

            Section {
            } footer: {
                Text("Private notes for your own memory. They stay on this iPhone and in your own backups, never appear on Home, and never send reminders. ALBERT keeps them exactly as you enter them and never rates them.")
            }
        }
        .albertList()
        .navigationTitle(BodyNotes.title)
        .sheet(item: $opening) { $0.view }
    }

    private func sectionHeader(_ icon: String, _ color: Color, _ title: String) -> some View {
        Label { Text(title) } icon: { Image(systemName: icon).foregroundStyle(color) }
    }

    private func latest(_ area: BodyArea) -> String {
        let notes = areaNotes.filter { $0.areaID == area.id }
        guard let last = notes.max(by: { $0.span(today: today).end < $1.span(today: today).end }) else { return "No notes yet" }
        let count = "\(notes.count) \(notes.count == 1 ? "note" : "notes")"
        return "Latest: \(last.when(today: today)) · \(count)"
    }

}

/// Progress's door to Body notes, beside How you felt. No values shown.
struct BodyNotesEntryRow: View {
    @AppStorage(BodyNotesPrefs.enabledKey) private var enabled = true

    var body: some View {
        if enabled {
            NavigationLink { BodyNotesView() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "note.text")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.popGold)
                        .frame(width: 30, height: 30)
                        .background(Theme.popGold.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Body notes").font(.body.weight(.semibold))
                        Text("Symptoms and discomfort. Private, and only here.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

// MARK: Pain and discomfort

struct AreaNoteSheet: View {
    /// The area to note against; nil lets the person pick or name one.
    let area: BodyArea?
    let editing: BodyAreaNote?
    /// Set when opened from a spoken draft (Ask ALBERT): what was heard,
    /// prefilled for the person to check before Log it.
    var prefillName = ""
    var prefillSeverity = ""
    var prefillStartYesterday = false
    /// Called only after a new note is saved, with a line saying what was.
    var onSaved: ((String) -> Void)? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query(sort: \BodyArea.createdAt) private var areas: [BodyArea]
    @State private var name = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var severalDays = false
    @State private var ongoing = false
    @State private var timeSet = false
    @State private var severity = ""
    @State private var note = ""
    @State private var loaded = false
    @State private var saved = false
    @FocusState private var naming: Bool

    private var cleanName: String { BodyNotes.issueName(name) }
    private var endValid: Bool { !severalDays || ongoing || LocalDay(end, in: .current) > LocalDay(start, in: .current) }

    var body: some View {
        NavigationStack {
            Form {
                if area == nil && editing == nil {
                    Section {
                        TextField("Nausea, right knee, left eye…", text: $name)
                            .textInputAutocapitalization(.sentences)
                            .focused($naming)
                        if !areas.isEmpty {
                            chips(areas.map { ($0.name, $0.name) })
                        }
                    } header: {
                        Text("What")
                    } footer: {
                        Text("Type anything in your own words, or tap one below. A name used before keeps its notes together.")
                    }
                    Section {
                        ForEach(BodyNotes.common, id: \.title) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                chips(group.items.filter { item in
                                    !areas.contains { $0.name.caseInsensitiveCompare(item.name) == .orderedSame }
                                })
                            }
                            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                        }
                    } header: {
                        Text("Common ones · optional")
                    }
                }
                Section {
                    DatePicker(severalDays ? "From" : "Day", selection: $start, in: ...clock.now, displayedComponents: .date)
                    Toggle("Lasted more than a day", isOn: $severalDays.animation())
                        .onChange(of: severalDays) { _, on in
                            // A stretch needs two days: start the day before, end on the day chosen.
                            guard on, LocalDay(end, in: .current) <= LocalDay(start, in: .current) else { return }
                            end = start
                            start = Calendar.current.date(byAdding: .day, value: -1, to: start) ?? start
                        }
                    if severalDays {
                        Toggle("Still going", isOn: $ongoing.animation())
                        if !ongoing {
                            DatePicker("Until", selection: $end, in: start...clock.now, displayedComponents: .date)
                        }
                    } else {
                        Toggle("Add a time", isOn: $timeSet.animation())
                        if timeSet {
                            DatePicker("Time", selection: $start, displayedComponents: .hourAndMinute)
                        }
                    }
                } header: {
                    Text("When")
                } footer: {
                    if severalDays && ongoing {
                        Text("Counted up to today until you edit it and set the last day.")
                    } else if !endValid {
                        Text("Until needs to be after the first day.")
                    }
                }
                Section("How strong · optional") {
                    Picker("How strong", selection: $severity) {
                        Text("Not set").tag("")
                        ForEach(BodyNotes.severities, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Note · optional") {
                    TextField("What it felt like, what you did", text: $note, axis: .vertical).lineLimit(1...4)
                }
                if let editing {
                    Section {
                        Button("Delete note", role: .destructive) {
                            context.delete(editing)
                            try? context.save()
                            dismiss()
                        }
                    } footer: {
                        Text("Entered \(editing.recordedAt.formatted(date: .abbreviated, time: .shortened)).")
                    }
                }
            }
            .albertList()
            .navigationTitle(area?.name ?? "New note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Log it" : "Save") { save() }
                        .sheetPrimaryAction()
                        .disabled(!endValid || (area == nil && editing == nil && cleanName.isEmpty))
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let e = editing {
                    start = e.time ?? e.start.date(hour: 12, minute: 0, in: .current) ?? clock.now
                    severalDays = e.end != nil || e.ongoing
                    ongoing = e.ongoing
                    end = e.end?.date(hour: 12, minute: 0, in: .current) ?? clock.now
                    timeSet = e.time != nil
                    severity = e.severity; note = e.note
                } else {
                    start = clock.now; end = clock.now
                    // A spoken draft: only what was heard is filled in.
                    if area == nil, !prefillName.isEmpty { name = prefillName }
                    if BodyNotes.severities.contains(prefillSeverity) { severity = prefillSeverity }
                    if prefillStartYesterday {
                        severalDays = true; ongoing = true
                        start = Calendar.current.date(byAdding: .day, value: -1, to: clock.now) ?? clock.now
                    }
                }
            }
        }
    }

    /// One tap fills the name; tapping it again clears it.
    private func chips(_ items: [(chip: String, name: String)]) -> some View {
        FlowTags(tags: items.map(\.chip),
                 isOn: { chip in items.first { $0.chip == chip }.map { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame } ?? false }) { chip in
            guard let item = items.first(where: { $0.chip == chip }) else { return }
            name = item.name.caseInsensitiveCompare(cleanName) == .orderedSame ? "" : item.name
            naming = false
        }
    }

    private func save() {
        guard !saved else { return }
        saved = true
        let first = LocalDay(start, in: .current)
        let last: LocalDay? = severalDays && !ongoing ? LocalDay(end, in: .current) : nil
        let time: Date? = !severalDays && timeSet ? start : nil
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = editing {
            e.startKey = first.description; e.endKey = last?.description ?? ""
            e.ongoing = severalDays && ongoing; e.time = time; e.severity = severity; e.note = trimmed
        } else {
            let target: BodyArea
            if let area {
                target = area
            } else if let match = areas.first(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame }) {
                target = match
            } else {
                target = BodyArea(name: cleanName)
                context.insert(target)
            }
            context.insert(BodyAreaNote(areaID: target.id, start: first, end: last, ongoing: severalDays && ongoing,
                                        time: time, severity: severity, note: trimmed))
            try? context.save()
            let today = LocalDay(clock.now, in: .current)
            let span = BodyNotes.spanText(.init(first, severalDays && ongoing ? today : last),
                                          ongoing: severalDays && ongoing, today: today)
            onSaved?([target.name, severity.isEmpty ? nil : severity, span].compactMap { $0 }.joined(separator: " · "))
            dismiss()
            return
        }
        try? context.save()
        dismiss()
    }
}

struct BodyAreaView: View {
    let area: BodyArea
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var allNotes: [BodyAreaNote]
    @State private var editing: BodyAreaNote?
    @State private var adding = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmingDelete = false

    var body: some View {
        let today = LocalDay(clock.now, in: .current)
        let notes = allNotes.filter { $0.areaID == area.id }
            .sorted { ($0.start, $0.recordedAt) > ($1.start, $1.recordedAt) }
        let stretches = BodyNotes.stretches(notes.map { $0.span(today: today) })
        let ongoingIDs = notes.filter(\.ongoing).map { $0.span(today: today) }
        List {
            if !stretches.isEmpty {
                Section {
                    ForEach(stretches.reversed(), id: \.self) { s in
                        let going = ongoingIDs.contains { s.contains($0.start) } && s.end == today
                        Text(BodyNotes.spanText(s, ongoing: going, today: today))
                    }
                } header: {
                    Text("Days noted")
                } footer: {
                    Text("Notes on days next to each other are joined into one stretch.")
                }
            }
            Section("Notes") {
                ForEach(notes) { n in
                    Button { editing = n } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(n.when(today: today)).font(.body.weight(.semibold))
                                Spacer()
                                if !n.severity.isEmpty { Text(n.severity).foregroundStyle(.secondary) }
                            }
                            if !n.note.isEmpty {
                                Text("“\(n.note)”").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit note")
                }
                Button { adding = true } label: { Label("Add a note", systemImage: "plus") }
            }
            Section {
                Button("Rename") { newName = area.name; renaming = true }
                Button("Delete \(area.name) and its notes", role: .destructive) { confirmingDelete = true }
            }
        }
        .albertList()
        .navigationTitle(area.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { AreaNoteSheet(area: area, editing: $0) }
        .sheet(isPresented: $adding) { AreaNoteSheet(area: area, editing: nil) }
        .alert("Rename", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let clean = BodyNotes.issueName(newName)
                if !clean.isEmpty { area.name = clean; try? context.save() }
            }
        }
        .confirmationDialog("Delete \(area.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete \(notes.count == 1 ? "it and 1 note" : "it and \(notes.count) notes")", role: .destructive) {
                for n in notes { context.delete(n) }
                context.delete(area)
                try? context.save()
                dismiss()
            }
        } message: {
            Text("This can't be undone, except from a backup.")
        }
    }
}

/// In Data: Body notes on or off. Turning it off hides it and keeps every note.
struct BodyNotesSection: View {
    @AppStorage(BodyNotesPrefs.enabledKey) private var enabled = true

    var body: some View {
        Section {
            Toggle("Body notes", isOn: $enabled)
        } footer: {
            Text("Symptoms and discomfort, in Add and on Progress. Off hides them; every note is kept and stays in your backups.")
        }
    }
}
