import AlbertCore
import SwiftUI
import UIKit

/// ALBERT's visual identity ("warm and calm", chosen 2026-12-21): a warm
/// paper canvas (warm charcoal in dark), one action colour (spruce), amber for
/// "due", and a serif display face for the greeting and the numbers that
/// matter. No gradients, no glow. Everything else is the system face, so it
/// scales and reads like the rest of the phone.
///
/// No colour judges a value, and no meaning is carried by colour alone.
/// Contrast (WCAG): text 4.5:1 or more, marks 3:1 or more, in light and dark,
/// on the canvas and on cards. See docs/decisions.md, 2026-11-24 and 2026-12-21.
enum Theme {
    /// The one action colour: buttons, selection, links. Never "good".
    static let accent = dynamic(light: 0x1E6B5A, dark: 0x3CB89A)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x0B1F1A)
    /// "Due" and "check carefully" only. Never an alarm, never red.
    static let due = dynamic(light: 0x985010, dark: 0xE8A050)
    static let dueFill = dynamic(light: 0xFBEBD7, dark: 0x2E2418)
    /// Warm paper in light; warm charcoal (a green-black, not pure black) in dark.
    static let canvas = dynamic(light: 0xF5F2EA, dark: 0x121410)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1C1F1D)
    static let well = dynamic(light: 0xF0ECE2, dark: 0x262A27)
    static let hairline = dynamic(light: 0xE4DFD3, dark: 0x2F342F)
    /// Warm near-black and a green-grey for secondary text.
    static let primaryText = dynamic(light: 0x1A1C1B, dark: 0xF2F0EA)
    static let secondaryText = dynamic(light: 0x5C635E, dark: 0xA3ACA5)

    /// Series colours: quiet, earthy inks that name a series (weight, body
    /// fat, muscle, a lab group), never a verdict and never an action, always
    /// with a label beside them.
    static let popBlue = dynamic(light: 0x3B5A78, dark: 0x93B4D4)
    static let popPurple = dynamic(light: 0x6A5482, dark: 0xBBA8D2)
    static let popGold = dynamic(light: 0x5F6B2E, dark: 0xB7C285)
    /// Home's weight line: a slate ink, quieter than the action colour.
    static let chartLine = dynamic(light: 0x2F4A5C, dark: 0xA9C1D4)
    /// Home's weight card is a plain card now: no wash, no glow.
    static let heroStart = card
    static let heroEnd = card
    static let heroGlow = Color.clear
    static let heroEdge = hairline
    static let heroInk = primaryText
    static let heroSoft = secondaryText
    /// Former second and third action colours, folded into the one action colour.
    static let logBlue = accent
    static let onLogBlue = onAccent
    static let onPopBlue = onAccent
    /// The date line and the greeting are plain ink now; the "next due" day uses `due`.
    static let headerGold = secondaryText
    static let greetingPurple = accent
    static let onPurple = onAccent

    /// Archive: the founder's bold red, on the one button that sets an entry
    /// aside. White text is 6.6:1 in both modes. Used nowhere else; it marks
    /// a big step, never a value.
    static let archiveRed = dynamic(light: 0xB3261E, dark: 0xB3261E)
    /// Text on a filled `due` button (Skip for today).
    static let onDue = dynamic(light: 0xFFFFFF, dark: 0x1F1306)

    static let cardRadius: CGFloat = 22
    /// Tiles inside a screen (the body-composition overview): a step tighter than cards.
    static let tileRadius: CGFloat = 18

    /// Serif display type (back from rounded on 2026-12-21) that follows the user's text size.
    static func display(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension View {
    /// Text uses ALBERT's warm primary and secondary, which keep AA contrast
    /// on the paper canvas (the system grey does not). Applied to each tab's
    /// content, not the TabView, so the tab bar keeps the system's own
    /// colours: set on the TabView, two-layer tab icons turned grey.
    func warmText() -> some View {
        foregroundStyle(Theme.primaryText, Theme.secondaryText)
    }

    /// A card on the canvas.
    func albertCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1))
    }

    /// Small tracked capitals used to title a card.
    func eyebrow() -> some View {
        self.font(.caption.weight(.semibold))
            .tracking(1.1)
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
    }

    /// Puts a standard list on ALBERT's canvas.
    func albertList() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Theme.canvas)
    }
}

/// A provenance label beside a number: how it was obtained (measured, or a
/// device estimate) and where it stands (confirmed by the person, or
/// imported and only shown). Neutral ink, a glyph and a word: it never
/// borrows a series colour and never reads as good or bad. The estimate
/// glyph is a dashed circle, like the dashed line on the charts.
struct ProvenanceTag: View {
    let tag: BodyTag
    /// Glyph and word only, no capsule: for narrow tiles.
    var compact = false
    var body: some View {
        HStack(spacing: compact ? 3 : 4) {
            Image(systemName: glyph).font(.caption2.weight(.bold)).accessibilityHidden(true)
            Text(tag.title).font(.caption2.weight(.semibold))
        }
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, compact ? 0 : 7).padding(.vertical, compact ? 0 : 3)
        .background(compact ? Color.clear : Theme.well, in: Capsule())
        .overlay(Capsule().strokeBorder(compact ? Color.clear : Theme.hairline, lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tag.meaning)
    }
    private var glyph: String {
        switch tag {
        case .measured: "circle.inset.filled"
        case .estimate: "circle.dashed"
        case .confirmed: "checkmark"
        case .imported: "arrow.down"
        }
    }
}

/// The filled capsule used for the one primary action on a card.
struct PrimaryCapsule: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
    }
}

/// A whole card or row that is one button: it answers the finger at once
/// (dims slightly, and with motion allowed settles a touch smaller), so a tap
/// never feels unheard. No bounce, no delay.
struct Pressable: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A quieter capsule for secondary actions.
struct QuietCapsule: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .foregroundStyle(Theme.accent)
            .background(Theme.well.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
    }
}

/// How ALBERT looks: light by default (the founder's choice, 2026-12-21),
/// with Dark or "Match iPhone" in Data → Appearance. Saved on this iPhone.
enum Appearance: String, CaseIterable, Identifiable {
    case light, dark, system
    static let key = "appearance"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        case .system: "Match iPhone"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}

enum Profile {
    static let nameKey = "profileName"
}

enum AppTab: Hashable {
    case home, doses, progress, data
}

extension View {
    /// The one action of a sheet, in its toolbar: filled, so it reads as the
    /// button that does the thing ("Log it", "Attach", "Save").
    func sheetPrimaryAction() -> some View {
        buttonStyle(.borderedProminent).tint(Theme.logBlue)
    }
}

extension View {
    /// Extra room under every scrolling screen in a tab, so the last row
    /// always scrolls fully clear of the floating tab bar.
    func clearsTabBar() -> some View {
        contentMargins(.bottom, 32, for: .scrollContent)
    }
}
