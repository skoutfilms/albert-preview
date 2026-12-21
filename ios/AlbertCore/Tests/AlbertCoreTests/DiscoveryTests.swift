import Foundation
import Testing
@testable import AlbertCore

// Document discovery over fictional files and notes. Vectors here are tiny
// made-up directions standing in for the on-device sentence embedding.
@Suite struct DiscoveryTests {
    let z = TimeZone(identifier: "America/New_York")!
    let today = LocalDay(2026, 11, 24)
    func at(_ m: Int, _ d: Int) -> Date { LocalDay(2026, m, d).date(hour: 12, minute: 0, in: z)! }

    // Directions: 0 = hormones, 1 = lipids, 2 = body water, 3 = shopping.
    func v(_ i: Int, _ lean: Float = 0) -> [Float] {
        var out: [Float] = [0.1, 0.1, 0.1, 0.1]; out[i] = 1; out[(i + 1) % 4] += lean; return out
    }

    func file(_ id: String, _ title: String, _ m: Int, _ d: Int, text: String, vector: [Float], note: String = "",
              noteVector: [Float] = []) -> DiscoveryEntry {
        var passages = [DiscoveryPassage(text: text, origin: .fileText, vector: vector)]
        if !note.isEmpty { passages.append(DiscoveryPassage(text: "\(title). \(note)", origin: .fileDetails, vector: noteVector)) }
        return DiscoveryEntry(recordID: "doc|\(id)", title: title, date: at(m, d), contentKey: "k-\(id)",
                              detailsKey: "d-\(id)", passages: passages)
    }

    var index: DiscoveryIndex {
        var i = DiscoveryIndex(embedder: "test")
        i.upsert(file("hormone", "Sample October panel", 10, 14,
                      text: "Sample Lab Co. Testosterone, Free 85.2 pg/mL Testosterone, Total 640 ng/dL Collected 10/14/2026",
                      vector: v(0)))
        // Closer in "meaning" to the question vector below, but no shared words.
        i.upsert(file("lipid", "Sample cholesterol panel", 7, 2,
                      text: "Sample Lab Co. Cholesterol, Total 180 mg/dL HDL 55 mg/dL LDL 101 mg/dL Triglycerides 90 mg/dL",
                      vector: v(1)))
        i.upsert(file("scan", "Sample body composition", 9, 3, text: "Body composition analysis Total body water 42.1 L",
                      vector: v(2), note: "drank a lot before the scan, probably extra water weight", noteVector: v(2)))
        i.upsert(file("receipt", "Pharmacy order", 8, 20, text: "Order 1 box insulin syringes alcohol prep pads",
                      vector: v(3)))
        i.upsert(DiscoveryEntry(recordID: "dose|r1", title: "Retatrutide", date: at(11, 20), contentKey: "", detailsKey: "n",
                                passages: [DiscoveryPassage(text: "Felt nauseous after this one", origin: .note, vector: v(0, 0.3))]))
        return i
    }

    @Test func keywordsLeadForReportLanguage() {
        // The question's meaning vector leans toward lipids; the words say testosterone.
        let hits = index.search("documents that mention free testosterone", queryVector: v(1), today: today, zone: z)
        #expect(hits.first?.recordID == "doc|hormone")
        #expect(hits.first?.origin == .fileText)
    }

    @Test func meaningFindsFilesWithNoSharedWord() {
        let hits = index.search("which inbody showed puffiness", queryVector: v(2), today: today, zone: z)
        #expect(hits.first?.recordID == "doc|scan")
        // Nothing shares a word or a meaning: nothing comes back.
        #expect(index.search("passport renewal", queryVector: [-1, -1, -1, -1], today: today, zone: z).isEmpty)
        #expect(index.search("passport renewal", queryVector: nil, today: today, zone: z).isEmpty)
    }

    @Test func askingForANoteShowsTheNote() {
        var i = DiscoveryIndex(embedder: "test")
        i.upsert(file("scan", "Sample body composition", 9, 3, text: "Total body water 98.4 lb water water", vector: v(2),
                      note: "drank a lot of water before this one", noteVector: v(2)))
        let hit = i.search("which inbody had the note about water", queryVector: v(2), today: today, zone: z).first
        #expect(hit?.origin == .fileDetails)
        #expect(hit?.snippet.contains("drank") == true)
    }

    @Test func notesAreFound() {
        let hits = index.search("the note about water weight", queryVector: nil, today: today, zone: z)
        #expect(hits.first?.recordID == "doc|scan")
        #expect(hits.first?.origin == .fileDetails)
        let dose = index.search("when I felt nauseous", queryVector: nil, today: today, zone: z)
        #expect(dose.first?.recordID == "dose|r1")
        #expect(dose.first?.origin == .note)
    }

    @Test func nicknamesAreSpelledOut() {
        var i = index
        i.upsert(file("rx", "Sample prescription", 6, 10, text: "Retatrutide 10 mg vial, compounded", vector: v(3)))
        let hits = i.search("find the file that mentions reta", queryVector: nil, today: today, zone: z)
        #expect(hits.first?.recordID == "doc|rx")
    }

    @Test func aNamedPeriodRanksItsFilesFirst() {
        var i = DiscoveryIndex(embedder: "test")
        i.upsert(file("jul", "Sample panel", 7, 16, text: "Comprehensive metabolic panel glucose sodium", vector: v(1)))
        i.upsert(file("oct", "Sample panel", 10, 20, text: "Comprehensive metabolic panel glucose sodium", vector: v(1)))
        #expect(i.search("the October panel", queryVector: nil, today: today, zone: z).first?.recordID == "doc|oct")
        #expect(i.search("the panel from the summer", queryVector: nil, today: today, zone: z).first?.recordID == "doc|jul")
    }

    @Test func removedFilesAreGone() {
        var i = index
        i.remove("doc|hormone")
        #expect(!i.search("free testosterone", queryVector: nil, today: today, zone: z).contains { $0.recordID == "doc|hormone" })
        i.prune(keeping: ["doc|scan"])
        #expect(Set(i.entries.keys) == ["doc|scan"])
    }

    @Test func readTextIsKeptWhenOnlyTheTitleChanges() {
        let i = index
        #expect(i.fileText(for: "doc|scan", contentKey: "k-scan")?.count == 1)
        #expect(i.fileText(for: "doc|scan", contentKey: "changed") == nil)
    }

    @Test func aNewEmbeddingKeepsTheTextAndRemakesVectors() {
        var i = index
        let count = i.passageCount
        i.adopt(embedder: "test")
        #expect(i.missingVectors.isEmpty)
        i.adopt(embedder: "other")
        #expect(i.passageCount == count)
        #expect(i.missingVectors.count == count)
        // Keywords still work meanwhile.
        #expect(i.search("free testosterone", queryVector: nil, today: today, zone: z).first?.recordID == "doc|hormone")
        for (r, p, _) in i.missingVectors { i.setVector(v(0), record: r, passage: p) }
        #expect(i.missingVectors.isEmpty)
    }

    @Test func savesAndLoads() throws {
        let data = try JSONEncoder().encode(index)
        let back = try JSONDecoder().decode(DiscoveryIndex.self, from: data)
        #expect(back == index)
        #expect(back.entries["doc|hormone"]?.passages[0].floats.count == 4)
    }

    @Test func passagesOverlap() {
        let words = (1...150).map { "w\($0)" }
        let parts = DocumentDiscovery.chunks([words.joined(separator: " ")])
        #expect(parts.count == 3)
        #expect(parts[1].hasPrefix("w46 "))
        #expect(parts.last!.hasSuffix("w150"))
        let huge = DocumentDiscovery.chunks([Array(repeating: "x", count: 10_000).joined(separator: " ")])
        #expect(huge.count == DocumentDiscovery.maxPassages)
    }

    @Test func routing() {
        for q in ["Find the Quest labs from the summer", "Which InBody had the note about water weight?",
                  "Show documents that mention free testosterone", "where's the pdf from my doctor", "receipt for syringes"] {
            #expect(DocumentDiscovery.looksLikeDiscovery(q), "\(q)")
        }
        for q in ["When was my last Reta?", "How much Wolverine this month?", "Weight since September",
                  "Last left-thigh injection", "What's my current testosterone?", "how much do i weigh"] {
            #expect(!DocumentDiscovery.looksLikeDiscovery(q), "\(q)")
        }
    }

    /// The real on-device sentence embedding, on fictional text: the
    /// thresholds hold with it, not just with made-up vectors.
    @Test func withTheOnDeviceEmbedding() throws {
        guard let e = SentenceEmbedder() else { return }
        var i = DiscoveryIndex(embedder: e.id)
        let docs = [("hormone", "Sample Lab Co. Testosterone, Free and Total. Estradiol. SHBG. Collected October 14."),
                    ("scan", "Body composition analysis. Total body water. Skeletal muscle mass. Note: drank a lot of water before the scan, puffy"),
                    ("receipt", "Pharmacy receipt: insulin syringes and alcohol prep pads"),
                    ("lipid", "Lipid panel: cholesterol, HDL, LDL, triglycerides, fasting")]
        for (id, text) in docs {
            i.upsert(DiscoveryEntry(recordID: "doc|\(id)", title: id, date: at(10, 1), contentKey: "", detailsKey: "",
                                    passages: [DiscoveryPassage(text: text, origin: .fileText, vector: e.vector(text) ?? [])]))
        }
        func top(_ q: String) -> String? { i.search(q, queryVector: e.vector(q), today: today, zone: z).first?.recordID }
        #expect(top("documents that mention free testosterone") == "doc|hormone")
        #expect(top("which body scan had the note about water weight") == "doc|scan")
        #expect(top("cholesterol labs") == "doc|lipid")
        #expect(top("syringe receipt") == "doc|receipt")
        #expect(top("my passport renewal form") == nil)
    }

    // MARK: Ask ALBERT boundary

    var record: [RecordItem] {
        [RecordItem(id: "lab|t1", kind: .lab, date: at(10, 14), title: "Total testosterone", detail: "640 ng/dL · Sample October panel",
                    measure: RecordMeasure(key: "testosteroneTotal", name: "Total testosterone", value: 640, unit: "ng/dL")),
         RecordItem(id: "dose|d1", kind: .dose, date: at(11, 20), title: "Retatrutide", detail: "2 mg · Left thigh")]
    }
    func ask(_ q: String, vector: [Float]? = nil) -> AskReply {
        let i = index
        return AskEngine.reply(to: q, after: nil, items: record, schedule: [], today: today, zone: z,
                               discover: { i.search($0, queryVector: vector, today: today, zone: z) }).1
    }

    @Test func discoveryNeverAnswersWithAValue() {
        let r = ask("Show documents that mention free testosterone")
        #expect(r.kind == .documents)
        #expect(r.sources.isEmpty)
        #expect(r.documents.first?.recordID == "doc|hormone")
        // The snippet holds printed numbers; nothing said or written as the answer does.
        #expect(r.documents.first?.snippet.contains("85.2") == true)
        #expect(!(r.lines + r.spoken).joined().contains("85.2"))
        #expect(r.lines.contains { $0.contains("isn't part of your confirmed record") })
    }

    @Test func preciseQuestionsStayStructured() {
        // A file mentions testosterone too, but the answer is the confirmed value.
        let r = ask("What's my current testosterone?")
        #expect(r.kind == .answer)
        #expect(r.documents.isEmpty)
        #expect(r.sources.allSatisfy { $0.id.hasPrefix("lab|") })
        #expect(ask("When was my last Reta?").documents.isEmpty)
    }

    @Test func nothingConfirmedOffersFilesThatMayMentionIt() {
        let r = ask("cholesterol")
        #expect(r.kind == .noData)
        #expect(r.sources.isEmpty)
        #expect(r.documents.first?.recordID == "doc|lipid")
        #expect(r.lines.last == "One file or note may mention it.")
    }

    @Test func aFileAlreadyNamedIsNotOfferedTwice() {
        let i = index
        let items = record + [RecordItem(id: "doc|lipid", kind: .document, date: at(7, 2), title: "Sample cholesterol panel",
                                         detail: "PDF document · 10 KB")]
        let r = AskEngine.reply(to: "What was my last cholesterol?", after: nil, items: items, schedule: [], today: today, zone: z,
                                discover: { i.search($0, queryVector: nil, today: today, zone: z) }).1
        #expect(r.kind == .noData)
        #expect(r.sources.map(\.id) == ["doc|lipid"])
        #expect(!r.documents.contains { $0.recordID == "doc|lipid" })
    }

    @Test func judgmentQuestionsNeverGoToDiscovery() {
        for q in ["Is the testosterone in my report normal?", "Is my cholesterol too high?"] {
            let r = ask(q)
            #expect(r.kind != .documents, "\(q)")
            #expect(r.documents.isEmpty, "\(q)")
        }
    }

    @Test func emptyState() {
        let r = ask("find the file about my passport")
        #expect(r.kind == .noData)
        #expect(r.lines == ["No matching documents found in your record."])
    }
}
