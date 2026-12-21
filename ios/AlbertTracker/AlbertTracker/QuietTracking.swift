import AlbertCore
import SwiftData
import SwiftUI

// Pause tracking: space from the app without losing anything. Every scheduled
// entry is paused from today until the person resumes. While paused nothing
// is due, no reminder is sent, and those days are never counted or shown as
// not logged. Logging still works for anyone who wants it. It uses each
// plan's own pause, so the record explains itself later.

@MainActor
enum QuietTracking {
    /// The local day tracking was paused ("2026-11-28"), or empty.
    static let sinceKey = "quiet.since"
    /// The entries this pause paused, so Resume leaves alone any that were
    /// already paused one by one.
    static let entriesKey = "quiet.entries"

    static var since: LocalDay? {
        UserDefaults.standard.string(forKey: sinceKey).flatMap { LocalDay(key: $0) }
    }

    /// Pauses every scheduled entry from today. Returns how many were paused.
    @discardableResult
    static func pause(context: ModelContext, now: Date) -> Int {
        var paused: [String] = []
        for c in (try? context.fetch(FetchDescriptor<Compound>())) ?? [] {
            guard let plan = c.currentPlan,
                  let next = QuietMode.pausing(plan, from: LocalDay(now, in: plan.timeZone)) else { continue }
            let v = PlanVersion(effectiveFrom: now, plan: next)
            context.insert(v)
            v.compound = c
            paused.append(c.id.uuidString)
        }
        try? context.save()
        UserDefaults.standard.set(LocalDay(now, in: .current).description, forKey: sinceKey)
        UserDefaults.standard.set(paused, forKey: entriesKey)
        return paused.count
    }

    /// Resumes the entries this pause paused, from today.
    static func resume(context: ModelContext, now: Date) {
        let ids = Set(UserDefaults.standard.stringArray(forKey: entriesKey) ?? [])
        for c in (try? context.fetch(FetchDescriptor<Compound>())) ?? [] where ids.contains(c.id.uuidString) {
            guard let plan = c.currentPlan,
                  let next = QuietMode.resuming(plan, on: LocalDay(now, in: plan.timeZone)) else { continue }
            let v = PlanVersion(effectiveFrom: now, plan: next)
            context.insert(v)
            v.compound = c
        }
        try? context.save()
        clear()
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: sinceKey)
        UserDefaults.standard.removeObject(forKey: entriesKey)
    }
}

/// On Home while tracking is paused: what that means, and the way back.
struct QuietBanner: View {
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @AppStorage(QuietTracking.sinceKey) private var since = ""

    var body: some View {
        if let day = LocalDay(key: since) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Tracking is paused", systemImage: "pause.circle")
                    .font(Theme.display(.title3))
                Text("Since \(day.display). Nothing is due and no reminders are sent. Everything you've recorded is kept, and these days are never counted.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Resume tracking") { QuietTracking.resume(context: context, now: clock.now) }
                    .buttonStyle(QuietCapsule())
            }
            .albertCard()
        }
    }
}

/// In Data: pause everything, or resume.
struct QuietSection: View {
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @AppStorage(QuietTracking.sinceKey) private var since = ""
    @State private var confirming = false

    var body: some View {
        Section {
            if let day = LocalDay(key: since) {
                LabeledContent("Paused since", value: day.display)
                Button("Resume tracking") { QuietTracking.resume(context: context, now: clock.now) }
            } else {
                Button("Pause tracking") { confirming = true }
                    .confirmationDialog("Pause tracking from today?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Pause tracking") { QuietTracking.pause(context: context, now: clock.now) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Nothing will be due and no reminders will be sent until you resume. Nothing is deleted.")
                    }
            }
        } header: {
            Text("Take a break")
        } footer: {
            Text(since.isEmpty
                 ? "Pauses every scheduled peptide and hormone from today. Nothing is due, no reminders are sent, and paused days are never counted or shown as not logged. Your record stays as it is, and you can still log anything."
                 : "Nothing is due and no reminders are sent. Resume whenever you like; the days in between are never counted.")
        }
    }
}
