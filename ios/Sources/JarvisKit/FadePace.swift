// The pace at which a streamed reply's words fade in (App/RichTextView.swift
// draws it). Pure, so it's tested without a screen.
import Foundation

/// When each character starts fading in. A batch's characters start one
/// after another, spread so the batch is under way within `catchUp`
/// seconds, never sooner than the batch before it finishes starting, and
/// never before they arrived, so nothing pops in.
public struct FadePace: Equatable, Sendable {
    public static let catchUp = 0.2
    /// How long one character takes to go from clear to solid.
    public static let fade = 0.15

    struct Run: Equatable, Sendable { var from: Int; var to: Int; var start: Double; var step: Double }
    /// Characters before this are solid.
    private(set) var solid = 0
    private(set) var runs: [Run] = []
    private(set) var length = 0

    public init() {}

    /// When the last character is solid; 0 before there are any.
    public var endsAt: Double {
        guard let last = runs.last else { return 0 }
        return last.start + Double(last.to - last.from - 1) * last.step + Self.fade
    }

    /// Gives the characters up to `newLength` their start times.
    public mutating func add(upTo newLength: Int, now: Double) {
        // Runs that are all in are folded into `solid`.
        while let first = runs.first, first.start + Double(first.to - first.from - 1) * first.step + Self.fade <= now {
            solid = first.to
            runs.removeFirst()
        }
        if runs.isEmpty { solid = length }
        guard newLength > length else { return }
        let count = newLength - length
        let previousEnd = runs.last.map { $0.start + Double($0.to - $0.from) * $0.step } ?? now
        let start = max(now, previousEnd)
        // No time left before `catchUp` (two batches at the same moment):
        // this one gets its own.
        let room = now + Self.catchUp - start
        let step = (room > 0 ? room : Self.catchUp) / Double(count)
        runs.append(Run(from: length, to: newLength, start: start, step: step))
        length = newLength
    }

    /// 0 to 1 for the character at `index`.
    public func opacity(_ index: Int, at now: Double) -> Double {
        if index < solid { return 1 }
        for run in runs where index < run.to {
            guard index >= run.from else { return 1 }
            return min(1, max(0, (now - run.start - Double(index - run.from) * run.step) / Self.fade))
        }
        return 0
    }
}
