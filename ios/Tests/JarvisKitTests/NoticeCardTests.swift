// Unasked messages in their cards: titles, icons and which ones join up.
import XCTest
@testable import JarvisKit

final class NoticeCardTests: XCTestCase {
    private let alert = "notice:alert"

    /// A row of the chat with no day line above it, unless said.
    private func row(_ model: String?, _ text: String = "Words.", dayAbove: Bool = false) -> NoticeCard.Row {
        NoticeCard.Row(model: model, text: text, dayAbove: dayAbove, isJarvis: model != nil)
    }

    func testAShortFirstLineWithAColonIsTheTitle() {
        let clash = NoticeCard.split("Calendar clashes:\n\n**Thu Jan 7, 7 to 8 PM**\nFasting Week and Practice")
        XCTAssertEqual(clash.title, "Calendar clashes")
        XCTAssertEqual(clash.words, "**Thu Jan 7, 7 to 8 PM**\nFasting Week and Practice")
        XCTAssertEqual(NoticeCard.split("**Calendar clash:**\n- One").title, "Calendar clash")
    }

    func testOtherwiseEveryWordStays() {
        for text in ["Package arrived.", "Leave now:", "Leave now:\n ", ":\nHm", "It's late.\nGo to bed.",
                     "This first line is a whole sentence that runs on and on:\nand more"] {
            let whole = NoticeCard.split(text)
            XCTAssertNil(whole.title, text)
            XCTAssertEqual(whole.words, text)
        }
    }

    func testIcons() {
        XCTAssertEqual(NoticeCard.symbol(model: alert, title: "2 calendar clashes"), "calendar")
        XCTAssertEqual(NoticeCard.symbol(model: alert, title: nil), "exclamationmark.circle")
        XCTAssertEqual(NoticeCard.symbol(model: "notice:reminder", title: nil), "bell")
        XCTAssertEqual(NoticeCard.symbol(model: "notice:unknown", title: nil), "sparkle")
    }

    func testAlertsInARowShareACard() {
        let places = NoticeCard.places([row("claude"), row(alert, "Calendar clash:\nA"), row(alert, "Calendar clash:\nB"), row(alert, "Low disk:\nC"), row(nil)])
        XCTAssertEqual(places.map(\.joinsAbove), [false, false, true, true, false])
        XCTAssertEqual(places.map(\.joinsBelow), [false, true, true, false, false])
        XCTAssertEqual(places.map(\.showsTitle), [true, true, false, true, true], "the same title is said once")
    }

    func testAShortLineOnlyBetweenTwoAnswers() {
        let rows = [row("claude"), row("claude"), row(alert), row("claude"), row(nil), row("claude"), row("claude", dayAbove: true)]
        XCTAssertEqual(NoticeCard.places(rows).map(\.lineAbove), [false, true, false, false, false, false, false])
    }

    func testOtherSourcesAndNewDaysStayApart() {
        XCTAssertEqual(NoticeCard.places([row(alert), row("notice:reminder")]), [.init(), .init()])
        XCTAssertEqual(NoticeCard.places([row(alert), row(alert, dayAbove: true)]), [.init(), .init()])
        XCTAssertEqual(NoticeCard.places([]), [])
    }
}
