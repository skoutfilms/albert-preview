import AlbertCore
import SwiftData
import SwiftUI

// A vial of a peptide or hormone: what's in it and in how much liquid, as the
// person entered it. ALBERT counts it down from their logged doses and shows
// each dose in mL and U-100 syringe units. Conversion and arithmetic from the
// person's own entry only; never a suggested dose, and never read from a note.

@Model
final class Vial {
    @Attribute(.unique) var id: UUID
    var compoundID: UUID
    /// The total in the vial, as a decimal string ("5"), in `unit`.
    var amount: String
    var unit: String
    /// The liquid it's in, in mL, as a decimal string ("2").
    var volumeML: String
    /// Entered per mL (a ready-made liquid) rather than mixed from a powder.
    var readyMade: Bool
    var mixedAt: Date
    var lot: String
    /// Show a note on Home at this many doses left; 0 = never.
    var noticeAtDoses: Int
    /// Set when a newer vial replaced it.
    var finishedAt: Date?
    var recordedAt: Date

    init(id: UUID = UUID(), compoundID: UUID, amount: String, unit: String, volumeML: String, readyMade: Bool,
         mixedAt: Date, lot: String = "", noticeAtDoses: Int = 0, finishedAt: Date? = nil, recordedAt: Date = Date()) {
        self.id = id; self.compoundID = compoundID; self.amount = amount; self.unit = unit; self.volumeML = volumeML
        self.readyMade = readyMade; self.mixedAt = mixedAt; self.lot = lot; self.noticeAtDoses = noticeAtDoses
        self.finishedAt = finishedAt; self.recordedAt = recordedAt
    }

    var strength: VialMath.Strength {
        VialMath.Strength(amount: BackupCodec.parseAmount(amount) ?? 0, unit: unit,
                          volumeML: BackupCodec.parseAmount(volumeML) ?? 0, readyMade: readyMade)
    }

    var backup: BackupFile.Vial {
        .init(id: id, compoundID: compoundID, amount: amount, unit: unit, volumeML: volumeML, readyMade: readyMade,
              mixedAt: mixedAt, lot: lot, noticeAtDoses: noticeAtDoses, finishedAt: finishedAt, recordedAt: recordedAt)
    }
}

@MainActor
enum VialStatus {
    static func current(_ compoundID: UUID, _ vials: [Vial]) -> Vial? {
        vials.filter { $0.compoundID == compoundID && $0.finishedAt == nil }.max { $0.mixedAt < $1.mixedAt }
    }

    static func result(_ vial: Vial, logs: [LogEvent], now: Date) -> VialMath.Result {
        let entries = logs.filter { $0.compound?.id == vial.compoundID && !$0.isSkip }
            .map { VialMath.Entry(amount: $0.amount, unit: $0.unit, takenAt: $0.eventTime) }
        return VialMath.count(vial.strength, mixedAt: vial.mixedAt, entries: entries, now: now)
    }

    /// Home's notes: vials whose chosen number of doses left is reached.
    /// Archived entries say nothing.
    static func notices(compounds: [Compound], vials: [Vial], logs: [LogEvent], now: Date) -> [(id: UUID, text: String)] {
        compounds.filter { !$0.isArchived }.compactMap { c in
            guard let v = current(c.id, vials), v.noticeAtDoses > 0,
                  let text = VialMath.notice(name: c.name, result(v, logs: logs, now: now), noticeAtDoses: v.noticeAtDoses)
            else { return nil }
            return (c.id, text)
        }
    }

    static func remove(for compoundID: UUID, in context: ModelContext) {
        for v in (try? context.fetch(FetchDescriptor<Vial>(predicate: #Predicate { $0.compoundID == compoundID }))) ?? [] {
            context.delete(v)
        }
    }

    static let noticeChoices = [0, 2, 3, 5, 7, 10]
    static func noticeLabel(_ d: Int) -> String { d == 0 ? "Never" : "\(d) doses left" }
}

// MARK: On the entry's screen

struct VialCard: View {
    let compound: Compound
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Query private var vials: [Vial]
    @Query private var logs: [LogEvent]
    @State private var sheet: VialSheetMode?

    var body: some View {
        let vial = VialStatus.current(compound.id, vials)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Vial").eyebrow()
                Spacer()
                Button { sheet = .new(previous: vial) } label: {
                    Label(vial == nil ? "Add a vial" : "New vial", systemImage: "plus")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
            if let vial {
                let r = VialStatus.result(vial, logs: logs, now: clock.now)
                Button { sheet = .edit(vial) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(VialMath.strengthLine(vial.strength))
                            .font(.headline).foregroundStyle(Theme.primaryText)
                        Text(mixedLine(vial)).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit this vial")
                VStack(alignment: .leading, spacing: 4) {
                    Text(VialMath.leftLine(r, mixedAt: vial.mixedAt, zone: .current))
                    if let doses = VialMath.dosesLine(r) {
                        Text(doses).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let line = VialMath.drawLine(compound.usualAmount, unit: compound.unit, vial.strength) {
                        Text(line).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let skipped = VialMath.notCountedLine(r) {
                        Text(skipped).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                Divider().overlay(Theme.hairline)
                HStack {
                    Text("Note on Home at").foregroundStyle(Theme.primaryText)
                    Spacer()
                    Picker("Note on Home at", selection: Binding(get: { vial.noticeAtDoses },
                                                                 set: { vial.noticeAtDoses = $0; try? context.save() })) {
                        ForEach(VialStatus.noticeChoices, id: \.self) { Text(VialStatus.noticeLabel($0)).tag($0) }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                }
            } else {
                Text("Enter what's in a vial and ALBERT counts it down from the doses you log, and shows each dose in mL and syringe units.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .albertCard()
        .sheet(item: $sheet) { mode in
            NavigationStack { VialSheet(compound: compound, mode: mode) }.warmText()
        }
    }

    private func mixedLine(_ v: Vial) -> String {
        let when = v.mixedAt.formatted(date: .abbreviated, time: .omitted)
        return [v.readyMade ? "Opened \(when)" : "Mixed \(when)", v.lot.isEmpty ? "" : "Lot \(v.lot)"]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

enum VialSheetMode: Identifiable {
    case new(previous: Vial?)
    case edit(Vial)
    var id: String {
        switch self {
        case .new: "new"
        case .edit(let v): v.id.uuidString
        }
    }
}

/// What's in a vial, as the person reads it off the label and their mixing.
struct VialSheet: View {
    let compound: Compound
    let mode: VialSheetMode
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @State private var readyMade = false
    @State private var amountText = ""
    @State private var unit = "mg"
    @State private var volumeText = ""
    @State private var mixedAt = Date()
    @State private var lot = ""
    @State private var noticeAt = 3
    @State private var loaded = false

    private func number(_ text: String) -> Decimal? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let d = try? Decimal(t, format: .number), d > 0 else { return nil }
        return d
    }

    /// The strength as entered so far, or nil until both numbers are in.
    private var strength: VialMath.Strength? {
        guard let a = number(amountText), let ml = number(volumeText) else { return nil }
        return readyMade ? .perML(a, unit: unit, volumeML: ml) : .init(amount: a, unit: unit, volumeML: ml)
    }

    private var editing: Vial? { if case .edit(let v) = mode { return v }; return nil }

    var body: some View {
        Form {
            Section {
                Picker("Kind", selection: $readyMade) {
                    Text("Powder I mixed").tag(false)
                    Text("Ready-made liquid").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                HStack {
                    Text(readyMade ? "Strength" : "In the vial")
                    Spacer()
                    TextField(readyMade ? "200" : "5", text: $amountText).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).font(.body.monospacedDigit()).frame(maxWidth: 90)
                    Menu {
                        Picker("Unit", selection: $unit) {
                            ForEach(VialMath.vialUnits, id: \.self) { Text($0) }
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text(readyMade ? "\(unit) per mL" : unit)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .foregroundStyle(Theme.accent)
                    }
                    .accessibilityLabel("Unit, \(unit)")
                }
                HStack {
                    Text(readyMade ? "Liquid in the vial" : "Water added")
                    Spacer()
                    TextField(readyMade ? "10" : "2", text: $volumeText).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).font(.body.monospacedDigit()).frame(maxWidth: 90)
                    Text("mL").foregroundStyle(.secondary)
                }
                DatePicker(readyMade ? "Opened" : "Mixed", selection: $mixedAt, in: ...clock.now,
                           displayedComponents: [.date, .hourAndMinute])
                TextField("Lot (optional)", text: $lot)
            } footer: {
                Text(readyMade
                     ? "As printed on the label: how much per mL, and how many mL the vial holds."
                     : "As on the label, and as you mixed it: what the vial holds, and the water you added.")
            }
            if let strength {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(VialMath.strengthLine(strength))
                        if let line = VialMath.drawLine(compound.usualAmount, unit: compound.unit, strength) {
                            Text(line).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } header: {
                    Text("Check before saving")
                } footer: {
                    Text("Worked out only from the numbers above. Every dose screen will show it this way, so check it against your vial's label.")
                }
            }
            Section {
                Picker("Note on Home at", selection: $noticeAt) {
                    ForEach(VialStatus.noticeChoices, id: \.self) { Text(VialStatus.noticeLabel($0)).tag($0) }
                }
            } footer: {
                Text("Shown on Home once the vial holds this many doses at your last logged dose.")
            }
            if editing == nil, case .new(let previous?) = mode {
                Section {} footer: {
                    Text("Saving starts the count again from this vial. The vial from \(previous.mixedAt.formatted(date: .abbreviated, time: .omitted)) is kept as finished.")
                }
            }
        }
        .albertList()
        .navigationTitle(editing != nil ? "Edit vial" : "New vial")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.sheetPrimaryAction().disabled(strength == nil)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        mixedAt = clock.now
        let compoundUnit = UnitText.display(compound.unit)
        unit = VialMath.isVialUnit(compoundUnit) ? compoundUnit : "mg"
        let from: Vial?
        switch mode {
        case .edit(let v): from = v
        case .new(let previous): from = previous
        }
        guard let from else { return }
        readyMade = from.readyMade
        unit = from.unit
        let s = from.strength
        amountText = (from.readyMade ? s.perML : s.amount).plain
        volumeText = s.volumeML.plain
        noticeAt = from.noticeAtDoses
        if case .edit(let v) = mode { mixedAt = v.mixedAt; lot = v.lot }
    }

    private func save() {
        guard let s = strength else { return }
        let amount = BackupCodec.formatAmount(s.amount)
        let volume = BackupCodec.formatAmount(s.volumeML)
        let lotText = lot.trimmingCharacters(in: .whitespacesAndNewlines)
        let when = min(mixedAt, clock.now)
        switch mode {
        case .edit(let v):
            v.amount = amount; v.unit = unit; v.volumeML = volume; v.readyMade = readyMade
            v.mixedAt = when; v.lot = lotText; v.noticeAtDoses = noticeAt
        case .new(let previous):
            previous?.finishedAt = clock.now
            context.insert(Vial(compoundID: compound.id, amount: amount, unit: unit, volumeML: volume, readyMade: readyMade,
                                mixedAt: when, lot: lotText, noticeAtDoses: noticeAt, recordedAt: clock.now))
        }
        try? context.save()
        dismiss()
    }
}

// MARK: On Home

/// Under the week strip: vials at the number of doses the person chose.
struct VialNoticesLine: View {
    let compounds: [Compound]
    @Environment(AppClock.self) private var clock
    @Query private var vials: [Vial]
    @Query private var logs: [LogEvent]

    var body: some View {
        let notes = VialStatus.notices(compounds: compounds, vials: vials, logs: logs, now: clock.now)
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(notes, id: \.id) { n in
                    Label(n.text, systemImage: "testtube.2")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .labelStyle(.titleAndIcon)
                }
            }
        }
    }
}
