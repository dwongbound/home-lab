// Jarvis's replies drawn as rich text, in Chat and on Talk (Dylan,
// 2026-11-20: "make the chat and the chaat from the talk tab support rich
// text"), the way the home page's Markdown component draws them: headings,
// lists, bold, italic, code, links, code blocks, dividers and tables. Parsed
// by JarvisKit RichText, once per text (cached), never on a redraw; a reply
// still streaming is parsed afresh as it grows, and half-written markup just
// reads as plain words until it closes. Links to Jarvis's reports open in
// the app's reader and web links in an in-app Safari view (the openURL
// handler in RootView). Bare addresses link too.
import SwiftUI
import JarvisKit

/// Parsed replies, kept so scrolling past a bubble again doesn't parse it again.
final class RichTextCache: @unchecked Sendable {
    static let shared = RichTextCache()
    private let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 400
        return c
    }()
    private final class Box { let blocks: [RichText.Block]; init(_ b: [RichText.Block]) { blocks = b } }

    /// `keep`: false for a reply still streaming. Each partial version
    /// is parsed once and dropped, so it can't push finished replies out
    /// of the cache (they were parsed again on scrolling back; speed pass,
    /// 2026-12-25).
    func blocks(_ text: String, keep: Bool = true) -> [RichText.Block] {
        if let hit = cache.object(forKey: text as NSString) { return hit.blocks }
        #if DEBUG
        PerfCount.bump("markdown")
        #endif
        let blocks = RichText.parse(text)
        if keep { cache.setObject(Box(blocks), forKey: text as NSString) }
        return blocks
    }
}

struct RichTextView: View {
    let text: String
    /// False while the text is still growing (not kept in the cache).
    var settled = true
    /// New words fade in as they arrive (Chat's streaming reply).
    var fading = false

    var body: some View {
        let blocks = RichTextCache.shared.blocks(text, keep: settled)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                // Only the block that's still growing is drawn again.
                RichBlockView(block: block, fading: fading).equatable()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        // Links in the app's blue.
        .tint(Theme.glacier)
    }

    /// One line's spans as styled text.
    static func attributed(_ spans: [RichText.Span]) -> AttributedString {
        var out = AttributedString()
        for span in spans {
            switch span {
            case .text(let words):
                out += AttributedString(words)
            case .bold(let words):
                var piece = AttributedString(words)
                piece.inlinePresentationIntent = .stronglyEmphasized
                out += piece
            case .italic(let words):
                var piece = AttributedString(words)
                piece.inlinePresentationIntent = .emphasized
                out += piece
            case .code(let words):
                var piece = AttributedString(words)
                piece.inlinePresentationIntent = .code
                out += piece
            case .link(let words, let href):
                var piece = AttributedString(words)
                piece.link = URL(string: href)
                // Underlined, so a link reads as one without colour alone.
                piece.underlineStyle = .single
                out += piece
            }
        }
        return out
    }
}

private struct RichBlockView: View, Equatable {
    let block: RichText.Block
    let fading: Bool

    var body: some View {
        switch block {
        case .heading(let level, let spans):
            SpansText(spans: spans, fading: fading)
                .font(level == 1 ? .title3.weight(.bold) : level == 2 ? .headline : .subheadline.weight(.semibold))
                .padding(.top, 2)
        case .paragraph(let spans):
            SpansText(spans: spans, fading: fading)
        case .list(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(marker(item))
                            .foregroundStyle(Theme.frostDim)
                            .monospacedDigit()
                        SpansText(spans: item.spans, fading: fading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    // A list inside a list steps in, up to three deep.
                    .padding(.leading, CGFloat(min(item.level, 3)) * 18)
                }
            }
        case .table(let header, let rows):
            // Wider than the bubble: it scrolls sideways inside it.
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                            Text(RichTextView.attributed(cell)).fontWeight(.semibold).fixedSize()
                        }
                    }
                    Divider().overlay(Theme.glassEdge)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(RichTextView.attributed(cell)).fixedSize()
                            }
                        }
                    }
                }
                .font(.subheadline)
                .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        case .rule:
            Rectangle().fill(Theme.glassEdge).frame(height: 1).padding(.vertical, 2)
        case .code(let code):
            CodeBlock(code: code)
        }
    }

    /// "2." for a numbered line, a dot for the outer bullets, a ring inside.
    private func marker(_ item: RichText.ListItem) -> String {
        if let number = item.number { return "\(number)." }
        return item.level == 0 ? "•" : "◦"
    }
}

/// A code block, scrolling sideways when it's wide, with its own Copy.
private struct CodeBlock: View {
    let code: String

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .lineSpacing(2)
                    .fixedSize()
                    .padding(.leading, 12)
                    .padding(.vertical, 13)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            CopyButton(text: code, label: "Copy code")
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.25)))
    }
}

/// Copies some text; its icon is a tick for a moment afterwards.
struct CopyButton: View {
    let text: String
    let label: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            Haptics.play(.keep)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.4))
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 15))
                .foregroundStyle(copied ? Theme.moss : Theme.frostDim)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copied" : label)
    }
}

/// One run of styled words; while a reply streams, new ones fade in.
private struct SpansText: View {
    let spans: [RichText.Span]
    let fading: Bool

    var body: some View {
        let words = RichTextView.attributed(spans)
        if fading, #available(iOS 18.0, *) {
            Text(words).modifier(FadeIn(length: words.characters.count))
        } else {
            Text(words)
        }
    }
}

/// Fades words in as the text grows (Dylan, 2026-12-25: "smoother and more
/// modern"; replies used to appear in chunks). Opacity only, and only the
/// drawing changes: the text is laid out once per change, never per frame.
/// Each batch's characters are given start times at a steady pace, so the
/// words come in as an even run; a SwiftUI animation retargeted every batch
/// sped up and slowed down each time, which read as pulses (2026-12-26).
@available(iOS 18.0, *)
private struct FadeIn: ViewModifier {
    let length: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pace = FadePace()
    /// The clock only runs while some character is still fading in.
    @State private var moving = false

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            TimelineView(.animation(paused: !moving)) { timeline in
                content.textRenderer(FadeInRenderer(pace: pace, now: timeline.date.timeIntervalSinceReferenceDate))
            }
            .onAppear { reveal() }
            .onChange(of: length) { reveal() }
        }
    }

    /// Schedules the new characters, then stops the clock once they're all in.
    private func reveal() {
        let now = Date.timeIntervalSinceReferenceDate
        pace.add(upTo: length, now: now)
        moving = true
        let end = pace.endsAt
        Task {
            try? await Task.sleep(for: .seconds(end - now + 0.05))
            if pace.endsAt <= Date.timeIntervalSinceReferenceDate { moving = false }
        }
    }
}

/// When each character starts fading in. A batch's characters start one
/// after another, spread so the batch is under way within `catchUp`
/// seconds, never sooner than the batch before it finishes starting, and
/// never before they arrived, so nothing pops in.
struct FadePace {
    static let catchUp = 0.2
    /// How long one character takes to go from clear to solid.
    static let fade = 0.15

    struct Run: Equatable { var from: Int; var to: Int; var start: Double; var step: Double }
    /// Characters before this are solid.
    private(set) var solid = 0
    private(set) var runs: [Run] = []
    private(set) var length = 0

    var endsAt: Double {
        guard let last = runs.last else { return 0 }
        return last.start + Double(last.to - last.from - 1) * last.step + Self.fade
    }

    mutating func add(upTo newLength: Int, now: Double) {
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
        let step = max(0, now + Self.catchUp - start) / Double(count)
        // Already behind: keep the speed it had rather than rushing.
        let kept = runs.last?.step ?? step
        runs.append(Run(from: length, to: newLength, start: start, step: step > 0 ? step : kept))
        length = newLength
    }

    /// 0 to 1 for the character at `index`.
    func opacity(_ index: Int, at now: Double) -> Double {
        if index < solid { return 1 }
        for run in runs where index < run.to {
            guard index >= run.from else { return 1 }
            return min(1, max(0, (now - run.start - Double(index - run.from) * run.step) / Self.fade))
        }
        return 0
    }
}

/// Draws each character at its own opacity; lines that are all in are drawn whole.
@available(iOS 18.0, *)
private struct FadeInRenderer: TextRenderer {
    var pace: FadePace
    var now: Double

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var index = 0
        for line in layout {
            let count = line.reduce(0) { $0 + $1.count }
            if count == 0 || pace.opacity(index + count - 1, at: now) >= 1 {
                context.draw(line)
                index += count
                continue
            }
            for run in line {
                for glyph in run {
                    let opacity = pace.opacity(index, at: now)
                    index += 1
                    guard opacity > 0 else { continue }
                    var faded = context
                    faded.opacity = opacity
                    faded.draw(glyph)
                }
            }
        }
    }
}
