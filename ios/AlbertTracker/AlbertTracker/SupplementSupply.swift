import AlbertCore
import SwiftData
import SwiftUI

// Pausing one supplement or medication (out of it until the next order), and
// counting a bottle down from the person's own entries. Both sit beside the
// item in their own tables; nothing about the item or its history changes.

/// One pause on an item: from a day until it is resumed.
@Model
final class SupplementPause {
    @Attribute(.unique) var id: UUID
    var itemID: UUID
    /// The local day it was paused ("2026-12-09").
    var fromDay: String
    /// The local day it was resumed, or nil while paused.
    var untilDay: String?
    var note: String
    var recordedAt: Date

    init(id: UUID = UUID(), itemID: UUID, fromDay: String, untilDay: String? = nil, note: String = "", recordedAt: Date = Date()) {
        self.id = id; self.itemID = itemID; self.fromDay = fromDay; self.untilDay = untilDay
        self.note = note; self.recordedAt = recordedAt
    }

    var period: SupplementPausePeriod? {
        guard let from = LocalDay(key: fromDay) else { return nil }
        return SupplementPausePeriod(from: from, until: untilDay.flatMap { LocalDay(key: $0) })
    }
    var backup: BackupFile.SupplementPause {
        .init(id: id, itemID: itemID, fromDay: fromDay, untilDay: untilDay, note: note, recordedAt: recordedAt)
    }
}

/// A bottle (box, pack) the person opened, counted down from their entries.
@Model
final class SupplementSupply {
    @Attribute(.unique) var id: UUID
    var itemID: UUID
    /// What it held, as a decimal string ("90").
    var held: String
    var unit: String
    var openedAt: Date
    /// Show a note on Home at this many days left by the logged pace; 0 = never.
    var noticeAtDays: Int
    /// Set when a newer bottle replaced it.
    var finishedAt: Date?

    init(id: UUID = UUID(), itemID: UUID, held: String, unit: String, openedAt: Date, noticeAtDays: Int = 0, finishedAt: Date? = nil) {
        self.id = id; self.itemID = itemID; self.held = held; self.unit = unit; self.openedAt = openedAt
        self.noticeAtDays = noticeAtDays; self.finishedAt = finishedAt
    }

    var heldAmount: Decimal { BackupCodec.parseAmount(held) ?? 0 }
    var backup: BackupFile.SupplementSupply {
        .init(id: id, itemID: itemID, held: held, unit: unit, openedAt: openedAt, noticeAtDays: noticeAtDays, finishedAt: finishedAt)
    }
}

@MainActor
enum SupplementPauses {
    /// Items paused on `day`.
    static func paused(on day: LocalDay, _ pauses: [SupplementPause]) -> Set<UUID> {
        Set(pauses.filter { $0.period?.covers(day) ?? false }.map(\.itemID))
    }

    /// The pause still open for an item, if any.
    static func open(_ itemID: UUID, _ pauses: [SupplementPause]) -> SupplementPause? {
        pauses.filter { $0.itemID == itemID && $0.untilDay == nil }.max { $0.recordedAt < $1.recordedAt }
    }

    static func pause(_ item: SupplementItem, note: String, context: ModelContext, now: Date) {
        context.insert(SupplementPause(itemID: item.id, fromDay: LocalDay(now, in: .current).description,
                                       note: note.trimmingCharacters(in: .whitespacesAndNewlines), recordedAt: now))
        try? context.save()
    }

    /// Ends the pause today: the item is due again from today.
    static func resume(_ pause: SupplementPause, context: ModelContext, now: Date) {
        let today = LocalDay(now, in: .current).description
        // Paused and resumed the same day: nothing was paused, so nothing is kept.
        if pause.fromDay == today { context.delete(pause) } else { pause.untilDay = today }
        try? context.save()
    }
}

@MainActor
enum SupplyStatus {
    static func current(_ itemID: UUID, _ supplies: [SupplementSupply]) -> SupplementSupply? {
        supplies.filter { $0.itemID == itemID && $0.finishedAt == nil }.max { $0.openedAt < $1.openedAt }
    }

    static func result(_ supply: SupplementSupply, logs: [SupplementLog], now: Date) -> SupplyCount.Result {
        let entries = logs.filter { $0.itemID == supply.itemID }.map {
            SupplyCount.Entry(amount: BackupCodec.parseAmount($0.amountText), unit: $0.unit, takenAt: $0.takenAt)
        }
        return SupplyCount.count(held: supply.heldAmount, unit: supply.unit, openedAt: supply.openedAt,
                                 entries: entries, now: now, zone: .current)
    }

    /// Home's notes: the bottles whose chosen number of days left is reached.
    /// Paused and archived items say nothing.
    static func notices(items: [SupplementItem], supplies: [SupplementSupply], pausedToday: Set<UUID>,
                        logs: [SupplementLog], now: Date) -> [(id: UUID, text: String)] {
        items.filter { $0.archivedAt == nil && !pausedToday.contains($0.id) }.compactMap { item in
            guard let s = current(item.id, supplies), s.noticeAtDays > 0,
                  let text = SupplyCount.notice(name: item.name, result(s, logs: logs, now: now), noticeAtDays: s.noticeAtDays)
            else { return nil }
            return (item.id, text)
        }
    }
}

// MARK: On the item's screen

/// Pause and Bottle, in the item's edit screen.
struct SupplementPauseSupplySections: View {
    let item: SupplementItem
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Query private var pauses: [SupplementPause]
    @Query private var supplies: [SupplementSupply]
    @Query private var logs: [SupplementLog]
    @State private var pausing = false
    @State private var pauseNote = "Out of it"
    @State private var addingBottle = false

    static let noticeChoices = [0, 3, 5, 7, 10, 14]

    var body: some View {
        let open = SupplementPauses.open(item.id, pauses)
        Section {
            if let open {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Paused since \(LocalDay(key: open.fromDay)?.display ?? open.fromDay)")
                    if !open.note.isEmpty { Text(open.note).font(.subheadline).foregroundStyle(.secondary) }
                }
                Button("Resume from today") { SupplementPauses.resume(open, context: context, now: clock.now) }
                    .foregroundStyle(Theme.accent)
            } else {
                Button("Pause") { pauseNote = "Out of it"; pausing = true }
                    .foregroundStyle(Theme.accent)
                    .alert("Pause \(item.name)?", isPresented: $pausing) {
                        TextField("Note (optional)", text: $pauseNote)
                        Button("Cancel", role: .cancel) {}
                        Button("Pause") { SupplementPauses.pause(item, note: pauseNote, context: context, now: clock.now) }
                    } message: {
                        Text("From today until you resume it.")
                    }
            }
        } header: {
            Text("Pause")
        } footer: {
            Text("While paused it isn't due on Home, and paused days are never counted as skipped or not recorded. You can still log it. Resume when you have it again.")
        }

        let supply = SupplyStatus.current(item.id, supplies)
        Section {
            if let supply {
                let r = SupplyStatus.result(supply, logs: logs, now: clock.now)
                VStack(alignment: .leading, spacing: 4) {
                    Text(SupplyCount.leftLine(r, openedAt: supply.openedAt, zone: .current))
                    if let pace = SupplyCount.paceLine(r) { Text(pace).font(.subheadline).foregroundStyle(.secondary) }
                    if let skipped = SupplyCount.notCountedLine(r) { Text(skipped).font(.caption).foregroundStyle(.secondary) }
                }
                .accessibilityElement(children: .combine)
                Picker("Note on Home at", selection: Binding(get: { supply.noticeAtDays },
                                                             set: { supply.noticeAtDays = $0; try? context.save() })) {
                    ForEach(Self.noticeChoices, id: \.self) { d in
                        Text(d == 0 ? "Never" : "\(d) days left").tag(d)
                    }
                }
            }
            Button(supply == nil ? "Add a bottle" : "New bottle") { addingBottle = true }
                .foregroundStyle(Theme.accent)
                .sheet(isPresented: $addingBottle) {
                    NavigationStack { BottleSheet(item: item, previous: supply) }.warmText()
                }
        } header: {
            Text("Bottle")
        } footer: {
            Text("ALBERT counts down from what the bottle held and what you've logged since you opened it. It's arithmetic from your entries, never a suggestion. If a count is off, start a new bottle with what's actually left.")
        }
    }
}

/// What a new bottle held, in the unit the item is logged in.
struct BottleSheet: View {
    let item: SupplementItem
    let previous: SupplementSupply?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @State private var held = ""
    @State private var unit = ""
    @State private var opened = Date()
    @State private var noticeAt = 7
    @State private var loaded = false

    private var amount: Decimal? {
        let t = held.trimmingCharacters(in: .whitespaces)
        guard let d = try? Decimal(t, format: .number), d > 0 else { return nil }
        return d
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("It holds")
                    Spacer()
                    TextField("90", text: $held).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    TextField("Unit", text: $unit).multilineTextAlignment(.trailing).frame(maxWidth: 100)
                }
                DatePicker("Opened", selection: $opened, in: ...clock.now, displayedComponents: [.date, .hourAndMinute])
            } footer: {
                Text("Use the unit you log \(item.name) in (for example capsules), so each entry counts against the bottle. To correct a count, enter what's actually left and open it now.")
            }
            Section {
                Picker("Note on Home at", selection: $noticeAt) {
                    ForEach(SupplementPauseSupplySections.noticeChoices, id: \.self) { d in
                        Text(d == 0 ? "Never" : "\(d) days left").tag(d)
                    }
                }
            } footer: {
                Text("Shown on Home once the bottle would last this many days at the pace you've logged.")
            }
        }
        .albertList()
        .navigationTitle(previous == nil ? "Add a bottle" : "New bottle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.sheetPrimaryAction()
                    .disabled(amount == nil || unit.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            opened = clock.now
            unit = previous?.unit ?? item.unit
            noticeAt = previous?.noticeAtDays ?? 7
        }
    }

    private func save() {
        guard let amount else { return }
        previous?.finishedAt = clock.now
        context.insert(SupplementSupply(itemID: item.id, held: BackupCodec.formatAmount(amount),
                                        unit: unit.trimmingCharacters(in: .whitespaces), openedAt: min(opened, clock.now),
                                        noticeAtDays: noticeAt))
        try? context.save()
        dismiss()
    }
}

/// On Home's routine card: paused items, each with Resume.
struct PausedItemsLine: View {
    let items: [SupplementItem]
    let pauses: [SupplementPause]
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock

    var body: some View {
        let paused = items.compactMap { i in SupplementPauses.open(i.id, pauses).map { (i, $0) } }
        if !paused.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Paused").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(paused, id: \.0.id) { item, pause in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text("Since \(LocalDay(key: pause.fromDay)?.display ?? pause.fromDay)\(pause.note.isEmpty ? "" : " · \(pause.note)")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        BuyAgainButton(item: item, compact: true)
                            .font(.subheadline.weight(.semibold))
                            .padding(.trailing, 12)
                        Button("Resume") { SupplementPauses.resume(pause, context: context, now: clock.now) }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                            .accessibilityLabel("Resume \(item.name)")
                    }
                }
            }
        }
    }
}

// MARK: Where I buy it

/// The person's own link to where they buy an item. Kept like a note: ALBERT
/// never picks a store, adds a link of its own or says when to buy.
@Model
final class SupplementLink {
    @Attribute(.unique) var id: UUID
    var itemID: UUID
    var url: String
    var label: String
    var updatedAt: Date

    init(id: UUID = UUID(), itemID: UUID, url: String, label: String = "", updatedAt: Date = Date()) {
        self.id = id; self.itemID = itemID; self.url = url; self.label = label; self.updatedAt = updatedAt
    }

    var link: URL? { BuyLink.normalize(url) }
    var backup: BackupFile.SupplementLink {
        .init(id: id, itemID: itemID, url: url, label: label, updatedAt: updatedAt)
    }
}

@MainActor
enum SupplementLinks {
    static func current(_ itemID: UUID, _ links: [SupplementLink]) -> SupplementLink? {
        links.filter { $0.itemID == itemID && $0.link != nil }.max { $0.updatedAt < $1.updatedAt }
    }

    static func remove(for itemID: UUID, in context: ModelContext) {
        for l in (try? context.fetch(FetchDescriptor<SupplementLink>(predicate: #Predicate { $0.itemID == itemID }))) ?? [] {
            context.delete(l)
        }
    }
}

/// "Buy again · Example Shop": opens the person's own link in Safari. Shows
/// nothing when the item has no link.
struct BuyAgainButton: View {
    let item: SupplementItem
    var compact = false
    @Query private var links: [SupplementLink]
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let saved = SupplementLinks.current(item.id, links), let url = saved.link {
            Button {
                openURL(url)
            } label: {
                if compact {
                    Label("Buy again", systemImage: "arrow.up.right.square")
                } else {
                    Label(BuyLink.title(label: saved.label, url: url), systemImage: "arrow.up.right.square")
                }
            }
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("Open your link for \(item.name), \(saved.label.isEmpty ? BuyLink.site(url) : saved.label)")
            .accessibilityHint("Opens in Safari")
        }
    }
}

/// On the item's edit screen: the link, with Edit.
struct BuyLinkSection: View {
    let item: SupplementItem
    @Query private var links: [SupplementLink]
    @State private var editing = false

    var body: some View {
        let saved = SupplementLinks.current(item.id, links)
        Section {
            if let saved, let url = saved.link {
                VStack(alignment: .leading, spacing: 2) {
                    Text(saved.label.isEmpty ? BuyLink.site(url) : saved.label)
                    Text(url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .accessibilityElement(children: .combine)
                BuyAgainButton(item: item)
            }
            Button(saved == nil ? "Add your link" : "Edit link") { editing = true }
                .foregroundStyle(Theme.accent)
                .sheet(isPresented: $editing) {
                    NavigationStack { BuyLinkSheet(item: item, saved: saved) }.warmText()
                }
        } header: {
            Text("Where I buy it")
        } footer: {
            Text("Your own link, such as your reorder page. It shows beside Pause and the bottle count, and opens in Safari. ALBERT never adds or suggests a store.")
        }
    }
}

struct BuyLinkSheet: View {
    let item: SupplementItem
    let saved: SupplementLink?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @State private var urlText = ""
    @State private var label = ""
    @State private var loaded = false

    private var url: URL? { BuyLink.normalize(urlText) }

    var body: some View {
        Form {
            Section {
                TextField("Paste your link", text: $urlText, axis: .vertical)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .lineLimit(1...3)
                TextField("Label (optional)", text: $label)
            } footer: {
                if !urlText.trimmingCharacters(in: .whitespaces).isEmpty, url == nil {
                    Text("That doesn't look like a web address. Copy the page's link from Safari or the store's app, then paste it here.")
                        .foregroundStyle(Theme.due)
                } else if let url {
                    Text("Opens \(BuyLink.site(url)) in Safari.")
                } else {
                    Text("For example your store's reorder page or the brand's site.")
                }
            }
            if let saved {
                Section {
                    Button("Remove link") {
                        context.delete(saved); try? context.save(); dismiss()
                    }
                    .foregroundStyle(Theme.due)
                }
            }
        }
        .albertList()
        .navigationTitle("Where I buy \(item.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.sheetPrimaryAction().disabled(url == nil)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            urlText = saved?.url ?? ""
            label = saved?.label ?? ""
        }
    }

    private func save() {
        guard let url else { return }
        let text = url.absoluteString
        let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if let saved {
            saved.url = text; saved.label = l; saved.updatedAt = clock.now
        } else {
            context.insert(SupplementLink(itemID: item.id, url: text, label: l, updatedAt: clock.now))
        }
        try? context.save()
        dismiss()
    }
}
