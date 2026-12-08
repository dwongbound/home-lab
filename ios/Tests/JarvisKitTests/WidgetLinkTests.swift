import XCTest
@testable import JarvisKit

final class WidgetLinkTests: XCTestCase {
    func testEachWidgetLinkOpensItsScreen() {
        XCTAssertEqual(WidgetLink.from(URL(string: "jarvis://sleep")!), .sleep)
        XCTAssertEqual(WidgetLink.from(URL(string: "jarvis://diet")!), .diet)
        XCTAssertEqual(WidgetLink.from(URL(string: "jarvis://notices")!), .notices)
        XCTAssertEqual(WidgetLink.from(URL(string: "jarvis://system")!), .system)
        XCTAssertEqual(WidgetLink.from(URL(string: "jarvis://home")!), .home)
        XCTAssertEqual(WidgetLink.from(URL(string: "jarvis://Sleep")!), .sleep)
    }

    func testOtherLinksOpenNothing() {
        XCTAssertNil(WidgetLink.from(URL(string: "jarvis://ask")!))
        XCTAssertNil(WidgetLink.from(URL(string: "https://sleep")!))
        XCTAssertNil(WidgetLink.from(URL(string: "jarvis:")!))
    }
}
