import AlbertCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct DataView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Environment(\.openURL) private var openURL
    @Query private var logs: [LogEvent]
    @AppStorage(Profile.nameKey) private var profileName = ""
    @AppStorage(GreetingStore.key) private var greetingRaw = ""
    @State private var showingPro = false
    @AppStorage(Appearance.key) private var appearanceRaw = Appearance.light.rawValue
    @AppStorage(SupplementPrefs.showOnHome) private var showSupplements = true
    @AppStorage(BodyPrefs.show(.weight)) private var showWeight = true
    @AppStorage(BodyPrefs.show(.muscle)) private var showMuscle = true
    @AppStorage(BodyPrefs.show(.bodyFat)) private var showFat = true
    @AppStorage(BodyPrefs.goal(.weight)) private var weightGoal = ""
    @AppStorage(BodyPrefs.goal(.muscle)) private var muscleGoal = ""
    @AppStorage(BodyPrefs.goal(.bodyFat)) private var fatGoal = ""
    @State private var settingGoal = false
    @Query private var supplementItems: [SupplementItem]
    @Query private var attachments: [RecordAttachment]
    @Query private var removedDoses: [RemovedDose]
    @Query private var removedRecords: [RemovedRecord]
    @AppStorage(RecordTrail.lastBackupKey) private var lastBackup: Double = 0

    private var reminders = ReminderScheduler.shared

    private var reminderSummary: String {
        let p = reminders.prefs
        guard p.enabled else { return "Off" }
        if reminders.authorization == .denied { return "Off in iOS Settings" }
        switch p.mode {
        case .priority: return "Priority only"
        case .all: return "All peptides"
        case .choose: return "\(p.chosen.count) chosen"
        }
    }

    @State private var exporting: ExportDocument?
    @State private var exportType: UTType = .json
    @State private var exportName = ""
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: ImportPlan?
    @State private var pendingManifest: BackupFile.Manifest?
    /// What the last JSON export held, shown once the file is saved.
    @State private var exportedManifest: BackupFile.Manifest?
    @State private var message: String?
    @State private var confirmErase = false

    @AppStorage(VoicePrefs.identifier) private var voiceID = ""
    private var voiceName: String {
        guard let v = VoiceCatalog.chosen() else { return "Default" }
        return (voiceID.isEmpty ? "Best · " : "") + v.name
    }

    private var goalsSummary: String {
        let set = [(BodyMetric.weight, weightGoal), (.muscle, muscleGoal), (.bodyFat, fatGoal)].filter { !$0.1.isEmpty }.map(\.0.title)
        return set.isEmpty ? "None" : set.joined(separator: ", ")
    }

    var body: some View {
        NavigationStack {
            Form {
                // Every 90 days while importing: what ALBERT reads, and a way to change it.
                SourceCheckSection()
                Section {
                    Picker("Appearance", selection: $appearanceRaw) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Appearance")
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("Light is the default. Match iPhone follows your iPhone's own light or dark setting.")
                }
                Section {
                    TextField("Your name", text: $profileName)
                        .textContentType(.givenName)
                } header: {
                    Text("Profile")
                } footer: {
                    NavigationLink {
                        GreetingEditor()
                    } label: {
                        LabeledContent("Home Greeting",
                                       value: GreetingStore.summary(GreetingStore.decode(greetingRaw),
                                                                    name: profileName, now: clock.now))
                    }
                    Text("Used for the greeting on Home. Kept on this device only.")
                }

                Section {
                    Button { showingPro = true } label: {
                        Label { LabeledContent("ALBERT Pro", value: ProStore.shared.isPro ? "Active" : "See plans") } icon: {
                            Image(systemName: "checkmark.seal").foregroundStyle(Theme.accent)
                        }
                    }
                    .foregroundStyle(Theme.primaryText)
                    .sheet(isPresented: $showingPro) { PaywallView() }
                }

                Section {
                    NavigationLink { ReminderSettingsView() } label: {
                        Label { LabeledContent("Reminders", value: reminderSummary) } icon: {
                            Image(systemName: "bell").foregroundStyle(Theme.accent)
                        }
                    }
                } footer: {
                    Text("Local reminders from this iPhone only. Private on the lock screen unless you choose otherwise.")
                }

                WorthWatchingSection()
                EveningCheckInSection()
                BodyNotesSection()

                QuietSection()

                Section {
                    NavigationLink {
                        YourRecordView()
                    } label: {
                        Label("Your Record", systemImage: "magnifyingglass")
                    }
                    NavigationLink {
                        RecordPacketView()
                    } label: {
                        Label("Record packet for a visit", systemImage: "doc.text")
                    }
                    NavigationLink {
                        RecordActivityView()
                    } label: {
                        Label("Record activity", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        RemovedDosesView()
                    } label: {
                        let open = removedDoses.filter(\.isOpen).count + removedRecords.filter(\.isOpen).count
                        Label { LabeledContent("Removed entries", value: open == 0 ? "None" : "\(open)") } icon: {
                            Image(systemName: "tray")
                        }
                    }
                } header: {
                    Text("Your record")
                } footer: {
                    Text("One record, kept as it happened. Every dose keeps when it happened, when you wrote it down and every correction since. Nothing leaves it without a trace: a removed dose, weigh-in or supplement entry is kept and can be put back.")
                }

                Section {
                    NavigationLink {
                        RecordsView()
                    } label: {
                        LabeledContent("Records", value: attachments.isEmpty ? "None yet" : "\(attachments.count)")
                    }
                    ReadingsImportButton()
                } footer: {
                    Text("Lab results, scan photos and documents you choose to keep. Stored on this iPhone and included in backups. ALBERT never interprets them; it can read numbers from a scan when you ask, and adds them only when you confirm. Past readings you kept in a spreadsheet (a CSV file) can be brought in the same way: you tick each one first.")
                }

                Section {
                    NavigationLink {
                        SupplementListView()
                    } label: {
                        let count = supplementItems.filter { $0.archivedAt == nil }.count
                        LabeledContent("Supplements & Medications", value: count == 0 ? "Set up" : "\(count)")
                    }
                    Toggle("Show on Home", isOn: $showSupplements)
                } footer: {
                    Text("Optional. Vitamins, minerals, supplements and medications you want to record, kept apart from your protocols.")
                }

                Section {
                    Toggle("Weight", isOn: $showWeight)
                    Toggle("Muscle", isOn: $showMuscle)
                    Toggle("Body fat", isOn: $showFat)
                    Button { settingGoal = true } label: {
                        LabeledContent("Goals", value: goalsSummary)
                    }
                    .foregroundStyle(.primary)
                } header: {
                    Text("Body on Home")
                } footer: {
                    Text("Home shows each latest number and how it differs from the one before, below what's due today. Each appears once you have an entry: a weigh-in, or body fat and muscle from a scan or Add a reading. Turned off, they stay in Progress and Your Record. Goals are optional and only show as a distance.")
                }
                .sheet(isPresented: $settingGoal) { BodyGoalsSheet() }

                Section {
                    NavigationLink { VoicePickerView() } label: {
                        LabeledContent("Voice", value: voiceName)
                    }
                } header: {
                    Text("Voice")
                } footer: {
                    Text("The voice that reads answers aloud, on this iPhone. Ask by voice with the mic in Your Record, or say “Ask ALBERT” to Siri.")
                }

                Section {
                    NavigationLink {
                        ConnectedSourcesView()
                    } label: {
                        LabeledContent("Connected Sources",
                                       value: HealthStore.shared.connected ? "Apple Health" : "None")
                    }
                } footer: {
                    Text("Optional. Bring in weight, steps and workouts you already collect. They appear on Progress, apart from your own records.")
                }

                Section {
                    Button("Export history (CSV)") { export(csv: true) }
                    Button("Export progress (CSV)") { exportProgress() }
                    Button("Save a backup") { export(csv: false) }
                } header: {
                    Text("Export")
                } footer: {
                    Text("Exported files contain your records in readable form. Keep them somewhere you trust. \(logs.count) log records on this device. A backup includes your progress photos, so it can be large; the CSV files do not. Records read from Apple Health are never included.")
                }

                Section {
                    Button("Restore from a backup") { showImporter = true }
                } header: {
                    Text("Restore")
                } footer: {
                    Text("You will see what a backup would add before anything changes. Records already on this device are never duplicated or overwritten.")
                }

                Section {
                    Button("Erase all data", role: .destructive) { confirmErase = true }
                } footer: {
                    Text("Erases every peptide, hormone, plan, log record, removed dose, weight, measurement, photo, document, lab value, supplement and check-in from this device and cancels all reminders. Files you have already exported are not affected.")
                }

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your records stay on this iPhone. ALBERT has no account, no server and no analytics, and sends nothing anywhere.")
                        Text("If your iPhone backs up to iCloud or a computer, that backup includes ALBERT's records, photos and documents, as it does for your other apps. Records read from Apple Health are left out.")
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .albertList()
            .navigationTitle("Data")
            .task { await reminders.refreshStatus() }
            .fileExporter(isPresented: $showExporter, document: exporting,
                          contentType: exportType, defaultFilename: exportName) { result in
                switch result {
                case .failure(let error): message = error.localizedDescription
                case .success:
                    if let m = exportedManifest {
                        lastBackup = clock.now.timeIntervalSince1970
                        message = "Saved: \(m.contents). Fingerprint \(m.shortFingerprint). Restoring this file checks every record against that fingerprint."
                    }
                }
                exportedManifest = nil
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
            .alert("Restore this backup?", isPresented: Binding(
                get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } })) {
                Button("Cancel", role: .cancel) { pendingImport = nil }
                Button("Restore") { applyImport() }
            } message: {
                Text((pendingImport.map(Self.describe) ?? "") + (pendingManifest.map {
                    "\n\nThis file matches its fingerprint \($0.shortFingerprint): \($0.contents)."
                } ?? "\n\nThis older file has no fingerprint; its records were checked one by one."))
            }
            .confirmationDialog("Erase all data?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Erase \(logs.count) log records, every peptide and all weights", role: .destructive) { eraseAll() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This cannot be undone. Save a backup first if you may want your records back.")
            }
            .alert("ALBERT", isPresented: Binding(
                get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    static func describe(_ plan: ImportPlan) -> String {
        "Adds \(plan.compounds.count) peptides, \(plan.plans.count) plan revisions, \(plan.logs.count) log records, \(plan.weights.count) weight entries, \(plan.photos.count) photos, \(plan.checkIns.count) check-ins, \(plan.corrections.count) correction notes, \(plan.supplementItems.count) supplements and medications, \(plan.supplementLogs.count) supplement entries, \(plan.attachments.count) attached files, \(plan.removals.count + plan.removedWeights.count + plan.removedSupplementLogs.count) removed entries, \(plan.bodyNotes.water.count + plan.bodyNotes.bowel.count + plan.bodyNotes.areaNotes.count) body notes and \(plan.sites.count) sites. \(plan.alreadyPresent) records are already on this device and will be left as they are."
    }

    private func eraseAll() {
        do {
            try context.save()
            // Deleting an entry removes its plans and logs with it.
            for compound in try context.fetch(FetchDescriptor<Compound>()) { context.delete(compound) }
            for log in try context.fetch(FetchDescriptor<LogEvent>()) { context.delete(log) }
            for version in try context.fetch(FetchDescriptor<PlanVersion>()) { context.delete(version) }
            for site in try context.fetch(FetchDescriptor<Site>()) { context.delete(site) }
            for weight in try context.fetch(FetchDescriptor<WeightEntry>()) { context.delete(weight) }
            for checkIn in try context.fetch(FetchDescriptor<CheckIn>()) { context.delete(checkIn) }
            for revision in try context.fetch(FetchDescriptor<LogRevision>()) { context.delete(revision) }
            for item in try context.fetch(FetchDescriptor<SupplementItem>()) { context.delete(item) }
            for log in try context.fetch(FetchDescriptor<SupplementLog>()) { context.delete(log) }
            for a in try context.fetch(FetchDescriptor<RecordAttachment>()) { context.delete(a) }
            for m in try context.fetch(FetchDescriptor<BodyMeasurement>()) { context.delete(m) }
            for v in try context.fetch(FetchDescriptor<LabValue>()) { context.delete(v) }
            for s in try context.fetch(FetchDescriptor<WeightSource>()) { context.delete(s) }
            for r in try context.fetch(FetchDescriptor<RemovedDose>()) { context.delete(r) }
            for r in try context.fetch(FetchDescriptor<RemovedRecord>()) { context.delete(r) }
            for t in try context.fetch(FetchDescriptor<EntryKindTag>()) { context.delete(t) }
            for d in try context.fetch(FetchDescriptor<OutcomeDetail>()) { context.delete(d) }
            for g in try context.fetch(FetchDescriptor<GirthEntry>()) { context.delete(g) }
            for w in try context.fetch(FetchDescriptor<WaterEntry>()) { context.delete(w) }
            for b in try context.fetch(FetchDescriptor<BowelEntry>()) { context.delete(b) }
            for a in try context.fetch(FetchDescriptor<BodyArea>()) { context.delete(a) }
            for n in try context.fetch(FetchDescriptor<BodyAreaNote>()) { context.delete(n) }
            for k in try context.fetch(FetchDescriptor<SupplementSkip>()) { context.delete(k) }
            for p in try context.fetch(FetchDescriptor<SupplementPause>()) { context.delete(p) }
            for b in try context.fetch(FetchDescriptor<SupplementSupply>()) { context.delete(b) }
            for v in try context.fetch(FetchDescriptor<Vial>()) { context.delete(v) }
            for l in try context.fetch(FetchDescriptor<SupplementLink>()) { context.delete(l) }
            for n in try context.fetch(FetchDescriptor<EntryNote>()) { context.delete(n) }
            for t in try context.fetch(FetchDescriptor<AttachmentTag>()) { context.delete(t) }
            QuietTracking.clear()
            AttachmentStore.removeAll()
            DocumentIndex.shared.removeAll()
            PhotoStore.shared.removeAll()
            // Choices about deleted entries go with them; style choices stay.
            ReminderScheduler.shared.cancelAll()
            ReminderScheduler.shared.edit { $0.priorityID = nil; $0.chosen = [] }
            HealthStore.shared.stopImporting()
            HealthStore.shared.clearImported()
            try context.save()
            DefaultSites.seedIfNeeded(context)
            try context.save()
            profileName = ""
            greetingRaw = ""
            lastBackup = 0
            message = "All data on this device has been erased."
        } catch {
            context.rollback()
            message = error.localizedDescription
        }
    }

    private func exportProgress() {
        do {
            exporting = ExportDocument(data: Data(try BackupService.weightsCSV(context).utf8))
            exportType = .commaSeparatedText
            exportName = "ALBERT-progress-\(LocalDay(clock.now, in: .current))"
            showExporter = true
        } catch {
            message = error.localizedDescription
        }
    }

    private func export(csv: Bool) {
        do {
            let day = LocalDay(clock.now, in: .current)
            if csv {
                exporting = ExportDocument(data: Data(try BackupService.csv(context).utf8))
                exportType = .commaSeparatedText
                exportName = "ALBERT-history-\(day)"
                exportedManifest = nil
            } else {
                let file = try BackupService.snapshot(context, now: clock.now)
                let data = try BackupCodec.encode(file)
                // Read back what was written, so the summary describes the file itself.
                exportedManifest = try BackupCodec.decodeVerified(data).manifest
                exporting = ExportDocument(data: data)
                exportType = .json
                exportName = "ALBERT-backup-\(day)"
            }
            showExporter = true
        } catch {
            message = error.localizedDescription
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let (plan, manifest) = try BackupService.previewVerified(try Data(contentsOf: url), context: context)
            if plan.isEmpty {
                message = "Everything in this backup is already on this device. Nothing was changed."
                    + (manifest.map { " The file matches its fingerprint \($0.shortFingerprint)." } ?? "")
            } else {
                pendingManifest = manifest
                pendingImport = plan
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func applyImport() {
        guard let plan = pendingImport else { return }
        pendingImport = nil
        do {
            try BackupService.apply(plan, context: context)
            message = "Restored \(plan.logs.count) doses with \(plan.corrections.count) correction notes, \(plan.compounds.count) peptides, \(plan.weights.count) weigh-ins and \(plan.photos.count) photos."
        } catch {
            message = error.localizedDescription
        }
    }
}
