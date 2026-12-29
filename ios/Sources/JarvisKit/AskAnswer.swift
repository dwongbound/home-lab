// "Ask Jarvis" from Siri, Shortcuts or the Action button (Dylan,
// 2026-12-21): the chat stream folded into the one answer Siri says or
// shows. Pure, so it's tested; App/AskJarvisIntent.swift runs it.
import Foundation

public struct AskAnswer: Equatable, Sendable {
    public private(set) var text = ""
    /// Jarvis stopped to ask for an OK, which needs the app.
    public private(set) var needsOK = false
    /// What went wrong, in his words.
    public private(set) var failure: String?
    public private(set) var finished = false

    public init() {}

    /// Takes one event; true once the answer is complete (done, an error,
    /// or an approval to give in the app).
    @discardableResult
    public mutating func add(_ event: ChatEvent) -> Bool {
        switch event {
        case .delta(let words): text += words
        case .done: finished = true
        case .error(let message): failure = message; finished = true
        case .approval: needsOK = true; finished = true
        default: break
        }
        return finished
    }

    /// What Siri says: the reply, or why there isn't one.
    public var spoken: String {
        let reply = RichText.plain(text).trimmingCharacters(in: .whitespacesAndNewlines)
        if needsOK {
            let ask = "Jarvis needs your OK first. Open the app to approve it."
            return reply.isEmpty ? ask : reply + "\n\n" + ask
        }
        if !reply.isEmpty { return reply }
        if let failure { return failure }
        return "Jarvis didn't answer. Try again in a moment."
    }
}
