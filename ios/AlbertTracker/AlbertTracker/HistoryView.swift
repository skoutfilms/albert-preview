import AlbertCore
import SwiftData
import SwiftUI

/// Every confirmed dose and skip across the stack, newest first, with filters
/// for entry and date range. Opened from the Doses tab.
struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Query(sort: \LogEvent.eventTime, order: .reverse) private var logs: [LogEvent]
    @Query(sort: \Compound.createdAt) private var compounds: [Compound]
    @Query private var revisions: [LogRevision]

    /// Filters and the last record touched survive leaving and coming back.
    @SceneStorage("history.compound") private var compoundKey = ""
    @SceneStorage("history.range") private var rangeKey = HistoryRange.all.rawValue
    @SceneStorage("history.anchor") private var anchorKey = ""

    @State private var target: LogTarget?
    @State private var notice: SavedNotice?
    @State private var focus: DoseFocus?
    @State private var scrollTarget: UUID?

    private var compoundID: UUID? { UUID(uuidString: compoundKey) }
    private var range: HistoryRange { HistoryRange(rawValue: rangeKey) ?? .all }
    private var filtersActive: Bool { compoundID != nil || range != .all }

    private var filtered: [LogEvent] {
        let cutoff = range.days.map { clock.now.addingTimeInterval(-Double($0) * 86_400) }
        return logs.filter { log in
            if let compoundID, log.compound?.id != compoundID { return false }
            if let cutoff, log.eventTime < cutoff { return false }
            return true
        }
    }

    var body: some View {
        let shown = filtered
        // "Edited" comes from the record's correction notes, so withdrawing
        // the only correction removes it and an earlier one keeps it.
        let edited = Set(revisions.map(\.logID))
        ScrollViewReader { proxy in
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { filterMenus }
                            VStack(alignment: .leading, spacing: 8) { filterMenus }
                        }
                        HStack {
                            Text(filtersActive ? "\(shown.count) of \(logs.count) records" : "\(logs.count) records")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if filtersActive {
                                Button("Clear filters") {
                                    compoundKey = ""
                                    rangeKey = HistoryRange.all.rawValue
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }
                    .buttonStyle(.borderless)
                }

                Section {
                    if shown.isEmpty && !logs.isEmpty {
                        Text("No records match these filters.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(shown) { log in
                        let isEdited = edited.contains(log.id)
                        DoseRow(log: log, edited: isEdited, onEdited: { openChanges(log) })
                            .onTapGesture { edit(log) }
                            .listRowBackground(log.id.uuidString == anchorKey && notice != nil ? Theme.well : Theme.card)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(log.isSkip ? [] : .isButton)
                            .accessibilityHint(log.isSkip ? "" : "Edit dose")
                            .accessibilityAction { edit(log) }
                            .accessibilityActions {
                                if isEdited { Button("See what changed") { openChanges(log) } }
                            }
                            // Removing keeps the dose in Data › Removed entries, where it can be put back.
                            .swipeActions {
                                Button("Remove", role: .destructive) {
                                    notice = Receipts.removed(log, context: context, now: clock.now)
                                }
                            }
                    }

                }
            }
            .albertList()
            .overlay {
                if logs.isEmpty {
                    ContentUnavailableView("No history yet", systemImage: "clock",
                                           description: Text("Confirmed doses appear here."))
                }
            }
            .navigationTitle("Dose History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !compounds.isEmpty {
                    Menu {
                        ForEach(compounds) { compound in
                            Button(compound.name) { target = LogTarget(compound: compound) }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add past dose")
                }
            }
            .sheet(item: $target) {
                LogEntrySheet(target: $0, onSaved: { event, before in
                    notice = Receipts.saved(event, before: before, context: context, now: clock.now)
                    // Follow the record to wherever it now sits in the list.
                    anchorKey = event.id.uuidString
                    scrollTarget = event.id
                }, onRemoved: { notice = $0 })
            }
            .receiptBanner($notice, onView: { event, carried in
                anchorKey = event.id.uuidString
                guard let compound = event.compound else { return }
                notice = nil
                focus = DoseFocus(compound: compound, logID: event.id, notice: carried)
            }, onRestored: { id in
                anchorKey = id.uuidString
                scrollTarget = id
            })
            .navigationDestination(item: $focus) {
                PeptideDetailView(compound: $0.compound, focus: $0.logID, notice: $0.notice, showChanges: $0.showChanges)
            }
            .onChange(of: scrollTarget) { _, id in
                guard let id else { return }
                Task {
                    // Let the list re-sort before scrolling to the record.
                    try? await Task.sleep(for: .milliseconds(300))
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                    scrollTarget = nil
                }
            }
            .onAppear {
                // Coming back: return to the last record touched, if it is still listed.
                if let id = UUID(uuidString: anchorKey), shown.contains(where: { $0.id == id }) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    /// A skip has nothing to correct; swipe to remove it.
    private func edit(_ log: LogEvent) {
        guard !log.isSkip, let compound = log.compound else { return }
        anchorKey = log.id.uuidString
        target = LogTarget(compound: compound, editing: log)
    }

    /// Opens this exact record, by ID, at what changed.
    private func openChanges(_ log: LogEvent) {
        guard let compound = log.compound else { return }
        anchorKey = log.id.uuidString
        focus = DoseFocus(compound: compound, logID: log.id, showChanges: true)
    }

    @ViewBuilder private var filterMenus: some View {
        Menu {
            Button("All entries") { compoundKey = "" }
            ForEach(compounds) { c in
                Button(c.name) { compoundKey = c.id.uuidString }
            }
        } label: {
            chip(compounds.first { $0.id == compoundID }?.name ?? "All entries",
                 icon: "syringe", on: compoundID != nil)
        }
        .accessibilityLabel("Entry filter, \(compounds.first { $0.id == compoundID }?.name ?? "all entries")")
        Menu {
            Picker("Date range", selection: Binding(get: { range }, set: { rangeKey = $0.rawValue })) {
                ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            chip(range.rawValue, icon: "calendar", on: range != .all)
        }
        .accessibilityLabel("Date range filter, \(range.rawValue)")
    }

    private func chip(_ text: String, icon: String, on: Bool) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(on ? Theme.onAccent : Theme.accent)
            .background(on ? Theme.accent : Theme.well, in: Capsule())
    }
}
