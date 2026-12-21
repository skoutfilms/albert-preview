import AlbertCore
import SwiftUI

/// The question behind Resolve on an earlier day's dose: did it happen, and
/// when? Each answer opens the usual log sheet (nothing is saved until it is
/// confirmed there) or records a skip with its own Undo.
struct ConfirmDoseView: View {
    let name: String
    let day: LocalDay
    let today: LocalDay
    var onTookThen: () -> Void
    var onTakingNow: () -> Void
    var onSkipped: () -> Void

    private var longDay: String {
        day.date(hour: 12, minute: 0, in: .current)?
            .formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) ?? day.shortDisplay
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Confirm dose")
                    .font(Theme.display(.title2, weight: .bold))
                    .foregroundStyle(Theme.greetingPurple)
                Text("Your \(name) dose was due \(longDay). Did you take it?")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 10) {
                choice("I took it on \(day.shortDisplay)", strong: true, action: onTookThen)
                choice("I'm taking it now", action: onTakingNow)
                choice("I skipped it", quiet: true, action: onSkipped)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 20)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func choice(_ title: String, strong: Bool = false, quiet: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(strong ? Theme.onPurple : quiet ? Theme.secondaryText : Theme.accent)
                .background(strong ? AnyShapeStyle(Theme.greetingPurple) : AnyShapeStyle(Theme.well), in: Capsule())
        }
        .buttonStyle(Pressable())
    }
}
