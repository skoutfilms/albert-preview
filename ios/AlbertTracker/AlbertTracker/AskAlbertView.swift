import AlbertCore
import SwiftData
import SwiftUI

// Ask ALBERT: a conversation with your own record. Type or speak; the words
// stay in the box until you send them, so a misheard name can be fixed
// first. Every answer comes from `AskEngine` over the confirmed record, with
// its sources one tap away, and can be read aloud. Files and notes that may
// match are offered separately, to open, never as values. A log statement
// ("log 2 mg …") is drafted by `AskCapture` and opens the same sheet every
// log goes through: nothing is saved until the person confirms there.

struct AskAlbertView: View {
    @Environment(AppClock.self) private var clock
    @Query(sort: \Compound.createdAt) private var compounds: [Compound]
    @Query private var logs: [LogEvent]
    @Query private var revisions: [LogRevision]
    @Query private var weights: [WeightEntry]
    @Query private var sources: [WeightSource]
    @Query private var measurements: [BodyMeasurement]
    @Query private var supplements: [SupplementLog]
    @Query private var checkIns: [CheckIn]
    @Query private var attachments: [RecordAttachment]
    @Query private var labValues: [LabValue]
    @Query private var entryNotes: [EntryNote]
    @Query(sort: \Site.sortOrder) private var sites: [Site]
    @Query(sort: \BodyArea.createdAt) private var bodyAreas: [BodyArea]
    @Query private var bodyAreaNotes: [BodyAreaNote]

    /// A question that opened this screen (Siri, Home).
    var initialQuestion = ""
    /// Speak answers as they arrive (always for Siri; otherwise the person's choice).
    var speakAnswers = false

    @AppStorage("ask.speak") private var speakPref = false
    @StateObject private var listener = Listener()
    @State private var turns: [AskTurn] = []
    @State private var draft = ""
    @State private var heardHint = false
    /// A Talk question: sent when the listening stops, answer read aloud.
    @State private var talking = false
    /// Read this one answer aloud even with read-aloud off (it came from Talk).
    @State private var speakNext = false
    /// A spoken dose draft, confirmed or discarded in the log sheet.
    @State private var captureTarget: LogTarget?
    @State private var captureSaved = false
    /// A spoken symptom draft, confirmed or discarded in the note sheet.
    @State private var symptomTarget: SymptomTarget?
    @State private var symptomSaved = false
    /// A spoken note on an entry, confirmed or discarded in the note sheet.
    @State private var noteTarget: NoteTarget?
    @State private var noteSaved = false
    /// A capture that fit more than one entry: the words, kept until the
    /// person picks which entry they meant.
    @State private var clarifyCapture: (turnID: Int, text: String)?

    struct NoteTarget: Identifiable {
        let id = UUID()
        var compound: Compound
        var text: String
    }

    struct SymptomTarget: Identifiable {
        let id = UUID()
        var area: BodyArea?
        var draft: AskCapture.SymptomDraft
    }

    private var today: LocalDay { LocalDay(clock.now, in: .current) }
    private var speaking: Bool { speakAnswers || speakPref }

    private var record: [RecordItem] {
        RecordBuilder.items(logs: logs, revisions: revisions, weights: weights, sources: sources,
                            measurements: measurements, supplements: supplements, checkIns: checkIns,
                            attachments: attachments, labValues: labValues)
    }

    /// Today's plan, for "what's due today?".
    private var schedule: [AskScheduleLine] {
        compounds.compactMap { c -> AskScheduleLine? in
            guard let plan = c.currentPlan else { return nil }
            let day = LocalDay(clock.now, in: plan.timeZone)
            guard plan.status(on: day) == .scheduled else { return nil }
            let occurrence = plan.occurrenceID(on: day)
            let logged = logs.contains { $0.occurrenceID == occurrence && !$0.isSkip }
            let time = plan.reminder.flatMap { r in day.date(hour: r.hour, minute: r.minute, in: plan.timeZone) }
                .map { $0.formatted(date: .omitted, time: .shortened) }
            return AskScheduleLine(name: c.name, amount: "\(c.usualAmount.plain) \(c.unit)", logged: logged, time: time)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if turns.isEmpty { welcome }
                    ForEach(turns) { turn in
                        AskTurnView(turn: turn, choose: { choose($0, in: turn) },
                                    connect: { connectHealth($0, then: turn.question) },
                                    edit: { draft = turn.question; heardHint = true }).id(turn.id)
                    }
                    Color.clear.frame(height: 4).id("end")
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: turns.count) { _, _ in withAnimation(.snappy) { proxy.scrollTo("end", anchor: .bottom) } }
        }
        .background(Theme.canvas)
        .navigationTitle("Ask ALBERT")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { speakPref.toggle() } label: {
                    Image(systemName: speakPref ? "speaker.wave.2.fill" : "speaker.slash")
                }
                .accessibilityLabel(speakPref ? "Answers are read aloud" : "Answers are not read aloud")
                .accessibilityHint("Changes whether answers are spoken")
            }
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { YourRecordView() } label: { Image(systemName: "list.bullet.rectangle") }
                    .accessibilityLabel("Your whole record")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if listener.state == .listening { ListeningBar(listener: listener) }
                if heardHint && !draft.isEmpty {
                    Label("Check the words, then tap the arrow. Tap the text to fix a name.", systemImage: "text.cursor")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 20).padding(.bottom, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }
                AskComposer(draft: $draft, asked: "", listening: listener.state == .listening,
                            highlight: heardHint && !draft.isEmpty,
                            onSend: send, onMic: { talking = false; heardHint = false; listener.toggle() },
                            onClear: { draft = ""; heardHint = false },
                            onTalk: {
                                if listener.state == .listening { listener.finish(); return }
                                talking = true; heardHint = false; draft = ""
                                listener.start()
                            },
                            talking: talking && listener.state == .listening)
            }
        }
        // Spoken words fill the box and wait there to be checked.
        .onChange(of: listener.transcript) { _, t in if !t.isEmpty { draft = t } }
        .onChange(of: listener.state) { old, new in
            guard old == .listening, new != .listening else {
                // Couldn't start (no permission, unavailable): Talk ends quietly.
                if new != .listening && new != .idle { talking = false }
                return
            }
            if talking {
                // Talk: what was heard is asked at once and answered aloud.
                talking = false
                if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { speakNext = true; send() }
            } else if new == .idle, !draft.isEmpty {
                withAnimation { heardHint = true }
            }
        }
        // A spoken dose draft: the same sheet every log goes through. Closing
        // it without saving discards the draft, and the thread says so.
        .sheet(item: $captureTarget, onDismiss: {
            if !captureSaved { info("Nothing was saved.") }
            captureSaved = false
        }) { target in
            LogEntrySheet(target: target, onSaved: { event, _ in
                captureSaved = true
                doseReceipt(event)
            })
        }
        .sheet(item: $noteTarget, onDismiss: {
            if !noteSaved { info("Nothing was saved.") }
            noteSaved = false
        }) { target in
            EntryNoteSheet(compound: target.compound, editing: nil, prefillText: target.text, onSaved: { text in
                noteSaved = true
                info("Noted on \(target.compound.name), \(clock.now.formatted(date: .abbreviated, time: .omitted)): “\(text)”")
            })
        }
        .sheet(item: $symptomTarget, onDismiss: {
            if !symptomSaved { info("Nothing was saved.") }
            symptomSaved = false
        }) { target in
            AreaNoteSheet(area: target.area, editing: nil,
                          prefillName: target.draft.name, prefillSeverity: target.draft.severity,
                          prefillStartYesterday: target.draft.startedYesterday,
                          onSaved: { line in
                symptomSaved = true
                info("Noted. \(line).")
            })
        }
        .task {
            // Loads the document index and the sentence model before the first question.
            _ = DocumentIndex.shared
            guard turns.isEmpty, !initialQuestion.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(150))
            ask(initialQuestion)
        }
    }

    // MARK: Welcome

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ask about your record").font(Theme.display(.title2))
            Text("Type, tap the mic, or tap Talk to ask out loud and hear the answer. ALBERT answers from what you've logged and confirmed, and from Apple Health if you connect it (marked as imported), here on this iPhone, and shows where each answer came from. It doesn't interpret or advise. You can also say a dose, a symptom or a note to log it — ALBERT drafts the entry, and nothing is saved until you confirm it.")
                .font(.subheadline).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(examples, id: \.self) { s in
                    Button { ask(s) } label: {
                        Text(s).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Theme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.hairline))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .padding(.top, 12)
    }

    /// The questions, plus one capture example in the person's own entries.
    private var examples: [String] {
        var out = ["What's due today?", "What's my current testosterone?", "My steps the last 7 days",
                   "How much do I weigh?", "Compare my weight since September",
                   "Find files that mention testosterone"]
        if let c = compounds.first(where: { !$0.isArchived }) {
            out.insert("Log \(c.usualAmount.plain) \(c.unit) \(c.name)", at: 1)
        }
        return out
    }

    // MARK: Asking

    private func send() {
        let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        draft = ""
        heardHint = false
        ask(q)
    }

    private func ask(_ question: String) {
        if capture(question) { return }
        let start = Date()
        let items = record
        let gathered = Date()
        let day = today
        let (query, reply) = AskEngine.reply(to: question, after: turns.last, items: items, schedule: schedule,
                                             today: day, zone: .current,
                                             discover: { DocumentIndex.shared.search($0, today: day) },
                                             health: healthContext,
                                             notes: noteTexts,
                                             bodyNotes: bodyNoteTexts)
        append(AskTurn(id: (turns.last?.id ?? 0) + 1, question: question, query: query, reply: reply))
        #if DEBUG
        print("ALBERT timing: answer ready \(Int(Date().timeIntervalSince(start) * 1000)) ms after send "
              + "(gathering \(items.count) records \(Int(gathered.timeIntervalSince(start) * 1000)) ms)")
        #endif
    }

    // MARK: Spoken capture

    /// Reads a log statement into a draft and opens the sheet to confirm it.
    /// False when the words are a question, answered as ever.
    private func capture(_ question: String) -> Bool {
        let active = compounds.filter { !$0.isArchived }
        guard let draft = AskCapture.draft(question, entries: active.map(\.name), sites: sites.map(\.name),
                                           areas: bodyAreas.map(\.name), today: today, zone: .current) else { return false }
        switch draft {
        case .clarify(let names):
            let line = "Your words fit more than one entry. Which did you mean?"
            append(AskTurn(id: nextID, question: question, query: nil,
                           reply: AskReply(kind: .clarify, lines: [line], sources: [], choices: names, spoken: [line])))
            clarifyCapture = (turns.last?.id ?? 0, question)
        case .dose(let d):
            guard let compound = active.first(where: { $0.name == d.entry }) else { return false }
            presentDose(d, compound: compound, question: question)
        case .note(let n):
            guard let compound = active.first(where: { $0.name == n.entry }) else { return false }
            presentNote(n, compound: compound, question: question)
        case .symptom(let s):
            let area = bodyAreas.first { $0.name.caseInsensitiveCompare(s.name) == .orderedSame }
            var parts = [s.name]
            if !s.severity.isEmpty { parts.append(s.severity) }
            if s.startedYesterday { parts.append("since yesterday") }
            let lines = ["Here's what I heard: \(parts.joined(separator: " · ")).",
                         "Check it, then tap Log it. Nothing is saved until you do."]
            append(AskTurn(id: nextID, question: question, query: nil,
                           reply: AskReply(kind: .info, lines: lines, sources: [], spoken: lines)))
            symptomTarget = SymptomTarget(area: area, draft: s)
        }
        return true
    }

    private func presentDose(_ d: AskCapture.DoseDraft, compound: Compound, question: String) {
        var parts = [compound.name]
        if let a = d.amount { parts.append("\(a.plain) \(d.unit ?? compound.unit)") }
        if let s = d.site { parts.append(s) }
        if let t = d.whenText, let when = d.when {
            parts.append("\(t) (\(when.formatted(date: .abbreviated, time: .shortened)))")
        }
        var lines = ["Here's what I heard: \(parts.joined(separator: " · "))."]
        if d.amount == nil { lines.append("No amount heard — the sheet starts from the usual amount for this entry.") }
        lines.append("Check it, then tap Log. Nothing is saved until you do.")
        append(AskTurn(id: nextID, question: question, query: nil,
                       reply: AskReply(kind: .info, lines: lines, sources: [], spoken: lines)))
        captureTarget = LogTarget(compound: compound, defaultTime: d.when,
                                  prefillAmount: d.amount, prefillUnit: d.unit, prefillSiteName: d.site)
    }

    private func presentNote(_ n: AskCapture.NoteDraft, compound: Compound, question: String) {
        let lines = ["Here's what I heard, as a note on \(compound.name): “\(n.text)”",
                     "Check it, then tap Save. Nothing is saved until you do."]
        append(AskTurn(id: nextID, question: question, query: nil,
                       reply: AskReply(kind: .info, lines: lines, sources: [], spoken: lines)))
        noteTarget = NoteTarget(compound: compound, text: n.text)
    }

    /// The saved dose, read back with its record one tap away.
    private func doseReceipt(_ event: LogEvent) {
        let name = event.compound?.name ?? ""
        let amount = "\(event.amount.plain) \(event.unit)"
        let detail = amount + (event.site.map { " · \($0.name)" } ?? "")
        let line = "Logged. \(name) · \(detail) · \(event.eventTime.formatted(date: .abbreviated, time: .shortened))."
        let item = RecordItem(id: "dose|\(event.id)", kind: .dose, date: event.eventTime, title: name, detail: detail)
        append(AskTurn(id: nextID, question: "", query: nil,
                       reply: AskReply(kind: .info, lines: [line], sources: [item], spoken: [line])))
    }

    private func info(_ line: String) {
        append(AskTurn(id: nextID, question: "", query: nil,
                       reply: AskReply(kind: .info, lines: [line], sources: [], spoken: [])))
    }

    private var nextID: Int { (turns.last?.id ?? 0) + 1 }

    /// The person's notes on each entry, for "how much BAC water did I use?".
    private var noteTexts: [EntryNoteText] {
        let names = Dictionary(compounds.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return entryNotes.compactMap { n in
            names[n.compoundID].map { EntryNoteText(id: n.id, entryName: $0, text: n.text, date: n.updatedAt) }
        }
    }

    /// The person's body notes, for "show me the nausea notes".
    private var bodyNoteTexts: [BodyNoteText] {
        let names = Dictionary(bodyAreas.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let day = today
        return bodyAreaNotes.compactMap { n in
            names[n.areaID].map {
                BodyNoteText(id: n.id, area: $0, span: n.span(today: day), ongoing: n.ongoing, severity: n.severity, note: n.note)
            }
        }
    }

    /// What Apple Health has shared, for step and workout questions. Nil
    /// while Apple Health is not connected at all.
    private var healthContext: HealthContext? {
        let h = HealthStore.shared
        return h.connected ? HealthContext(records: h.observations, enabled: h.enabled) : nil
    }

    /// The person tapped Connect: iOS asks them, and on Allow the import runs
    /// and the same question is answered again.
    private func connectHealth(_ kind: ObservationKind, then question: String) {
        Task {
            let h = HealthStore.shared
            h.connect()
            await h.setEnabled(kind, true, now: clock.now)
            if h.enabled.contains(kind) { ask(question) }
        }
    }

    /// "Did you mean…?" answered: the same question, narrowed to that entry.
    private func choose(_ name: String, in turn: AskTurn) {
        // A capture that fit more than one entry: the same words, read
        // against the one the person picked.
        if let pending = clarifyCapture, pending.turnID == turn.id {
            clarifyCapture = nil
            if let compound = compounds.first(where: { $0.name == name && !$0.isArchived }) {
                switch AskCapture.draft(pending.text, entries: [name], sites: sites.map(\.name),
                                        areas: bodyAreas.map(\.name), today: today, zone: .current) {
                case .dose(let d)?: presentDose(d, compound: compound, question: name)
                case .note(let n)?: presentNote(n, compound: compound, question: name)
                default: break
                }
            }
            return
        }
        guard var q = turn.query else { return }
        q.entry = name
        // A closest-name offer replaces the words that found nothing.
        if turn.reply.kind == .noData { q.terms = []; q.alternatives = [] }
        let reply = AskEngine.answer(q, items: record, zone: .current)
        append(AskTurn(id: (turns.last?.id ?? 0) + 1, question: name, query: q, reply: reply))
    }

    private func append(_ turn: AskTurn) {
        withAnimation(.snappy) { turns.append(turn) }
        if speaking || speakNext { Speaker.shared.speak(turn.reply.spoken) }
        speakNext = false
    }
}

/// One exchange: the question, then ALBERT's answer with its sources.
struct AskTurnView: View {
    let turn: AskTurn
    let choose: (String) -> Void
    /// Connects the Apple Health category the answer needs.
    var connect: (ObservationKind) -> Void = { _ in }
    /// Puts the question back in the box to fix and ask again.
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A receipt ("Logged.", "Nothing was saved.") has no question.
            if !turn.question.isEmpty {
            HStack {
                Spacer(minLength: 48)
                Button(action: edit) {
                    Text(turn.question)
                        .font(.body)
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.well, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("You asked: \(turn.question)")
                .accessibilityHint("Puts the question back in the box to fix and ask again")
            }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Label("ALBERT", systemImage: "books.vertical.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    Spacer()
                    if !turn.reply.spoken.isEmpty { ReadAloudButton(sentences: turn.reply.spoken) }
                }
                ForEach(Array(turn.reply.lines.enumerated()), id: \.offset) { i, line in
                    Text(line)
                        .font(i == 0 && turn.reply.kind == .answer ? Theme.display(.title3, weight: .semibold) : .body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !turn.reply.choices.isEmpty {
                    FlowChips(names: turn.reply.choices, pick: choose)
                }
                if !turn.reply.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(turn.reply.sources.count == 1 ? "Source" : "Sources").eyebrow().padding(.bottom, 6)
                        ForEach(Array(turn.reply.sources.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { Divider().overlay(Theme.hairline) }
                            NavigationLink { SourceDestination(item: item) } label: {
                                HStack {
                                    RecordRow(item: item, showDate: true)
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if let kind = turn.reply.connectHealth {
                    Button { connect(kind) } label: {
                        Label("Connect Apple Health for \(kind == .steps ? "steps" : "workouts")", systemImage: "heart.text.square")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(QuietCapsule())
                    .accessibilityHint("iOS asks you first. ALBERT only reads, on this iPhone.")
                }
                if !turn.reply.documents.isEmpty {
                    DocumentHitsView(hits: turn.reply.documents)
                }
                if turn.reply.kind == .noData {
                    NavigationLink { YourRecordView() } label: {
                        Label("Browse your record", systemImage: "list.bullet.rectangle").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                if turn.reply.moreCount > 0 {
                    NavigationLink { YourRecordView(initialQuery: turn.question) } label: {
                        Label("See all \(turn.reply.moreCount + turn.reply.sources.count) in Your Record", systemImage: "list.bullet")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .accessibilityElement(children: .contain)
        }
    }
}

/// Where a source record opens: the dose, weigh-in, lab value or file itself.
struct SourceDestination: View {
    let item: RecordItem
    @Query private var logs: [LogEvent]
    @Query private var weights: [WeightEntry]
    @Query private var attachments: [RecordAttachment]
    @Query private var labValues: [LabValue]

    var body: some View {
        let parts = item.id.split(separator: "|")
        let id = parts.count == 2 ? UUID(uuidString: String(parts[1])) : nil
        switch parts.first.map(String.init) {
        case "dose":
            if let l = logs.first(where: { $0.id == id }), let c = l.compound { PeptideDetailView(compound: c, focus: l.id) } else { missing }
        case "weight":
            if let w = weights.first(where: { $0.id == id }) { WeighInDetailView(entry: w) } else { missing }
        case "doc":
            if let a = attachments.first(where: { $0.id == id }) { AttachmentDetailView(attachment: a) } else { missing }
        case "lab":
            if let v = labValues.first(where: { $0.id == id }) { LabValueDetailView(value: v) } else { missing }
        case "measure": BodyMeasurementsView()
        case "supp": SupplementHistoryView()
        case "checkin": CheckInHistoryView()
        default: missing
        }
    }

    private var missing: some View {
        ContentUnavailableView("This record has been removed", systemImage: "tray",
                               description: Text("It may be in Removed entries, where it can be put back."))
    }
}
