import XCTest
@testable import JarvisKit

final class PushTests: XCTestCase {
    func testTokenAsHex() {
        XCTAssertEqual(PushWords.hex(Data([0x00, 0xAB, 0x10, 0xFF])), "00ab10ff")
    }

    func testEnvironmentFollowsTheBuild() {
        XCTAssertEqual(PushWords.environment(debug: true), "sandbox")
        XCTAssertEqual(PushWords.environment(debug: false), "production")
    }

    func testApprovalAndNoticeIdsFromThePayload() {
        XCTAssertEqual(PushWords.approvalId(from: ["approval_id": "ap1", "aps": [:]]), "ap1")
        XCTAssertEqual(PushWords.approvalId(from: ["jarvis": ["approval_id": "ap2"]]), "ap2")
        XCTAssertNil(PushWords.approvalId(from: ["approval_id": ""]))
        XCTAssertEqual(PushWords.noticeId(from: ["jarvis": ["notice_id": "n1"]]), "n1")
        XCTAssertNil(PushWords.noticeId(from: [:]))
    }
}

final class NoticeResponseTests: XCTestCase {
    func testActingClearsAndBeingShownNeverDoes() {
        XCTAssertFalse(NoticeResponse.shown.clearsNotice, "a banner popping up isn't reading it")
        XCTAssertFalse(NoticeResponse.dismissed.clearsNotice)
        XCTAssertTrue(NoticeResponse.opened.clearsNotice)
        XCTAssertTrue(NoticeResponse.approved.clearsNotice)
        XCTAssertTrue(NoticeResponse.denied.clearsNotice)
    }

    func testActionsMap() {
        XCTAssertEqual(NoticeResponse.from(action: "com.apple.UNNotificationDefaultActionIdentifier"), .opened)
        XCTAssertEqual(NoticeResponse.from(action: PushWords.approveAction), .approved)
        XCTAssertEqual(NoticeResponse.from(action: PushWords.denyAction), .denied)
        XCTAssertEqual(NoticeResponse.from(action: "com.apple.UNNotificationDismissActionIdentifier"), .dismissed)
        XCTAssertEqual(PushStatus.registered.words, "Push: registered")
    }

    /// Notifications whose notice Jarvis dropped come down; chat replies
    /// and anything under two minutes old stay (Dylan 2026-11-30).
    func testStaleDeliveredNotifications() {
        let now = Date(timeIntervalSince1970: 10_000)
        let old = now.addingTimeInterval(-600)
        let delivered = [
            PushWords.Delivered(request: "a", noticeId: "n1", date: old),
            PushWords.Delivered(request: "b", noticeId: "n2", date: old),
            PushWords.Delivered(request: "c", noticeId: nil, date: old),
            PushWords.Delivered(request: "d", noticeId: "n3", date: now.addingTimeInterval(-30)),
        ]
        XCTAssertEqual(PushWords.stale(delivered, listed: ["n1"], now: now), ["b"])
    }
}
