// Siri, Shortcuts and the Action button (Dylan, 2026-12-21: "Do 2, 3, and
// 4"): "Ask Jarvis" sends a question as a chat message and says or shows
// his answer, without opening the app; "Set Jarvis Focus" is for his
// Focus automations, since iOS tells an app only whether some Focus is on,
// never which.
import AppIntents
import Foundation
import JarvisKit

/// Jarvis at the address in Settings; intents can run before any screen exists.
enum IntentClient {
    static var client: JarvisClient {
        let server = UserDefaults.standard.string(forKey: "jarvis.server") ?? ""
        return JarvisClient(base: URL(string: server.trimmingCharacters(in: .whitespaces)) ?? JarvisClient.defaultBase)
    }
}

struct AskJarvisIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Jarvis"
    static let description = IntentDescription("Ask Jarvis anything and hear his answer. It shows in your chat too.")
    static let openAppWhenRun = false

    @Parameter(title: "Question", requestValueDialog: "What do you want to ask?")
    var question: String

    /// Siri gives up on a long wait; past this he answers in the chat and a notification.
    private static let wait: Duration = .seconds(25)

    /// Sends the question and waits for the whole reply (or an approval,
    /// an error, or the wait running out).
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .result(value: "", dialog: "Ask me something first.") }
        let answer = await Self.ask(text)
        return .result(value: answer, dialog: "\(answer)")
    }

    /// The reply in words, or why there isn't one.
    private static func ask(_ text: String) async -> String {
        await withTaskGroup(of: String?.self) { group in
            group.addTask {
                var answer = AskAnswer()
                do {
                    for try await event in IntentClient.client.chat(text) {
                        if answer.add(event) { break }
                    }
                } catch {
                    return "I can't reach Jarvis right now. Check Tailscale is on."
                }
                return answer.spoken
            }
            group.addTask {
                try? await Task.sleep(for: wait)
                return nil
            }
            // Whichever ends first: the reply, or the wait.
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? "Jarvis is still working on it. He'll send the answer to your phone."
        }
    }
}

struct SetJarvisFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Jarvis Focus"
    static let description = IntentDescription("Tells Jarvis a Focus turned on or off, by name. Use it in a Focus automation in Shortcuts.")
    static let openAppWhenRun = false

    @Parameter(title: "Focus", requestValueDialog: "Which Focus?")
    var name: String

    @Parameter(title: "On", default: true)
    var on: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Tell Jarvis \(\.$name) is \(\.$on)")
    }

    func perform() async throws -> some IntentResult {
        await DeviceStatusSync.shared.focusChanged(FocusReading(on: on, name: name))
        return .result()
    }
}

/// Shows "Ask Jarvis" in Siri, Spotlight, Shortcuts and the Action button list.
struct JarvisShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskJarvisIntent(),
                    phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) something"],
                    shortTitle: "Ask Jarvis", systemImageName: "sparkles")
        AppShortcut(intent: SetJarvisFocusIntent(),
                    phrases: ["Set \(.applicationName) Focus"],
                    shortTitle: "Set Jarvis Focus", systemImageName: "moon")
    }
}
