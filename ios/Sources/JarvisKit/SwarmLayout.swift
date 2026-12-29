// Where the orb's swarm points sit and which are joined, the same every
// launch (Dylan, 2026-12-26: "1500 points. Ice blue. and swarm + orb",
// version C of /mnt/project-files/jarvis-orb/orb-mockup.html). Plain maths,
// kept here so it's tested; the app's Metal drawing (App/OrbSwarm.swift)
// uploads it once.
import Foundation

public enum SwarmLayout {
    /// One point: x, y, z on the unit ball (tilted toward the viewer like
    /// the old 60-point shell), a size factor (2.1 for the 7% big ones),
    /// a wobble phase, and its distance from the middle.
    public struct Point: Equatable, Sendable {
        public let x, y, z, size, phase, depth: Double
    }

    /// The mockup's golden spiral with repeatable random depths: 42% near
    /// the skin, the rest crowding toward a bright middle.
    public static func points(count: Int) -> [Point] {
        raw(count: count).map { p in
            let tilt = 0.45
            return Point(x: p.x, y: p.y * cos(tilt) - p.z * sin(tilt), z: p.y * sin(tilt) + p.z * cos(tilt), size: p.size, phase: p.phase, depth: p.depth)
        }
    }

    /// Each point joined to its two nearest, found by looking only in the
    /// neighbouring cells of a grid (the mockup's way). The swarm only ever
    /// turns as a whole, so who is next to whom never changes. Pairs are
    /// (smaller index, larger index), each once.
    public static func edges(count: Int) -> [(Int, Int)] {
        let points = raw(count: count)
        let cell = max(0.09, 2.6 / cbrt(Double(count)))
        struct Key: Hashable { let x, y, z: Int }
        func at(_ p: Point) -> Key { Key(x: Int(floor(p.x / cell)), y: Int(floor(p.y / cell)), z: Int(floor(p.z / cell))) }
        var grid: [Key: [Int]] = [:]
        for (i, p) in points.enumerated() { grid[at(p), default: []].append(i) }
        var seen = Set<Int>()
        var out: [(Int, Int)] = []
        for (i, p) in points.enumerated() {
            let home = at(p)
            var near: [(Double, Int)] = []
            for a in -1...1 { for b in -1...1 { for c in -1...1 {
                for j in grid[Key(x: home.x + a, y: home.y + b, z: home.z + c)] ?? [] where j != i {
                    let o = points[j]
                    near.append(((o.x - p.x) * (o.x - p.x) + (o.y - p.y) * (o.y - p.y) + (o.z - p.z) * (o.z - p.z), j))
                }
            } } }
            near.sort { $0.0 < $1.0 }
            for (_, j) in near.prefix(2) where seen.insert(min(i, j) * 4096 + max(i, j)).inserted {
                out.append((min(i, j), max(i, j)))
            }
        }
        return out
    }

    /// The points before the tilt, exactly as the mockup lays them out.
    private static func raw(count: Int) -> [Point] {
        var random = Mulberry(seed: 7)
        var out: [Point] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let y = 1 - Double(i) / Double(max(count - 1, 1)) * 2
            let ring = (1 - y * y).squareRoot()
            let angle = Double(i) * 2.39996
            let depth: Double
            if random.next() < 0.42 {
                depth = 0.86 + random.next() * 0.16
            } else {
                depth = pow(random.next(), 0.5) * 0.92 + 0.04
            }
            let size = random.next() < 0.07 ? 2.1 : 0.55 + random.next() * 0.7
            let phase = random.next() * 6.28
            out.append(Point(x: cos(angle) * ring * depth, y: y * depth, z: sin(angle) * ring * depth, size: size, phase: phase, depth: depth))
        }
        return out
    }
}

/// The mockup's repeatable random numbers (mulberry32), so the swarm here
/// is the one he picked.
public struct Mulberry {
    private var state: UInt32

    public init(seed: UInt32) { state = seed }

    /// The next number in 0..<1.
    public mutating func next() -> Double {
        state = state &+ 0x6D2B_79F5
        var t = (state ^ (state >> 15)) &* (1 | state)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4_294_967_296
    }
}
