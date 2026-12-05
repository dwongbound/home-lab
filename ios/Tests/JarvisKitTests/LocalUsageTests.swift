import XCTest
@testable import JarvisKit

final class LocalUsageTests: XCTestCase {
    /// Ornith's calls and tokens come through the snapshot and add up.
    func testLocalUsageFromTheSnapshot() throws {
        let json = """
        {"localUsage": {"model": "ornith-1.5:9b", "tokensPerSec": 38.4,
          "today": [{"kind": "lookout", "calls": 31, "tokens": 186000}, {"kind": "chat", "calls": 3, "tokens": null}],
          "days": [{"date": "2026-11-29", "calls": 52, "tokens": 280000}, {"date": "2026-11-30", "calls": 47, "tokens": null}]}}
        """
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8))
        let use = try XCTUnwrap(snapshot.localUsage)
        XCTAssertEqual(use.name, "Ornith")
        XCTAssertEqual(use.tokensPerSec, 38.4)
        XCTAssertEqual(use.todayCalls, 34)
        XCTAssertEqual(use.todayTokens, 186_000)
        XCTAssertEqual(use.weekCalls, 99)
        XCTAssertEqual(use.weekTokens, 280_000)
        XCTAssertTrue(use.hasTokens)
        XCTAssertNil(use.weekSavedUSD, "no saving until Jarvis prices it")
    }

    /// The breakdown follows the picked day, the whole week by default.
    func testKindsFollowThePickedDay() throws {
        let json = """
        {"localUsage": {"today": [{"kind": "lookout", "calls": 2, "tokens": 10}],
          "days": [{"date": "2026-12-03", "calls": 5, "tokens": 50, "kinds": [{"kind": "lookout", "calls": 4, "tokens": 40, "savedUsd": 0.01}, {"kind": "situation", "calls": 1, "tokens": 10}]},
                   {"date": "2026-12-04", "calls": 3, "tokens": 70, "kinds": [{"kind": "situation", "calls": 3, "tokens": 70, "savedUsd": 0.02}]}]}}
        """
        let use = try XCTUnwrap(try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)).localUsage)
        let week = try XCTUnwrap(use.kinds(on: nil))
        XCTAssertEqual(week.map(\.kind), ["situation", "lookout"])
        XCTAssertEqual(week.first?.calls, 4)
        XCTAssertEqual(week.first?.tokens, 80)
        XCTAssertEqual(week.first?.savedUsd, 0.02)
        XCTAssertEqual(use.kinds(on: "2026-12-03")?.map(\.kind), ["lookout", "situation"])
        XCTAssertNil(use.kinds(on: "2026-11-01"))
    }

    /// An older Jarvis: the week and today show today's kinds, past days nothing.
    func testKindsWithoutDailyBreakdown() throws {
        let json = """
        {"localUsage": {"today": [{"kind": "lookout", "calls": 2, "tokens": 10}],
          "days": [{"date": "2026-12-03", "calls": 5, "tokens": 50}, {"date": "2026-12-04", "calls": 2, "tokens": 10}]}}
        """
        let use = try XCTUnwrap(try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)).localUsage)
        XCTAssertEqual(use.kinds(on: nil)?.map(\.kind), ["lookout"])
        XCTAssertEqual(use.kinds(on: "2026-12-04")?.map(\.kind), ["lookout"])
        XCTAssertNil(use.kinds(on: "2026-12-03"))
    }

    /// Savings add up over the rows that carry them.
    func testSavings() throws {
        let json = #"{"localUsage":{"today":[{"kind":"lookout","calls":3,"tokens":10,"savedUsd":0.12},{"kind":"chat","calls":1}],"days":[{"date":"2026-11-30","calls":4,"savedUsd":0.5},{"date":"2026-12-01","calls":4,"savedUsd":0.25}]}}"#
        let use = try XCTUnwrap(try JSONDecoder().decode(Snapshot.self, from: Data(json.utf8)).localUsage)
        XCTAssertEqual(use.todaySavedUSD ?? 0, 0.12, accuracy: 0.0001)
        XCTAssertEqual(use.weekSavedUSD ?? 0, 0.75, accuracy: 0.0001)
    }

    /// An older server leaves it nil; a broken list reads as empty.
    func testMissingOrBrokenLocalUsage() throws {
        XCTAssertNil(try JSONDecoder().decode(Snapshot.self, from: Data("{}".utf8)).localUsage)
        let use = try XCTUnwrap(try JSONDecoder().decode(Snapshot.self, from: Data(#"{"localUsage":{"today":"x","days":[]}}"#.utf8)).localUsage)
        XCTAssertEqual(use.today, [])
        XCTAssertNil(use.todayTokens)
        XCTAssertEqual(use.name, "Ornith")
    }

    /// Claude's model names aren't local; Ornith's is.
    func testIsLocal() {
        XCTAssertTrue(LocalUsage.isLocal("ornith-1.5:9b"))
        XCTAssertFalse(LocalUsage.isLocal("claude-opus-5-5"))
        XCTAssertFalse(LocalUsage.isLocal(nil))
    }
}
