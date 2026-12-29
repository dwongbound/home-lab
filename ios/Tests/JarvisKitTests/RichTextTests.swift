// The page's markdown tests (tests/unit/markdown.test.ts), ported so the
// app and the page read Jarvis's replies the same way.
import XCTest
@testable import JarvisKit

final class RichTextTests: XCTestCase {
    /// A list line, plain words.
    private func item(_ words: String, _ number: Int? = nil, level: Int = 0) -> RichText.ListItem {
        RichText.ListItem(level: level, number: number, spans: [.text(words)])
    }

    func testAPlainReplyIsOneParagraphWithItsLineBreaks() {
        XCTAssertEqual(RichText.parse("It is 64°.\nClear tonight."), [.paragraph([.text("It is 64°.\nClear tonight.")])])
    }

    func testHeadingsListsADividerAndParagraphs() {
        let blocks = RichText.parse("## Today\n- Church 10 AM\n- Golf 2 PM\n\n---\n1. First\n2. Second\n\nDone.")
        XCTAssertEqual(blocks.count, 5)
        XCTAssertEqual(blocks[0], .heading(level: 2, spans: [.text("Today")]))
        XCTAssertEqual(blocks[1], .list([item("Church 10 AM"), item("Golf 2 PM")]))
        XCTAssertEqual(blocks[2], .rule)
        XCTAssertEqual(blocks[3], .list([item("First", 1), item("Second", 2)]))
        XCTAssertEqual(blocks[4], .paragraph([.text("Done.")]))
    }

    func testABoldFirstLineWithWordsUnderItIsATitle() {
        XCTAssertTrue(RichText.isTitled(RichText.spans("**Salmon poke bowl**\n580 cal, 30P 25C 41F. Logged.")))
        for text in ["**Tomorrow morning.** Tonight looks wet.", "**Just bold**", "Plain\nlines", "One **two**\nthree"] {
            XCTAssertFalse(RichText.isTitled(RichText.spans(text)), text)
        }
    }

    func testPlainLeavesOnlyTheWords() {
        XCTAssertEqual(RichText.plain("**Poke bowl**\n580 cal, see [the log](https://x.com/a) or `more`."), "Poke bowl\n580 cal, see the log or more.")
        XCTAssertEqual(RichText.plain("2 * 3 is 6"), "2 * 3 is 6")
        XCTAssertEqual(RichText.plain(""), "")
    }

    func testListsInsideLists() {
        XCTAssertEqual(RichText.parse("- Friday\n  - Dinner\n    - Bring wine\n  - Movie\n- Saturday"), [.list([
            item("Friday"), item("Dinner", level: 1), item("Bring wine", level: 2), item("Movie", level: 1), item("Saturday"),
        ])])
        XCTAssertEqual(RichText.parse("1. Pack\n   - Shoes\n   - Hat\n2. Drive"), [.list([
            item("Pack", 1), item("Shoes", level: 1), item("Hat", level: 1), item("Drive", 2),
        ])])
        XCTAssertEqual(RichText.parse("- A\n\t1. One\n\t2. Two\n- B\n\t1. One"), [.list([
            item("A"), item("One", 1, level: 1), item("Two", 2, level: 1), item("B"), item("One", 1, level: 1),
        ])])
    }

    func testListNumbersCountOn() {
        XCTAssertEqual(RichText.parse("1. A\n1. B\n1. C"), [.list([item("A", 1), item("B", 2), item("C", 3)])])
        XCTAssertEqual(RichText.parse("1. A\n\nWhy.\n\n2. B"), [.list([item("A", 1)]), .paragraph([.text("Why.")]), .list([item("B", 2)])])
        XCTAssertEqual(RichText.parse("- A\n1. B"), [.list([item("A")]), .list([item("B", 1)])])
    }

    func testAPipeTableWithAHeaderRow() {
        XCTAssertEqual(RichText.parse("| Item | Price |\n|---|---:|\n| A30 | $900 |\n| A20 | **$650** |"), [
            .table(header: [[.text("Item")], [.text("Price")]],
                   rows: [[[.text("A30")], [.text("$900")]], [[.text("A20")], [.bold("$650")]]]),
        ])
    }

    func testFencedCodeStaysAsIs() {
        XCTAssertEqual(RichText.parse("Run:\n```\n# a comment\n- not a list\n```"), [
            .paragraph([.text("Run:")]),
            .code("# a comment\n- not a list"),
        ])
    }

    func testHTMLIsNeverMarkup() {
        XCTAssertEqual(RichText.parse("<b>hi</b>"), [.paragraph([.text("<b>hi</b>")])])
    }

    func testInlineStylesAndStrayStars() {
        XCTAssertEqual(RichText.spans("**Bold** and *soft* with `code` at [Bose](https://bose.com/x) 5*3"), [
            .bold("Bold"), .text(" and "), .italic("soft"), .text(" with "), .code("code"),
            .text(" at "), .link("Bose", href: "https://bose.com/x"), .text(" 5*3"),
        ])
    }

    /// Half-written replies (still streaming) read sensibly, never crash.
    func testHalfWrittenMarkupStaysPlain() {
        XCTAssertEqual(RichText.parse("- **Bose QC"), [.list([item("**Bose QC")])])
        XCTAssertEqual(RichText.parse("Code:\n```\nlet x"), [.paragraph([.text("Code:")]), .code("let x")])
        XCTAssertEqual(RichText.parse("| a | b |"), [.paragraph([.text("| a | b |")])])
    }

    /// Bare web addresses link, without the full stop or bracket after them.
    func testBareAddressesBecomeLinks() {
        XCTAssertEqual(RichText.spans("See https://bose.com/x. Or (https://a.io/b) now"), [
            .text("See "), .link("https://bose.com/x", href: "https://bose.com/x"),
            .text(". Or ("), .link("https://a.io/b", href: "https://a.io/b"), .text(") now"),
        ])
        XCTAssertEqual(RichText.spans("**Bold** https://x.com/a_b"), [
            .bold("Bold"), .text(" "), .link("https://x.com/a_b", href: "https://x.com/a_b"),
        ])
        XCTAssertEqual(RichText.spans("no link here, only https://"), [.text("no link here, only https://")])
        XCTAssertEqual(RichText.spans("[Bose](https://bose.com)"), [.link("Bose", href: "https://bose.com")])
    }
}
