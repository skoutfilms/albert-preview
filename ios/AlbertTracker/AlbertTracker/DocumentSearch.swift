import AlbertCore
import CryptoKit
import SwiftData
import SwiftUI

// Finding files and notes by what they say, on this iPhone. The index is a
// cache built from the files and notes themselves: the text each file holds
// (read here, never sent anywhere), cut into passages, each with a meaning
// vector from Apple's built-in sentence embedding. It is saved as one
// protected file, left out of iCloud backups, and rebuilt whenever it's
// missing. Search reads it; nothing here changes the record.

@MainActor
final class DocumentIndex {
    static let shared = DocumentIndex()

    private(set) var index: DiscoveryIndex
    /// Nil while the sentence model can't be loaded (for example, before
    /// first unlock); tried again at each sync.
    private(set) var embedder = SentenceEmbedder()
    private var syncing = false
    private var again = false
    /// Pages read from one file (three batches of four).
    static let maxBatches = 3

    private init() {
        index = DiscoveryIndex(embedder: embedder?.id ?? Self.keywordsOnly)
        load()
    }

    /// False until the saved index has been read (it can't be while the
    /// iPhone is locked); a sync reads it first.
    private var loaded = false

    private func load() {
        guard FileManager.default.fileExists(atPath: Self.url.path) else { loaded = true; return }
        guard let data = try? Data(contentsOf: Self.url) else { return }
        loaded = true
        guard let saved = try? JSONDecoder().decode(DiscoveryIndex.self, from: data),
              saved.version == DiscoveryIndex.formatVersion else { return }
        index = saved
        // Another model, or none yet: the text stays; only vectors are redone.
        if let embedder { index.adopt(embedder: embedder.id) }
    }

    static let keywordsOnly = "keywords-only"

    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("document-index.json")
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: Self.url, options: [.atomic, .completeFileProtectionUnlessOpen])
        var u = Self.url
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }

    /// Wipes the index (Erase everything).
    func removeAll() {
        index = DiscoveryIndex(embedder: index.embedder)
        try? FileManager.default.removeItem(at: Self.url)
    }

    // MARK: Search

    func search(_ question: String, today: LocalDay) -> [DiscoveryHit] {
        let start = Date()
        let hits = index.search(question, queryVector: embedder?.vector(question), today: today, zone: .current)
        #if DEBUG
        print("ALBERT timing: document search \(Int(Date().timeIntervalSince(start) * 1000)) ms over "
              + "\(index.passageCount) passages, \(hits.count) hits")
        #endif
        return hits
    }

    // MARK: Indexing

    struct NoteSource { let recordID: String; let title: String; let date: Date; let note: String }
    struct FileSource {
        let recordID: String; let id: UUID; let title: String; let note: String; let date: Date
        let contentKey: String; let readable: Bool; let isPDF: Bool; let url: URL
    }

    /// Brings the index in line with the files and notes as they are now:
    /// new or changed ones are read and embedded, removed ones dropped. One
    /// file at a time, saved after each, so an interrupted run loses little.
    func sync(files: [FileSource], notes: [NoteSource]) async {
        // Locked: the files and the model can't be read yet. Try again when unlocked.
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        if !loaded { load() }
        if embedder == nil, let e = SentenceEmbedder() { embedder = e; index.adopt(embedder: e.id) }
        guard !syncing else { again = true; return }
        syncing = true
        defer { syncing = false }
        repeat {
            again = false
            await run(files: files, notes: notes)
        } while again && !Task.isCancelled
    }

    private func run(files: [FileSource], notes: [NoteSource]) async {
        let start = Date()
        var changed = 0
        let keep = Set(files.map(\.recordID) + notes.map(\.recordID))
        if index.entries.keys.contains(where: { !keep.contains($0) }) { index.prune(keeping: keep); changed += 1 }

        for n in notes {
            let details = Self.key(n.title + "\n" + n.note)
            if index.entries[n.recordID]?.detailsKey == details { continue }
            let vector = await embed(n.note)
            index.upsert(DiscoveryEntry(recordID: n.recordID, title: n.title, date: n.date, contentKey: "",
                                        detailsKey: details,
                                        passages: [DiscoveryPassage(text: n.note, origin: .note, vector: vector)]))
            changed += 1
        }
        if changed > 0 { save() }

        for f in files {
            if Task.isCancelled { return }
            let details = Self.key(f.title + "\n" + f.note)
            let existing = index.entries[f.recordID]
            if existing?.contentKey == f.contentKey, existing?.detailsKey == details { continue }

            var passages: [DiscoveryPassage] = []
            let about = f.note.isEmpty ? f.title : "\(f.title). \(f.note)"
            passages.append(DiscoveryPassage(text: about, origin: .fileDetails, vector: await embed(about)))
            if let kept = index.fileText(for: f.recordID, contentKey: f.contentKey) {
                passages += kept
            } else if f.readable {
                // Not readable right now: leave it for the next run rather than index it empty.
                guard let data = try? Data(contentsOf: f.url) else { continue }
                var outcome = ReadOutcome()
                for _ in 0..<Self.maxBatches {
                    let before = outcome.pagesRead
                    outcome = await TextReader.read(data: data, isPDF: f.isPDF, continuing: outcome, thorough: false)
                    if outcome.pagesRead == before || outcome.pagesRead >= outcome.pageCount || Task.isCancelled { break }
                }
                let lines = outcome.lines.filter { $0.confidence >= 0.3 }.map(\.text)
                for (i, text) in DocumentDiscovery.chunks(lines).enumerated() {
                    passages.append(DiscoveryPassage(text: text, origin: .fileText, chunk: i, vector: await embed(text)))
                }
            }
            if Task.isCancelled { return }
            index.upsert(DiscoveryEntry(recordID: f.recordID, title: f.title, date: f.date, contentKey: f.contentKey,
                                        detailsKey: details, passages: passages))
            save()
            changed += 1
        }
        // Vectors still to make (a new model, or one that wasn't ready before).
        if embedder != nil {
            let missing = index.missingVectors
            for (record, passage, text) in missing {
                if Task.isCancelled { break }
                let v = await embed(text)
                if !v.isEmpty { index.setVector(v, record: record, passage: passage) }
            }
            if !missing.isEmpty { save(); changed += 1 }
        }
        #if DEBUG
        if changed > 0 {
            print("ALBERT timing: document index updated \(changed) in \(Int(Date().timeIntervalSince(start) * 1000)) ms, "
                  + "\(index.entries.count) records, \(index.passageCount) passages")
        }
        #endif
    }

    /// The meaning vector, made off the main thread.
    private func embed(_ text: String) async -> [Float] {
        guard let embedder else { return [] }
        return await Task.detached(priority: .utility) { embedder.vector(text) ?? [] }.value
    }

    static func key(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// Keeps the index current in the background. Placed once, behind the tabs.
struct DocumentIndexing: View {
    @Query private var attachments: [RecordAttachment]
    @Query private var logs: [LogEvent]
    @Query private var weights: [WeightEntry]
    @Query private var supplements: [SupplementLog]
    @Query private var checkIns: [CheckIn]
    @Environment(\.scenePhase) private var phase

    private var files: [DocumentIndex.FileSource] {
        attachments.map { a in
            DocumentIndex.FileSource(recordID: "doc|\(a.id.uuidString)", id: a.id, title: a.title, note: a.note,
                                     date: a.day?.date(hour: 12, minute: 0, in: .current) ?? a.addedAt,
                                     contentKey: "\(a.byteCount)",
                                     readable: a.isImage || a.type.conforms(to: .pdf), isPDF: a.type.conforms(to: .pdf),
                                     url: AttachmentStore.url(for: a))
        }
    }

    private var notes: [DocumentIndex.NoteSource] {
        func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        var out: [DocumentIndex.NoteSource] = []
        for l in logs where !clean(l.note).isEmpty {
            out.append(.init(recordID: "dose|\(l.id.uuidString)", title: l.compound?.name ?? "Entry", date: l.eventTime, note: clean(l.note)))
        }
        for w in weights where !clean(w.note).isEmpty {
            out.append(.init(recordID: "weight|\(w.id.uuidString)", title: "Weight", date: w.takenAt, note: clean(w.note)))
        }
        for s in supplements where !clean(s.note).isEmpty {
            out.append(.init(recordID: "supp|\(s.id.uuidString)", title: s.itemName, date: s.takenAt, note: clean(s.note)))
        }
        for c in checkIns where !clean(c.note).isEmpty {
            let when = c.day?.date(hour: 20, minute: 0, in: .current) ?? c.recordedAt
            out.append(.init(recordID: "checkin|\(c.id.uuidString)", title: "Check-in", date: when, note: clean(c.note)))
        }
        return out
    }

    /// Changes whenever something to index changes.
    private var signature: String {
        DocumentIndex.key(files.map { "\($0.recordID)\($0.contentKey)\($0.title)\($0.note)" }.joined()
                          + notes.map { $0.recordID + $0.title + $0.note }.joined())
    }

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .task(id: "\(signature)\(phase == .active)") {
                // Let launch and the add-a-file flow finish first.
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, phase == .active else { return }
                await DocumentIndex.shared.sync(files: files, notes: notes)
            }
    }
}

/// "May match" results in an Ask ALBERT answer: files and notes to open.
struct DocumentHitsView: View {
    let hits: [DiscoveryHit]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("May match").eyebrow().padding(.bottom, 4)
            ForEach(hits) { hit in
                NavigationLink {
                    SourceDestination(item: RecordItem(id: hit.recordID, kind: hit.isFile ? .document : .dose,
                                                       date: hit.date, title: hit.title, detail: ""))
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: hit.isFile ? "doc.text" : "note.text")
                            .font(.body).foregroundStyle(Theme.accent).frame(width: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hit.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(hit.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundStyle(.secondary)
                            Text("“\(hit.snippet)”").font(.caption).foregroundStyle(.secondary).lineLimit(3)
                            Text(label(hit.origin)).font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens it")
            }
        }
    }

    private func label(_ origin: DiscoveryOrigin) -> String {
        switch origin {
        case .fileText: "Text read from the file · not a confirmed value"
        case .fileDetails: "Your title or note on the file"
        case .note: "Your note"
        }
    }
}
