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
    /// and finds the dot under a finger.
    func testForceGraphSettles() {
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

    /// A hub every line meets at doesn't bounce: Dylan's own dot stays in
    /// the middle, and a big hub of another name moves less and less each
    /// frame as it settles (Dylan, 2026-12-01: "it just keeps glitching
    /// (especially the middle dot)", when it swung 14 units back and forth).
    func testHubSettlesWithoutBouncing() {
        for hubId in ["dylan", "hub"] {
            let nodes = (0..<146).map { MemoryGraph.Node(id: $0 == 0 ? hubId : "n\($0)", type: "other", name: "N\($0)") }
            var links = (1..<140).map { MemoryGraph.Link(from: hubId, to: "n\($0)") }
            links += (1..<130).map { MemoryGraph.Link(from: "n\($0)", to: "n\(($0 * 7) % 145 + 1)") }
            let web = ForceGraph(MemoryGraph(nodes: nodes, links: links))
            var moves: [Double] = []
            for _ in 0..<300 {
                let px = web.x[0], py = web.y[0]
                web.step()
                moves.append(hypot(web.x[0] - px, web.y[0] - py))
            }
            if hubId == "dylan" { XCTAssertEqual(web.x[0], 0); XCTAssertEqual(web.y[0], 0) }
            XCTAssertLessThan(moves[30...].max() ?? 0, 3, "\(hubId): never swings far in a frame")
            XCTAssertLessThan(moves[250...].max() ?? 0, 0.05, "\(hubId): still by the end")
        }
    }

    /// Dots are sized by how much is known about them, not their links.
    func testDotsSizedByFacts() {
        let graph = MemoryGraph(nodes: [
            MemoryGraph.Node(id: "a", type: "person", name: "A", facts: 0, links: 9),
            MemoryGraph.Node(id: "b", type: "person", name: "B", facts: 25),
            MemoryGraph.Node(id: "c", type: "person", name: "C", facts: 900),
        ], links: [MemoryGraph.Link(from: "a", to: "b")])
        let web = ForceGraph(graph)
        XCTAssertEqual(web.radius(0), 3)
        XCTAssertGreaterThan(web.radius(1), web.radius(0))
        XCTAssertEqual(web.radius(2), 16, "capped")
    }

    func testNodeIdIsOneEncodedPiece() {
        let url = JarvisClient(base: URL(string: "https://x.example")!).memoryNodeRequest("loops/priya flight").url!.absoluteString
        XCTAssertEqual(url, "https://x.example/api/jarvis/memory/node/loops%2Fpriya%20flight")
    }
}
