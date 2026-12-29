import XCTest
@testable import JarvisKit

final class TalkTimingTests: XCTestCase {
    private let zero = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { zero.addingTimeInterval(seconds) }

    /// Counted from his last audible moment, each stage's first time only.
    func testPlainTurn() {
        var timing = TalkTiming()
        timing.heardVoice(at: at(-1))
        timing.heardVoice(at: at(0))
        timing.turnAccepted(at: at(0.8))
        timing.gotWords(at: at(2))
        timing.gotWords(at: at(2.5))
        timing.gotAudio(at: at(2.4))
        XCTAssertTrue(timing.awaitingSound)
        timing.played(at: at(2.45))
        timing.gotAudio(at: at(4))
        timing.played(at: at(4.1))
        XCTAssertEqual(timing.finish(), "turn ms after he stopped: accepted 800, waiting line none, words 2000, answer audio 2400, first sound 2450")
        XCTAssertNil(timing.finish())
    }

    /// Audio before any words is a waiting line, kept apart from the answer.
    func testWaitingLineIsNotTheAnswer() {
        var timing = TalkTiming()
        timing.heardVoice(at: at(0))
        timing.turnAccepted(at: at(1))
        timing.gotAudio(at: at(3))
        timing.played(at: at(3.1))
        timing.gotWords(at: at(6))
        timing.gotAudio(at: at(6.4))
        XCTAssertEqual(timing.finish(), "turn ms after he stopped: accepted 1000, waiting line 3000, words 6000, answer audio 6400, first sound 3100")
    }

    /// Sound with no turn (a greeting) makes no line, and nothing is awaited.
    func testNoTurnNoLine() {
        var timing = TalkTiming()
        timing.gotWords(at: at(0))
        timing.gotAudio(at: at(0))
        XCTAssertFalse(timing.awaitingSound)
        XCTAssertNil(timing.finish())
    }
}
