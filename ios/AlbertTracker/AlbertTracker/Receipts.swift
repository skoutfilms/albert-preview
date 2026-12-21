import AlbertCore
import Combine
import SwiftData
import SwiftUI

/// The receipt shown after a save, with what Undo needs to put things back.
/// Read top to bottom: what happened, which entry, the record now.
struct SavedNotice: Identifiable, Equatable {
    enum Kind { case saved, skipped, updated, moved, restored, undone, removed, info }
    let id = UUID()
    let kind: Kind
    let eventID: UUID?
    /// What happened: "Moved to Sun, Nov 15".
    let headline: String
    /// Which entry it affected: "Sample Peptide 2". Empty when none.
    let entry: String
    /// The record as it is now (amount, unit, site, time), or why nothing changed.
    let detail: String
    var next: String? = nil
    var ticket: UndoTicket? = nil
    /// For a correction: each field that actually changed, old → new. When
    /// present it replaces `detail`, which would only repeat the new values.
    var changes: [ChangeLine] = []
    /// What kind of record the receipt is about, so Undo acts on the right store.
    var isSupplement = false
    /// For a removal: the kept copy, so "Put back" can return it in place.
    var removalID: UUID? = nil

    /// The whole receipt as one sentence, for VoiceOver.
    var spoken: String {
        let body = changes.isEmpty ? [detail] : changes.map(\.spoken)
        return ([headline, entry] + body + [next ?? ""]).filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

/// One changed field on a receipt: "Amount: 250 → 300 mcg".
struct ChangeLine: Equatable {
    let label: String
    let old: String
    let new: String
    var spoken: String { "\(label) changed from \(old) to \(new)" }
}

/// A saved dose to open, held by its record ID so it is the same record even
/// if its position or dose number changed. It can carry the receipt along, so
/// Undo stays available on the screen it opens.
struct DoseFocus: Hashable {
    let compound: Compound
    let logID: UUID
    var notice: SavedNotice? = nil
    /// Opened from an Edited label: show what changed, not just the dose.
    var showChanges = false

    static func == (a: DoseFocus, b: DoseFocus) -> Bool {
        a.logID == b.logID && a.notice?.id == b.notice?.id && a.showChanges == b.showChanges
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(logID)
        hasher.combine(notice?.id)
        hasher.combine(showChanges)
    }
}

/// Builds receipts, applies corrections and carries out Undo. Every screen
/// that saves a dose goes through here, so a correction made anywhere gets the
/// same receipt and the same Undo. Records are read straight from the store.
@MainActor
enum Receipts {
    /// How long a receipt stays up. VoiceOver users keep it until they close it.
    static func seconds(largeText: Bool) -> Double {
        #if DEBUG
        let override = UserDefaults.standard.double(forKey: "albertReceiptSeconds")
        if override > 0 { return override }
        #endif
        return largeText ? 20 : 10
    }

    /// Removes a dose with a trace and returns its receipt, whose action puts
    /// it back. Reversible, so it needs no confirmation first.
    static func removed(_ log: LogEvent, context: ModelContext, now: Date) -> SavedNotice? {
        let name = log.compound?.name ?? ""
        let line = [log.isSkip ? "Skipped" : "\(log.amount.plain) \(log.unit)",
                    log.eventTime.formatted(.dateTime.month(.abbreviated).day().hour().minute())].joined(separator: " · ")
        guard let id = try? RecordTrail.remove(log, context: context, now: now) else { return nil }
        var n = SavedNotice(kind: .removed, eventID: nil, headline: "Removed from your record", entry: name,
                            detail: line, next: "Kept in Data › Removed entries.")
        n.removalID = id
        return n
    }

    private static let when = Date.FormatStyle.dateTime.month(.abbreviated).day().hour().minute()

    /// Removes a weigh-in (photo kept) and returns its receipt with Put back.
    static func removed(_ w: WeightEntry, context: ModelContext, now: Date) -> SavedNotice? {
        let line = "\(w.value.plain) \(w.unit) · \(w.takenAt.formatted(when))"
        guard let id = try? RecordTrail.remove(w, context: context, now: now) else { return nil }
        var n = SavedNotice(kind: .removed, eventID: nil, headline: "Removed from your record", entry: "Weigh-in",
                            detail: line, next: "Kept, with its photo, in Data › Removed entries.")
        n.removalID = id
        return n
    }

    /// Removes a supplement or medication entry and returns its receipt with Put back.
    static func removed(_ l: SupplementLog, context: ModelContext, now: Date) -> SavedNotice? {
        let line = (l.amountLine + " · " + l.takenAt.formatted(when))
            .trimmingCharacters(in: CharacterSet(charactersIn: " ·"))
        guard let id = try? RecordTrail.remove(l, context: context, now: now) else { return nil }
        var n = SavedNotice(kind: .removed, eventID: nil, headline: "Removed from your record", entry: l.itemName,
                            detail: line, next: "Kept in Data › Removed entries.")
        n.removalID = id
        n.isSupplement = true
        return n
    }

    /// Puts a just-removed dose, weigh-in or supplement entry back and says so.
    static func putBack(_ removalID: UUID, context: ModelContext, now: Date) -> SavedNotice {
        let rid = removalID
        var other = FetchDescriptor<RemovedRecord>(predicate: #Predicate { $0.id == rid }); other.fetchLimit = 1
        if let record = try? context.fetch(other).first {
            do {
                try RecordTrail.putBack(record, context: context, now: now)
                let detail = record.weight.map { "\($0.value) \($0.unit) · \($0.takenAt.formatted(when))" }
                    ?? record.supplementLog.map { ([$0.amount, $0.unit].filter { !$0.isEmpty }.joined(separator: " ") + " · " + $0.takenAt.formatted(when))
                        .trimmingCharacters(in: CharacterSet(charactersIn: " ·")) } ?? ""
                var n = SavedNotice(kind: .restored, eventID: nil, headline: "Put back", entry: record.name, detail: detail)
                n.isSupplement = record.kind == .supplementEntry
                return n
            } catch {
                return SavedNotice(kind: .info, eventID: nil, headline: "Not put back", entry: record.name,
                                   detail: error.localizedDescription)
            }
        }
        var d = FetchDescriptor<RemovedDose>(predicate: #Predicate { $0.id == rid }); d.fetchLimit = 1
        guard let removed = try? context.fetch(d).first else {
            return SavedNotice(kind: .info, eventID: nil, headline: "Nothing to put back", entry: "",
                               detail: "It is no longer among your removed entries.")
        }
        do {
            let event = try RecordTrail.putBack(removed, context: context, now: now)
            return SavedNotice(kind: .restored, eventID: event.id, headline: "Put back", entry: event.compound?.name ?? "",
                               detail: "\(event.amount.plain) \(event.unit) · \(event.eventTime.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
        } catch {
            return SavedNotice(kind: .info, eventID: nil, headline: "Not put back", entry: removed.compoundName,
                               detail: error.localizedDescription)
        }
    }

    static func record(_ id: UUID?, in context: ModelContext) -> LogEvent? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<LogEvent>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    private static func site(_ id: UUID?, in context: ModelContext) -> Site? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<Site>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    private static func nextText(for compound: Compound?, context: ModelContext, now: Date) -> String? {
        guard let compound, let plan = compound.currentPlan else { return nil }
        let logs = (try? context.fetch(FetchDescriptor<LogEvent>())) ?? []
        let confirmed = Set(logs.compactMap(\.occurrenceID))
        guard let next = Upcoming.next(plans: [plan], confirmed: confirmed, now: now).first else { return nil }
        let today = LocalDay(now, in: plan.timeZone)
        return "Next due \(next.day.relative(to: today).lowercased()), \(next.day.shortDisplay)"
    }

    /// The fields that differ between two versions of a record, old → new.
    /// Empty when nothing changed.
    static func changeLines(from before: LogSnapshot, to after: LogSnapshot, context: ModelContext) -> [ChangeLine] {
        let change = LogChange.between(before, after, zone: .current)
        var lines: [ChangeLine] = []
        if change.unit {
            lines.append(ChangeLine(label: "Amount", old: "\(before.amount) \(UnitText.display(before.unit))", new: "\(after.amount) \(UnitText.display(after.unit))"))
        } else if change.amount {
            lines.append(ChangeLine(label: "Amount", old: before.amount, new: "\(after.amount) \(UnitText.display(after.unit))"))
        }
        if change.day {
            let style = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day().hour().minute()
            lines.append(ChangeLine(label: "Date", old: before.eventTime.formatted(style), new: after.eventTime.formatted(style)))
        } else if change.time {
            lines.append(ChangeLine(label: "Time", old: before.eventTime.formatted(date: .omitted, time: .shortened),
                                    new: after.eventTime.formatted(date: .omitted, time: .shortened)))
        }
        if change.site {
            func name(_ id: UUID?) -> String {
                guard let id else { return "Site not recorded" }
                return site(id, in: context)?.name ?? "a removed site"
            }
            lines.append(ChangeLine(label: "Site", old: name(before.siteID), new: name(after.siteID)))
        }
        return lines
    }

    /// "250 mcg · Left abdomen · 9:15 PM"
    static func line(_ event: LogEvent) -> String {
        "\(event.amount.plain) \(event.unit) · \(event.site?.name ?? "site not recorded") · \(event.eventTime.formatted(date: .omitted, time: .shortened))"
    }

    /// Applies a correction to a saved record and notes what it said before.
    /// Returns the prior values, or nil when nothing actually changed. The
    /// caller saves.
    static func correct(_ event: LogEvent, amount: Decimal, unit: String, eventTime: Date, site: Site?,
                        occurrenceID: String?, context: ModelContext) -> LogSnapshot? {
        let before = event.snapshot
        let priorSite = event.site?.name ?? ""
        let priorSiteID = event.site?.id
        let priorAmount = event.amount, priorUnit = event.unit, priorTime = event.eventTime
        event.amount = amount
        event.unit = unit
        event.eventTime = eventTime
        event.site = site
        event.occurrenceID = occurrenceID
        event.isSkip = false
        guard event.snapshot != before else { return nil }
        context.insert(LogRevision(logID: event.id, changedAt: Date(), amount: priorAmount, unit: priorUnit,
                                   eventTime: priorTime, siteName: priorSite, siteID: priorSiteID))
        return before
    }

    /// Puts a record back to what it said before its latest correction, at
    /// any time after the receipt has gone. The revert is itself a noted
    /// correction, so nothing is erased and it can be undone or reverted.
    static func revert(_ event: LogEvent, to revision: LogRevision, context: ModelContext, now: Date) -> SavedNotice {
        let name = event.compound?.name ?? "Entry"
        var site: Site? = nil
        if revision.siteID != nil || !revision.siteName.isEmpty {
            let sites = (try? context.fetch(FetchDescriptor<Site>())) ?? []
            // By ID when the note has one, so a renamed site still matches;
            // older notes have only the name.
            let match = revision.siteID.flatMap { id in sites.first { $0.id == id } }
                ?? sites.first { $0.name == revision.siteName }
            guard let match else {
                return SavedNotice(kind: .info, eventID: event.id, headline: "Not reverted", entry: name,
                                   detail: "The site \(revision.siteName) no longer exists, so nothing was changed. Use Edit this dose instead.")
            }
            site = match
        }
        let others = ((try? context.fetch(FetchDescriptor<LogEvent>())) ?? []).filter { $0.id != event.id }
        let occurrence = event.compound?.history?
            .occurrenceID(forEventAt: revision.eventTime, intended: event.occurrenceID,
                          taken: Set(others.compactMap(\.occurrenceID)))
        guard let before = correct(event, amount: revision.amount, unit: revision.unit, eventTime: revision.eventTime,
                                   site: site, occurrenceID: occurrence, context: context) else {
            return SavedNotice(kind: .info, eventID: event.id, headline: "Nothing to revert", entry: name,
                               detail: "This entry already matches what it said before that correction.")
        }
        guard save(context) else {
            return SavedNotice(kind: .info, eventID: event.id, headline: "Not reverted", entry: name,
                               detail: "ALBERT could not save that change, so nothing was changed. Try again.")
        }
        let receipt = saved(event, before: before, context: context, now: now)
        let day = LocalDay(event.eventTime, in: .current)
        return SavedNotice(kind: receipt.kind, eventID: event.id,
                           headline: receipt.kind == .moved ? "Reverted to \(day.shortDisplay)" : "Reverted",
                           entry: name, detail: receipt.detail, next: receipt.next, ticket: receipt.ticket,
                           changes: receipt.changes)
    }

    /// The receipt for a save that has already succeeded.
    static func saved(_ event: LogEvent, before: LogSnapshot?, context: ModelContext, now: Date) -> SavedNotice {
        let zone = TimeZone.current
        let day = LocalDay(event.eventTime, in: zone)
        let isToday = day == LocalDay(now, in: zone)
        let ticket = UndoTicket(recordID: event.id, before: before, after: event.snapshot)
        let movedDay = before.map { LocalDay($0.eventTime, in: zone) != day } ?? false

        let kind: SavedNotice.Kind
        let headline: String
        if before == nil {
            kind = .saved
            headline = isToday ? "Saved" : "Saved under \(day.shortDisplay)"
        } else if movedDay {
            kind = .moved
            headline = "Moved to \(day.shortDisplay)"
        } else {
            kind = .updated
            headline = isToday ? "Updated" : "Updated · \(day.shortDisplay)"
        }
        return SavedNotice(kind: kind, eventID: event.id, headline: headline,
                           entry: event.compound?.name ?? "Entry", detail: line(event),
                           next: nextText(for: event.compound, context: context, now: now), ticket: ticket,
                           changes: before.map { changeLines(from: $0, to: event.snapshot, context: context) } ?? [])
    }

    static func skipped(_ event: LogEvent, context: ModelContext, now: Date) -> SavedNotice {
        SavedNotice(kind: .skipped, eventID: event.id, headline: "Skipped",
                    entry: event.compound?.name ?? "Entry", detail: "Nothing was logged for this dose.",
                    next: nextText(for: event.compound, context: context, now: now),
                    ticket: UndoTicket(recordID: event.id, before: nil, after: event.snapshot))
    }

    private static func notSaved(_ name: String) -> SavedNotice {
        SavedNotice(kind: .info, eventID: nil, headline: "Not undone", entry: name,
                    detail: "ALBERT could not save that change, so nothing was changed. Try again.")
    }

    private static func save(_ context: ModelContext) -> Bool {
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            return false
        }
    }

    /// Carries out Undo and returns the receipt that says what happened. It
    /// acts only if the record is still exactly as that save left it; a newer
    /// change is never overwritten.
    static func undo(_ ticket: UndoTicket, context: ModelContext) -> SavedNotice {
        let event = record(ticket.recordID, in: context)
        let name = event?.compound?.name ?? "Entry"
        switch UndoPlanner.decide(ticket, current: event?.snapshot) {
        case .gone:
            return SavedNotice(kind: .info, eventID: nil, headline: "Nothing to undo", entry: "",
                               detail: "That entry has already been removed.")
        case .changedSince:
            return SavedNotice(kind: .info, eventID: ticket.recordID, headline: "Can't undo that earlier change",
                               entry: name,
                               detail: "You changed this entry again after that save, so ALBERT kept your newer change. View it to check or correct it.")
        case .remove:
            guard let event else { return notSaved(name) }
            let day = LocalDay(event.eventTime, in: .current)
            let what = event.isSkip ? "skip" : "entry"
            context.delete(event)
            guard save(context) else { return notSaved(name) }
            return SavedNotice(kind: .undone, eventID: nil, headline: "Undone", entry: name,
                               detail: "Removed the \(what) saved under \(day.shortDisplay).")
        case .restore(let before):
            guard let event else { return notSaved(name) }
            let undone = event.snapshot
            let movedDay = LocalDay(event.eventTime, in: .current) != LocalDay(before.eventTime, in: .current)
            event.amount = BackupCodec.parseAmount(before.amount) ?? event.amount
            event.unit = before.unit
            event.eventTime = before.eventTime
            event.site = site(before.siteID, in: context)
            event.occurrenceID = before.occurrenceID
            event.isSkip = before.isSkip
            // The correction is withdrawn, so its note goes too.
            let logID = event.id
            var latest = FetchDescriptor<LogRevision>(predicate: #Predicate { $0.logID == logID },
                                                      sortBy: [SortDescriptor(\.changedAt, order: .reverse)])
            latest.fetchLimit = 1
            if let revision = (try? context.fetch(latest))?.first { context.delete(revision) }
            guard save(context) else { return notSaved(name) }
            let day = LocalDay(event.eventTime, in: .current)
            // Name the day only when Undo moved the entry back to it.
            return SavedNotice(kind: .restored, eventID: event.id,
                               headline: movedDay ? "Restored to \(day.shortDisplay)" : "Restored",
                               entry: name, detail: line(event),
                               changes: changeLines(from: undone, to: event.snapshot, context: context))
        }
    }
}

/// A button on the receipt: at least 44 points tall, spruce on paper.
private struct ReceiptAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .foregroundStyle(Theme.accent)
            .background(Theme.well.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.25), lineWidth: 1))
    }
}

/// Shows a receipt along the bottom of a screen, with Undo and View. It is
/// placed as a safe-area inset, so the screen's own content scrolls clear of
/// it and of the tab bar. Any screen that saves a dose attaches this.
struct ReceiptBanner: ViewModifier {
    @Binding var notice: SavedNotice?
    /// Where View goes, given the record and the receipt to carry along.
    /// Without it, View is not offered.
    var onView: ((LogEvent, SavedNotice) -> Void)?
    /// Told which record an Undo restored, so the screen can bring it into view.
    var onRestored: ((UUID) -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var voiceOver = UIAccessibility.isVoiceOverRunning

    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.35) }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { banner }
            .animation(motion, value: notice?.id)
            // A light confirmation on save and on Undo; a warning when nothing changed.
            // A save is confirmed; a reversal (Undo, removal, put back) is
            // acknowledged more lightly; a problem gets a warning.
            .sensoryFeedback(trigger: notice?.id) { _, _ in
                guard let kind = notice?.kind else { return nil }
                switch kind {
                case .info: return .warning
                case .undone, .restored, .removed: return .impact(weight: .light)
                default: return .success
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in
                voiceOver = UIAccessibility.isVoiceOverRunning
            }
            .task(id: notice?.id) {
                guard let current = notice else { return }
                // VoiceOver reads the receipt aloud the moment it appears.
                AccessibilityNotification.Announcement(current.spoken).post()
                // With VoiceOver on there is no time limit; the receipt stays
                // until it is closed, so Undo can always be reached.
                guard !voiceOver else { return }
                let seconds = Receipts.seconds(largeText: typeSize.isAccessibilitySize)
                do {
                    try await Task.sleep(for: .seconds(seconds))
                } catch {
                    return
                }
                if notice?.id == current.id { notice = nil }
            }
    }

    @ViewBuilder private var banner: some View {
        if let notice {
            let large = typeSize.isAccessibilitySize
            let target = Receipts.record(notice.eventID, in: context)
            let canView = onView != nil && notice.kind != .skipped && target != nil
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: icon(notice.kind))
                        .font(.title2)
                        .foregroundStyle(notice.kind == .info ? Theme.due : Theme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(notice.headline)
                            .font(.headline)
                        if !notice.entry.isEmpty {
                            Text(notice.entry)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        if notice.changes.isEmpty {
                            Text(notice.detail)
                                .font(.subheadline)
                                .monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            // Only what changed, old → new.
                            ForEach(notice.changes, id: \.label) { change in
                                Text("\(Text(change.label + ":").foregroundStyle(.secondary)) \(change.old) → \(change.new)")
                                    .font(.subheadline)
                                    .monospacedDigit()
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        // When space is tight, the actions win over the next date.
                        if !large, let next = notice.next {
                            Text(next).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(notice.spoken)
                    .accessibilitySortPriority(3)
                    Button {
                        self.notice = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, -10)
                    .padding(.trailing, -10)
                    .accessibilityLabel("Close receipt")
                    .accessibilitySortPriority(0)
                }
                if notice.ticket != nil || canView || notice.removalID != nil {
                    // Side by side when they fit, stacked at large text sizes.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { actions(notice, target: target, canView: canView) }
                        VStack(alignment: .leading, spacing: 8) { actions(notice, target: target, canView: canView) }
                    }
                    .padding(.leading, large ? 0 : 38)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.hairline))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func icon(_ kind: SavedNotice.Kind) -> String {
        switch kind {
        case .info: "exclamationmark.circle.fill"
        case .skipped: "forward.end.circle.fill"
        case .restored, .undone: "arrow.uturn.backward.circle.fill"
        case .removed: "tray.and.arrow.down.fill"
        default: "checkmark.circle.fill"
        }
    }

    @ViewBuilder
    private func actions(_ notice: SavedNotice, target: LogEvent?, canView: Bool) -> some View {
        if let removal = notice.removalID {
            Button("Put back") {
                let result = Receipts.putBack(removal, context: context, now: .now)
                self.notice = result
                if result.kind == .restored, let id = result.eventID { onRestored?(id) }
            }
            .buttonStyle(ReceiptAction())
            .accessibilityHint("Returns it to your record, unchanged")
            .accessibilitySortPriority(2)
        }
        if let ticket = notice.ticket {
            Button("Undo") {
                let result = notice.isSupplement ? SupplementRecords.undo(ticket, context: context)
                                                 : Receipts.undo(ticket, context: context)
                self.notice = result
                if result.kind == .restored, let id = result.eventID { onRestored?(id) }
            }
            .buttonStyle(ReceiptAction())
            .accessibilityHint(ticket.before == nil ? "Removes this entry"
                                                    : "Puts this entry back as it was before this change")
            .accessibilitySortPriority(2)
        }
        if canView, let target {
            Button("View") { onView?(target, notice) }
                .buttonStyle(ReceiptAction())
                .accessibilityHint("Opens this entry")
                .accessibilitySortPriority(1)
        }
    }
}

extension View {
    func receiptBanner(_ notice: Binding<SavedNotice?>,
                       onView: ((LogEvent, SavedNotice) -> Void)? = nil,
                       onRestored: ((UUID) -> Void)? = nil) -> some View {
        modifier(ReceiptBanner(notice: notice, onView: onView, onRestored: onRestored))
    }
}
