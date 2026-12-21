import AlbertCore
import SwiftData
import SwiftUI

/// The Doses tab: what is next across the stack, every entry's state, a quick
/// daily check-in, a timeline of what was logged, and recent doses.
struct DoseTrackerView: View {
    @Environment(AppClock.self) private var clock
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \Compound.createdAt) private var allCompounds: [Compound]
    /// Active entries; archived ones sit in their own card below.
    private var compounds: [Compound] { allCompounds.filter { !$0.isArchived } }
    private var archived: [Compound] { allCompounds.filter(\.isArchived) }
    @Query(sort: \LogEvent.eventTime, order: .reverse) private var logs: [LogEvent]

    @State private var logging: LogTarget?
    @State private var adding = false
    @State private var addingHormone = false
    @State private var selected: Compound?
    @State private var showHistory = false
    @State private var showCheckIns = false
    @State private var notice: SavedNotice?
    @State private var focus: DoseFocus?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if allCompounds.isEmpty {
                        emptyCard
                    } else {
                        nextUpCard
                        if !compounds.isEmpty { protocolCard }
                        if !archived.isEmpty { archivedCard }
                    }
                    CheckInCard(onHistory: { showCheckIns = true })
                    if !allCompounds.isEmpty {
                        DoseTimelineCard(onOpen: { log in
                            if let compound = log.compound { logging = LogTarget(compound: compound, editing: log) }
                        })
                        recentCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(Theme.canvas)
            .navigationTitle("Protocols")
            .toolbar {
                Menu {
                    Button { adding = true } label: { Label("Add a peptide", systemImage: "syringe") }
                    Button { addingHormone = true } label: { Label("Add a hormone", systemImage: "drop") }
                } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a peptide or hormone")
            }
            .navigationDestination(item: $selected) { PeptideDetailView(compound: $0) }
            .navigationDestination(isPresented: $showHistory) { HistoryView() }
            .navigationDestination(isPresented: $showCheckIns) { CheckInHistoryView() }
            .sheet(item: $logging) {
                LogEntrySheet(target: $0, onSaved: { event, before in
                    notice = Receipts.saved(event, before: before, context: context, now: clock.now)
                }, onRemoved: { notice = $0 })
            }
            .receiptBanner($notice, onView: { event, carried in
                guard let compound = event.compound else { return }
                notice = nil
                focus = DoseFocus(compound: compound, logID: event.id, notice: carried)
            })
            .navigationDestination(item: $focus) { PeptideDetailView(compound: $0.compound, focus: $0.logID, notice: $0.notice) }
            .sheet(isPresented: $adding) { NavigationStack { PlanEditor(compound: nil) } }
            .sheet(isPresented: $addingHormone) { NavigationStack { PlanEditor(compound: nil, initialKind: .hormone) } }
        }
    }

    private var stackedLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                     : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }

    // MARK: Next up

    private var upcoming: [(occurrence: Occurrence, compound: Compound)] {
        let byID = Dictionary(compounds.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Upcoming.next(plans: compounds.compactMap(\.currentPlan),
                             confirmed: Set(logs.compactMap(\.occurrenceID)), now: clock.now)
            .compactMap { occ in byID[occ.planID].map { (occ, $0) } }
            .sorted { $0.compound.createdAt < $1.compound.createdAt }
    }

    private var nextUpCard: some View {
        let items = upcoming
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Next up", systemImage: "clock").eyebrow()
                Spacer()
                if items.count > 1 {
                    Text("\(items.count) due together").font(.caption).foregroundStyle(.secondary)
                }
            }
            if items.isEmpty {
                Text("Nothing coming up").font(Theme.display(.title3))
                Text("Paused, completed and as-needed peptides don't appear here.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(items.enumerated()), id: \.element.occurrence.id) { index, item in
                if index > 0 { Divider().overlay(Theme.hairline) }
                nextUpRow(item.occurrence, item.compound)
            }
        }
        .albertCard()
    }

    private func nextUpRow(_ occurrence: Occurrence, _ compound: Compound) -> some View {
        let zone = compound.currentPlan?.timeZone ?? .current
        let today = LocalDay(clock.now, in: zone)
        let isToday = occurrence.day == today
        var when = "\(occurrence.day.relative(to: today)) · \(occurrence.day.shortDisplay)"
        if let fire = occurrence.fireDate {
            when += " at \(fire.formatted(date: .omitted, time: .shortened))"
        }
        return stackedLayout {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(Palette.color(compound.colorIndex))
                    .frame(width: 4).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(compound.name).font(Theme.display(.title3))
                    Text(when).font(.subheadline)
                    Text("\(compound.usualAmount.plain) \(compound.unit) from your plan")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if isToday {
                Button {
                    logging = LogTarget(compound: compound, occurrenceID: occurrence.id)
                } label: {
                    Label("Log", systemImage: "syringe")
                }
                .buttonStyle(PrimaryCapsule())
                .accessibilityLabel("Log \(compound.name), due today")
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isToday {
                logging = LogTarget(compound: compound, occurrenceID: occurrence.id)
            } else {
                selected = compound
            }
        }
    }

    // MARK: My protocol

    private var protocolCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("My stack").eyebrow()
            ForEach(Array(compounds.enumerated()), id: \.element.id) { index, compound in
                if index > 0 { Divider().overlay(Theme.hairline) }
                Button { selected = compound } label: { protocolRow(compound) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Open details and history")
            }
        }
        .albertCard()
    }

    /// Set aside, history kept. Open one to see its doses or restore it.
    private var archivedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Archived").eyebrow()
            ForEach(Array(archived.enumerated()), id: \.element.id) { index, compound in
                if index > 0 { Divider().overlay(Theme.hairline) }
                Button { selected = compound } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 2).fill(Palette.color(compound.colorIndex).opacity(0.5))
                            .frame(width: 4).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(compound.name).font(.body.weight(.medium)).foregroundStyle(Theme.primaryText)
                                .multilineTextAlignment(.leading)
                            Text(compound.currentPlan?.archivedOn.map { "Archived \($0.display)" } ?? "Archived")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Open its record or restore it")
            }
        }
        .albertCard()
    }

    private func protocolRow(_ compound: Compound) -> some View {
        let state = compound.protocolState(logs: logs, now: clock.now)
        let cadence = compound.currentPlan?.cadence.summary ?? "No plan"
        return stackedLayout {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(Palette.color(compound.colorIndex))
                    .frame(width: 4).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(compound.name).font(.headline)
                    Text("\(cadence) · \(compound.usualAmount.plain) \(compound.unit)")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let state {
                        Text(state.headline).font(.subheadline)
                        if let detail = state.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(spacing: 8) {
                if let state {
                    StatusChip(text: state.chip, icon: state.chipIcon, prominent: state.isDue)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    // MARK: Recent doses

    private var recentCard: some View {
        let recent = logs.filter { !$0.isSkip }.prefix(3)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Recent doses").eyebrow()
            if recent.isEmpty {
                Text("No doses logged yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(recent.enumerated()), id: \.element.id) { index, log in
                if index > 0 { Divider().overlay(Theme.hairline) }
                Button {
                    if let compound = log.compound { logging = LogTarget(compound: compound, editing: log) }
                } label: {
                    DoseRow(log: log)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit dose")
            }
            Divider().overlay(Theme.hairline)
            Button { showHistory = true } label: {
                HStack(spacing: 4) {
                    Text("View dose history")
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Theme.accent)
        }
        .albertCard()
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("My stack").eyebrow()
            Text("Nothing in your stack yet").font(Theme.display(.title3))
            Text("Add what you take with the name you use for it. Enter the date it really started and ALBERT works out what is next.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Add a peptide") { adding = true }.buttonStyle(PrimaryCapsule())
        }
        .albertCard()
    }
}
