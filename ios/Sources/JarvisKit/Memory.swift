// Jarvis's memory as a web (Dylan, 2026-11-26): the things he knows about
// (people, places, projects…) as bubbles, the links between them as lines,
// and one bubble's facts on a tap. Server: GET /api/jarvis/memory/graph and
// /api/jarvis/memory/node/<id> (server/sources/memory-graph.mjs).
import Foundation

public struct MemoryGraph: Decodable, Equatable, Sendable {
    public struct Node: Decodable, Equatable, Identifiable, Sendable {
        public let id: String
        public let type: String
        public let name: String
        /// How many facts and links it has (counts, not the facts themselves).
        public let facts: Int
        public let links: Int
        public init(id: String, type: String, name: String, facts: Int = 0, links: Int = 0) {
            self.id = id; self.type = type; self.name = name; self.facts = facts; self.links = links
        }
    }
    /// Reads from → to: "girlfriend of" means `from` is the girlfriend of `to`.
    public struct Link: Decodable, Equatable, Sendable {
        public let from: String
        public let to: String
        public let kind: String?
        public init(from: String, to: String, kind: String? = nil) { self.from = from; self.to = to; self.kind = kind }
    }
    public let nodes: [Node]
    public let links: [Link]
    public init(nodes: [Node], links: [Link]) { self.nodes = nodes; self.links = links }
}

/// One bubble opened: its facts, what it links to, and open loops.
public struct MemoryNode: Decodable, Equatable, Sendable {
    public struct Fact: Decodable, Equatable, Identifiable, Sendable {
        public let id: String
        public let text: String
    }
    public struct Neighbour: Decodable, Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let type: String?
        public let kind: String?
    }
    public struct Loop: Decodable, Equatable, Sendable {
        public let text: String
        public let due: String?
    }
    public let id: String
    public let type: String
    public let name: String
    public let facts: [Fact]
    public let links: [Neighbour]
    public let loops: [Loop]

    enum CodingKeys: String, CodingKey { case id, type, name, facts, links, loops }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        type = (try? c.decode(String.self, forKey: .type)) ?? "other"
        name = try c.decode(String.self, forKey: .name)
        facts = (try? c.decode([Fact].self, forKey: .facts)) ?? []
        links = (try? c.decode([Neighbour].self, forKey: .links)) ?? []
        loops = (try? c.decode([Loop].self, forKey: .loops)) ?? []
    }
}

/// The memory web as a live force layout, the way Obsidian's graph view
/// moves (Dylan 2026-11-30: "make it nicer to match obsidian"): dots push
/// apart, links pull like springs, a soft pull to the middle, and it all
/// settles. `step()` runs once a frame until it cools. Nothing is dragged:
/// a drag pans the view (Dylan 2026-12-01: "if i drag it, it shouldnt move").
/// Positions are in web units around (0, 0), Dylan's own dot in the middle.
/// Dylan 2026-12-01: "extremely buggy and doesn't scale well", "when
/// dragging dots it just glitches": every dot used to push on every other
/// one each frame (n² work on the main thread, so a big web stuttered while
/// a drag kept it moving), and neighbours could jump 30 units a frame. Now
/// only dots in nearby grid cells push, moves are capped smaller, and the
/// first settle runs off the main thread (`settle`). Only set up on one
/// thread at a time: built and settled in the background, then handed over.
public final class ForceGraph: @unchecked Sendable {
    public let ids: [String]
    public private(set) var x: [Double]
    public private(set) var y: [Double]
    /// How many links each dot has (its size).
    public let degree: [Int]
    /// Each link as a pair of positions in `ids`.
    public let edges: [(Int, Int)]
    /// How many facts each dot holds: what sizes it (Dylan, 2026-12-01:
    /// "the dots should be sized based on how much info we know").
    public let facts: [Int]
    /// How heavy each dot is: one plus its links, so a hub that dozens of
    /// lines pull on moves slowly instead of bouncing between them.
    private let mass: [Double]
    /// Dylan's own dot, held still in the middle: every line meets there.
    private let anchor: Int?
    private var vx: [Double]
    private var vy: [Double]
    /// How much it's still moving, 1 down to 0.
    public private(set) var heat: Double = 1
    private let neighbours: [Set<Int>]

    /// How far apart linked dots like to be, in web units.
    public static let linkLength = 60.0
    /// Dots further apart than this don't push each other (the grid's cell size).
    static let reach = 150.0
    /// The most a dot moves in one frame, so a drag never makes others jump.
    static let maxMove = 10.0

    public init(_ graph: MemoryGraph) {
        ids = graph.nodes.map(\.id)
        let index = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        edges = graph.links.compactMap { link in
            guard let a = index[link.from], let b = index[link.to], a != b else { return nil }
            return (a, b)
        }
        var count = [Int](repeating: 0, count: ids.count)
        var near = [Set<Int>](repeating: [], count: ids.count)
        for (a, b) in edges {
            count[a] += 1; count[b] += 1
            near[a].insert(b); near[b].insert(a)
        }
        degree = count
        neighbours = near
        facts = graph.nodes.map { max(0, $0.facts) }
        mass = count.map { 1 + Double($0) }
        anchor = index["dylan"]
        // A sunflower spiral to start from: spread out, the same every time.
        x = ids.indices.map { i in 12 * Double(i).squareRoot() * cos(Double(i) * 2.399963) }
        y = ids.indices.map { i in 12 * Double(i).squareRoot() * sin(Double(i) * 2.399963) }
        if let me = index["dylan"] { x[me] = 0; y[me] = 0 }
        vx = [Double](repeating: 0, count: ids.count)
        vy = vx
    }

    /// True once it has settled.
    public var settled: Bool { heat < 0.004 }

    /// Runs the layout until it settles (or `limit` frames), for the first
    /// showing; meant for a background task.
    public func settle(limit: Int = 1500) {
        var frames = 0
        while !settled && frames < limit {
            step()
            frames += 1
        }
    }

    /// The grid cell a point falls in.
    private struct Cell: Hashable { let col: Int; let row: Int }

    /// One frame of movement. Does nothing once settled.
    public func step() {
        guard !settled else { return }
        let n = ids.count
        // Forces this frame; turned into movement below, divided by mass.
        var fx = [Double](repeating: 0, count: n)
        var fy = fx
        // Dots in the same or a neighbouring grid cell push apart, harder
        // up close; further ones are left alone, so a frame costs about n
        // rather than n².
        var grid: [Cell: [Int]] = [:]
        for i in 0..<n {
            grid[Cell(col: Int((x[i] / Self.reach).rounded(.down)), row: Int((y[i] / Self.reach).rounded(.down))), default: []].append(i)
        }
        for (cell, members) in grid {
            for dc in -1...1 {
                for dr in -1...1 {
                    guard let others = grid[Cell(col: cell.col + dc, row: cell.row + dr)] else { continue }
                    for i in members {
                        for j in others where j > i {
                            let dx = x[i] - x[j], dy = y[i] - y[j]
                            let d2 = max(dx * dx + dy * dy, 30)
                            guard d2 < Self.reach * Self.reach else { continue }
                            // Fades to nothing at the edge of reach, so dots
                            // don't pop as they cross from one cell to the next.
                            let edge = 1 - d2 / (Self.reach * Self.reach)
                            let push = 200 * heat / d2 * edge * edge
                            fx[i] += dx * push; fy[i] += dy * push
                            fx[j] -= dx * push; fy[j] -= dy * push
                        }
                    }
                }
            }
        }
        // Links pull towards their length.
        for (a, b) in edges {
            let dx = x[b] - x[a], dy = y[b] - y[a]
            let d = max((dx * dx + dy * dy).squareRoot(), 1)
            let pull = (d - Self.linkLength) / d * 0.3 * heat
            fx[a] += dx * pull; fy[a] += dy * pull
            fx[b] -= dx * pull; fy[b] -= dy * pull
        }
        for i in 0..<n {
            if i == anchor { x[i] = 0; y[i] = 0; vx[i] = 0; vy[i] = 0; continue }
            // A soft pull to the middle keeps loose dots near.
            fx[i] -= x[i] * 0.04 * heat
            fy[i] -= y[i] * 0.04 * heat
            // Heavier dots answer less; the speed itself is capped (not just
            // the step), so nothing builds momentum and bounces back and forth.
            vx[i] = (vx[i] + fx[i] / mass[i]) * 0.62
            vy[i] = (vy[i] + fy[i] / mass[i]) * 0.62
            let speed = (vx[i] * vx[i] + vy[i] * vy[i]).squareRoot()
            if speed > Self.maxMove { vx[i] *= Self.maxMove / speed; vy[i] *= Self.maxMove / speed }
            x[i] += vx[i]
            y[i] += vy[i]
        }
        heat *= 0.985
    }

    /// The dot nearest a point, within `radius`, or nil.
    public func nearest(x px: Double, y py: Double, within radius: Double) -> Int? {
        var best: Int?
        var bestD = radius * radius
        for i in ids.indices {
            let d = (x[i] - px) * (x[i] - px) + (y[i] - py) * (y[i] - py)
            if d <= bestD { bestD = d; best = i }
        }
        return best
    }

    /// The dots linked to dot `i`.
    public func neighbours(of i: Int) -> Set<Int> { neighbours[i] }

    /// The box around every dot: minX, minY, maxX, maxY.
    public var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        guard !ids.isEmpty else { return (0, 0, 0, 0) }
        return (x.min()!, y.min()!, x.max()!, y.max()!)
    }

    /// A dot's radius in web units: bigger the more Jarvis knows about it
    /// (its facts), from 3 for nothing known to 16 at most.
    public func radius(_ i: Int) -> Double { min(16, 3 + Double(facts[i]).squareRoot() * 1.9) }
}

extension JarvisClient {
    /// The whole web, or nil from a Jarvis that doesn't have one yet.
    public func memoryGraph() async throws -> MemoryGraph? {
        struct Answer: Decodable { let graph: MemoryGraph? }
        let data = try await send(request("api/jarvis/memory/graph"))
        return try JSONDecoder().decode(Answer.self, from: data).graph
    }

    /// The request for one bubble. Ids are Jarvis's own paths ("people/calla"),
    /// so the whole id is one percent-encoded path piece.
    public func memoryNodeRequest(_ id: String) -> URLRequest {
        var request = request("api/jarvis/memory/node")
        let piece = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id
        request.url = URL(string: (request.url?.absoluteString ?? "") + "/" + piece)
        return request
    }

    /// One bubble's facts, links and loops.
    public func memoryNode(_ id: String) async throws -> MemoryNode {
        struct Answer: Decodable { let node: MemoryNode }
        return try JSONDecoder().decode(Answer.self, from: try await send(memoryNodeRequest(id))).node
    }

    /// Jarvis forgets one fact.
    public func forgetFact(_ id: String) async throws {
        _ = try await send(request("api/jarvis/memory", method: "POST", json: ["op": "forget", "id": id]))
    }
}

/// How Jarvis sounds: GET/POST /api/jarvis/voice, sample WAVs.
public struct VoiceSettings: Decodable, Equatable, Sendable {
    public struct Option: Decodable, Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let accent: String
        public let gender: String
        /// "British · man".
        public var kind: String { (accent == "gb" ? "British" : "American") + " · " + (gender == "f" ? "woman" : "man") }
    }
    public struct Blend: Decodable, Equatable, Sendable {
        public let voice2: String
        public let mix: Double
    }
    public var voice: String
    /// 0.7 to 1.4, 1 is normal.
    public var speed: Double
    /// Kept as Jarvis has it; the app doesn't edit blends.
    public let blend: Blend?
    public let voices: [Option]

    /// The body a save sends.
    public var body: [String: Any] {
        var out: [String: Any] = ["voice": voice, "speed": speed]
        if let blend { out["blend"] = ["voice2": blend.voice2, "mix": blend.mix] }
        return out
    }

    /// The sample's query (?voice=&speed=&voice2=&mix=).
    public var sampleQuery: [String: String] {
        var out = ["voice": voice, "speed": String(speed)]
        if let blend { out["voice2"] = blend.voice2; out["mix"] = String(blend.mix) }
        return out
    }
}

extension JarvisClient {
    public func voiceSettings() async throws -> VoiceSettings {
        struct Answer: Decodable { let voice: VoiceSettings }
        return try JSONDecoder().decode(Answer.self, from: try await send(request("api/jarvis/voice"))).voice
    }

    public func saveVoice(_ settings: VoiceSettings) async throws {
        _ = try await send(request("api/jarvis/voice", method: "POST", json: settings.body))
    }

    /// A spoken sample as WAV bytes.
    public func voiceSample(_ settings: VoiceSettings) async throws -> Data {
        try await send(request("api/jarvis/voice/sample", query: settings.sampleQuery))
    }
}
