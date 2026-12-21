import AlbertCore
import SwiftUI

// What ALBERT reads: every 90 days while ALBERT imports from Apple Health, a
// quiet card at the top of Data lists what it asks for and what arrived, with
// Looks right, Change in Settings and Stop importing. Never on Home, never a
// notification, waits while tracking is paused. Rules in AlbertCore's
// `SourceCheck`. See docs/decisions.md, "What ALBERT reads".

enum SourceCheckPrefs {
    /// When importing was turned on, as seconds since 1970.
    static let connectedSinceKey = "health.connectedSince"
    /// When the person last answered the check, as seconds since 1970.
    static let lastReviewedKey = "health.lastReviewed"
}

struct SourceCheckSection: View {
    @Environment(AppClock.self) private var clock
    @Environment(\.openURL) private var openURL
    @AppStorage(SourceCheckPrefs.connectedSinceKey) private var connectedSince: Double = 0
    @AppStorage(SourceCheckPrefs.lastReviewedKey) private var lastReviewed: Double = 0
    @AppStorage(QuietTracking.sinceKey) private var quietSince = ""
    @State private var confirmStop = false
    private var health = HealthStore.shared

    private var due: Bool {
        SourceCheck.isDue(connected: health.connected, anyEnabled: !health.enabled.isEmpty, paused: !quietSince.isEmpty,
                          connectedSince: connectedSince > 0 ? Date(timeIntervalSince1970: connectedSince) : nil,
                          lastReviewed: lastReviewed > 0 ? Date(timeIntervalSince1970: lastReviewed) : nil,
                          now: clock.now)
    }

    var body: some View {
        if due {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("What ALBERT reads", systemImage: "heart.text.square")
                        .font(.headline)
                    Text("From Apple Health, read-only, kept on this iPhone. A look every \(SourceCheck.everyDays) days, so nothing is read that you have forgotten about.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                ForEach(SourceCheck.lines(enabled: health.enabled, records: health.observations,
                                          lookbackDays: HealthStore.lookbackDays, zone: .current), id: \.kind) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(line.kind.title, systemImage: line.kind.icon).font(.body.weight(.semibold))
                        Text(line.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button { markReviewed() } label: {
                    Label("Looks right", systemImage: "checkmark")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(Theme.accent)
                .foregroundStyle(Theme.onAccent)
                Button("Change in Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Stop importing", role: .destructive) { confirmStop = true }
            } footer: {
                Text("iOS doesn't tell apps which categories you allowed, so this lists what ALBERT asks for and what actually arrived. In Settings, choose Health, then ALBERT.")
            }
            .confirmationDialog("Stop importing from Apple Health?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Stop importing", role: .destructive) {
                    health.stopImporting()
                    markReviewed()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("ALBERT stops reading. What was already imported stays until you clear it in Connected Sources. You can connect again any time.")
            }
        }
    }

    private func markReviewed() {
        withAnimation(.snappy(duration: 0.3)) { lastReviewed = clock.now.timeIntervalSince1970 }
    }
}
