import AppIntents
import SwiftUI

/// Where a question asked from Siri or Shortcuts should land. Home watches it,
/// opens Your Record with the question, and reads the answer aloud.
@MainActor
@Observable
final class AskRouter {
    static let shared = AskRouter()
    var question: String?
}

/// "Ask ALBERT": opens ALBERT on the answer to a question about the record.
/// The question goes through the same search as typing; nothing is sent
/// anywhere, and the answer comes only from confirmed records.
struct AskAlbertIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask ALBERT"
    static let description = IntentDescription("Find something in your ALBERT record, such as your most recent testosterone or weight.")
    static let openAppWhenRun = true

    @Parameter(title: "Question", requestValueDialog: "What do you want to find in your record?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult {
        AskRouter.shared.question = question
        return .result()
    }
}

struct AlbertShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskAlbertIntent(),
                    phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) a question", "Search \(.applicationName)"],
                    shortTitle: "Ask ALBERT", systemImageName: "magnifyingglass")
    }
}
