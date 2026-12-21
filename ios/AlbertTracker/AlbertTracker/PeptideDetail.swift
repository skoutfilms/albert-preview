import AlbertCore
import SwiftData
import SwiftUI

/// One entry: what is scheduled next, its confirmed doses with a "Dose #N"
/// browser, its plan, and the way in to its full journey.
struct PeptideDetailView: View {
    let compound: Compound

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query(sort: \LogEvent.eventTime) private var allLogs: [LogEvent]
    @Query(sort: \LogRevision.changedAt, order: .reverse) private var revisions: [LogRevision]

    /// The dose being shown, held by its stable ID so an edit that moves it
    /// in the timeline keeps this screen on the same record.
    @State private var selectedID: UUID?
    @State private var logging: LogTarget?
    @State private var confirmDelete = false
    @State private var confirmArchive = false
    @State private var gone = false
    @State private var notice: SavedNotice?
    @State private var reverting: RevertRequest?
    @State private var renaming = false
    @Query private var kindTags: [EntryKindTag]
    private var noun: String { kindTags.kind(of: compound).noun }
    private var reminders = ReminderScheduler.shared

    private var reminderLine: String {
        let prefs = reminders.prefs
        let star = prefs.priorityID == compound.id ? "Priority \(noun) · " : ""
        guard prefs.isOn(compound.id), let plan = compound.currentPlan else { return star + "No reminders" }
        guard let next = ReminderPolicy.nextFire(plan, prefs: prefs, after: clock.now, windowDays: ReminderScheduler.windowDays)
        else { return star + "Reminders on · none in the next \(ReminderScheduler.windowDays) days" }
        return star + "Reminder " + next.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
    }

    /// Only an entry with an active schedule can be the priority.
    private var canBePriority: Bool {
        guard let plan = compound.currentPlan, plan.archivedOn == nil else { return false }
        if case .asNeeded = plan.cadence { return false }
        if let end = plan.end, end < LocalDay(clock.now, in: plan.timeZone) { return false }
        return true
    }

    struct RevertRequest: Identifiable {
        let log: LogEvent
        let revision: LogRevision
        var id: UUID { revision.id }
    }

    /// Opens on a particular dose when `focus` is given, else on the latest.
    /// A receipt carried here from another screen stays usable here.
    /// Opened from an Edited label: scroll to what changed.
    let showChanges: Bool

    init(compound: Compound, focus: UUID? = nil, notice: SavedNotice? = nil, showChanges: Bool = false) {
        self.compound = compound
        self.showChanges = showChanges
        _selectedID = State(initialValue: focus)
        _notice = State(initialValue: notice)
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            if !gone {
                let numbered = compound.numberedDoses(in: allLogs)
                VStack(alignment: .leading, spacing: 16) {
                    // Archived: the banner says it; no "next scheduled" to repeat it.
                    if let day = compound.currentPlan?.archivedOn { archivedBanner(day) } else { nextCard }
                    if !compound.isArchived { VialCard(compound: compound) }
                    EntryNotesCard(compound: compound)
                    dosesCard(numbered).id("doses")
                    NavigationLink {
                        FullJourneyView(compound: compound)
                    } label: {
                        Label("Full record", systemImage: "list.bullet.below.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryCapsule())
                    planCard
                    RecordFactsCard(compound: compound, logs: allLogs)
                    EntryAttachmentsCard(compound: compound)
                    if !compound.isArchived && compound.currentPlan != nil {
                        Button { confirmArchive = true } label: {
                            Label("Archive", systemImage: "archivebox.fill")
                                .font(.headline.weight(.bold))
                                .textCase(.uppercase)
                                .tracking(1)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(Theme.archiveRed, in: Capsule())
                        }
                        .buttonStyle(Pressable())
                        .padding(.top, 8)
                        .accessibilityHint("Stops this \(noun) from today and keeps every dose")
                    }
                    Button("Delete \(noun)", role: .destructive) { confirmDelete = true }
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(16)
            }
        }
        .background(Theme.canvas)
        .navigationTitle(gone ? "" : compound.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !gone {
                Button { renaming = true } label: { Image(systemName: "pencil") }
                    .accessibilityLabel("Rename")
                    .accessibilityHint("Changes how this entry's name is written, everywhere")
            }
            if !gone && canBePriority {
                let starred = reminders.prefs.priorityID == compound.id
                Button {
                    reminders.edit { $0.toggleStar(compound.id) }
                } label: {
                    Image(systemName: starred ? "star.fill" : "star")
                        .foregroundStyle(starred ? Theme.due : Theme.accent)
                }
                .accessibilityLabel(starred ? "Priority \(noun)" : "Make priority \(noun)")
                .accessibilityValue(starred ? "Starred" : "Not starred")
                .accessibilityHint(starred ? "Removes the star" : "Moves the star here from any other entry")
            }
        }
        .sheet(isPresented: $renaming) { RenameEntrySheet(compound: compound) }
        .sheet(item: $logging) {
            LogEntrySheet(target: $0, onSaved: { event, before in
                // Stay on the record just saved, wherever it now sits.
                selectedID = event.id
                notice = Receipts.saved(event, before: before, context: context, now: clock.now)
            }, onRemoved: { notice = $0; selectedID = nil })
        }
        // View while already here: stay, move to that record, and bring it into view.
        .receiptBanner($notice, onView: { event, _ in
            selectedID = event.id
            withAnimation { proxy.scrollTo("doses", anchor: .top) }
        }, onRestored: { id in
            selectedID = id
            withAnimation { proxy.scrollTo("doses", anchor: .top) }
        })
        .onAppear {
            // Arriving from View: show the record, not the top of the page.
            if showChanges {
                proxy.scrollTo("changes", anchor: .center)
            } else if notice != nil {
                proxy.scrollTo("doses", anchor: .top)
            }
        }
        .confirmationDialog("Revert last correction?", isPresented: Binding(
            get: { reverting != nil }, set: { if !$0 { reverting = nil } }),
                            titleVisibility: .visible, presenting: reverting) { request in
            Button("Revert this dose") {
                notice = Receipts.revert(request.log, to: request.revision, context: context, now: clock.now)
                selectedID = request.log.id
                reverting = nil
            }
            Button("Keep as it is", role: .cancel) { reverting = nil }
        } message: { request in
            Text("This dose goes back to \(Self.priorLine(request.revision)). The revert is noted on the record, and you can undo it.")
        }
        .confirmationDialog("Archive \(compound.name)?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive") { archive() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It stops from today: nothing is due and no reminders. Every dose stays in your record, and it moves to Archived on Protocols. You can restore it any time.")
        }
        .confirmationDialog("Delete this \(noun)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete \(noun) and its history", role: .destructive) {
                EntryKindTag.set(.peptide, for: compound.id, in: context)
                gone = true
                dismiss()
                // The star and the switch go with the entry.
                reminders.edit {
                    if $0.priorityID == compound.id { $0.priorityID = nil }
                    $0.chosen.remove(compound.id)
                }
                RecordTrail.eraseTrail(of: compound, context: context)
                let id = compound.id
                for n in (try? context.fetch(FetchDescriptor<EntryNote>(predicate: #Predicate { $0.compoundID == id }))) ?? [] {
                    context.delete(n)
                }
                VialStatus.remove(for: id, in: context)
                context.delete(compound)
                try? context.save()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This erases the \(noun), its plans, its doses, their corrections, its notes, its vials and any removed doses from this iPhone. It can't be put back. Save a backup first if you may want it.")
        }
        }
    }

    // MARK: Archive

    private func archivedBanner(_ day: LocalDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Archived \(day.display)", systemImage: "archivebox").font(.headline)
            Text("Stopped and set aside. Every dose before then is kept here. Nothing is due and no reminders are sent.")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { restore() } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
                .buttonStyle(PrimaryCapsule())
                .accessibilityHint("Starts this \(noun) again from today")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .albertCard()
    }

    private func revise(_ change: (Plan, LocalDay) -> Plan?) -> Bool {
        guard let plan = compound.currentPlan,
              let next = change(plan, LocalDay(clock.now, in: plan.timeZone)) else { return false }
        // Always after the revision it replaces, even within the same second.
        let latest = compound.planVersions.map(\.effectiveFrom).max() ?? .distantPast
        let v = PlanVersion(effectiveFrom: max(clock.now, latest.addingTimeInterval(1)), plan: next)
        context.insert(v)
        v.compound = compound
        guard (try? context.save()) != nil else { context.rollback(); return false }
        return true
    }

    private func archive() {
        guard revise(EntryArchive.archiving) else { return }
        // The star goes; the reminder switch stays, for a restore.
        reminders.edit { if $0.priorityID == compound.id { $0.priorityID = nil } }
        notice = SavedNotice(kind: .removed, eventID: nil, headline: "Archived", entry: compound.name,
                             detail: "Stopped from today. Every dose is kept. It's under Archived on Protocols.")
    }

    private func restore() {
        guard revise(EntryArchive.restoring) else { return }
        notice = SavedNotice(kind: .restored, eventID: nil, headline: "Restored", entry: compound.name,
                             detail: "Back in your stack from today. Earlier archived days stay paused.")
    }

    // MARK: Next scheduled

    private var nextCard: some View {
        let plan = compound.currentPlan
        let today = LocalDay(clock.now, in: plan?.timeZone ?? .current)
        let confirmed = Set(allLogs.compactMap(\.occurrenceID))
        let next = plan.flatMap { Upcoming.next(plans: [$0], confirmed: confirmed, now: clock.now).first }
        let state = compound.protocolState(logs: allLogs, now: clock.now)

        return VStack(alignment: .leading, spacing: 8) {
            Text(kindTags.kind(of: compound) == .hormone ? "Hormone · next scheduled" : "Next scheduled").eyebrow()
            if let next {
                Text("\(next.day.relative(to: today)) · \(next.day.shortDisplay)")
                    .font(Theme.display(.title3))
                Text("\(compound.usualAmount.plain) \(compound.unit) from your plan · not logged yet")
                    .font(.subheadline).foregroundStyle(.secondary)
                if next.day == today {
                    Button {
                        logging = LogTarget(compound: compound, occurrenceID: next.id)
                    } label: {
                        Label("Log", systemImage: "syringe")
                    }
                    .buttonStyle(PrimaryCapsule())
                    .accessibilityLabel("Log \(compound.name), due today")
                }
            } else {
                Text(state?.headline ?? "Nothing scheduled").font(Theme.display(.title3))
                if let detail = state?.detail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Button("Log a dose anyway") { logging = LogTarget(compound: compound) }
                    .buttonStyle(QuietCapsule())
            }
            // This entry's reminder, stated plainly, one tap from its settings.
            if canBePriority {
                NavigationLink { ReminderSettingsView() } label: {
                    Label(reminderLine, systemImage: reminders.prefs.isOn(compound.id) ? "bell" : "bell.slash")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
        }
        .albertCard()
    }

    // MARK: Confirmed doses

    private func dosesCard(_ numbered: [NumberedRecord<LogEvent>]) -> some View {
        let index = numbered.firstIndex { $0.record.id == selectedID } ?? (numbered.count - 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Confirmed doses").eyebrow()
                Spacer()
                Text("\(numbered.count) logged").font(.caption).foregroundStyle(.secondary)
            }
            if numbered.isEmpty {
                Text("No doses logged yet").font(Theme.display(.title3))
                Text("Confirmed doses are counted here by the day they actually happened.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                let current = numbered[index]
                let isLatest = index == numbered.count - 1
                HStack(alignment: .center) {
                    Button {
                        selectedID = numbered[index - 1].record.id
                    } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .disabled(index == 0)
                    .accessibilityLabel("Earlier dose")
                    Spacer()
                    VStack(spacing: 4) {
                        Text("Dose #\(current.number)")
                            .font(Theme.display(.title, weight: .bold))
                        Text(isLatest ? "Latest completed" : "\(current.number) of \(numbered.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isLatest ? Theme.accent : Theme.secondaryText)
                    }
                    Spacer()
                    Button {
                        selectedID = numbered[index + 1].record.id
                    } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }
                    .disabled(isLatest)
                    .accessibilityLabel("Later dose")
                }
                .foregroundStyle(Theme.accent)

                DoseRow(log: current.record, showName: false,
                        edited: revisions.contains { $0.logID == current.record.id })
                    .padding(14)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                evidence(current.record)

                HStack {
                    Button("Edit this dose") { logging = LogTarget(compound: compound, editing: current.record) }
                        .buttonStyle(QuietCapsule())
                    Spacer()
                    if !isLatest {
                        Button("Jump to latest") { selectedID = nil }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
        .albertCard()
    }

    /// What this record can prove, in plain words. Only facts that were
    /// actually captured are shown.
    private func evidence(_ log: LogEvent) -> some View {
        let changes = revisions.filter { $0.logID == log.id }
        return VStack(alignment: .leading, spacing: 6) {
            Text("About this record").eyebrow()
            fact("Happened", log.eventTime.formatted(date: .abbreviated, time: .shortened))
            fact("Entered", log.recordedAt.formatted(date: .abbreviated, time: .shortened)
                 + (log.isBackdated ? " · entered later" : ""))
            if let last = changes.first {
                // What changed sits in its own block, so it is easy to find.
                VStack(alignment: .leading, spacing: 6) {
                    fact(changes.count == 1 ? "Corrected" : "Corrected \(changes.count) times",
                         "last \(last.changedAt.formatted(date: .abbreviated, time: .shortened))")
                    fact("Before that", Self.priorLine(last))
                    NavigationLink {
                        CorrectionHistoryView(log: log)
                    } label: {
                        Label(changes.count == 1 ? "See what changed" : "See all \(changes.count) corrections",
                              systemImage: "clock.arrow.circlepath")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Theme.accent)
                    Button("Revert last correction") { reverting = RevertRequest(log: log, revision: last) }
                        .buttonStyle(QuietCapsule())
                        .accessibilityHint("Asks before changing this dose back to \(Self.priorLine(last))")
                        .padding(.top, 4)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .id("changes")
            } else {
                fact("Corrected", "No corrections recorded")
            }
            Text(changes.isEmpty ? "Something wrong? Use Edit this dose. Corrections are noted here."
                                 : "A revert is noted as a correction too, so nothing is erased.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "250 mcg · Nov 18, 2026 at 9:15 PM · Left upper arm"
    static func priorLine(_ revision: LogRevision) -> String {
        "\(revision.amount.plain) \(revision.unit) · \(revision.eventTime.formatted(date: .abbreviated, time: .shortened)) · \(revision.siteName.isEmpty ? "site not recorded" : revision.siteName)"
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Plan

    private var planCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Plan").eyebrow()
            if let plan = compound.currentPlan {
                Text("\(plan.cadence.summary) · \(compound.usualAmount.plain) \(compound.unit)").font(.headline)
                Text("Started \(plan.start.display)" + (plan.end.map { " · ends \($0.display)" } ?? ""))
                    .font(.subheadline).foregroundStyle(.secondary)
                if let detail = compound.protocolState(logs: allLogs, now: clock.now)?.detail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            NavigationLink {
                PlanEditor(compound: compound)
            } label: {
                Text("Edit plan")
            }
            .buttonStyle(QuietCapsule())
        }
        .albertCard()
    }
}

/// Everything recorded for one entry, newest day first: numbered doses, skips,
/// and the check-ins logged on the same dates.
struct FullJourneyView: View {
    let compound: Compound

    @Environment(AppClock.self) private var clock
    @Query(sort: \LogEvent.eventTime, order: .reverse) private var allLogs: [LogEvent]
    @Query private var checkIns: [CheckIn]
    @Query private var outcomeDetails: [OutcomeDetail]
    @Query private var revisions: [LogRevision]
    @Environment(\.modelContext) private var context
    @State private var logging: LogTarget?
    @State private var notice: SavedNotice?
    @State private var focus: DoseFocus?
    @AppStorage("journey.showHealth") private var showHealth = false
    private var health = HealthStore.shared

    init(compound: Compound) { self.compound = compound }

    private struct DayGroup: Identifiable {
        let day: LocalDay
        var logs: [LogEvent]
        var id: Int { day.dayNumber }
    }

    private var groups: [DayGroup] {
        var result: [DayGroup] = []
        for log in allLogs where log.compound?.id == compound.id {
            let day = LocalDay(log.eventTime, in: .current)
            if let last = result.indices.last, result[last].day == day {
                result[last].logs.append(log)
            } else {
                result.append(DayGroup(day: day, logs: [log]))
            }
        }
        return result
    }

    var body: some View {
        let numbered = compound.numberedDoses(in: allLogs)
        let numbers = Dictionary(numbered.map { ($0.record.id, $0.number) }, uniquingKeysWith: { a, _ in a })
        let byDay = Dictionary(checkIns.map { ($0.dayKey, $0) }, uniquingKeysWith: { a, _ in a })
        let confirmed = Set(allLogs.compactMap(\.occurrenceID))
        let next = compound.currentPlan.flatMap { Upcoming.next(plans: [$0], confirmed: confirmed, now: clock.now).first }

        List {
            Section {
                LabeledContent("Confirmed doses", value: "\(numbered.count)")
                if let first = numbered.first {
                    LabeledContent("First logged", value: first.record.eventTime.formatted(date: .abbreviated, time: .omitted))
                }
                if let next {
                    LabeledContent("Next scheduled") {
                        Text("\(next.day.shortDisplay) · not logged yet")
                    }
                }
                if health.connected {
                    Toggle("Show Apple Health data", isOn: $showHealth)
                }
            } footer: {
                Text("Doses are numbered by when they actually happened. Check-ins are shown as you logged them, on the dates that also have a dose record.")
            }

            ForEach(groups) { group in
                Section(group.day.display) {
                    ForEach(group.logs) { log in
                        let isEdited = edited.contains(log.id)
                        DoseRow(log: log, number: numbers[log.id], showName: false, edited: isEdited,
                                onEdited: { openChanges(log) })
                            .onTapGesture { edit(log) }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(log.isSkip ? [] : .isButton)
                            .accessibilityHint(log.isSkip ? "" : "Edit dose")
                            .accessibilityAction { edit(log) }
                            .accessibilityActions {
                                if isEdited { Button("See what changed") { openChanges(log) } }
                            }
                    }
                    if let checkIn = byDay[group.day.description] {
                        CheckInObservation(checkIn: checkIn, detail: outcomeDetails.first { $0.dayKey == checkIn.dayKey })
                    }
                    if showHealth && health.connected {
                        HealthDayObservation(day: group.day)
                    }
                }
            }
        }
        .albertList()
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView("Nothing logged yet", systemImage: "list.bullet.below.rectangle",
                                       description: Text("Doses you log for \(compound.name) appear here."))
            }
        }
        .navigationTitle("Full record")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $logging) {
            LogEntrySheet(target: $0, onSaved: { event, before in
                notice = Receipts.saved(event, before: before, context: context, now: clock.now)
            }, onRemoved: { notice = $0 })
        }
        .receiptBanner($notice, onView: { event, carried in
            notice = nil
            focus = DoseFocus(compound: compound, logID: event.id, notice: carried)
        })
        .navigationDestination(item: $focus) {
            PeptideDetailView(compound: $0.compound, focus: $0.logID, notice: $0.notice, showChanges: $0.showChanges)
        }
    }

    private var edited: Set<UUID> { Set(revisions.map(\.logID)) }

    private func edit(_ log: LogEvent) {
        if !log.isSkip { logging = LogTarget(compound: compound, editing: log) }
    }

    /// Opens this exact record, by ID, at what changed.
    private func openChanges(_ log: LogEvent) {
        focus = DoseFocus(compound: compound, logID: log.id, showChanges: true)
    }
}

/// Renames an entry. The name is only a label: every dose, plan, reminder
/// and chart stays attached, and the new name shows everywhere at once.
struct RenameEntrySheet: View {
    let compound: Compound
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, as you call it", text: $name)
                        .focused($focused)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(save)
                    if let tidy = EntryName.tidied(name) {
                        Button { name = tidy } label: {
                            Label("Use “\(tidy)”", systemImage: "textformat")
                        }
                    }
                } footer: {
                    Text("Write it however you like. Past doses, the plan and reminders stay with it; only the name changes, everywhere. Ask ALBERT still finds it by nicknames such as “reta”.")
                }
            }
            .navigationTitle("Rename")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(trimmed.isEmpty || trimmed == compound.name)
                }
            }
            .onAppear { name = compound.name; focused = true }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard !trimmed.isEmpty, trimmed != compound.name else { return }
        compound.name = trimmed
        try? context.save()
        dismiss()
    }
}
