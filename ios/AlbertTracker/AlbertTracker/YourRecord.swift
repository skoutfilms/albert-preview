import AlbertCore
import SwiftData
import SwiftUI

// Your Record: everything you logged, measured, corrected and attached, on one
// timeline, searchable in plain words. A librarian for your own history: it
// finds and shows records; it never interprets, advises or explains causes.

@MainActor
enum RecordBuilder {
    static func items(logs: [LogEvent], revisions: [LogRevision], weights: [WeightEntry], sources: [WeightSource],
                      measurements: [BodyMeasurement], supplements: [SupplementLog], checkIns: [CheckIn],
                      attachments: [RecordAttachment], labValues: [LabValue] = []) -> [RecordItem] {
        let corrected = Set(revisions.map(\.logID))
        let fromDoc = Set(sources.map(\.weightID))
        // A value can be found by the name of the file it came from ("InBody", "Quest July").
        let docTitles = Dictionary(attachments.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let weightDocs = Dictionary(sources.map { ($0.weightID, $0.attachmentID) }, uniquingKeysWith: { a, _ in a })
        var out: [RecordItem] = []
        for l in logs {
            var s: Set<RecordSource> = []
            if corrected.contains(l.id) { s.insert(.corrected) }
            if l.isBackdated { s.insert(.backdated) }
            let site = l.site?.name ?? "site not recorded"
            out.append(RecordItem(id: "dose|\(l.id.uuidString)", kind: l.isSkip ? .skip : .dose, date: l.eventTime,
                                  title: l.compound?.name ?? "Entry",
                                  detail: l.isSkip ? "Skipped" : "\(l.amount.plain) \(l.unit) · \(site)",
                                  keywords: [site, l.unit, l.note] + l.components.map(\.name), sources: s))
        }
        for w in weights {
            let doc = weightDocs[w.id].flatMap { docTitles[$0] }
            out.append(RecordItem(id: "weight|\(w.id.uuidString)", kind: .weight, date: w.takenAt, title: "Weight",
                                  detail: "\(w.value.plain) \(w.unit)" + (doc.map { " · \($0)" } ?? ""), keywords: [w.note, "weigh-in"] + (doc.map { [$0] } ?? []),
                                  sources: fromDoc.contains(w.id) ? [.fromDocument] : [],
                                  measure: RecordMeasure(key: "weight", name: "Weight", value: w.value, unit: w.unit)))
        }
        for m in measurements {
            let doc = m.sourceAttachmentID.flatMap { docTitles[$0] }
            out.append(RecordItem(id: "measure|\(m.id.uuidString)", kind: .measurement, date: m.takenAt, title: m.kind.title,
                                  detail: "\(m.value.plain) \(m.unit)" + Self.source(doc: doc, linked: m.sourceAttachmentID != nil,
                                                                                  device: BodySource.handDevice(from: m.sourceText)),
                                  keywords: ["body composition", BodySource.handDevice(from: m.sourceText)] + (doc.map { [$0] } ?? []),
                                  sources: m.sourceAttachmentID != nil ? [.fromDocument] : [],
                                  measure: RecordMeasure(key: m.kind.rawValue, name: m.kind.title, value: m.value, unit: m.unit)))
        }
        // A pulse taken with a blood pressure answers "my blood pressure" too.
        let pressureMoments = Set(labValues.filter { $0.markerID == "bpSystolic" }.map(\.collectedAt))
        for v in labValues {
            let doc = v.sourceAttachmentID.flatMap { docTitles[$0] }
            let withPressure = v.markerID == "pulse" && pressureMoments.contains(v.collectedAt) ? ["blood pressure", "bp"] : []
            out.append(RecordItem(id: "lab|\(v.id.uuidString)", kind: v.marker?.group.recordKind ?? .lab, date: v.collectedAt, title: v.name,
                                  detail: v.display + Self.source(doc: doc, linked: v.sourceAttachmentID != nil,
                                                                 provider: v.provider,
                                                                 device: v.sourceAttachmentID == nil ? v.provider : ""),
                                  keywords: [v.printedName, v.provider, "lab"] + (doc.map { [$0] } ?? []) + (v.marker?.labels ?? []) + withPressure,
                                  sources: v.sourceAttachmentID != nil ? [.fromDocument] : [],
                                  measure: RecordMeasure(key: v.markerID, name: v.name, value: v.value, unit: v.unit,
                                                         comparator: v.comparator)))
        }
        for s in supplements {
            out.append(RecordItem(id: "supp|\(s.id.uuidString)", kind: .supplement, date: s.takenAt, title: s.itemName,
                                  detail: s.amountLine.isEmpty ? "Logged" : s.amountLine, keywords: [s.note]))
        }
        for c in checkIns {
            guard let day = c.day, let at = day.date(hour: 20, minute: 0, in: .current) else { continue }
            out.append(RecordItem(id: "checkin|\(c.id.uuidString)", kind: .checkIn, date: min(at, c.recordedAt), title: "Check-in",
                                  detail: c.summary, keywords: [c.note]))
        }
        for a in attachments {
            let when = a.day?.date(hour: 12, minute: 0, in: .current) ?? a.addedAt
            out.append(RecordItem(id: "doc|\(a.id.uuidString)", kind: .document, date: when, title: a.title,
                                  detail: "\(a.type.localizedDescription ?? "File") · \(a.sizeText)",
                                  keywords: [a.originalName, a.note]))
        }
        return out
    }
}

extension RecordBuilder {
    /// Where a value came from, after its number: " · Sample July labs",
    /// " · entered by hand", " · file deleted".
    /// `device`: what a hand entry was measured with ("Hume Body Pod"), when named.
    static func source(doc: String?, linked: Bool, provider: String = "", device: String = "") -> String {
        if let doc { return " · \(doc)" }
        if linked { return " · file deleted" + (provider.isEmpty ? "" : " (\(provider))") }
        return " · entered by hand" + (device.isEmpty ? "" : " · \(device)")
    }
}

/// Quick filters under the search field.
enum RecordScope: String, CaseIterable, Identifiable {
    case all = "All", doses = "Doses", body = "Body", labs = "Labs", supplements = "Supplements", checkIns = "Check-ins", documents = "Documents"
    var id: String { rawValue }
    var kinds: Set<RecordKind> {
        switch self {
        case .all: []
        case .doses: [.dose, .skip]
        case .body: [.weight, .measurement, .vital]
        case .labs: [.lab]
        case .supplements: [.supplement]
        case .checkIns: [.checkIn]
        case .documents: [.document]
        }
    }
}

@MainActor
struct RecordData {
    let items: [RecordItem]
    let gaps: [RecordGap]
}

struct YourRecordView: View {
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

    /// The question as asked; results follow it.
    @State private var text = ""
    /// "All of them" was chosen for this question; don't ask again.
    @State private var allFor: String?
    /// What is in the box, sent with the arrow, Return or the end of listening.
    @State private var draft = ""
    /// A spoken question is in the box, not yet sent.
    @State private var heardSpoken = false
    @State private var scope: RecordScope = .all
    /// Set by a "widen the search" button; cleared when the person types.
    @State private var widened: RecordQuery?
    @State private var logging: LogTarget?
    @State private var showGaps = false
    @State private var reviewing: RecordAttachment?
    /// A compared value the person tapped, opened at its source.
    @State private var openedValue: String?

    var initialQuery = ""
    /// Read the answer aloud on arrival (a question asked from Siri).
    var speakAnswer = false
    @StateObject private var listener = Listener()
    /// How much to show before a search, so years of data never arrive at once.
    private let browseLimit = 120

    private var today: LocalDay { LocalDay(clock.now, in: .current) }

    var body: some View {
        let all = RecordBuilder.items(logs: logs, revisions: revisions, weights: weights, sources: sources,
                                      measurements: measurements, supplements: supplements, checkIns: checkIns,
                                      attachments: attachments, labValues: labValues)
        let parsed = (widened ?? RecordQuery.parse(text, today: today)).resolved(in: all, today: today, zone: .current)
        let scoped = scope == .all ? all : all.filter { scope.kinds.contains($0.kind) }
        // A spoken filler word ("trends", "chart") that no record contains is
        // set aside, shown as "Ignored …", rather than emptying the answer.
        let query = parsed.run(scoped, zone: .current).isEmpty
            ? (parsed.settingAsideUnknownWords(scoped, zone: .current) ?? parsed) : parsed
        let results = query.run(scoped, zone: .current)
        let searching = !query.isEmpty

        List {
            scopeBar
            if searching, let names = query.choices(results), allFor != text {
                didYouMean(query, names: names)
            }
            if searching {
                resultHeader(query, results: results, scoped: scoped)
            } else if scope == .all {
                summary(all)
                bySchedule
            }
            if searching { labOffer(query, results: results) }
            if results.isEmpty {
                emptyState(searching: searching, total: all.count)
            } else {
                timeline(results, limit: searching ? nil : browseLimit)
            }
        }
        .albertList()
        // Compact rows: day labels and records are only as tall as their text.
        .environment(\.defaultMinListRowHeight, 0)
        .navigationTitle("Your Record")
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: text) { widened = nil }
        .onAppear { if text.isEmpty { text = initialQuery; draft = initialQuery } }
        .task(id: initialQuery) {
            // Hands-free: a question from Siri is answered out loud.
            guard speakAnswer, !initialQuery.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(700))
            let q = RecordQuery.parse(initialQuery, today: today).resolved(in: all, today: today, zone: .current)
            let answers = q.answers(q.run(all, zone: .current))
            if !answers.isEmpty {
                Speaker.shared.speak(SpokenAnswer.sentences(answers, latest: q.intent == .latest, zone: .current))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { RecordPacketView() } label: { Image(systemName: "doc.text") }
                    .accessibilityLabel("Record packet")
                    .accessibilityHint("A document of your confirmed record to share")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if listener.state == .listening { ListeningBar(listener: listener) }
                AskComposer(draft: $draft, asked: text, listening: listener.state == .listening,
                            highlight: heardSpoken && draft != text,
                            onSend: send, onMic: { listener.toggle() }, onClear: { draft = ""; text = "" })
            }
        }
        // Spoken words fill the box and wait there to be checked; nothing is
        // searched until the person sends it.
        .onChange(of: listener.transcript) { _, t in if !t.isEmpty { draft = t } }
        .onChange(of: listener.state) { old, new in
            if old == .listening, new == .idle, !draft.trimmingCharacters(in: .whitespaces).isEmpty { heardSpoken = true }
        }
        .alert(listenerAlertTitle, isPresented: Binding(get: { listenerAlert != nil }, set: { if !$0 { listener.state = .idle } })) {
            if listener.state == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            Button("OK", role: .cancel) { listener.state = .idle }
        } message: { Text(listenerAlert ?? "") }
        .sheet(item: $logging) { LogEntrySheet(target: $0) }
        .sheet(item: $reviewing) { a in NavigationStack { ExtractionReviewView(attachment: a) } }
        .navigationDestination(item: $openedValue) { id in
            if let item = all.first(where: { $0.id == id }), let dest = destination(item) { dest }
        }
    }

    /// "Did you mean…?": a nickname fits more than one of the person's entries.
    private func didYouMean(_ q: RecordQuery, names: [String]) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(names.count == 2 ? "Did you mean \(names[0]) or \(names[1])?" : "Did you mean one of these?")
                    .font(.headline)
                FlowChips(names: names) { name in
                    var narrowed = q
                    narrowed.entry = name
                    withAnimation(.snappy) { widened = narrowed }
                }
                Button("All of them") { withAnimation(.snappy) { allFor = text } }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } footer: {
            Text("Your words fit more than one entry, so ALBERT asks rather than guess.")
        }
    }

    private func send() {
        heardSpoken = false
        let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = q
        text = q
    }

    private var listenerAlert: String? {
        switch listener.state {
        case .denied: "ALBERT needs microphone and speech recognition permission to listen. It recognises speech on this iPhone only. You can also use the keyboard's mic."
        case .unavailable: "On-device speech recognition isn't available for your language on this iPhone, and ALBERT doesn't send audio anywhere. Use the keyboard's mic instead."
        case .failed(let m): m
        default: nil
        }
    }
    private var listenerAlertTitle: String { listener.state == .denied ? "Listening is off" : "Can't listen right now" }

    // MARK: Scope

    private var scopeBar: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RecordScope.allCases) { s in
                        let on = s == scope
                        Button { scope = s } label: {
                            Text(s.rawValue).font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .foregroundStyle(on ? Theme.onAccent : Theme.accent)
                                .background(on ? Theme.accent : Theme.well, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Summary and completeness

    private func summary(_ all: [RecordItem]) -> some View {
        let s = RecordSummary.of(all)
        let byID = Dictionary(compounds.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Same window and definition as "By schedule, last 4 weeks", so the
        // two always agree: its "without a record" total equals this count.
        let gaps = RecordGaps.unrecorded(histories: compounds.compactMap(\.history),
                                         answered: Set(logs.compactMap(\.occurrenceID)),
                                         from: today.adding(days: -27), through: today.adding(days: -1),
                                         trackedFrom: compounds.trackedFrom)
        let shown: [(RecordKind, RecordScope)] = [(.dose, .doses), (.weight, .body), (.measurement, .body), (.vital, .body), (.lab, .labs),
                                                  (.supplement, .supplements), (.checkIn, .checkIns), (.document, .documents)]
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.total == 0 ? "Nothing recorded yet" : "\(s.total.formatted()) \(s.total == 1 ? "record" : "records")")
                        .font(Theme.display(.title2, weight: .bold))
                    if let first = s.earliest {
                        Text("Since \(first.formatted(date: .long, time: .omitted)). Kept on this iPhone.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                // A quiet grid of counts; each opens that part of the record.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading, spacing: 10) {
                    ForEach(shown, id: \.0) { kind, sc in
                        if let n = s.byKind[kind], n > 0 {
                            Button { scope = sc } label: {
                                Text(kind.count(n)).font(.subheadline).foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if s.fromDocuments > 0 || s.corrected > 0 {
                    HStack(spacing: 16) {
                        if s.fromDocuments > 0 {
                            Button { text = "from documents" } label: {
                                Label("\(s.fromDocuments) from documents", systemImage: "paperclip")
                            }
                        }
                        if s.corrected > 0 {
                            Button { text = "corrected" } label: {
                                Label("\(s.corrected) corrected", systemImage: "pencil")
                            }
                        }
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)

            // Completeness, stated as a fact. No streaks, no scores, no scolding.
            if compounds.contains(where: { $0.currentPlan != nil }) {
                if gaps.isEmpty {
                    Label("Every scheduled dose in the last 4 weeks has a record.", systemImage: "checkmark.seal")
                        .font(.subheadline).foregroundStyle(Theme.accent)
                } else {
                    DisclosureGroup(isExpanded: $showGaps) {
                        ForEach(gaps.prefix(20)) { gap in
                            if let c = byID[gap.planID], let plan = c.history?.plan(on: gap.day) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.name)
                                        Text(gap.day.display).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Record it") {
                                        logging = LogTarget(compound: c, occurrenceID: plan.occurrenceID(on: gap.day),
                                                            defaultTime: gap.day.date(hour: 9, minute: 0, in: plan.timeZone),
                                                            scheduledDay: gap.day)
                                    }
                                    .buttonStyle(QuietCapsule())
                                }
                            }
                        }
                        Text("Record what happened, or mark it skipped. Planned days off and pauses are never counted.")
                            .font(.caption).foregroundStyle(.secondary)
                    } label: {
                        Label("\(gaps.count) scheduled \(gaps.count == 1 ? "dose" : "doses") without a record in the last 4 weeks",
                              systemImage: "circle.dashed")
                            .font(.subheadline)
                    }
                }
            }
        }
    }

    // MARK: By schedule

    /// Each entry's last four weeks counted against its own schedule: a weekly
    /// entry has four chances, an on/off cycle skips its off-blocks, and
    /// nothing before the entry was added counts. Facts only, no percentages.
    /// Shown on this iPhone only; nothing is sent anywhere.
    @ViewBuilder
    private var bySchedule: some View {
        let active = compounds.filter { $0.currentPlan != nil }
        if !active.isEmpty {
            let tallies = Opportunities.tally(histories: active.compactMap(\.history), answers: scheduleAnswers,
                                              from: today.adding(days: -27), today: today,
                                              trackedFrom: compounds.trackedFrom)
            let byID = Dictionary(active.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            Section {
                ForEach(tallies, id: \.planID) { t in
                    if let c = byID[t.planID] {
                        HStack(alignment: .top, spacing: 10) {
                            RoundedRectangle(cornerRadius: 2).fill(Palette.color(c.colorIndex))
                                .frame(width: 4).frame(minHeight: 18)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.name).font(.subheadline.weight(.semibold))
                                Text(Self.tallyLine(t)).font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let detail = Self.tallyDetail(t, today: today) {
                                    Text(detail).font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } header: {
                Text("By schedule, last 4 weeks")
            } footer: {
                Text("Counted against each plan as it was on each day, not the calendar. Planned days off, pauses and days before you added an entry are never counted. A dose due later today counts once it is logged or skipped. \u{201C}Written down later\u{201D} still counts as logged; it only means you entered it after the day you took it. A change to a plan applies from the day you save it; earlier days keep the plan you had then.")
            }
        }
    }

    /// The strongest answer for each scheduled occurrence, from the record.
    /// Which dose it answers (occurrence), when it happened (event time),
    /// when it was entered (recorded time) and whether it was corrected are
    /// kept apart. Days are counted in the plan's own time zone.
    private var scheduleAnswers: [String: Opportunities.Answer] {
        let corrected = Set(revisions.map(\.logID))
        return Opportunities.merge(logs.compactMap { log in
            guard let id = log.occurrenceID, let target = ReminderTarget(occurrenceID: id) else { return nil }
            if log.isSkip {
                return (id, Opportunities.Answer(kind: .skipped, corrected: corrected.contains(log.id)))
            }
            let zone = log.compound?.currentPlan?.timeZone ?? TimeZone(identifier: log.zoneID) ?? .current
            return (id, .logged(occurrenceDay: target.day, eventTime: log.eventTime, recordedAt: log.recordedAt,
                                zone: zone, corrected: corrected.contains(log.id)))
        })
    }

    static func tallyLine(_ t: Opportunities.Tally) -> String {
        if t.isAsNeeded { return "As needed, so nothing is scheduled" }
        if t.scheduled == 0 { return "Nothing scheduled yet" }
        var parts = ["\(t.scheduled) scheduled", "\(t.logged) logged"]
        if t.skipped > 0 { parts.append("\(t.skipped) skipped") }
        if t.noRecord > 0 { parts.append("\(t.noRecord) without a record") }
        return parts.joined(separator: " · ")
    }

    /// The finer facts, in plain words, only when they apply.
    static func tallyDetail(_ t: Opportunities.Tally, today: LocalDay) -> String? {
        var parts: [String] = []
        if t.takenOnAnotherDay > 0 { parts.append("\(t.takenOnAnotherDay) taken on a different day") }
        if t.enteredLater > 0 { parts.append("\(t.enteredLater) written down a day or more later") }
        if t.corrected > 0 { parts.append("\(t.corrected) corrected since") }
        if t.daysOff > 0 { parts.append("\(t.daysOff) \(t.daysOff == 1 ? "day" : "days") off") }
        if t.from > today.adding(days: -27) { parts.append("since \(t.from.shortDisplay)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Search header and answers

    private func resultHeader(_ q: RecordQuery, results: [RecordItem], scoped: [RecordItem]) -> some View {
        Section {
            if q.asksForJudgment {
                // Fail closed: say plainly what ALBERT doesn't do, then show the record.
                Label("ALBERT doesn't say whether a value is normal, high or low, or what to do about it. Here is what your record holds.",
                      systemImage: "books.vertical")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            let answers = q.answers(results)
            if !answers.isEmpty {
                // "What's my current testosterone?": the latest of each thing
                // asked about, each with its source and how long ago. Nothing more.
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(q.intent == .latest ? "Most recent" : "First on record").eyebrow()
                        Spacer()
                        ReadAloudButton(sentences: SpokenAnswer.sentences(answers, latest: q.intent == .latest, zone: .current))
                    }
                    ForEach(RecordGrouping.readings(answers)) { answer in
                        VStack(alignment: .leading, spacing: 4) {
                            if let dest = destination(answer) {
                                NavigationLink { dest } label: { RecordRow(item: answer, showDate: true) }
                            } else {
                                RecordRow(item: answer, showDate: true)
                            }
                            Text(relative(answer.date)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                                .padding(.leading, 32)
                        }
                    }
                }
            } else if q.intent == .count {
                Text(countLine(q, results))
                    .font(Theme.display(.title3, weight: .bold))
            } else if q.intent == .compare {
                comparison(q.comparisons(results))
            } else if q.intent == .summary {
                summaryCard(q, results)
            }
            ReadAsChips(chips: q.explanation + (scope == .all ? [] : [scope.rawValue]))
            if !results.isEmpty {
                ShareLink(item: exportFile(results, q), preview: SharePreview("ALBERT record export")) {
                    Label("Export these \(results.count) \(results.count == 1 ? "record" : "records")", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Theme.accent)
            }
        } header: {
            Text(results.count == 1 ? "1 record" : "\(results.count.formatted()) records")
        } footer: {
            Text("How ALBERT read your search. It only finds your own records and never interprets them.")
        }
    }

    /// First and last value of each thing measured, side by side. A
    /// difference is arithmetic only; ALBERT never says better or worse.
    @ViewBuilder private func comparison(_ list: [RecordComparison]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Compared").eyebrow()
            if list.isEmpty {
                Text("Nothing with a number to compare in these records.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(list) { c in
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.name).font(.headline)
                    if c.count > 1 {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { compareValue(c.first); Image(systemName: "arrow.right").foregroundStyle(.secondary); compareValue(c.last) }
                            VStack(alignment: .leading, spacing: 4) { compareValue(c.first); compareValue(c.last) }
                        }
                    } else {
                        compareValue(c.last)
                    }
                    if let d = c.differenceText {
                        Text("Difference: \(d)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    } else if let why = c.noDifferenceReason {
                        Text(why).font(.caption).foregroundStyle(.secondary)
                    }
                    if c.count > 2 {
                        Text("First and last of \(c.count) values in this period; all of them are listed below.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }

    /// A compared number opens the record it came from.
    @ViewBuilder private func compareValue(_ item: RecordItem) -> some View {
        let label = VStack(alignment: .leading, spacing: 1) {
            Text(item.measure?.display ?? item.detail).font(.title3.weight(.semibold)).monospacedDigit()
            Text(item.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
        }
        if destination(item) != nil {
            // A plain tap target, without the list's disclosure arrow.
            Button { openedValue = item.id } label: { label }
                .buttonStyle(.plain)
                .accessibilityHint("Opens where this value came from")
        } else {
            label
        }
    }

    /// "Summarize…": what the period holds, counted by kind and by name. Facts only.
    private func summaryCard(_ q: RecordQuery, _ results: [RecordItem]) -> some View {
        let parts = q.summary(results)
        return VStack(alignment: .leading, spacing: 10) {
            Text("In this period").eyebrow()
            if parts.isEmpty {
                Text("Nothing is recorded in this period.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(parts, id: \.kind) { p in
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.kind.count(p.count)).font(.headline)
                    if [.dose, .supplement, .lab, .measurement, .vital].contains(p.kind) {
                        Text(p.titles.prefix(4).map { "\($0.0) (\($0.1))" }.joined(separator: " · ")
                             + (p.titles.count > 4 ? " · and \(p.titles.count - 4) more" : ""))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }

    /// When a question is about lab values and none answer it: say so, and
    /// point at the files values could be added from. Never a guess.
    @ViewBuilder private func labOffer(_ q: RecordQuery, results: [RecordItem]) -> some View {
        // Files that could hold the answer: any PDF or photo that has not
        // already given a confirmed value for this question. Files nothing
        // has been added from come first.
        let answered = Set(results.compactMap { r -> UUID? in
            guard r.id.hasPrefix("lab|"), let id = UUID(uuidString: String(r.id.dropFirst(4))) else { return nil }
            return labValues.first { $0.id == id }?.sourceAttachmentID
        })
        let used = Set(labValues.compactMap(\.sourceAttachmentID))
            .union(measurements.compactMap(\.sourceAttachmentID)).union(sources.map(\.attachmentID))
        let unread = attachments.filter { ($0.isImage || $0.type.conforms(to: .pdf)) && !answered.contains($0.id) }
            .sorted { (used.contains($0.id) ? 1 : 0, $1.addedAt) < (used.contains($1.id) ? 1 : 0, $0.addedAt) }
        if Self.asksAboutLabs(q), !results.contains(where: { $0.measure != nil && $0.kind != .weight }), !unread.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not confirmed in your record yet").font(.headline)
                    Text("ALBERT answers only from values you've confirmed. If it's in one of these files, ALBERT can read it now; nothing is added until you tick it.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(unread.prefix(3)) { a in
                    // One tap to the review: read, tick, add.
                    Button { reviewing = a } label: {
                        Label("Find values in \(a.title)", systemImage: "text.viewfinder").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                if unread.count > 3 {
                    Text("\(unread.count - 3) more files have no values added yet. They are in Data › Records.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    static func asksAboutLabs(_ q: RecordQuery) -> Bool {
        let kinds = q.kinds.union(q.alternatives.flatMap(\.kinds))
        if !kinds.isDisjoint(with: [.lab, .measurement, .vital]) { return true }
        return (q.terms + q.alternatives.flatMap(\.terms)).contains { term in
            LabCatalog.markers.contains { m in m.searchPhrases.contains(term) || LabCatalog.normalise(m.name) == term }
        }
    }

    private func countLine(_ q: RecordQuery, _ results: [RecordItem]) -> String {
        let kinds = Set(results.map(\.kind))
        let noun = kinds.count == 1 ? kinds.first!.count(results.count) : "\(results.count.formatted()) \(results.count == 1 ? "record" : "records")"
        return [noun, q.periodLabel.map { "in \($0)" }].compactMap { $0 }.joined(separator: " ")
    }

    private func relative(_ date: Date) -> String {
        let days = today.days(since: LocalDay(date, in: .current))
        switch days {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2...: return "\(days) days ago"
        default: return "On a future date"
        }
    }

    private func exportFile(_ items: [RecordItem], _ q: RecordQuery) -> URL {
        let csv = RecordExport.csv(items, query: q, zone: .current, exportedAt: clock.now)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ALBERT-record-\(today).csv")
        try? Data(csv.utf8).write(to: url, options: .atomic)
        return url
    }

    // MARK: Empty and zero-result states

    @ViewBuilder private func emptyState(searching: Bool, total: Int) -> some View {
        Section {
            if total == 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your record starts with your first entry").font(.headline)
                    Text("Doses, weigh-ins, supplements, check-ins and documents all collect here, on one timeline you can search.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else if searching {
                let parsed = widened ?? RecordQuery.parse(text, today: today)
                let all = RecordBuilder.items(logs: logs, revisions: revisions, weights: weights, sources: sources,
                                              measurements: measurements, supplements: supplements, checkIns: checkIns,
                                              attachments: attachments, labValues: labValues)
                let q = parsed.resolved(in: all, today: today, zone: .current)
                let options = q.relaxations(scope == .all ? all : all.filter { scope.kinds.contains($0.kind) }, zone: .current)
                VStack(alignment: .leading, spacing: 10) {
                    // A known peptide name that isn't in the record says so by its full name.
                    let named = (q.terms + q.alternatives.flatMap(\.terms)).compactMap { PeptideNames.entry(for: $0)?.canonical }
                    Text(named.isEmpty ? "Nothing in your record matches all of that."
                         : "No \(named.joined(separator: " or ")) in your record\(q.from == nil ? "" : " for this period").")
                        .font(.headline)
                    if options.isEmpty {
                        Text(scope == .all ? "Try fewer words, a site, an entry name or a month." : "Try All instead of \(scope.rawValue).")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("Widen it:").font(.subheadline).foregroundStyle(.secondary)
                        ForEach(options, id: \.dropped) { o in
                            Button { widened = o.query } label: {
                                Text("Without \(o.dropped): \(o.count) \(o.count == 1 ? "record" : "records")")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.accent)
                        }
                    }
                }
            } else {
                Text("Nothing of this type yet.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Timeline

    /// One card per month, a small day label inside, compact rows: years of
    /// records stay scannable.
    @ViewBuilder private func timeline(_ items: [RecordItem], limit: Int?) -> some View {
        let shown = limit.map { Array(items.prefix($0)) } ?? items
        let months = Dictionary(grouping: shown) { item -> String in
            let d = LocalDay(item.date, in: .current)
            return String(format: "%04d-%02d", d.year, d.month)
        }.sorted { $0.key > $1.key }
        ForEach(months, id: \.key) { key, rows in
            Section {
                let days = Dictionary(grouping: rows) { LocalDay($0.date, in: .current) }.sorted { $0.key > $1.key }
                ForEach(days, id: \.key) { day, dayRows in
                    Text(day.date(hour: 12, minute: 0, in: .current)?.formatted(.dateTime.weekday(.abbreviated).day()) ?? day.display)
                        .font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 0, trailing: 16))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(dayRows) { item in
                        Group {
                            if let dest = destination(item) {
                                NavigationLink { dest } label: { RecordRow(item: item) }
                            } else {
                                RecordRow(item: item)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text(monthTitle(key)).font(Theme.display(.title3, weight: .bold)).foregroundStyle(.primary).textCase(nil)
                    Spacer()
                    Text(rows.count == 1 ? "1 record" : "\(rows.count) records").font(.caption).textCase(nil)
                }
            }
        }
        if let limit, items.count > limit {
            Section {
                Text("Showing the latest \(limit) records. Search, or choose a type above, to reach anything older.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func monthTitle(_ key: String) -> String {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2, let d = LocalDay(p[0], p[1], 1).date(hour: 12, minute: 0, in: .current) else { return key }
        return d.formatted(.dateTime.month(.wide).year())
    }

    /// The real record behind a row, so every result can be opened and checked.
    private func destination(_ item: RecordItem) -> AnyView? {
        let parts = item.id.split(separator: "|")
        guard parts.count == 2, let id = UUID(uuidString: String(parts[1])) else { return nil }
        switch parts[0] {
        case "dose":
            if let l = logs.first(where: { $0.id == id }), let c = l.compound { return AnyView(PeptideDetailView(compound: c, focus: id)) }
        case "weight":
            if let w = weights.first(where: { $0.id == id }) { return AnyView(WeighInDetailView(entry: w)) }
        case "doc":
            if let a = attachments.first(where: { $0.id == id }) { return AnyView(AttachmentDetailView(attachment: a)) }
        case "measure":
            return AnyView(BodyMeasurementsView())
        case "lab":
            if let v = labValues.first(where: { $0.id == id }) { return AnyView(LabValueDetailView(value: v)) }
        case "supp":
            return AnyView(SupplementHistoryView())
        case "checkin":
            return AnyView(CheckInHistoryView())
        default: break
        }
        return nil
    }
}

/// On Home: the latest few things recorded, and the way into the whole record.
struct RecentRecordCard: View {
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

    var body: some View {
        let today = LocalDay(clock.now, in: .current)
        let all = RecordBuilder.items(logs: logs, revisions: revisions, weights: weights, sources: sources,
                                      measurements: measurements, supplements: supplements, checkIns: checkIns,
                                      attachments: attachments, labValues: labValues)
        // A blood pressure taken together reads as one reading on Home.
        let recent = RecordGrouping.readings(all.filter { $0.date <= clock.now }.sorted { $0.date > $1.date }).prefix(3)
        // Last 4 weeks, minus the two days Today already shows as "not logged".
        let gaps = RecordGaps.unrecorded(histories: compounds.compactMap(\.history),
                                         answered: Set(logs.compactMap(\.occurrenceID)),
                                         from: today.adding(days: -27), through: today.adding(days: -3),
                                         trackedFrom: compounds.trackedFrom)
        if !all.isEmpty {
            NavigationLink { YourRecordView() } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Your record").eyebrow()
                        Spacer()
                        Text(all.count == 1 ? "1 entry" : "\(all.count.formatted()) entries").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(Array(recent)) { item in
                        RecordRow(item: item, compact: true)
                    }
                    // Completeness as a quiet fact, never the card's headline.
                    if !gaps.isEmpty {
                        Label("\(gaps.count) earlier scheduled \(gaps.count == 1 ? "dose" : "doses") without a record",
                              systemImage: "circle.dashed")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Divider().overlay(Theme.hairline)
                    // The door is always the same words in the same place.
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.caption.weight(.semibold)).accessibilityHidden(true)
                        Text("Search your record").font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(Theme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            .albertCard()
            .accessibilityHint("Opens your whole record")
        }
    }
}

struct RecordRow: View {
    let item: RecordItem
    /// Show the date as well as the time (answers, Home).
    var showDate = false
    var compact = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(item.kind == .skip ? Theme.secondaryText : Theme.accent)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // At accessibility sizes the time moves under the title so
                // neither breaks mid-word.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    Text(item.title).font(compact ? .subheadline.weight(.medium) : .body.weight(.medium)).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    // Lab values have a collection day, not a time worth showing.
                    // Lab values and documents have a day, not a time worth showing.
                    Text(item.kind == .lab || item.kind == .document
                         ? (showDate || compact ? item.date.formatted(.dateTime.month(.abbreviated).day())
                                                : item.kind == .lab ? "Collected" : "")
                         : showDate || compact ? item.date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
                                               : item.date.formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                HStack(spacing: 6) {
                    Text(item.detail).font(compact ? .caption : .subheadline).foregroundStyle(.secondary).monospacedDigit()
                    ProvenanceGlyphs(sources: item.sources)
                    // A body-composition number is the device's own estimate, wherever it appears.
                    if let key = item.measure?.key, BodyKind.estimateKeys.contains(key) {
                        ProvenanceTag(tag: .estimate)
                    }
                }
            }
        }
        .padding(.vertical, compact ? 0 : 2)
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch item.kind {
        case .dose: "syringe"
        case .skip: "forward.end"
        case .weight: "scalemass"
        case .measurement: "figure.arms.open"
        case .lab: "testtube.2"
        case .vital: "heart.text.square"
        case .supplement: "pills"
        case .checkIn: "face.smiling"
        case .document: "doc"
        }
    }
}

/// Where a value came from, as small quiet marks; VoiceOver reads them in words.
struct ProvenanceGlyphs: View {
    let sources: Set<RecordSource>
    var body: some View {
        if !sources.isEmpty {
            HStack(spacing: 4) {
                ForEach(RecordSource.allCases.filter { sources.contains($0) }, id: \.self) { s in
                    Image(systemName: icon(s))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(s == .fromDocument ? Theme.accent : Theme.secondaryText)
                        .accessibilityLabel(s.title)
                }
            }
        }
    }
    private func icon(_ s: RecordSource) -> String {
        switch s {
        case .fromDocument: "paperclip"
        case .corrected: "pencil"
        case .backdated: "clock.arrow.circlepath"
        }
    }
}

struct SourceBadge: View {
    let source: RecordSource
    var count: Int? = nil

    var body: some View {
        Label(count.map { "\($0) \(source.title.lowercased())" } ?? source.title, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(source == .fromDocument ? Theme.accent : Theme.secondaryText)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Theme.well, in: Capsule())
    }

    private var icon: String {
        switch source {
        case .fromDocument: "paperclip"
        case .corrected: "pencil"
        case .backdated: "clock.arrow.circlepath"
        }
    }
}

struct ReadAsChips: View {
    let chips: [String]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { content }
            VStack(alignment: .leading, spacing: 6) { content }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Searching for " + chips.joined(separator: ", "))
    }
    @ViewBuilder private var content: some View {
        Text("Read as").font(.caption).foregroundStyle(.secondary)
        ForEach(chips, id: \.self) { c in
            Text(c).font(.caption.weight(.semibold)).foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Theme.accent, in: Capsule())
        }
    }
}

/// The question box, in the manner of a chat composer: the question, then a
/// row with where it is answered ("On this iPhone"), the mic, and a send
/// arrow. Answers come from the person's confirmed records on this iPhone;
/// nothing is sent anywhere.
struct AskComposer: View {
    @Binding var draft: String
    /// The question the results currently answer.
    let asked: String
    let listening: Bool
    /// A spoken question is waiting to be checked: the box is outlined in the accent.
    var highlight = false
    let onSend: () -> Void
    let onMic: () -> Void
    let onClear: () -> Void
    /// Talk: ask out loud, sent when you stop, answered aloud. Nil hides it.
    var onTalk: (() -> Void)? = nil
    /// A Talk question is being heard.
    var talking = false

    @FocusState private var focused: Bool
    @State private var explaining = false

    @State private var sent = 0

    /// Any words in the box can be sent, the same question again included.
    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !listening
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField(listening ? "Listening…" : "Ask your record", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.body)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onChange(of: draft) { _, d in
                        // Return sends, as in any chat box.
                        if d.contains("\n") { draft = d.replacingOccurrences(of: "\n", with: ""); send() }
                    }
                    .accessibilityLabel("Ask your record")
                    .accessibilityHint("For example, my current testosterone, or blood pressure since March")
                if !draft.isEmpty || !asked.isEmpty {
                    Button {
                        onClear()
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.body).foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear the question")
                }
            }
            HStack(spacing: 10) {
                Button {
                    explaining = true
                } label: {
                    Label {
                        Text("On this iPhone")
                    } icon: {
                        Image(systemName: "lock.fill").foregroundStyle(Theme.accent)
                    }
                        .font(.footnote.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.well, in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityHint("Explains where your question is answered")
                .popover(isPresented: $explaining) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Answered on this iPhone", systemImage: "lock.fill").font(.headline)
                        Text("ALBERT searches only the records you've confirmed, here on your phone. Your question and your voice are never sent anywhere, and ALBERT never interprets what it finds.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(18)
                    .frame(maxWidth: 320)
                    .presentationCompactAdaptation(.popover)
                }
                Spacer(minLength: 0)
                if let onTalk {
                    Button(action: onTalk) {
                        Label(talking ? "Stop" : "Talk", systemImage: talking ? "stop.fill" : "waveform")
                            .font(.subheadline.weight(.bold))
                            .labelStyle(.titleAndIcon)
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .foregroundStyle(Theme.canvas)
                            .background(Theme.primaryText, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(talking ? "Stop listening" : "Talk")
                    .accessibilityHint("Ask out loud. ALBERT asks when you stop speaking and reads the answer aloud, all on this iPhone.")
                }
                Button(action: onMic) {
                    Image(systemName: listening ? "stop.fill" : "mic")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(listening ? Theme.onAccent : Theme.primaryText)
                        .background(listening ? Theme.accent : Theme.well, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(listening ? "Stop listening" : "Ask by voice")
                .accessibilityHint("Listens on this iPhone and fills in your question")
                // Bright the moment there is something to send, so it is
                // plain where to tap; a quiet outline while the box is empty.
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.heavy))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(canSend ? Theme.onAccent : Theme.secondaryText)
                        .background(canSend ? Theme.accent : Theme.well, in: Circle())
                        .overlay(Circle().strokeBorder(canSend ? Color.clear : Theme.hairline))
                        .shadow(color: canSend ? Theme.accent.opacity(0.45) : .clear, radius: 8)
                        .scaleEffect(canSend ? 1 : 0.92)
                        .animation(.spring(duration: 0.25, bounce: 0.3), value: canSend)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Ask")
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(highlight ? Theme.accent : Theme.hairline, lineWidth: highlight ? 2 : 1))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
        .padding(.horizontal, 12).padding(.bottom, 8)
        .sensoryFeedback(.impact(weight: .light), trigger: sent)
    }

    private func send() {
        guard canSend else { return }
        focused = false
        sent += 1
        onSend()
    }
}

/// Entry names as tappable chips that wrap onto new lines.
struct FlowChips: View {
    let names: [String]
    let pick: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chips }
            VStack(alignment: .leading, spacing: 8) { chips }
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(names, id: \.self) { name in
            Button { pick(name) } label: {
                Text(name).font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .foregroundStyle(Theme.onAccent)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows only \(name)")
        }
    }
}
