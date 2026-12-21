import AlbertCore
import SwiftUI
import UIKit

/// "Ask my AI" (growth guardrail 3). ALBERT doesn't answer what-to-do
/// questions; the person's own AI app can. This sheet shows exactly what
/// would be sent, lets them edit or cut any of it, and sends nothing until
/// they pick an app in the share sheet. The reply stays in that app.
struct AskMyAISheet: View {
    let question: String
    @State var text: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("ALBERT reads your record back but doesn't say what to do. Your own AI app can answer this, with your record as context.")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What would be sent").eyebrow()
                        Text("Edit or delete anything first. It's only this text.")
                            .font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    TextEditor(text: $text)
                        .font(.callout)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 280)
                        .padding(10)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline))
                        .accessibilityLabel("Text to send to your AI app")
                    Label("Nothing leaves ALBERT until you choose an app and send it there. The reply stays in that app, under its own privacy terms; ALBERT doesn't see it.",
                          systemImage: "lock")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    ShareLink(item: text) {
                        Label("Send to my AI app…", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(WidePrimary())
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Text(copied ? "Copied. Paste it into your AI app." : "Copy instead")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
                .background(Theme.canvas)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Ask my AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .warmText()
    }
}
