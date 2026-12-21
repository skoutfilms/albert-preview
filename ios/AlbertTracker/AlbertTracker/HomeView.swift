import AlbertCore
import Charts
import SwiftData
import SwiftUI

/// The first screen. It answers one question in the first glance, "where do
/// I stand today?", as a sentence, then puts the one next action under it.
/// Order, top to bottom: date and greeting, today's status, Today (the next
/// dose filled, the rest quiet, the week for every peptide), Supplements &
/// Medications when set up, and the way into Your Record. Weight lives on
/// Progress; it is not a today question. See docs/decisions.md, "Home".
struct HomeView: View {
    @Binding var tab: AppTab

    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Profile.nameKey) private var profileName = ""
    @AppStorage(GreetingStore.key) private var greetingRaw = ""
    @State private var editingGreeting = false
    /// Set the first time Home shows a real Today plan; ALBERT Pro is offered on the next launch.
    @AppStorage(PaywallConfig.planSeenKey) private var planSeen = false
    /// Header circles grow with text size, up to a point, and the icons
    /// inside stop growing at that point, so they never spill out.
    @ScaledMetric(relativeTo: .headline) private var headerScaled: CGFloat = 44
    private var headerButton: CGFloat { min(max(headerScaled, 44), 64) }
    @State private var addingSupplement = false
    @State private var showingRecords = false
    @State private var addingReading = false
    @State private var addingBody = false
    @State private var checkingIn: CheckInDay?
    @State private var bodyNote: BodyNoteSheet?
    /// The not-logged row whose Confirm dose pop-up is open.
    @State private var resolving: String?
    /// What Confirm dose chose to log, opened once the pop-up has gone.
    @State private var pendingLog: LogTarget?
    /// A question from Siri or Shortcuts, opened in Your Record and read aloud.
    @State private var asked: String?
    @AppStorage(SupplementPrefs.showOnHome) private var showSupplements = true
    /// While tracking is paused, the day's supplement list rests too.
    @AppStorage(QuietTracking.sinceKey) private var quietSince = ""
    @Query private var supplementItems: [SupplementItem]
    @Query(sort: \SupplementLog.takenAt) private var supplementLogs: [SupplementLog]
    @Query private var supplementSkips: [SupplementSkip]
    @Query private var supplementPauses: [SupplementPause]
    @AppStorage(SupplementPrefs.expanded) private var supplementsExpanded = false
    @State private var showingRoutine = false
    @Query(sort: \Compound.createdAt) private var allCompounds: [Compound]
    /// Archived entries are set aside: never on Home.
    private var compounds: [Compound] { allCompounds.filter { !$0.isArchived } }
    @Query private var logs: [LogEvent]
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]

    @State private var logging: LogTarget?
    @State private var weighing: WeightTarget?
    @State private var addingEntry = false
    @State private var addingHormone = false
    @State private var notice: SavedNotice?
    @State private var selected: WeightEntry?
    @State private var focus: DoseFocus?
    @State private var showingKind: ObservationKind?
    @State private var stackOpen: Compound?
    @State private var landing: Landing?
    private var router = ReminderRouter.shared
    /// nil until the person chooses: open for one or two logged entries,
    /// tucked into a count from three, so a full stack never buries the week.
    @State private var doneChoice: Bool?
    private func doneOpen(_ count: Int) -> Bool { doneChoice ?? (count <= 2) }

    /// Motion follows the eye from what was tapped to what changed. With
    /// Reduce Motion on, states still change, without movement.
    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.35) }

    var body: some View {
        NavigationStack {
            ScrollView {
                ScrollViewReader { proxy in
                VStack(alignment: .leading, spacing: 16) {
                    header(proxy)
                    QuietBanner()
                    // Evening, nothing recorded today: one quiet card, easily set aside.
                    EveningCheckInCard(onShowDue: (standing?.remaining ?? 0) > 0 ? { showPending(proxy) } : nil,
                                       onCheckIn: { checkingIn = CheckInDay(key: LocalDay(clock.now, in: .current).description) },
                                       onWeight: { weighing = WeightTarget(editing: nil) },
                                       onReading: { addingReading = true })
                    // The founder's order (2026-12-20): weight large, its
                    // line, then today's doses, then the small body tiles.
                    // First run: the one clear action comes before the empty weight card.
                    if compounds.isEmpty { todayCard.id("today") }
                    HomeWeightHero(onOpen: { tab = .progress }, onLogWeight: { weighing = WeightTarget(editing: nil) },
                                   onAddReading: { addingBody = true })
                    HomeWeightChart(onOpen: { tab = .progress })
                    if !compounds.isEmpty { todayCard.id("today") }
                    HomeBodyTiles(onOpen: { tab = .progress })
                    // One plain fact from the record, below what is due.
                    WorthWatchingCard()
                    // Below the peptide timeline, collapsed by default.
                    if showSupplements && quietSince.isEmpty && supplementItems.contains(where: { $0.archivedAt == nil }) {
                        SupplementsSection(notice: $notice).id("routine")
                    }
                    // The front door to the whole record.
                    RecentRecordCard()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
                }
            }
            .background(Theme.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .receiptBanner($notice, onView: { event, carried in
                guard let compound = event.compound else { return }
                notice = nil
                focus = DoseFocus(compound: compound, logID: event.id, notice: carried)
            })
            .task { await HealthStore.shared.refresh(now: clock.now) }
            .sheet(isPresented: $editingGreeting) { NavigationStack { GreetingEditor() } }
            .onAppear { if !planSeen, compounds.contains(where: { $0.currentPlan != nil }) { planSeen = true } }
            .navigationDestination(item: $selected) { WeighInDetailView(entry: $0) }
            .navigationDestination(item: $focus) { PeptideDetailView(compound: $0.compound, focus: $0.logID, notice: $0.notice) }
            .navigationDestination(item: $showingKind) { ObservationListView(kind: $0) }
            .navigationDestination(item: $stackOpen) { PeptideDetailView(compound: $0) }
            // A tapped reminder opens its own occurrence, or says what is true now.
            .onChange(of: router.occurrenceID, initial: true) { _, id in
                guard let id else { return }
                router.occurrenceID = nil
                open(reminderFor: id)
            }
            .sheet(item: $landing) { l in
                ReminderLandingSheet(landing: l, onEdit: { log in
                    landing = nil
                    if let c = log.compound { logging = LogTarget(compound: c, editing: log) }
                }, onOpen: { c in
                    landing = nil
                    stackOpen = c
                })
                .presentationDetents([.medium])
            }
            .sheet(item: $logging) { target in
                LogEntrySheet(target: target,
                              onSaved: { saved($0, before: $1) },
                              onSkip: {
                                  if let id = target.occurrenceID {
                                      skip(target.compound, occurrenceID: id, at: target.defaultTime ?? clock.now)
                                  }
                              },
                              onRemoved: { notice = $0 })
            }
            .sheet(item: $weighing) { WeightSheet(target: $0, defaultUnit: weights.first?.unit ?? WeightEntry.units[0]) }
            .sheet(isPresented: $addingEntry) { NavigationStack { PlanEditor(compound: nil) } }
            .sheet(isPresented: $addingHormone) { NavigationStack { PlanEditor(compound: nil, initialKind: .hormone) } }
            .sheet(isPresented: $addingSupplement) { NavigationStack { SupplementItemEditor(item: nil) } }
            .sheet(isPresented: $addingReading) { ReadingEntrySheet() }
            .sheet(item: $checkingIn) { CheckInSheet(dayKey: $0.key) }
            .sheet(item: $bodyNote) { $0.view }
            .navigationDestination(item: $asked) { q in AskAlbertView(initialQuestion: q, speakAnswers: true) }
            .onChange(of: AskRouter.shared.question, initial: true) { _, q in
                guard let q else { return }
                asked = q
                AskRouter.shared.question = nil
            }
            .sheet(isPresented: $addingBody) { ReadingEntrySheet(initialChoice: ExtractedKind.bodyFatPercent.rawValue) }
            .navigationDestination(isPresented: $showingRecords) { RecordsView() }
            .navigationDestination(isPresented: $showingRoutine) { RoutineTodayView(notice: $notice) }
        }
    }

    // MARK: Header

    /// One greeting, always: "Hey, {Name}", or "Hey there" before a name is set.
    /// (Design hand-off, Dec 2026: the rotating styles and adaptive lines were retired.)
    /// The headline for this moment, or nil when hidden. The default style
    /// reads "Hey, {Name}"; the founder kept every other style (2026-12-21).
    /// Recomputed each minute, so a new day or time-of-day greeting turns over.
    private func greeting(at date: Date) -> String? {
        Greeting.resolve(GreetingStore.decode(greetingRaw), name: profileName, now: date, zone: .current,
                         context: greetingContext(at: date))
    }

    /// Today's facts for "Adapt to my day", from the same engine and records
    /// as the Today card. A backdated entry saved now does not count as recent.
    private func greetingContext(at date: Date) -> GreetingContext {
        let recent = logs.contains { !$0.isSkip && TodayStatus.recently(happened: $0.eventTime, now: date) != nil }
        let remaining = standing?.remaining
            ?? TodayBuilder.items(compounds: compounds, logs: logs, now: date).filter(\.isActionable).count
        return GreetingContext(loggedRecently: recent, remaining: remaining)
    }

    /// Today's standing across the whole saved routine: protocols and every
    /// scheduled supplement, vitamin, mineral and medication, counted by
    /// occurrence. A hidden or collapsed section still counts; as-needed
    /// items never do. While tracking is paused, the routine rests too.
    private var standing: (title: String, detail: String, remaining: Int)? {
        let routine = quietSince.isEmpty ? RoutineToday.entries(items: supplementItems, logs: supplementLogs, skips: supplementSkips, pauses: supplementPauses, now: clock.now) : []
        guard compounds.contains(where: { $0.currentPlan != nil }) || !routine.isEmpty else { return nil }
        let nowMinute = Calendar.current.component(.hour, from: clock.now) * 60 + Calendar.current.component(.minute, from: clock.now)
        var entries = routine
        var late = Set<UUID>()
        for item in items {
            switch item.state {
            case .due:
                if let r = item.plan.reminder {
                    entries.append(DayEntry(.protocolEntry, DaySummary.timed(minuteOfDay: r.hour * 60 + r.minute,
                                                                             label: DaySummary.partOfDay(hour: r.hour), nowMinute: nowMinute)))
                } else {
                    entries.append(DayEntry(.protocolEntry, .pending))
                }
            case .notLogged: late.insert(item.compound.id)
            case .logged: entries.append(DayEntry(.protocolEntry, .logged))
            case .skipped: entries.append(DayEntry(.protocolEntry, .skipped))
            case .dayOff: entries.append(DayEntry(.protocolEntry, .dayOff))
            }
        }
        let line = DaySummary.line(entries, earlierNotLogged: late.count, nextDue: nextUp?.day.shortDisplay)
        return (line.headline, line.detail, line.remaining)
    }

    /// The greeting as written, in royal purple once a plan exists (the
    /// headline then leads); on first run it is the headline itself.
    static func greetingText(_ line: String, name: String, base: Color) -> Text {
        Text(line).foregroundStyle(Theme.primaryText)
    }

    /// Today's facts, with "next due …" in the header tint so the eye finds it.
    static func detailText(_ detail: String) -> Text {
        let parts = detail.components(separatedBy: " · ")
        return parts.enumerated().reduce(Text("")) { acc, p in
            let sep = p.offset == 0 ? Text("") : Text(" · ").foregroundStyle(Theme.secondaryText)
            let lead = "next due "
            let piece: Text
            if p.element.lowercased().hasPrefix(lead) {
                // The words stay quiet; the day itself carries the tint.
                piece = Text(p.element.prefix(lead.count)).foregroundStyle(Theme.secondaryText)
                    + Text(p.element.dropFirst(lead.count)).fontWeight(.semibold).foregroundStyle(Theme.due)
            } else {
                piece = Text(p.element).foregroundStyle(Theme.secondaryText)
            }
            return acc + sep + piece
        }
    }

    /// Takes the person to what is still open: the protocol card when a
    /// protocol is waiting, else the routine, opened.
    private func showPending(_ proxy: ScrollViewProxy) {
        if items.contains(where: { if case .due = $0.state { return true }; return false }) {
            withAnimation(motion) { proxy.scrollTo("today", anchor: .top) }
        } else if showSupplements {
            supplementsExpanded = true
            withAnimation(motion) { proxy.scrollTo("routine", anchor: .top) }
        } else {
            showingRoutine = true
        }
    }

    private func header(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .top) {
            // A debug clock pinned for a demo wins over the minute timer.
            TimelineView(.everyMinute) { context in
                let now = clock.pinned ?? context.date
                let status = standing
                VStack(alignment: .leading, spacing: 6) {
                    // The eyebrow's look, in the header tint at full strength.
                    Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.caption.weight(.semibold)).tracking(1.1).textCase(.uppercase)
                        .foregroundStyle(Theme.headerGold)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .fixedSize(horizontal: false, vertical: true)
                    // At accessibility sizes the greeting gives way to today's
                    // standing, so the next action stays on the first screen.
                    if let line = greeting(at: now), status == nil || !typeSize.isAccessibilitySize {
                        // Tap the greeting to change its style.
                        Button { editingGreeting = true } label: {
                            Self.greetingText(line, name: profileName, base: Theme.primaryText)
                                .font(Theme.display(typeSize.isAccessibilitySize ? .title2 : .largeTitle, weight: .bold))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(line)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHint("Change Home greeting")
                        .accessibilityAction(named: "Change Home greeting") { editingGreeting = true }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            // Ask your record, one tap from the first screen.
            NavigationLink { AskAlbertView() } label: {
                Image(systemName: "magnifyingglass")
                    .font(.headline)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .foregroundStyle(Theme.accent)
                    .frame(width: headerButton, height: headerButton)
                    .background(Theme.well, in: Circle())
            }
            .accessibilityLabel("Ask ALBERT about your record")
            Menu {
                Button { weighing = WeightTarget(editing: nil) } label: { Label("Log weight", systemImage: "scalemass") }
                Button { addingEntry = true } label: { Label("Add a peptide", systemImage: "syringe") }
                Button { addingHormone = true } label: { Label("Add a hormone", systemImage: "drop") }
                Button { addingSupplement = true } label: { Label("Add supplement or medication", systemImage: "pills") }
                Button { addingReading = true } label: { Label("Add a reading", systemImage: "list.clipboard") }
                BodyNotesMenu(opening: $bodyNote)
                Button { showingRecords = true } label: { Label("Attach a document or photo", systemImage: "paperclip") }
            } label: {
                // The greeting's purple on a soft purple well: 7:1 or more in
                // both modes (purple on the green fill would be about 1.3:1).
                Image(systemName: "plus")
                    .font(.headline.weight(.bold))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .foregroundStyle(Theme.greetingPurple)
                    .frame(width: headerButton, height: headerButton)
                    .background(Theme.greetingPurple.opacity(0.14), in: Circle())
                    .background(Theme.well, in: Circle())
            }
            .accessibilityLabel("Add")
        }
            // Where today stands, full width under the header row.
            // Recomputed each minute, so a later item turns due on time and a
            // new local day starts fresh without the app being reopened.
            TimelineView(.everyMinute) { _ in
            if let status = standing {
                // With something still open, the line is the way to it.
                Button { showPending(proxy) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(status.title)
                            .font(Theme.display(typeSize.isAccessibilitySize ? .title3 : .title2, weight: .semibold))
                            .foregroundStyle(Theme.primaryText)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.opacity)
                            .multilineTextAlignment(.leading)
                        if !status.detail.isEmpty || status.remaining > 0 {
                            // One line of text, so it wraps as a sentence.
                            (Self.detailText(status.detail)
                             + Text(status.remaining > 0 ? (status.detail.isEmpty ? "Show what's left ›" : "  Show ›") : "")
                                .fontWeight(.semibold).foregroundStyle(Theme.accent))
                            .font(.subheadline)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Nothing left: not a button, and never dimmed.
                .allowsHitTesting(status.remaining > 0)
                .padding(.top, 2)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint(status.remaining > 0 ? "Shows what is still to record today" : "")
            }
            }
        }
        .animation(motion, value: standing?.title)
        .padding(.top, 12)
    }

    // MARK: Today

    private var items: [TodayItem] {
        TodayBuilder.items(compounds: compounds, logs: logs, now: clock.now)
    }

    private var nextUp: (day: LocalDay, names: [String])? {
        let byID = Dictionary(compounds.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let today = LocalDay(clock.now, in: .current)
        let queue = Upcoming.queue(plans: compounds.compactMap(\.currentPlan),
                                   confirmed: Set(logs.compactMap(\.occurrenceID)), now: clock.now)
            .filter { $0.day > today }
        guard let first = queue.first else { return nil }
        let names = queue.filter { $0.day == first.day }.compactMap { byID[$0.planID]?.name }
        return (first.day, names)
    }

    private var todayCard: some View {
        let list = items
        // One row per peptide: several missed days of the same entry collapse
        // into its most recent one, with the rest counted, never stacked.
        var seenLate = Set<UUID>()
        // Today's doses first; an earlier day never takes today's place.
        let pending = list.filter(\.isActionable).filter { item in
            guard case .notLogged = item.state else { return true }
            return seenLate.insert(item.compound.id).inserted
        }.sorted { a, b in
            if case .due = a.state, case .notLogged = b.state { return true }
            return false
        }
        let done = list.filter { if case .logged = $0.state { return true }; if case .skipped = $0.state { return true }; return false }
        let hasPlans = compounds.contains { $0.currentPlan != nil }
        return VStack(alignment: .leading, spacing: 16) {
            if !hasPlans {
                emptyToday
            } else {
                // Anything still to do comes first, above what is done.
                if !pending.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(pending.enumerated()), id: \.element.id) { index, item in
                            // The next dose is the one filled block, full width;
                            // the rest follow quietly on the rail.
                            Group {
                                if index == 0, case .due = item.state {
                                    row(item, focal: true)
                                        .padding(.bottom, pending.count > 1 ? 18 : 0)
                                } else {
                                    RailRow(state: item.state, isLast: index == pending.count - 1) {
                                        row(item, focal: false)
                                    }
                                }
                            }
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }

                if !done.isEmpty {
                    doneHeader(count: done.count)
                    if doneOpen(done.count) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(done.enumerated()), id: \.element.id) { index, item in
                                RailRow(state: item.state, isLast: index == done.count - 1) {
                                    row(item, focal: false)
                                }
                                .transition(.opacity)
                            }
                        }
                    }
                }

                // The whole stack across the week: rest days, what is logged,
                // what is coming, in one picture. On a quiet day it is the card.
                if !pending.isEmpty || !done.isEmpty { Divider().overlay(Theme.hairline) }
                StackWeekStrip(onOpen: { stackOpen = $0 })
                VialNoticesLine(compounds: compounds)
            }
        }
        .animation(motion, value: list.map(\.id))
        .animation(motion, value: doneChoice)
        .albertCard()
    }

    /// "Done for today · 2" with one control that tucks the entries away or
    /// brings them back. The count stays visible either way.
    private func doneHeader(count: Int) -> some View {
        let doneExpanded = doneOpen(count)
        let large = typeSize.isAccessibilitySize
        // The headline already says "All done for today"; this only labels the list.
        let title = Text("Logged today")
            .font(.headline)
            .foregroundStyle(.primary)
        let badge = Text("\(count)")
            .font(.subheadline.weight(.bold)).monospacedDigit()
            .padding(.horizontal, 9).padding(.vertical, 3)
            .foregroundStyle(Theme.accent)
            .background(Theme.well, in: Capsule())
        let toggle = HStack(spacing: 6) {
            Text(doneExpanded ? "Hide" : "Show")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            Image(systemName: "chevron.down")
                .font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                .rotationEffect(.degrees(doneExpanded ? 180 : 0))
        }
        return Button { doneChoice = !doneExpanded } label: {
            Group {
                if large {
                    // Stacked so nothing breaks mid-word at large text sizes.
                    VStack(alignment: .leading, spacing: 6) {
                        title
                        HStack(spacing: 12) { badge; toggle }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "checkmark.circle")
                            .font(.headline).foregroundStyle(Theme.accent)
                        title
                        badge
                        Spacer(minLength: 8)
                        toggle
                    }
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Logged today, \(count) \(count == 1 ? "peptide" : "peptides")")
        .accessibilityValue(doneExpanded ? "Expanded" : "Collapsed")
        .accessibilityHint(doneExpanded ? "Hides them" : "Shows them")
        .accessibilityAddTraits(.isHeader)
    }

    private var emptyToday: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add what you're running").font(Theme.display(.title2, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("One peptide or a full stack. Mid-cycle starts are fine.")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Label("Kept on this iPhone. No account, nothing else to set up.", systemImage: "lock")
                .font(.caption).foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack { firstRunButtons }
                VStack(alignment: .leading, spacing: 10) { firstRunButtons }
            }
        }
    }

    @ViewBuilder private var firstRunButtons: some View {
                Button("Add your first entry") { addingEntry = true }.buttonStyle(PrimaryCapsule())
                #if DEBUG
                Button("Load sample data") {
                    DefaultSites.seedIfNeeded(context)
                    try? context.save()
                    DemoData.load(into: context, now: clock.now)
                    try? context.save()
                }
                .buttonStyle(QuietCapsule())
                #endif
    }

    @ViewBuilder
    private func row(_ item: TodayItem, focal: Bool) -> some View {
        switch item.state {
        case .due, .notLogged:
            if focal { focalRow(item) } else { actionRow(item) }
        case .logged(let log):
            loggedRow(item, log)
        case .skipped(let log):
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    StateWord(text: "Skipped")
                    Text(item.compound.name).font(.body).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Undo") { remove(log) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    .accessibilityLabel("Undo skip for \(item.compound.name)")
            }
        case .dayOff:
            VStack(alignment: .leading, spacing: 2) {
                StateWord(text: "Day off")
                Text(item.compound.name).font(.body).foregroundStyle(.secondary)
                Text(offDetail(item)).font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Further unlogged days for this entry beyond the one shown.
    private func earlierUnlogged(_ item: TodayItem) -> Int {
        guard case .notLogged(let shown) = item.state else { return 0 }
        return items.filter {
            guard $0.compound.id == item.compound.id, case .notLogged(let d) = $0.state else { return false }
            return d < shown
        }.count
    }

    private func word(_ item: TodayItem) -> String {
        if case .notLogged(let day) = item.state {
            return "Not logged · \(day.relative(to: LocalDay(clock.now, in: item.plan.timeZone)))"
        }
        if let fire = item.plan.reminder.flatMap({ LocalDay(clock.now, in: item.plan.timeZone).date(hour: $0.hour, minute: $0.minute, in: item.plan.timeZone) }) {
            return "Due today · \(fire.formatted(date: .omitted, time: .shortened))"
        }
        return "Due today"
    }

    private func shortWord(_ item: TodayItem) -> String {
        if case .notLogged = item.state { return "Not logged" }
        return "Due today"
    }

    private func position(_ item: TodayItem) -> String {
        let today = LocalDay(clock.now, in: item.plan.timeZone)
        return [item.plan.cadence.summary, item.plan.position(on: today)?.label].compactMap { $0 }.joined(separator: " · ")
    }

    private func target(_ item: TodayItem) -> LogTarget {
        var t = LogTarget(compound: item.compound, occurrenceID: item.occurrenceID)
        if case .notLogged(let day) = item.state {
            // Open on the day it was scheduled, at this time of day.
            let c = Calendar.current.dateComponents([.hour, .minute], from: clock.now)
            t.defaultTime = day.date(hour: c.hour ?? 12, minute: c.minute ?? 0, in: item.plan.timeZone)
            t.scheduledDay = day
        }
        return t
    }

    /// The next thing to do: a quiet amber card whose Log button is the one filled action.
    private func focalRow(_ item: TodayItem) -> some View {
        Button { logging = target(item) } label: {
            VStack(alignment: .leading, spacing: 10) {
                // At large text sizes the card keeps only what is needed to act,
                // so the Log button stays on the first screen.
                let large = typeSize.isAccessibilitySize
                Text(large ? shortWord(item) : word(item))
                    .font(.caption.weight(.bold)).tracking(0.9).textCase(.uppercase)
                    .foregroundStyle(Theme.due)
                Text(item.compound.name)
                    .font(Theme.display(large ? .title3 : .title, weight: .bold))
                    .multilineTextAlignment(.leading)
                AmountText(amount: item.compound.usualAmount, unit: item.compound.unit, font: large ? .body : .title3)
                if !large { Text(position(item)).font(.subheadline).foregroundStyle(Theme.secondaryText) }
                Label("Log", systemImage: "syringe")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent, in: Capsule())
                    .padding(.top, 4)
            }
            .foregroundStyle(Theme.primaryText)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Quiet amber ground with an amber edge: "due" is said by the
            // word and the edge, and the only filled colour is the Log button.
            .background(Theme.dueFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.due.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(Pressable())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Log \(item.compound.name), \(item.compound.usualAmount.plain) \(item.compound.unit), \(word(item))")
        .accessibilityAddTraits(.isButton)
    }

    private func actionRow(_ item: TodayItem) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                             : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        var late = false
        if case .notLogged = item.state { late = true }
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                // An earlier day is a fact: said plainly in the waiting
                // amber, with one way to settle it. Never red, never a count.
                if case .notLogged(let day) = item.state {
                    Text("Overdue · \(day.shortDisplay)")
                        .font(.caption.weight(.heavy)).tracking(0.9).textCase(.uppercase)
                        .foregroundStyle(Theme.due)
                        .lineLimit(stacked ? nil : 1).minimumScaleFactor(0.75)
                } else {
                    StateWord(text: word(item))
                        .lineLimit(stacked ? nil : 1).minimumScaleFactor(0.75)
                }
                Text(item.compound.name).font(.headline)
                AmountText(amount: item.compound.usualAmount, unit: item.compound.unit, font: .subheadline)
                    .foregroundStyle(.secondary)
                if late {
                    let more = earlierUnlogged(item)
                    if more > 0 {
                        Text("\(more) earlier day\(more == 1 ? "" : "s") not logged too")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(position(item)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .layoutPriority(1)
            if !stacked { Spacer(minLength: 8) }
            if case .notLogged(let day) = item.state, let occ = item.occurrenceID {
                // An earlier day asks one question before anything is saved.
                Button { resolving = occ } label: {
                    Text("Resolve")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .foregroundStyle(Theme.onPurple)
                        .background(Theme.greetingPurple, in: Capsule())
                }
                .buttonStyle(Pressable())
                .fixedSize()
                .accessibilityLabel("Resolve \(item.compound.name), due \(day.shortDisplay)")
                .popover(isPresented: Binding(get: { resolving == occ }, set: { if !$0 { resolving = nil } }),
                         arrowEdge: .bottom) {
                    ConfirmDoseView(name: item.compound.name, day: day, today: LocalDay(clock.now, in: item.plan.timeZone),
                                    onTookThen: { after(target(item)) },
                                    onTakingNow: {
                                        var t = LogTarget(compound: item.compound, occurrenceID: occ)
                                        t.scheduledDay = day
                                        after(t)
                                    },
                                    onSkipped: {
                                        resolving = nil
                                        skip(item.compound, occurrenceID: occ, at: target(item).defaultTime ?? clock.now)
                                    })
                    .presentationCompactAdaptation(.popover)
                    .onDisappear {
                        guard let t = pendingLog else { return }
                        pendingLog = nil
                        logging = t
                    }
                    // Solid, so the card behind never shows through the words.
                    .presentationBackground(Theme.card)
                }
            } else {
                // The focal card is the one filled thing on Home; every other
                // dose due today gets a quiet button.
                Button { logging = target(item) } label: { Label("Log", systemImage: "syringe") }
                    .buttonStyle(QuietCapsule())
                    .fixedSize()
                    .accessibilityLabel("Log \(item.compound.name), \(word(item))")
            }
        }
    }

    /// Closes the pop-up; the log sheet opens once it has gone (see the
    /// pop-up's onDisappear), since iOS drops a sheet asked for mid-dismissal.
    private func after(_ open: LogTarget) {
        pendingLog = open
        resolving = nil
    }

    /// A logged entry stays here all day as the way back to the record.
    private func loggedRow(_ item: TodayItem, _ log: LogEvent) -> some View {
        let fresh = notice?.eventID == log.id
        return Button {
            logging = LogTarget(compound: item.compound, editing: log)
        } label: {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    StateWord(text: "Logged · \(log.eventTime.formatted(date: .omitted, time: .shortened))")
                    Text(item.compound.name).font(.body.weight(.medium))
                    Text("\(log.amount.plain) \(log.unit) · \(log.site?.name ?? "site not recorded")")
                        .font(.subheadline).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                if !typeSize.isAccessibilitySize {
                    Text("Edit").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(fresh ? 10 : 0)
            .background(fresh ? Theme.well : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .animation(motion, value: fresh)
        .accessibilityLabel("Logged \(item.compound.name), \(log.amount.plain) \(log.unit), \(log.site?.name ?? "site not recorded"), at \(log.eventTime.formatted(date: .omitted, time: .shortened))")
        .accessibilityHint("Edit this peptide")
    }

    private func offDetail(_ item: TodayItem) -> String {
        let today = LocalDay(clock.now, in: item.plan.timeZone)
        var parts: [String] = []
        if let p = item.plan.position(on: today) { parts.append(p.label) }
        if let back = item.plan.nextDay(after: today) { parts.append("back \(back.shortDisplay)") }
        return parts.joined(separator: " · ")
    }

    // MARK: Reminders

    /// Routes a tapped reminder: the log sheet for that day if it is still
    /// open, otherwise an honest account of what happened to it.
    private func open(reminderFor occurrenceID: String) {
        guard let target = ReminderTarget(occurrenceID: occurrenceID) else { return }
        let compound = allCompounds.first { $0.id == target.planID }
        var answered: [String: Bool] = [:]
        for log in logs { if let o = log.occurrenceID { answered[o] = log.isSkip } }
        let state = ReminderLanding.resolve(target: target, occurrenceID: occurrenceID,
                                            plan: compound?.history?.plan(on: target.day) ?? compound?.currentPlan,
                                            answered: answered)
        if state == .open, let compound {
            var t = LogTarget(compound: compound, occurrenceID: occurrenceID)
            t.scheduledDay = target.day
            if target.day != LocalDay(clock.now, in: compound.currentPlan?.timeZone ?? .current) {
                let c = Calendar.current.dateComponents([.hour, .minute], from: clock.now)
                t.defaultTime = target.day.date(hour: c.hour ?? 12, minute: c.minute ?? 0,
                                                in: compound.currentPlan?.timeZone ?? .current)
            }
            logging = t
        } else {
            landing = Landing(state: state, day: target.day, compound: compound,
                              log: logs.first { $0.occurrenceID == occurrenceID })
        }
    }

    // MARK: Actions

    /// Called by the sheet only after the change has been saved.
    private func saved(_ event: LogEvent, before: LogSnapshot?) {
        notice = Receipts.saved(event, before: before, context: context, now: clock.now)
    }

    private func skip(_ compound: Compound, occurrenceID: String, at time: Date) {
        guard !logs.contains(where: { $0.occurrenceID == occurrenceID }) else { return }
        let event = LogEvent(occurrenceID: occurrenceID, amount: 0, unit: compound.unit,
                             eventTime: time, zoneID: TimeZone.current.identifier,
                             recordedAt: Date(), isSkip: true)
        context.insert(event)
        event.compound = compound
        guard (try? context.save()) != nil else { context.rollback(); return }
        notice = Receipts.skipped(event, context: context, now: clock.now)
    }

    /// Removes a record directly (the Undo on a skipped row).
    private func remove(_ event: LogEvent) {
        if notice?.eventID == event.id { notice = nil }
        withAnimation(motion) {
            context.delete(event)
            try? context.save()
        }
    }

}

private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.font(.caption.weight(.bold))
        }
    }
}

private extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
}
