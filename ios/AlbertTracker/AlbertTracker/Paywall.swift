import StoreKit
import SwiftUI

// ALBERT Pro: a calm, honest paywall (design hand-off, 2026-12-21).
// The price is always visible, "Not now" and "Restore purchases" are always
// there, there is no countdown or fake urgency, and nothing says free users
// lose their record. Nothing is gated yet: the free vs Pro boundary is the
// founder's decision, so this file sells Pro and records whether someone has
// it, and the app does not yet change for them.

enum PaywallConfig {
    /// How Pro is offered. `.freeTier`: ALBERT stays usable without Pro, and
    /// "Not now" keeps the free version. `.trial`: the subscription's
    /// introductory free trial (set in App Store Connect) is offered first.
    enum Mode { case freeTier, trial }
    static let mode: Mode = .freeTier

    static let annualID = "albert.pro.annual"
    static let monthlyID = "albert.pro.monthly"
    static var productIDs: [String] { [annualID, monthlyID] }

    /// What Pro adds. Placeholder wording until the boundary is decided;
    /// change it here and the paywall follows.
    static let benefits: [(symbol: String, text: String)] = [
        ("square.stack.3d.up", "Unlimited protocols and full history"),
        ("figure.stand", "Site history across your stack"),
        ("text.magnifyingglass", "Ask ALBERT over your own record"),
        ("doc.on.doc", "Documents and export, on this iPhone"),
    ]

    static let shownKey = "paywall.shown"
    static let planSeenKey = "paywall.planSeen"
}

/// Loads the products, buys, restores, and keeps "has Pro" current.
@MainActor @Observable
final class ProStore {
    static let shared = ProStore()

    private(set) var products: [Product] = []
    private(set) var isPro = false
    private(set) var loadFailed = false
    private var updates: Task<Void, Never>?

    private init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refreshEntitlement()
            }
        }
    }

    var annual: Product? { products.first { $0.id == PaywallConfig.annualID } }
    var monthly: Product? { products.first { $0.id == PaywallConfig.monthlyID } }

    func load() async {
        do {
            products = try await Product.products(for: PaywallConfig.productIDs)
            loadFailed = products.isEmpty
        } catch {
            loadFailed = true
        }
        await refreshEntitlement()
    }

    func refreshEntitlement() async {
        var pro = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, PaywallConfig.productIDs.contains(t.productID), t.revocationDate == nil {
                pro = true
            }
        }
        isPro = pro
    }

    /// True when the purchase went through.
    func purchase(_ product: Product) async throws -> Bool {
        switch try await product.purchase() {
        case .success(let result):
            if case .verified(let t) = result { await t.finish() }
            await refreshEntitlement()
            return isPro
        default:
            return false
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlement()
    }
}

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = ProStore.shared
    @State private var choice = PaywallConfig.annualID
    @State private var working = false
    @State private var message: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// At the largest text sizes nothing is pinned: prices come right after
    /// the title, then the actions, then what Pro adds, so the price is
    /// always on the first screen.
    private var large: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Label("On this iPhone", systemImage: "lock")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                Text("ALBERT Pro")
                    .font(Theme.display(.largeTitle, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                if large { plans; actions } else { benefits; plans }
                if large { benefits }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !large { actions.padding(.horizontal, 24) } }
        .background(Theme.canvas.ignoresSafeArea())
        .warmText()
        .task { if store.products.isEmpty { await store.load() } }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(PaywallConfig.benefits, id: \.text) { b in
                Label {
                    Text(b.text).font(.body)
                } icon: {
                    Image(systemName: b.symbol).foregroundStyle(Theme.accent)
                }
            }
        }
    }

    // MARK: Plans

    @ViewBuilder private var plans: some View {
        if previewPrices {
            // DEBUG only: the layout with sample prices, for design checks in
            // the simulator, where App Store products can't load.
            VStack(spacing: 10) {
                planRow(id: PaywallConfig.annualID, title: "Yearly", price: "$39.99 / year", note: "Save 44%", trial: nil)
                planRow(id: PaywallConfig.monthlyID, title: "Monthly", price: "$5.99 / month", note: nil, trial: nil)
            }
        } else if store.loadFailed {
            Text("Plans can't be shown right now. ALBERT keeps working as it is; you can come back to this from the Data tab.")
                .font(.subheadline).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else if store.products.isEmpty {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else {
            VStack(spacing: 10) {
                if let a = store.annual {
                    planRow(id: a.id, title: "Yearly", price: "\(a.displayPrice) / \(period(a))", note: savingNote, trial: trialText(a))
                }
                if let m = store.monthly {
                    planRow(id: m.id, title: "Monthly", price: "\(m.displayPrice) / \(period(m))", note: nil, trial: trialText(m))
                }
            }
        }
    }

    /// "Save 44% against monthly", worked out from the real prices.
    private var savingNote: String? {
        guard let a = store.annual?.price, let m = store.monthly?.price, m > 0 else { return nil }
        let yearOfMonthly = m * 12
        guard yearOfMonthly > a else { return nil }
        let pct = NSDecimalNumber(decimal: (yearOfMonthly - a) / yearOfMonthly * 100).intValue
        return pct > 0 ? "Save \(pct)%" : nil
    }

    private var previewPrices: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "albertPaywallPreview")
        #else
        false
        #endif
    }

    private func planRow(id: String, title: String, price: String, note: String?, trial: String?) -> some View {
        let selected = choice == id
        return Button { choice = id } label: {
            HStack(alignment: .center, spacing: large ? 10 : 14) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Theme.secondaryText)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    // At the largest sizes the price sits under the name
                    // instead of beside it, so neither breaks mid-word.
                    if large { Text(price).font(.headline).monospacedDigit() }
                    if let note { Text(note).font(.subheadline).foregroundStyle(Theme.secondaryText) }
                    if let trial { Text(trial).font(.subheadline).foregroundStyle(Theme.secondaryText) }
                }
                Spacer(minLength: 0)
                if !large {
                    Text(price)
                        .font(.headline).monospacedDigit()
                }
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func period(_ p: Product) -> String {
        guard let unit = p.subscription?.subscriptionPeriod.unit else { return "once" }
        switch unit {
        case .year: return "year"
        case .month: return "month"
        case .week: return "week"
        case .day: return "day"
        @unknown default: return "period"
        }
    }

    /// The trial, stated with the price and when billing starts, in the same view.
    private func trialText(_ p: Product) -> String? {
        guard PaywallConfig.mode == .trial, let offer = p.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        let days = offer.period.value * (offer.period.unit == .week ? 7 : offer.period.unit == .month ? 30 : 1)
        let start = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        return "Free for \(days) days, then \(p.displayPrice). Billing starts \(start.formatted(date: .abbreviated, time: .omitted))."
    }

    // MARK: Actions

    private var selectedProduct: Product? { store.products.first { $0.id == choice } }

    private var restoreButton: some View {
        Button("Restore purchases") {
            Task {
                await store.restore()
                if store.isPro { dismiss() } else { message = "No ALBERT Pro purchase was found for this Apple Account." }
            }
        }
        .lineLimit(1)
    }

    private var notNowButton: some View {
        Button("Not now") { dismiss() }.lineLimit(1)
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if !store.loadFailed || previewPrices {
                Button {
                    guard let p = selectedProduct else { return }
                    working = true
                    Task {
                        defer { working = false }
                        do {
                            if try await store.purchase(p) { dismiss() }
                        } catch {
                            message = "The purchase didn't go through. Nothing was charged."
                        }
                    }
                } label: {
                    if working { ProgressView().tint(Theme.onAccent) } else { Text("Continue") }
                }
                .buttonStyle(WidePrimary())
                .disabled(selectedProduct == nil || working)
                Text("Auto-renews. Cancel any time in Settings.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) { restoreButton; notNowButton }
                VStack(alignment: .leading, spacing: 12) { restoreButton; notNowButton }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .frame(minHeight: 44)
        }
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Theme.canvas)
    }
}
