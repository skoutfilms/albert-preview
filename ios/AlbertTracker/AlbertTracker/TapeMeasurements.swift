import AlbertCore
import Charts
import SwiftData
import SwiftUI

// Tape measurements: the distance around a body part, as the person measured
// and typed it. Any part, inches or centimetres, any date. Optional and calm:
// no targets, no ratios, nothing said about a number.

struct TapeMeasurementsView: View {
    @Query(sort: \GirthEntry.takenAt, order: .reverse) private var entries: [GirthEntry]
    @AppStorage("girth.unit") private var unit = "in"
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var adding: GirthTarget?

    var body: some View {
        let tiles = Girths.tiles(entries.map(\.reading), unit: unit)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Measurements you took with a tape, by body part. Each is the number you entered, with its date. Optional, whenever you like.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !entries.isEmpty {
                    Picker("Show in", selection: $unit) {
                        Text("Inches").tag("in")
                        Text("Centimetres").tag("cm")
                    }
                    .pickerStyle(.segmented)
                }

                if tiles.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No measurements yet").font(Theme.display(.title3))
                        Text("Waist, chest, an arm, a thigh: any part you want to keep track of.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Add a measurement") { adding = GirthTarget() }.buttonStyle(QuietCapsule())
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                        .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                } else {
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        let columns = typeSize.isAccessibilitySize ? 1 : 2
                        ForEach(Array(stride(from: 0, to: tiles.count, by: columns)), id: \.self) { i in
                            GridRow {
                                ForEach(tiles[i..<min(i + columns, tiles.count)]) { tile in
                                    NavigationLink { GirthHistoryView(part: tile.part) } label: {
                                        GirthTileView(tile: tile, unit: unit)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if columns == 2 && i + 1 >= tiles.count { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.canvas)
        .navigationTitle("Tape measurements")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { adding = GirthTarget() } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add a measurement")
        }
        .sheet(item: $adding) { GirthEntrySheet(target: $0) }
    }
}

struct GirthTarget: Identifiable {
    let id = UUID()
    var editing: GirthEntry? = nil
    var part: String = ""
}

private struct GirthTileView: View {
    let tile: GirthTile
    let unit: String

    var body: some View {
        let shown = Girths.convert(tile.latest.value, from: tile.latest.unit, to: unit)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "ruler")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.popBlue)
                    .frame(width: 28, height: 28)
                    .background(Theme.popBlue.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text(tile.part).font(.subheadline.weight(.semibold)).lineLimit(2)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Girths.plain(shown)).font(Theme.display(.title)).monospacedDigit()
                Text(unit).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(tile.latest.date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
            if let change = tile.change, let first = tile.first {
                Text("\(Girths.changeText(change, unit: unit)) since \(first.date.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("\(tile.count) \(tile.count == 1 ? "entry" : "entries") · entered by hand")
                .font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens every entry for this part")
    }
}

/// Every entry for one part: a line when there are at least two, then the list.
struct GirthHistoryView: View {
    let part: String
    @Query(sort: \GirthEntry.takenAt, order: .reverse) private var entries: [GirthEntry]
    @AppStorage("girth.unit") private var unit = "in"
    @State private var target: GirthTarget?

    var body: some View {
        let mine = entries.filter { $0.part.caseInsensitiveCompare(part) == .orderedSame }
        List {
            if mine.count >= 2 {
                Section {
                    Chart(mine) { e in
                        let v = NSDecimalNumber(decimal: Girths.convert(e.value, from: e.unit, to: unit)).doubleValue
                        LineMark(x: .value("Date", e.takenAt), y: .value(unit, v)).foregroundStyle(Theme.popBlue)
                        PointMark(x: .value("Date", e.takenAt), y: .value(unit, v)).foregroundStyle(Theme.popBlue)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxisLabel(unit)
                    .frame(height: 170)
                    .padding(.vertical, 6)
                    .accessibilityLabel("\(part), \(mine.count) entries over time")
                }
            }
            Section {
                ForEach(mine) { e in
                    Button { target = GirthTarget(editing: e) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(Girths.plain(e.value)) \(e.unit)").font(.headline).monospacedDigit()
                                if e.unit != unit {
                                    Text("(\(Girths.plain(Girths.convert(e.value, from: e.unit, to: unit))) \(unit))")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(e.takenAt.formatted(date: .abbreviated, time: .omitted))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            if !e.note.isEmpty { Text(e.note).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit this entry")
                }
            } footer: {
                Text("Entered by hand, shown as you typed them. Tap one to correct or remove it.")
            }
        }
        .albertList()
        .navigationTitle(part)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { target = GirthTarget(part: part) } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add a \(part) measurement")
        }
        .sheet(item: $target) { GirthEntrySheet(target: $0) }
    }
}

/// Add or correct one tape measurement. Any date up to today.
struct GirthEntrySheet: View {
    let target: GirthTarget

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var entries: [GirthEntry]
    @AppStorage("girth.unit") private var preferredUnit = "in"

    @State private var part = ""
    @State private var valueText = ""
    @State private var unit = "in"
    @State private var date = Date()
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false
    @FocusState private var valueFocused: Bool

    private var value: Decimal? {
        guard let d = try? Decimal(valueText, format: .number), d > 0 else { return nil }
        return d
    }
    private var cleanPart: String { Girths.cleanPart(part) }
    /// Parts already used come first, then the common ones.
    private var suggestions: [String] {
        var seen = Set<String>(), out: [String] = []
        for p in entries.sorted(by: { $0.takenAt > $1.takenAt }).map(\.part) + Girths.commonParts
        where seen.insert(p.lowercased()).inserted { out.append(p) }
        return out
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Body part, as you call it", text: $part).textInputAutocapitalization(.sentences)
                    FlowTags(tags: Array(suggestions.prefix(12)),
                             isOn: { $0.caseInsensitiveCompare(cleanPart) == .orderedSame }) { part = $0 }
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                } header: { Text("Where") }
                Section {
                    HStack {
                        Text("Measurement")
                        Spacer()
                        TextField("0", text: $valueText)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 100)
                            .accessibilityLabel("Measurement")
                            .focused($valueFocused)
                        Picker("Unit", selection: $unit) {
                            ForEach(Girths.units, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                    }
                    // The whole row is the target, not just the digits.
                    .contentShape(Rectangle())
                    .onTapGesture { valueFocused = true }
                    DatePicker("Date", selection: $date, in: ...clock.now, displayedComponents: .date)
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...3)
                } footer: {
                    Text("Kept exactly as entered. You can correct or remove it at any time.")
                }
                if target.editing != nil {
                    Section { Button("Delete this entry", role: .destructive) { confirmDelete = true } }
                }
            }
            .albertList()
            .navigationTitle(target.editing == nil ? "Add a measurement" : "Edit measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(target.editing == nil ? "Log it" : "Save") { save() }
                        .sheetPrimaryAction()
                        .disabled(value == nil || cleanPart.isEmpty)
                }
            }
            .confirmationDialog("Delete this measurement?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let e = target.editing { context.delete(e); try? context.save() }
                    dismiss()
                }
            } message: { Text("It is removed from this iPhone. This cannot be undone.") }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                date = clock.now
                unit = preferredUnit
                part = target.part
                if let e = target.editing {
                    part = e.part; valueText = Girths.plain(e.value); unit = e.unit; date = e.takenAt; note = e.note
                }
            }
        }
    }

    private func save() {
        guard let value else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = target.editing {
            e.part = cleanPart; e.value = value; e.unit = unit; e.takenAt = date; e.note = trimmed
        } else {
            context.insert(GirthEntry(part: cleanPart, value: value, unit: unit, takenAt: date, recordedAt: Date(), note: trimmed))
            preferredUnit = unit
        }
        try? context.save()
        dismiss()
    }
}

/// On Progress: the ways in to tape measurements and to how the days went.
struct MoreRecordsEntry: View {
    @Query private var girths: [GirthEntry]
    @Query private var checkIns: [CheckIn]

    var body: some View {
        Section {
            NavigationLink { TapeMeasurementsView() } label: {
                row("ruler", Theme.popBlue, "Tape measurements",
                    girths.isEmpty ? "Waist, chest, arms: any part, in or cm." : "\(Set(girths.map { $0.part.lowercased() }).count) body parts · \(girths.count) entries")
            }
            NavigationLink { OutcomesView() } label: {
                row("moon.zzz", Theme.popPurple, "How you felt",
                    checkIns.isEmpty ? "Feeling, energy, sleep and what you noticed, next to your doses."
                    : "\(checkIns.count) days noted, shown next to your doses.")
            }
            BodyNotesEntryRow()
        }
    }

    private func row(_ icon: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold)).foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
