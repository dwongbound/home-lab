import XCTest
@testable import JarvisKit

final class SwarmLayoutTests: XCTestCase {
    /// The same random numbers as the mockup's JavaScript (mulberry32, seed 7).
    func testRandomMatchesTheMockup() {
        var random = Mulberry(seed: 7)
        XCTAssertEqual(random.next(), 0.011704753153026104, accuracy: 1e-12)
        XCTAssertEqual(random.next(), 0.06195825757458806, accuracy: 1e-12)
        XCTAssertEqual(random.next(), 0.97690763277933, accuracy: 1e-12)
    }

    /// The swarm he picked: the mockup's first and last points, its 92 big ones.
    func testPointsMatchTheMockup() {
        let points = SwarmLayout.points(count: 1500)
        XCTAssertEqual(points.count, 1500)
        XCTAssertEqual(points[0].depth, 0.8699133212119341, accuracy: 1e-9)
        XCTAssertEqual(points[0].size, 1.0393200939986855, accuracy: 1e-9)
        XCTAssertEqual(points[0].phase, 3.2746762863826007, accuracy: 1e-9)
        XCTAssertEqual(points[1499].size, 2.1)
        XCTAssertEqual(points.filter { $0.size == 2.1 }.count, 92)
        // All inside the ball, tilt and all; the mockup's skin points reach
        // 1.02 (depth 0.86 + up to 0.16), so that is the bound.
        XCTAssertTrue(points.allSatisfy { ($0.x * $0.x + $0.y * $0.y + $0.z * $0.z).squareRoot() <= 1.0201 })
    }

    /// Every point joined to at least one neighbour, each pair once, in range.
    func testEdgesJoinEveryPointOnce() {
        let edges = SwarmLayout.edges(count: 1500)
        var touched = Set<Int>()
        var pairs = Set<Int>()
        for (a, b) in edges {
            XCTAssertLessThan(a, b)
            XCTAssertLessThan(b, 1500)
            XCTAssertTrue(pairs.insert(a * 4096 + b).inserted)
            touched.insert(a)
            touched.insert(b)
        }
        XCTAssertEqual(touched.count, 1500)
        // As many as the mockup draws.
        XCTAssertEqual(edges.count, 1949)
    }
}
