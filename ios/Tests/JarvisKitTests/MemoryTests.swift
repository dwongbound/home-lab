import XCTest
@testable import JarvisKit

final class MemoryTests: XCTestCase {
    func testGraphAndNodeDecode() throws {
        let graph = try JSONDecoder().decode(MemoryGraph.self, from: Data(#"{"nodes":[{"id":"dylan","type":"person","name":"Dylan","group":"","facts":3,"links":1,"updated":""},{"id":"people/sam","type":"person","name":"Sam","facts":1,"links":1}],"links":[{"from":"people/sam","to":"dylan","kind":"knows"}]}"#.utf8))
        XCTAssertEqual(graph.nodes.count, 2)
        let node = try JSONDecoder().decode(MemoryNode.self, from: Data(#"{"id":"dylan","type":"person","name":"Dylan","facts":[{"id":"f1","text":"Up late","source":"chat"}],"links":[{"id":"people/sam","name":"Sam","type":"person","kind":"knows"}]}"#.utf8))
        XCTAssertEqual(node.facts.first?.text, "Up late")
        XCTAssertTrue(node.loops.isEmpty)
    }

    /// The live layout spreads dots out, keeps linked ones near, settles,
    /// and a drag moves only the held dot.
    func testForceGraphSettlesAndFollowsADrag() {
        let graph = MemoryGraph(nodes: [.init(id: "dylan", type: "person", name: "Dylan"), .init(id: "a", type: "place", name: "A"), .init(id: "b", type: "plan", name: "B"), .init(id: "c", type: "other", name: "C")], links: [.init(from: "dylan", to: "a"), .init(from: "dylan", to: "b"), .init(from: "zzz", to: "a")])
        let web = ForceGraph(graph)
        XCTAssertEqual(web.edges.count, 2)
        XCTAssertEqual(web.degree, [2, 1, 1, 0])
        for _ in 0..<2000 where !web.settled { web.step() }
        XCTAssertTrue(web.settled)
        let link = hypot(web.x[1] - web.x[0], web.y[1] - web.y[0])
        XCTAssertLessThan(link, ForceGraph.linkLength * 3)
        XCTAssertGreaterThan(link, 5)
        XCTAssertEqual(web.nearest(x: web.x[2], y: web.y[2], within: 4), 2)
        let dylan = (web.x[0], web.y[0])
        web.pin(1, x: 500, y: 500)
        for _ in 0..<200 { web.step() }
        XCTAssertEqual(web.x[1], 500)
        XCTAssertEqual(web.x[0], dylan.0, "the rest of the web stays put during a drag")
        XCTAssertEqual(web.y[0], dylan.1)
        web.unpin()
        XCTAssertEqual(web.neighbours(of: 0), [1, 2])
    }

    /// A big web (600 dots) settles in the background pass and stays spread
    /// out: only nearby dots push, so this runs quickly.
    func testBigWebSettlesSpreadOut() {
        let nodes = (0..<600).map { MemoryGraph.Node(id: $0 == 0 ? "dylan" : "n\($0)", type: "other", name: "N\($0)") }
        let links = (1..<600).map { MemoryGraph.Link(from: $0 < 30 ? "dylan" : "n\($0 % 30 + 1)", to: "n\($0)") }
        let web = ForceGraph(MemoryGraph(nodes: nodes, links: links))
        web.settle()
        XCTAssertTrue(web.settled)
        let box = web.bounds
        XCTAssertGreaterThan(box.maxX - box.minX, 200, "spread out, not one clump")
        XCTAssertTrue(web.x.allSatisfy(\.isFinite) && web.y.allSatisfy(\.isFinite))
    }

    func testNodeIdIsOneEncodedPiece() {
        let url = JarvisClient(base: URL(string: "https://x.example")!).memoryNodeRequest("loops/priya flight").url!.absoluteString
        XCTAssertEqual(url, "https://x.example/api/jarvis/memory/node/loops%2Fpriya%20flight")
    }
}
