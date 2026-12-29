// Points of interest for Instruments (the speed work, Dylan 2026-12-25:
// "using flamegraphs to measure bottlenecks and actually measure changes").
// Each is a mark on the Points of Interest track: launch, the Home snapshot
// fetched and drawn, tab changes, the chat history loaded and shown, the
// notices drawer, and a reply's bytes arriving versus its words drawn.
// Emitting costs next to nothing when nobody is recording, and nothing here
// changes what the app does.
import os

enum Signposts {
    static let poi = OSSignposter(subsystem: "com.dwongbound.jarvis", category: .pointsOfInterest)

    /// One mark at this moment.
    static func event(_ name: StaticString) { poi.emitEvent(name) }

    /// A timed stretch: begin returns the state end needs.
    static func begin(_ name: StaticString) -> OSSignpostIntervalState { poi.beginInterval(name) }
    static func end(_ name: StaticString, _ state: OSSignpostIntervalState) { poi.endInterval(name, state) }
}
