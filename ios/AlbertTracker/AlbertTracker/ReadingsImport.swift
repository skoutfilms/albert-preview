import AlbertCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// Past body readings the person already has, in a CSV file (a spreadsheet they
// kept, or numbers copied out of a scale's or scanner's own app). ALBERT
// keeps the file under Records, shows every reading it found, and adds only
// the ones the person ticks. Nothing is ticked until they look.

/// The picked file, read and checked, waiting for the person.
struct PendingReadings: Identifiable {
    let id = UUID()
    let data: Data
    let fileName: String
    let parsed: ReadingsFile.Parsed

    static let types: [UTType] = [.commaSeparatedText, .plainText]

    @MainActor
    static func read(_ url: URL, today: LocalDay) -> Result<PendingReadings, ReadingsProblem> {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), !data.isEmpty,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return .failure(.init(message: "That file could not be read, so nothing was brought in.")) }
        guard data.count <= AttachmentStore.maxBytes else { return .failure(.init(message: "That file is too large to read.")) }
        let parsed = ReadingsFile.parse(text, today: today)
        if let why = parsed.unreadable { return .failure(.init(message: why)) }
        return .success(PendingReadings(data: data, fileName: url.lastPathComponent, parsed: parsed))
    }
}

struct ReadingsProblem: Error, Identifiable {
    let message: String
    var id: String { message }
}

/// Data › Records: "Bring in past readings".
struct ReadingsImportButton: View {
    @Environment(AppClock.self) private var clock
    @State private var picking = false
    @State private var pending: PendingReadings?
    @State private var problem: ReadingsProblem?

    var body: some View {
        Button { picking = true } label: {
            Label("Bring in past readings (CSV)", systemImage: "tablecells")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: PendingReadings.types) { result in
            guard case .success(let url) = result else { return }
            switch PendingReadings.read(url, today: LocalDay(clock.now, in: .current)) {
            case .success(let p): pending = p
            case .failure(let e): problem = e
            }
        }
        #if DEBUG
        // Screenshots and checks: `-albertReadings <file>` opens the review as if the file were picked.
        .onAppear {
            if pending == nil, let path = UserDefaults.standard.string(forKey: "albertReadings"), !path.isEmpty,
               case .success(let p) = PendingReadings.read(URL(fileURLWithPath: path), today: LocalDay(clock.now, in: .current)) {
                UserDefaults.standard.removeObject(forKey: "albertReadings")
                pending = p
            }
        }
        #endif
        .sheet(item: $pending) { p in NavigationStack { ReadingsReviewView(pending: p) }.warmText() }
        .alert("Nothing brought in", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text((problem?.message ?? "") + "\n\nThe first row names the columns: date, kind, value, unit, and optionally time and device. Dates are written 2025-03-01.")
        }
    }
}

struct ReadingsReviewView: View {
    let pending: PendingReadings
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var weights: [WeightEntry]
    @Query private var measurements: [BodyMeasurement]
    @Query private var labValues: [LabValue]

    /// Line numbers the person ticked.
    @State private var ticked: Set<Int> = []
    @State private var recorded: Set<Int>?
    @State private var added: Added?
    @State private var failed = false

    struct Added {
        let attachmentID: UUID
        var weightIDs: [UUID] = []
        var measurementIDs: [UUID] = []
        var labValueIDs: [UUID] = []
        var count: Int { weightIDs.count + measurementIDs.count + labValueIDs.count }
        var days = 0
    }

    private var title: String { (pending.fileName as NSString).deletingPathExtension }
    private var readings: [ReadingsFile.Reading] { pending.parsed.readings }
    private var addable: [ReadingsFile.Reading] { readings.filter { !(recorded ?? []).contains($0.line) } }
    private var days: [LocalDay] { Array(Set(readings.map(\.day))).sorted(by: >) }

    var body: some View {
        Group {
            if let added { done(added) } else { review }
        }
        .onAppear { if recorded == nil { recorded = findRecorded() } }
        .alert("Not added", isPresented: $failed) { Button("OK", role: .cancel) {} } message: {
            Text("The readings could not be saved, so nothing was added. Try again.")
        }
    }

    // MARK: Review

    private var review: some View {
        List {
            Section {
                Text("\(readings.count) \(readings.count == 1 ? "reading" : "readings") in “\(pending.fileName)”. Nothing is ticked until you look. Tick the ones to add.")
                if addable.isEmpty {
                    Text("Every reading in this file is already in your record, so there is nothing to add.")
                        .foregroundStyle(.secondary)
                } else {
                    Button(ticked.count == addable.count ? "Untick all" : "Tick all \(addable.count)") {
                        ticked = ticked.count == addable.count ? [] : Set(addable.map(\.line))
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
            ForEach(days, id: \.self) { day in
                Section(day.display) {
                    ForEach(readings.filter { $0.day == day }) { r in row(r) }
                }
            }
            if !pending.parsed.problems.isEmpty {
                Section {
                    ForEach(pending.parsed.problems) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Line \(p.line): \(p.reason)")
                            Text(p.rowText).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text("Not brought in")
                } footer: {
                    Text("These rows stay in the file as written. Fix them in the file and bring it in again if you want them.")
                }
            }
            Section {
            } footer: {
                Text("ALBERT keeps the numbers exactly as written in the file and doesn't say whether they're high or low. The file is kept under Records, and each reading links back to its row.")
            }
        }
        .albertList()
        .navigationTitle("Past readings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .safeAreaInset(edge: .bottom) {
            Button { add() } label: {
                Text(ticked.isEmpty ? "Tick readings to add" : "Add \(ticked.count) \(ticked.count == 1 ? "reading" : "readings")")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryCapsule())
            .disabled(ticked.isEmpty)
            .opacity(ticked.isEmpty ? 0.5 : 1)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.bar)
        }
    }

    @ViewBuilder private func row(_ r: ReadingsFile.Reading) -> some View {
        let already = (recorded ?? []).contains(r.line)
        let on = Binding(get: { ticked.contains(r.line) }, set: { if $0 { ticked.insert(r.line) } else { ticked.remove(r.line) } })
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(r.kind.title)
                    Spacer()
                    Text("\(r.valueText) \(r.unit)").monospacedDigit().font(.body.weight(.semibold))
                }
                let detail = [timeText(r), r.device.isEmpty ? nil : r.device, already ? "Already in your record" : nil]
                    .compactMap { $0 }.joined(separator: " · ")
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .tint(Theme.accent)
        .disabled(already)
    }

    private func timeText(_ r: ReadingsFile.Reading) -> String? {
        guard let h = r.hour, let m = r.minute, let d = r.day.date(hour: h, minute: m, in: .current) else { return nil }
        return d.formatted(date: .omitted, time: .shortened)
    }

    /// Lines whose kind, day, value and unit are already in the record.
    private func findRecorded() -> Set<Int> {
        var existing: [ReadingsFile.Existing] = []
        for w in weights {
            let zone = TimeZone(identifier: w.zoneID) ?? .current
            existing.append(.init(key: ExtractedKind.weight.rawValue, day: LocalDay(w.takenAt, in: zone), value: w.value, unit: w.unit))
        }
        for m in measurements {
            existing.append(.init(key: m.kind.rawValue, day: LocalDay(m.takenAt, in: .current), value: m.value, unit: m.unit))
        }
        for v in labValues {
            existing.append(.init(key: v.markerID, day: LocalDay(v.collectedAt, in: .current), value: v.value, unit: v.unit))
        }
        return Set(readings.filter { ReadingsFile.alreadyRecorded($0, in: existing) }.map(\.line))
    }

    // MARK: Add

    private func add() {
        let zone = TimeZone.current
        let now = clock.now
        let chosen = readings.filter { ticked.contains($0.line) && !(recorded ?? []).contains($0.line) }
        guard !chosen.isEmpty else { return }

        let file = RecordAttachment(title: title, originalName: pending.fileName,
                                    contentType: UTType.commaSeparatedText.identifier, addedAt: now,
                                    note: "Past readings file", byteCount: pending.data.count)
        do { try AttachmentStore.write(pending.data, for: file) } catch { failed = true; return }
        context.insert(file)

        var batch = Added(attachmentID: file.id)
        for r in chosen {
            let at = min(r.day.date(hour: r.hour ?? 12, minute: r.minute ?? 0, in: zone) ?? now, now)
            let source = "\(pending.fileName), line \(r.line): \(r.rowText)"
            switch r.kind {
            case .body(.weight):
                let w = WeightEntry(value: r.value, unit: r.unit, takenAt: at, zoneID: zone.identifier, recordedAt: now,
                                    note: r.device.isEmpty ? "From \(title)" : "\(r.device) · from \(title)")
                context.insert(w)
                context.insert(WeightSource(weightID: w.id, attachmentID: file.id, sourceText: source,
                                            addedValue: BackupCodec.formatAmount(r.value), addedUnit: r.unit))
                batch.weightIDs.append(w.id)
            case .body(let kind):
                let m = BodyMeasurement(kind: kind, value: r.value, unit: r.unit, takenAt: at, recordedAt: now,
                                        sourceAttachmentID: file.id, sourceText: source)
                context.insert(m)
                batch.measurementIDs.append(m.id)
            case .marker(let marker):
                let v = LabValue(markerID: marker.id, name: marker.name, printedName: marker.name, value: r.value,
                                 comparator: "", unit: r.unit, collectedAt: at, recordedAt: now,
                                 sourceAttachmentID: file.id, sourceText: source, provider: r.device)
                context.insert(v)
                batch.labValueIDs.append(v.id)
            }
        }
        batch.days = Set(chosen.map(\.day)).count
        do {
            try context.save()
            withAnimation { added = batch }
        } catch {
            context.rollback()
            AttachmentStore.remove(file)
            failed = true
        }
    }

    private func undo(_ batch: Added) {
        for id in batch.weightIDs {
            let wid = id
            if let w = try? context.fetch(FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.id == wid })).first { context.delete(w) }
            WeightSource.removeLinks(to: id, in: context)
        }
        for id in batch.measurementIDs {
            let mid = id
            if let m = try? context.fetch(FetchDescriptor<BodyMeasurement>(predicate: #Predicate { $0.id == mid })).first { context.delete(m) }
        }
        for id in batch.labValueIDs {
            let lid = id
            if let v = try? context.fetch(FetchDescriptor<LabValue>(predicate: #Predicate { $0.id == lid })).first { context.delete(v) }
        }
        let fid = batch.attachmentID
        if let f = try? context.fetch(FetchDescriptor<RecordAttachment>(predicate: #Predicate { $0.id == fid })).first {
            AttachmentStore.remove(f)
            context.delete(f)
        }
        do { try context.save(); dismiss() } catch { context.rollback(); failed = true }
    }

    // MARK: Done

    private func done(_ batch: Added) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44)).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                Text("Added to your history").font(Theme.display(.title2, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("\(batch.count) \(batch.count == 1 ? "reading" : "readings") across \(batch.days) \(batch.days == 1 ? "day" : "days"), each on the day the file gives.")
                    .albertCard()
                Label {
                    Text("Each reading links back to its row in “\(title)”, which is kept under Records. "
                         + "Weight appears in Progress; the other readings under Records.")
                } icon: {
                    Image(systemName: "paperclip").foregroundStyle(Theme.accent)
                }
                .font(.subheadline).foregroundStyle(.secondary)
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryCapsule())
                Button { undo(batch) } label: { Text("Undo").frame(maxWidth: .infinity) }
                    .buttonStyle(QuietCapsule())
                    .accessibilityHint("Removes the readings just added and the kept file")
            }
            .padding(20)
        }
        .background(Theme.canvas)
        .navigationTitle("Added")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .sensoryFeedback(.success, trigger: batch.count)
    }
}
