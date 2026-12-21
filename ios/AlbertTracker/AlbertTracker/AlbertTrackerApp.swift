import AlbertCore
import SwiftData
import SwiftUI
import UserNotifications

@main
struct AlbertTrackerApp: App {
    @State private var clock = AppClock.fromLaunchArguments()

    init() {
        // Set before launch finishes so a tap that opened the app is not lost.
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        ReminderScheduler.registerCategories()
    }

    /// Opened once at launch. If the store cannot be opened the app says so
    /// and leaves the file alone; it never deletes data to recover.
    private let store: Result<ModelContainer, Error> = Result {
        try ModelContainer(for: Schema(versionedSchema: AlbertSchema.current),
                           migrationPlan: AlbertMigrationPlan.self)
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                RootView()
                    .environment(clock)
                    .modelContainer(container)
            case .failure(let error):
                StoreErrorView(detail: error.localizedDescription)
            }
        }
    }
}

struct StoreErrorView: View {
    let detail: String

    var body: some View {
        ContentUnavailableView {
            Label("ALBERT could not open its data", systemImage: "exclamationmark.triangle")
        } description: {
            Text("Your records have not been deleted. Update ALBERT if an update is available, or restore this phone from its backup. If the problem continues, contact support and include this message:\n\n\(detail)")
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppClock.self) private var clock
    @Query private var versions: [PlanVersion]
    @Query private var logs: [LogEvent]
    @Query private var compounds: [Compound]

    @State private var tab: AppTab = .home
    @State private var zoneChanges = 0
    private var reminders = ReminderScheduler.shared
    private var router = ReminderRouter.shared

    var body: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab)
                .warmText()
                .tabItem { Label("Home", systemImage: "house") }
                .tag(AppTab.home)
            DoseTrackerView()
                .warmText()
                .tabItem { Label("Protocols", systemImage: "syringe") }
                .tag(AppTab.doses)
            ProgressTab()
                .warmText()
                .tabItem { Label("Progress", systemImage: "chart.xyaxis.line") }
                .tag(AppTab.progress)
            DataView()
                .warmText()
                .tabItem { Label("Data", systemImage: "externaldrive") }
                .tag(AppTab.data)
        }
        .tint(Theme.accent)
        .modifier(OpenedFileFlow())
        .background(DocumentIndexing())
        .background(EveningNotificationSync())
        .onAppear {
            DefaultSites.seedIfNeeded(context)
            #if DEBUG
            // -albertAsk "question": behaves like "Ask ALBERT" from Siri, for testing.
            if let q = UserDefaults.standard.string(forKey: "albertAsk"), !q.isEmpty { AskRouter.shared.question = q }
            DebugHooks.run(context: context, now: clock.now)
            // -albertOpenReminder <occurrenceID>: the same route a tapped
            // reminder takes, for checking every landing state.
            if let occ = UserDefaults.standard.string(forKey: "albertOpenReminder") {
                ReminderRouter.shared.occurrenceID = occ
            }
            #endif
        }
        // Re-check the notification queue whenever anything that affects it
        // changes: a plan revision, a confirmed or skipped entry, a removed
        // entry, or the app coming back to the foreground.
        .task(id: syncToken) {
            guard scenePhase == .active else { return }
            await ReminderScheduler.shared.sync(
                plans: compounds.compactMap(\.currentPlan),
                names: Dictionary(compounds.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                confirmed: Set(logs.compactMap(\.occurrenceID)),
                now: clock.now)
            #if DEBUG
            await ReminderScheduler.shared.debugFireSoon(
                plans: compounds.compactMap(\.currentPlan),
                names: Dictionary(compounds.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                confirmed: Set(logs.compactMap(\.occurrenceID)), now: clock.now)
            #endif
        }
        // Travel: reminders are queued as absolute times, so a zone change
        // re-checks the queue against each plan's own zone.
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in zoneChanges += 1 }
        // A tapped reminder lands on Home, which opens the occurrence.
        .onChange(of: router.occurrenceID) { _, id in if id != nil { tab = .home } }
        .onChange(of: router.showHome) { _, go in if go { tab = .home; router.showHome = false } }
        .onChange(of: AskRouter.shared.question) { _, q in if q != nil { tab = .home } }
    }

    private var syncToken: Int {
        var hasher = Hasher()
        hasher.combine(scenePhase)
        hasher.combine(compounds.count)
        hasher.combine(versions.count)
        hasher.combine(Set(logs.compactMap(\.occurrenceID)))
        hasher.combine(compounds.map(\.name))
        hasher.combine(reminders.prefs)
        hasher.combine(zoneChanges)
        hasher.combine(TimeZone.current.identifier)
        return hasher.finalize()
    }
}

#if DEBUG
/// Launch-argument hooks so the export and restore paths can be checked
/// without driving the system file picker. Debug builds only.
///   -albertDemo 1          loads the fictional sample data if the store is empty
///   -albertExport 1        writes backup.json and history.csv to Documents
///   -albertImport <path>   previews and applies a backup, twice
/// Results are written to Documents/debug-result.txt.
@MainActor
enum DebugHooks {
    static var ran = false

    static func run(context: ModelContext, now: Date) {
        guard !ran else { return }
        ran = true
        let defaults = UserDefaults.standard
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var lines: [String] = []
        if defaults.bool(forKey: "albertReportMotion") {
            lines.append("UIAccessibility.isReduceMotionEnabled=\(UIAccessibility.isReduceMotionEnabled)")
        }

        if defaults.bool(forKey: "albertDemo"),
           ((try? context.fetchCount(FetchDescriptor<Compound>())) ?? 0) == 0 {
            try? context.save()
            DemoData.load(into: context, now: now)
            try? context.save()
            lines.append("demo loaded")
        }

        if defaults.bool(forKey: "albertExport") {
            do {
                let file = try BackupService.snapshot(context, now: now)
                try BackupCodec.encode(file).write(to: docs.appendingPathComponent("backup.json"))
                try Data(try BackupService.csv(context).utf8).write(to: docs.appendingPathComponent("history.csv"))
                try Data(try BackupService.weightsCSV(context).utf8).write(to: docs.appendingPathComponent("progress.csv"))
                lines.append("export ok: compounds=\(file.compounds.count) plans=\(file.plans.count) logs=\(file.logs.count) sites=\(file.sites.count) weights=\(file.weights?.count ?? 0) photos=\(PhotoStore.shared.count) checkIns=\(file.checkIns?.count ?? 0) corrections=\(file.corrections?.count ?? 0) suppItems=\(file.supplementItems?.count ?? 0) suppLogs=\(file.supplementLogs?.count ?? 0) attachments=\(file.attachments?.count ?? 0) measurements=\(file.measurements?.count ?? 0)")
            } catch { lines.append("export failed: \(error.localizedDescription)") }
        }

        if let path = defaults.string(forKey: "albertImport") {
            for pass in 1...2 {
                do {
                    let before = try context.fetchCount(FetchDescriptor<LogEvent>())
                    let (plan, manifest) = try BackupService.previewVerified(try Data(contentsOf: URL(fileURLWithPath: path)), context: context)
                    lines.append("fingerprint: \(manifest.map { "verified \($0.shortFingerprint), \($0.doseCount) doses, \($0.correctionCount) corrections" } ?? "none in file")")
                    try BackupService.apply(plan, context: context)
                    let after = try context.fetchCount(FetchDescriptor<LogEvent>())
                    lines.append("import pass \(pass): added compounds=\(plan.compounds.count) plans=\(plan.plans.count) logs=\(plan.logs.count) weights=\(plan.weights.count) photos=\(plan.photos.count) checkIns=\(plan.checkIns.count) corrections=\(plan.corrections.count) suppItems=\(plan.supplementItems.count) suppLogs=\(plan.supplementLogs.count) attachments=\(plan.attachments.count) sites=\(plan.sites.count) remappedSites=\(plan.siteRemap.count) alreadyPresent=\(plan.alreadyPresent) logCount \(before)->\(after)")
                } catch {
                    let count = (try? context.fetchCount(FetchDescriptor<LogEvent>())) ?? -1
                    lines.append("import pass \(pass) rejected: \(error.localizedDescription) logCount=\(count)")
                }
            }
        }

        // Debug only: read every file in Documents/readtest and report what was found.
        if defaults.bool(forKey: "albertReadTest") {
            let dir = docs.appendingPathComponent("readtest")
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
            Task { @MainActor in
                var out: [String] = []
                for name in files {
                    guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { continue }
                    var o = await TextReader.read(data: data, isPDF: name.hasSuffix(".pdf"))
                    var line = "\(name): pages \(o.pagesRead)/\(o.pageCount) issues=\(o.issues.map(\.rawValue)) secondPass=\(o.usedSecondPass)"
                    line += " found=\(o.result.candidates.map { "\($0.kind.rawValue)=\($0.value)\($0.unit)\($0.needsCareCheck ? "(check)" : "")" })"
                    line += " date=\(o.result.date?.description ?? "-")"
                    while o.pagesRead < o.pageCount {
                        o = await TextReader.read(data: data, isPDF: true, continuing: o)
                        line += " | after pages 1-\(o.pagesRead): \(o.result.candidates.map { "\($0.kind.rawValue)=\($0.value)" })"
                    }
                    line += "\n   first: \(o.lines.map(\.text).joined(separator: " ¦ "))"
                    if o.usedSecondPass { line += "\n   second: \(o.enhancedLines.map(\.text).joined(separator: " ¦ "))" }
                    out.append(line)
                }
                try? out.joined(separator: "\n").write(to: docs.appendingPathComponent("readtest-result.txt"), atomically: true, encoding: .utf8)
            }
        }

        if defaults.bool(forKey: "albertStaleUndoTest") {
            lines += staleUndoTest(context: context, now: now)
        }

        if defaults.bool(forKey: "albertHealthTest") {
            Task { await healthTest(context: context, now: now, docs: docs) }
        }

        if !lines.isEmpty {
            try? lines.joined(separator: "\n").write(
                to: docs.appendingPathComponent("debug-result.txt"), atomically: true, encoding: .utf8)
        }
    }
    /// Runs the Doses-tab stale-Undo case on the real store, through the same
    /// correction, receipt and Undo code the screens use: move an older dose
    /// to another day and site, correct it again, then try the first receipt's
    /// Undo. Leaves the record as it started.
    static func staleUndoTest(context: ModelContext, now: Date) -> [String] {
        let zone = TimeZone.current
        let today = LocalDay(now, in: zone)
        func all() -> [LogEvent] { (try? context.fetch(FetchDescriptor<LogEvent>())) ?? [] }
        let sites = (try? context.fetch(FetchDescriptor<Site>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard let event = all()
                .filter({ $0.compound?.name == "Sample Peptide 2" && !$0.isSkip
                          && today.days(since: LocalDay($0.eventTime, in: zone)) >= 3 })
                .max(by: { $0.eventTime < $1.eventTime }),
              let compound = event.compound,
              let newSite = sites.first(where: { $0.name == "Left glute" }) else {
            return ["stale test: no suitable record"]
        }
        let id = event.id
        func state(_ label: String) -> String {
            guard let e = Receipts.record(id, in: context) else { return "\(label): record gone" }
            let number = compound.numberedDoses(in: all()).first { $0.record.id == id }?.number ?? -1
            let revisions = ((try? context.fetch(FetchDescriptor<LogRevision>())) ?? []).filter { $0.logID == id }.count
            return "\(label): id=\(id.uuidString.prefix(8)) \(e.amount.plain) \(e.unit) · \(LocalDay(e.eventTime, in: zone)) · \(e.site?.name ?? "no site") · Dose #\(number) · corrections noted=\(revisions)"
        }
        var out = [state("original")]
        let originalSnapshot = event.snapshot

        // 1. Move it four days earlier and to another site.
        let movedTime = event.eventTime.addingTimeInterval(-4 * 86_400)
        let taken = Set(all().filter { $0.id != id }.compactMap(\.occurrenceID))
        let occ = compound.plan(at: movedTime)?.occurrenceID(forEventAt: movedTime, taken: taken)
        guard let before1 = Receipts.correct(event, amount: event.amount, unit: event.unit, eventTime: movedTime,
                                             site: newSite, occurrenceID: occ, context: context),
              (try? context.save()) != nil else { return out + ["move failed"] }
        let first = Receipts.saved(event, before: before1, context: context, now: now)
        out.append("first receipt: \(first.headline) · \(first.entry) · \(first.detail)")
        out.append(state("after move"))

        // 2. Correct it again: a different amount.
        guard let before2 = Receipts.correct(event, amount: 300, unit: event.unit, eventTime: event.eventTime,
                                             site: event.site, occurrenceID: event.occurrenceID, context: context),
              (try? context.save()) != nil else { return out + ["second edit failed"] }
        let second = Receipts.saved(event, before: before2, context: context, now: now)
        out.append("second receipt: \(second.headline) · \(second.detail)")

        // 3. Try the first receipt's Undo.
        let stale = Receipts.undo(first.ticket!, context: context)
        out.append("Undo on FIRST receipt -> \(stale.headline): \(stale.detail)")
        out.append(state("after stale Undo"))

        // 4. Undo the second change, then the first, in order.
        let undo2 = Receipts.undo(second.ticket!, context: context)
        out.append("Undo on SECOND receipt -> \(undo2.headline) · \(undo2.detail)")
        let undo1 = Receipts.undo(first.ticket!, context: context)
        out.append("Undo on FIRST receipt again -> \(undo1.headline) · \(undo1.detail)")
        out.append(state("final"))
        out.append("final equals original: \(Receipts.record(id, in: context)?.snapshot == originalSnapshot)")
        return out
    }

    /// Drives the import through its awkward cases with the fixture source and
    /// writes what happened to Documents/health-result.txt.
    static func healthTest(context: ModelContext, now: Date, docs: URL) async {
        let defaults = UserDefaults.standard
        let health = HealthStore.shared
        var lines: [String] = []
        func counts() -> String {
            "weight=\(health.of(.weight).count) steps=\(health.of(.steps).count) workouts=\(health.of(.workout).count)"
        }
        func result() -> String {
            guard let r = health.lastResult else { return "no result" }
            return "added=\(r.added) updated=\(r.updated) removed=\(r.removed) unchanged=\(r.unchanged)"
        }
        func manual() -> String {
            let w = (try? context.fetchCount(FetchDescriptor<WeightEntry>())) ?? -1
            let l = (try? context.fetchCount(FetchDescriptor<LogEvent>())) ?? -1
            let c = (try? context.fetchCount(FetchDescriptor<CheckIn>())) ?? -1
            return "manualWeighIns=\(w) photos=\(PhotoStore.shared.count) doses=\(l) checkIns=\(c)"
        }
        defaults.set(true, forKey: "health.fixture")
        defaults.set("normal", forKey: "health.fixtureVariant")
        health.stopImporting(); health.clearImported()
        lines.append("before: \(counts()) | \(manual())")

        health.connect()
        await health.setEnabled(.weight, true, now: now)
        lines.append("weight only: \(counts()) | \(result())")

        await health.setEnabled(.steps, true, now: now)
        await health.setEnabled(.workout, true, now: now)
        lines.append("all three: \(counts())")

        // Compare one day's de-duplicated steps with a naive sum of the raw samples.
        let zone = TimeZone.current
        let today = LocalDay(now, in: zone)
        let yesterday = today.adding(days: -1)
        let source = health.source(now: now)
        let raw = (try? await source.fetch([.steps, .workout], from: health.windowStart(now: now), to: now)) ?? []
        let naive = raw.filter { $0.kind == .steps && LocalDay($0.start, in: zone) == yesterday }.reduce(0.0) { $0 + $1.value }
        let kept = health.of(.steps).first { $0.day == yesterday }
        lines.append("steps yesterday: naiveSum=\(Int(naive)) counted=\(Int(kept?.value ?? -1)) sources=\(kept?.sourceName ?? "-")")
        let merged = health.of(.workout).filter { !$0.alsoRecordedBy.isEmpty }.map { "\($0.sourceName)+\($0.alsoRecordedBy.joined())" }
        lines.append("workouts: rawRecords=\(raw.filter { $0.kind == .workout }.count) sessions=\(health.of(.workout).count) merged=\(merged)")
        let manualWeights = (try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []
        lines.append("weights: imported=\(health.of(.weight).count) distinctFromManual=\(health.distinctWeights(manual: manualWeights).count)")

        await health.refresh(now: now)
        lines.append("refresh again: \(counts()) | \(result())")

        defaults.set("deleted", forKey: "health.fixtureVariant")
        await health.refresh(now: now)
        lines.append("two source records deleted: \(counts()) | \(result())")

        defaults.set("stale", forKey: "health.fixtureVariant")
        await health.refresh(now: now)
        let age = HealthInsights.daysSinceLatest(.steps, in: health.of(.steps), today: today)
        let insight = HealthInsights.steps(health.of(.steps), today: today) == nil ? "none" : "present"
        lines.append("stale source: \(counts()) | newest steps \(age ?? -1) days old | 7-day insight=\(insight)")

        defaults.set("empty", forKey: "health.fixtureVariant")
        await health.refresh(now: now)
        lines.append("empty source: \(counts()) | \(result())")

        defaults.set("normal", forKey: "health.fixtureVariant")
        await health.refresh(now: now)
        health.clearImported()
        lines.append("after clear: \(counts()) | \(manual())")

        // Leave the demo connected with everything on.
        await health.refresh(now: now)
        lines.append("demo state: \(counts())")
        try? lines.joined(separator: "\n").write(to: docs.appendingPathComponent("health-result.txt"),
                                                  atomically: true, encoding: .utf8)
    }
}
#endif
