import XCTest
@testable import JarvisKit

/// A settled approval goes back after the turn it followed, never at the
/// end among later messages (Dylan 2026-11-27).
final class ApprovalPlaceTests: XCTestCase {
    func testAfterItsAnchorTurn() {
        let ids: [Int?] = [10, 11, 12, 13]
        let texts = ["move it", "Done", "dinner?", "Pho 45"]
        XCTAssertEqual(ApprovalPlace.index(anchor: 10, afterText: "changed text", turnIds: ids, texts: texts), 1)
    }

    func testMissingAnchorGoesBeforeTheFirstNewerTurn() {
        XCTAssertEqual(ApprovalPlace.index(anchor: 11, afterText: nil, turnIds: [10, 12, 13], texts: ["a", "b", "c"]), 1)
        XCTAssertEqual(ApprovalPlace.index(anchor: 5, afterText: nil, turnIds: [10, 12], texts: ["a", "b"]), 0)
    }

    func testNoAnchorFallsBackToTextThenTheEnd() {
        XCTAssertEqual(ApprovalPlace.index(anchor: nil, afterText: "b", turnIds: [nil, nil, nil], texts: ["a", "b", "c"]), 2)
        XCTAssertEqual(ApprovalPlace.index(anchor: nil, afterText: "zz", turnIds: [nil, nil], texts: ["a", "b"]), 2)
    }

    /// An approval names the message that asked (turnId), read from the server.
    func testApprovalDecodesItsTurn() throws {
        let json = #"{"pending":[{"id":"a1","tool":"t","summary":"s","expires":"","turnId":40},{"id":"a2","tool":"t","summary":"s","expires":""}]}"#
        struct Body: Decodable { let pending: [Approval] }
        let body = try JSONDecoder().decode(Body.self, from: Data(json.utf8))
        XCTAssertEqual(body.pending.map(\.turnId), [40, nil])
        // A card for turn 40 goes right after it, above Jarvis's reply.
        XCTAssertEqual(ApprovalPlace.index(anchor: 40, afterText: nil, turnIds: [39, 40, 41], texts: ["a", "b", "c"]), 2)
    }
}
