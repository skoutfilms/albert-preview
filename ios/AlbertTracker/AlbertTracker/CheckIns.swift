import AlbertCore
import SwiftData
import SwiftUI

enum CheckInOptions {
    static let feelings = ["Great", "Good", "Okay", "Rough"]
    static let levels = ["Low", "Usual", "High"]
}

extension CheckIn {
    var day: LocalDay? { LocalDay(key: dayKey) }

    /// "Feeling good · energy usual · appetite low"
    var summary: String {
        var parts = feeling.isEmpty ? [] : ["Feeling \(feeling.lowercased())"]
        if !energy.isEmpty { parts.append("energy \(energy.lowercased())") }
        if !appetite.isEmpty { parts.append("appetite \(appetite.lowercased())") }
        return parts.isEmpty ? "Noted" : parts.joined(separator: " · ")
    }
}

struct CheckInDay: Identifiable {
    let key: String
    var id: String { key }
}

/// A check-in shown beside other records. Worded as something the person
/// logged, never as a finding.
struct CheckInObservation: View {
    let checkIn: CheckIn
    var detail: OutcomeDetail? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label("You noted", systemImage: "pencil.line")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(checkIn.summary).font(.subheadline)
            if let detail, !detail.isEmpty {
                Text(detail.summary.prefix(1).uppercased() + detail.summary.dropFirst()).font(.subheadline)
            }
            if !checkIn.note.isEmpty {
                Text("“\(checkIn.note)”").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The quick daily check-in on the Doses tab. One tap saves it.
struct CheckInCard: View {
    var onHistory: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Query(sort: \CheckIn.dayKey, order: .reverse) private var checkIns: [CheckIn]
    @State private var editing: CheckInDay?

    private var today: LocalDay { LocalDay(clock.now, in: .current) }
    private var todayEntry: CheckIn? { checkIns.first { $0.dayKey == today.description } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("How'd today go?").font(Theme.display(.title3))
                Text("How are you feeling? One tap is enough.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                ForEach(CheckInOptions.feelings, id: \.self) { feeling in
                    let on = todayEntry?.feeling == feeling
                    Button { save(feeling) } label: {
                        Text(feeling)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(on ? Theme.onAccent : Theme.primaryText)
                            .background(on ? Theme.accent : Theme.well,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            if let entry = todayEntry {
                HStack(alignment: .firstTextBaseline) {
                    Label("Saved · \(entry.summary)", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Add detail") { editing = CheckInDay(key: entry.dayKey) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                }
            }

            Divider().overlay(Theme.hairline)

            HStack(spacing: 0) {
                ForEach((0..<7).reversed(), id: \.self) { back in
                    let day = today.adding(days: -back)
                    let entry = checkIns.first { $0.dayKey == day.description }
                    Button {
                        if entry != nil { editing = CheckInDay(key: day.description) }
                    } label: {
                        VStack(spacing: 6) {
                            Text(back == 0 ? "Today" : weekdayLetter(day))
                                .font(.caption2).foregroundStyle(.secondary)
                            Circle()
                                .fill(entry == nil ? Color.clear : Theme.accent)
                                .overlay(Circle().strokeBorder(entry == nil ? Theme.hairline : Theme.accent, lineWidth: 1.5))
                                .frame(width: 16, height: 16)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .disabled(entry == nil)
                    .accessibilityLabel("\(day.shortDisplay), \(entry.map { $0.summary } ?? "no check-in")")
                }
            }

            Button(action: onHistory) {
                HStack(spacing: 4) {
                    Text("View check-in history")
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Theme.accent)
        }
        .albertCard()
        .sheet(item: $editing) { CheckInSheet(dayKey: $0.key) }
    }

    private func weekdayLetter(_ day: LocalDay) -> String {
        Calendar(identifier: .gregorian).veryShortWeekdaySymbols[day.weekday - 1]
    }

    private func save(_ feeling: String) {
        if let entry = todayEntry {
            entry.feeling = feeling
            entry.updatedAt = Date()
        } else {
            context.insert(CheckIn(dayKey: today.description, feeling: feeling))
        }
        try? context.save()
    }
}

/// Read or edit one day's check-in. Only the feeling is required.
struct CheckInSheet: View {
    let dayKey: String

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var checkIns: [CheckIn]
    @Query private var details: [OutcomeDetail]

    @State private var feeling = ""
    @State private var energy = ""
    @State private var appetite = ""
    @State private var note = ""
    @State private var sleepHours = ""
    @State private var sleepQuality = ""
    @State private var noted = ""
    @State private var loaded = false

    private var existing: CheckIn? { checkIns.first { $0.dayKey == dayKey } }
    private var existingDetail: OutcomeDetail? { details.first { $0.dayKey == dayKey } }
    private var hoursValid: Bool { sleepHours.trimmingCharacters(in: .whitespaces).isEmpty || Outcomes.hours(sleepHours) != nil }
    /// Any one thing is enough; nothing is required.
    private var hasAnything: Bool {
        !feeling.isEmpty || !energy.isEmpty || !appetite.isEmpty || !sleepQuality.isEmpty
            || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !sleepHours.trimmingCharacters(in: .whitespaces).isEmpty || !Outcomes.tags(in: noted).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("How are you feeling?") {
                    Picker("Feeling", selection: $feeling) {
                        ForEach(CheckInOptions.feelings, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Optional") {
                    levelPicker("Energy", $energy)
                    levelPicker("Appetite", $appetite)
                    TextField("A short note", text: $note, axis: .vertical).lineLimit(1...4)
                }
                Section {
                    HStack {
                        Text("Hours slept")
                        Spacer()
                        TextField("Not set", text: $sleepHours)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                            .accessibilityLabel("Hours slept")
                    }
                    Picker("How the night was", selection: $sleepQuality) {
                        Text("Not set").tag("")
                        ForEach(Outcomes.sleepQualities, id: \.self) { Text($0).tag($0) }
                    }
                } header: {
                    Text("Sleep · optional")
                } footer: {
                    if !hoursValid { Text("Hours slept needs a number from 0 to 24.") }
                }
                Section {
                    FlowTags(tags: Outcomes.noticedTags, isOn: { Outcomes.has($0, in: noted) }) {
                        noted = Outcomes.toggling($0, in: noted)
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                    TextField("In your own words", text: $noted, axis: .vertical).lineLimit(1...3)
                } header: {
                    Text("Anything you noticed · optional")
                } footer: {
                    Text("Kept exactly as you write it, beside that day's doses. ALBERT never rates a day or connects it to anything you take.")
                }
                if let existing {
                    Section {
                        Button("Delete check-in", role: .destructive) {
                            context.delete(existing)
                            if let d = existingDetail { context.delete(d) }
                            try? context.save()
                            dismiss()
                        }
                    } footer: {
                        Text("Last saved \(existing.updatedAt.formatted(date: .abbreviated, time: .shortened)).")
                    }
                }
            }
            .albertList()
            .navigationTitle(LocalDay(key: dayKey)?.display ?? "Check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Log it" : "Save") { save() }
                        .sheetPrimaryAction()
                        .disabled(!hasAnything || !hoursValid)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let existing {
                    feeling = existing.feeling
                    energy = existing.energy
                    appetite = existing.appetite
                    note = existing.note
                }
                if let d = existingDetail {
                    sleepHours = d.sleepHours; sleepQuality = d.sleepQuality; noted = d.noted
                }
            }
        }
    }

    private func levelPicker(_ title: String, _ selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("Not set").tag("")
            ForEach(CheckInOptions.levels, id: \.self) { Text($0).tag($0) }
        }
    }

    private func save() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing {
            existing.feeling = feeling
            existing.energy = energy
            existing.appetite = appetite
            existing.note = trimmed
            existing.updatedAt = Date()
        } else {
            context.insert(CheckIn(dayKey: dayKey, feeling: feeling, energy: energy, appetite: appetite, note: trimmed))
        }
        let hours = Outcomes.hours(sleepHours).map { BackupCodec.formatAmount(Decimal($0)) } ?? ""
        let words = Outcomes.tags(in: noted).joined(separator: ", ")
        if let d = existingDetail {
            if hours.isEmpty && sleepQuality.isEmpty && words.isEmpty {
                context.delete(d)
            } else if d.sleepHours != hours || d.sleepQuality != sleepQuality || d.noted != words {
                d.sleepHours = hours; d.sleepQuality = sleepQuality; d.noted = words; d.updatedAt = Date()
            }
        } else if !(hours.isEmpty && sleepQuality.isEmpty && words.isEmpty) {
            context.insert(OutcomeDetail(dayKey: dayKey, sleepHours: hours, sleepQuality: sleepQuality, noted: words))
        }
        try? context.save()
        dismiss()
    }
}

struct CheckInHistoryView: View {
    @Query(sort: \CheckIn.dayKey, order: .reverse) private var checkIns: [CheckIn]
    @Query private var details: [OutcomeDetail]
    @State private var editing: CheckInDay?

    var body: some View {
        let byDay = Dictionary(details.map { ($0.dayKey, $0) }, uniquingKeysWith: { a, _ in a })
        List {
            if !checkIns.isEmpty {
                Section {
                    NavigationLink { OutcomesView() } label: {
                        Label("See them next to your doses", systemImage: "chart.dots.scatter")
                    }
                }
            }
            ForEach(checkIns) { checkIn in
                Button { editing = CheckInDay(key: checkIn.dayKey) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(checkIn.day?.display ?? checkIn.dayKey).font(.headline)
                        Text(checkIn.summary).font(.subheadline)
                        if let d = byDay[checkIn.dayKey], !d.isEmpty {
                            Text(d.summary.prefix(1).uppercased() + d.summary.dropFirst()).font(.subheadline)
                        }
                        if !checkIn.note.isEmpty {
                            Text("“\(checkIn.note)”").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Open check-in")
            }
        }
        .albertList()
        .overlay {
            if checkIns.isEmpty {
                ContentUnavailableView("No check-ins yet", systemImage: "hand.tap",
                                       description: Text("Tap how you feel on the Protocols tab. One tap saves it."))
            }
        }
        .navigationTitle("Check-In History")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { CheckInSheet(dayKey: $0.key) }
    }
}

/// Tappable words that wrap onto as many lines as they need.
struct FlowTags: View {
    let tags: [String]
    let isOn: (String) -> Bool
    let toggle: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags, id: \.self) { tag in
                let on = isOn(tag)
                Button { toggle(tag) } label: {
                    Text(tag)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .foregroundStyle(on ? Theme.onAccent : Theme.primaryText)
                        .background(on ? Theme.accent : Theme.well, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y),
                                           proposal: ProposedViewSize(item.size))
            }
        }
    }

    private struct Row { var y: CGFloat; var height: CGFloat; var width: CGFloat; var items: [(index: Int, x: CGFloat, size: CGSize)] }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row(y: 0, height: 0, width: 0, items: [])
        for (i, sub) in subviews.enumerated() {
            let size = sub.sizeThatFits(ProposedViewSize(width: width, height: nil))
            let x = current.items.isEmpty ? 0 : current.width + spacing
            if !current.items.isEmpty && x + size.width > width {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing, height: 0, width: 0, items: [])
                current.items.append((i, 0, size)); current.width = size.width; current.height = size.height
            } else {
                current.items.append((i, x, size)); current.width = x + size.width
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
