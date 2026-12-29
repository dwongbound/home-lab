// Where the time goes between Dylan finishing a sentence and hearing Jarvis
// (Dylan, 2026-12-25: "i care a lot more about the performance of talk ...
// close to how fast claude talk is"). TalkLine tells it what happened and
// when, and writes the one line it makes per turn to talk-log.txt. It only
// watches: nothing about how he's heard depends on it. No words go in it.
import Foundation

public struct TalkTiming: Equatable, Sendable {
    /// How loud (TalkAudio.loudness, 0..1) the microphone must be to count
    /// as Dylan talking here. An estimate for the log, not a turn-taking rule.
    public static let voiceLevel: Float = 0.25

    /// The last time he was audible, while Jarvis listened.
    private var lastVoice: Date?
    /// Jarvis took the turn (his state left "listening").
    private var accepted: Date?
    /// The reply's first text, its first audio, and any waiting line's audio.
    private var words: Date?
    private var answer: Date?
    private var filler: Date?
    /// The first sound that came out of the speaker this turn.
    private var sound: Date?

    public init() {}

    /// The microphone was loud enough to be Dylan talking.
    public mutating func heardVoice(at time: Date) { lastVoice = time }

    /// Jarvis took the turn: a new count starts.
    public mutating func turnAccepted(at time: Date) {
        let voice = lastVoice
        self = TalkTiming()
        lastVoice = voice
        accepted = time
    }

    /// Some reply text arrived.
    public mutating func gotWords(at time: Date) {
        if accepted != nil, words == nil { words = time }
    }

    /// Some of his voice arrived. Before any reply text it's a waiting line
    /// ("Hmm."), not the answer.
    public mutating func gotAudio(at time: Date) {
        guard accepted != nil else { return }
        if words == nil {
            if filler == nil { filler = time }
        } else if answer == nil {
            answer = time
        }
    }

    /// True while the turn's first sound is still to come.
    public var awaitingSound: Bool { sound == nil && (filler != nil || answer != nil) }

    /// The speaker played something.
    public mutating func played(at time: Date) {
        if awaitingSound { sound = time }
    }

    /// The turn's line for the log, counted from when he stopped talking
    /// (from when Jarvis took the turn, if he was never heard); nil when
    /// there was no turn. Clears the turn.
    public mutating func finish() -> String? {
        defer { self = TalkTiming() }
        guard let accepted else { return nil }
        let start = min(lastVoice ?? accepted, accepted)
        func ms(_ time: Date?) -> String { time.map { "\(Int(($0.timeIntervalSince(start) * 1000).rounded()))" } ?? "none" }
        return "turn ms after \(lastVoice == nil ? "accepted" : "he stopped"): accepted \(ms(accepted)), waiting line \(ms(filler)), words \(ms(words)), answer audio \(ms(answer)), first sound \(ms(sound))"
    }
}
