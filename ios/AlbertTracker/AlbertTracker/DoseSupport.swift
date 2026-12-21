import AlbertCore
import SwiftData
import SwiftUI

extension LocalDay {
    /// Parses the "2026-11-21" form used as a check-in's day key.
    init?(key: String) {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(parts[0], parts[1], parts[2])
    }

    /// "Sat, Nov 21"
    var shortDisplay: String {
        (date(hour: 12, minute: 0, in: .current) ?? Date())
            .formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Today", "Tomorrow", "In 3 days", "Yesterday", "4 days ago"
    func relative(to today: LocalDay) -> String {
        let n = days(since: today)
        switch n {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case 2...: return "In \(n) days"
        default: return "\(-n) days ago"
        }
    }
}

extension Plan {
    /// The next scheduled day after the given one, if any.
    func nextDay(after day: LocalDay) -> LocalDay? {
        occurrences(from: day.adding(days: 1), through: day.adding(days: 90)).first?.day
    }
}

/// Where one entry stands today, in words. Home and Doses both read plans
/// through the same engine, so they cannot disagree.
struct ProtocolState {
    var headline: String
    var detail: String?
    var chip: String
    var chipIcon: String
    var isDue = false
}

extension Compound {
    func protocolState(logs: [LogEvent], now: Date) -> ProtocolState? {
        guard let plan = currentPlan else { return nil }
        let today = LocalDay(now, in: plan.timeZone)
        let status = plan.status(on: today)
        let next = plan.nextDay(after: today).map { "next \($0.shortDisplay)" }

        var detail: String?
        if let position = plan.position(on: today), let total = position.totalWeeks, let end = plan.end {
            detail = "Week \(min(position.weekOfPlan, total)) of \(total) · ends \(end.display)"
        }

        switch status {
        case .scheduled:
            if let log = logs.first(where: { $0.occurrenceID == plan.occurrenceID(on: today) }) {
                let done = log.isSkip ? "Skipped today" : "Logged today"
                return ProtocolState(headline: [done, next].compactMap { $0 }.joined(separator: " · "),
                                     detail: detail, chip: "Done", chipIcon: "checkmark.circle")
            }
            return ProtocolState(headline: "Due today", detail: detail, chip: "Due", chipIcon: "syringe", isDue: true)
        case .plannedOff:
            if case .onOff = plan.cadence {
                return ProtocolState(headline: ["Scheduled day off", next].compactMap { $0 }.joined(separator: " · "),
                                     detail: detail, chip: "Day off", chipIcon: "moon.zzz")
            }
            return ProtocolState(headline: next.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Nothing scheduled",
                                 detail: detail, chip: "Upcoming", chipIcon: "calendar")
        case .paused:
            let since = plan.pauses.last { $0.start <= today && ($0.end.map { today <= $0 } ?? true) }?.start
            return ProtocolState(headline: since.map { "Paused since \($0.display)" } ?? "Paused",
                                 detail: detail, chip: "Paused", chipIcon: "pause.circle")
        case .ended:
            let weeks = plan.position(on: plan.end ?? today)?.totalWeeks
            return ProtocolState(headline: plan.end.map { "Completed \($0.display)" } ?? "Completed",
                                 detail: weeks.map { "Ran \($0) week\($0 == 1 ? "" : "s")" },
                                 chip: "Completed", chipIcon: "flag.checkered")
        case .notStarted:
            return ProtocolState(headline: "Starts \(plan.start.display)", detail: detail,
                                 chip: "Upcoming", chipIcon: "calendar")
        case .asNeeded:
            return ProtocolState(headline: "Log it when you take it", detail: nil,
                                 chip: "As needed", chipIcon: "hand.tap")
        }
    }

    /// Confirmed doses for this entry, numbered by when each actually happened.
    func numberedDoses(in logs: [LogEvent]) -> [NumberedRecord<LogEvent>] {
        DoseSequence.numbered(logs.filter { $0.compound?.id == id && !$0.isSkip },
                              time: { $0.eventTime }, id: { $0.id })
    }
}

extension LogEvent {
    /// Entered on a later day than it happened.
    var isBackdated: Bool {
        Backdating.isBackdated(eventTime: eventTime, recordedAt: recordedAt,
                               zone: TimeZone(identifier: zoneID) ?? .current)
    }
}

struct StatusChip: View {
    let text: String
    let icon: String
    var prominent = false

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(prominent ? Theme.due : Theme.secondaryText)
            .background(prominent ? Theme.dueFill : Theme.well, in: Capsule())
    }
}

/// One confirmed dose or skip in a list.
struct DoseRow: View {
    let log: LogEvent
    var number: Int? = nil
    var showName = true
    /// The record has at least one correction on file.
    var edited = false
    /// When set, the Edited label is a button that opens the record's details.
    var onEdited: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Palette.color(log.compound?.colorIndex ?? 0))
                .frame(width: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                // Tags sit beside the amount when they fit, else on their own line.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { amountLine; tags }
                    VStack(alignment: .leading, spacing: 4) { amountLine; HStack(spacing: 8) { tags } }
                }
                Text(log.eventTime.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline).foregroundStyle(.secondary)
                let parts = [showName ? log.compound?.name : nil,
                             log.isSkip ? nil : (log.site?.name ?? "Site not recorded")].compactMap { $0 }
                if !parts.isEmpty {
                    Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
                if !log.components.isEmpty {
                    Text("Blend: " + log.components.summary).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var amountLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let number {
                Text("#\(number)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            Text(log.isSkip ? "Skipped" : "\(log.amount.plain) \(log.unit)")
                .font(.body.weight(.semibold)).monospacedDigit()
                .foregroundStyle(log.isSkip ? .secondary : .primary)
        }
    }

    /// Two separate facts: Backdated = logged after the day it happened
    /// (from the record's times); Edited = changed after it was logged (from
    /// its correction notes). A record can be either, both or neither.
    @ViewBuilder private var tags: some View {
        if log.isBackdated && !log.isSkip {
            Text("Backdated")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.due)
                .accessibilityLabel("Backdated: entered after the day it happened")
        }
        if edited && !log.isSkip {
            if let onEdited {
                Button(action: onEdited) { editedLabel(chevron: true) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edited after it was logged")
                    .accessibilityHint("Opens this dose and what changed")
            } else {
                editedLabel(chevron: false)
                    .accessibilityLabel("Edited after it was logged")
            }
        }
    }

    private func editedLabel(chevron: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "pencil").imageScale(.small)
            Text("Edited")
            if chevron { Image(systemName: "chevron.right").imageScale(.small) }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Theme.well, in: Capsule())
        .contentShape(Capsule())
    }
}
