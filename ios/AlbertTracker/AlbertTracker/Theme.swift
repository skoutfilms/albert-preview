import AlbertCore
import SwiftUI
import UIKit

/// ALBERT's visual identity: a warm paper canvas, spruce green for action,
/// amber for "due", and a serif display face for the greeting and the numbers
/// that matter. Everything else is the system face, so it scales and reads
/// like the rest of the phone.
///
/// No colour judges a value, and no meaning is carried by colour alone.
/// Contrast (WCAG): text 4.5:1 or more, marks 3:1 or more, in light and dark,
/// on the canvas and on cards. See docs/decisions.md, 2026-11-24.
enum Theme {
    /// Action only: buttons, selection, links. Never "good".
    static let accent = dynamic(light: 0x1E6B5A, dark: 0x4FE3B5)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x0B1F1A)
    /// "Due" and "check carefully" only. Never an alarm, never red.
    /// Light is a shade darker than before so it reads on `dueFill` (5.2:1).
    static let due = dynamic(light: 0x985010, dark: 0xF0A860)
    static let dueFill = dynamic(light: 0xFBEBD7, dark: 0x3A2A16)
    static let canvas = dynamic(light: 0xF5F2EA, dark: 0x000000)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x151718)
    static let well = dynamic(light: 0xF0ECE2, dark: 0x222527)
    static let hairline = dynamic(light: 0xE4DFD3, dark: 0x2A2E30)
    /// Warm near-black and a green-grey for secondary text. The system's grey
    /// secondary text is only 3.3:1 on the warm canvas; this is 5.5:1.
    static let primaryText = dynamic(light: 0x1A1C1B, dark: 0xF2F0EA)
    static let secondaryText = dynamic(light: 0x5C635E, dark: 0xA8B0AA)

    /// Body composition's three series. A little colour that names a series,
    /// never a verdict, always with its label beside it (and a solid line for
    /// measured, dashed for estimated). Marks and text pass contrast in both modes.
    static let popBlue = dynamic(light: 0x1466D8, dark: 0x5B9DFF)
    /// Home's weight line and range buttons: a bright electric blue in dark.
    static let chartLine = dynamic(light: 0x1466D8, dark: 0x4DA3FF)
    /// Home's weight card: a cinematic wash, deep blue into violet, in both
    /// modes, with white ink on it (12:1 or more at the lightest point).
    static let heroStart = dynamic(light: 0x0F2A5C, dark: 0x0B2350)
    static let heroEnd = dynamic(light: 0x3B1670, dark: 0x3A1470)
    static let heroGlow = dynamic(light: 0x4D7DFF, dark: 0x3F7BFF)
    static let heroEdge = dynamic(light: 0x2A3A7A, dark: 0x2C3770)
    static let heroInk = Color.white
    static let heroSoft = Color.white.opacity(0.78)
    static let popPurple = dynamic(light: 0x6B3FA0, dark: 0xB69CF0)
    static let popGold = dynamic(light: 0x8C6A0C, dark: 0xE8C55A)
    /// The filled "Log it" button on every sheet: a bold blue in both modes,
    /// so the one action that saves stands out. White text is 5.6:1.
    static let logBlue = dynamic(light: 0x1466D8, dark: 0x1466D8)
    static let onLogBlue = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF)
    /// Text on a filled popBlue (the selected source chip): 5.6:1 light, 7:1 dark.
    static let onPopBlue = dynamic(light: 0xFFFFFF, dark: 0x0B1A33)

    /// Home's header thread: the date, the person's name and the "next due"
    /// day. The Body Composition gold (`popGold`) family, a step deeper in
    /// light so small caps hold on paper (5.5:1 on canvas, 6.2:1 on card) and
    /// a step brighter in dark (12.2:1). Kept clear of `due` amber, which
    /// means something is waiting; this means nothing, it is just warmth.
    static let headerGold = dynamic(light: 0x7D5C08, dark: 0xF0CC6A)
    /// Home's greeting: a royal purple, bluer and deeper than `popPurple`.
    /// 7.9:1 on the light canvas, 8.8:1 on the dark one. Words, never a button.
    static let greetingPurple = dynamic(light: 0x5A2EA6, dark: 0xBFA2FF)
    /// Text on a `greetingPurple` fill: the one purple button, Resolve.
    /// 8.6:1 in light (white on deep purple), 8.2:1 in dark.
    static let onPurple = dynamic(light: 0xFFFFFF, dark: 0x1C1036)

    /// Archive: the founder's bold red, on the one button that sets an entry
    /// aside. White text is 6.6:1 in both modes. Used nowhere else; it marks
    /// a big step, never a value.
    static let archiveRed = dynamic(light: 0xB3261E, dark: 0xB3261E)
    /// Text on a filled `due` button (Skip for today): 5.9:1 light, 9.6:1 dark.
    static let onDue = dynamic(light: 0xFFFFFF, dark: 0x1F1306)

    static let cardRadius: CGFloat = 22
    /// Tiles inside a screen (the body-composition overview): a step tighter than cards.
    static let tileRadius: CGFloat = 18

    /// Rounded display type (it was serif until 2026-12-20) that follows the user's text size.
    static func display(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight)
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
