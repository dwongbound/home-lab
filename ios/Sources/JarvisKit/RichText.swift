// Jarvis's replies as rich text (Dylan, 2026-11-20: "can we also make the
// chat and the chaat from the talk tab support rich text"). The native twin
// of the home page's src/lib/markdown.ts: headings, paragraphs, bullet and
// numbered lists, pipe tables, dividers, fenced code and, inline, bold,
// italic, code and links. No HTML is ever read as markup. Keep the two in
// step; the page's unit tests are ported in RichTextTests.
import Foundation

public enum RichText {
    /// One piece of a line: plain words, or words with one style on them.
    public enum Span: Equatable, Sendable {
        case text(String)
        case bold(String)
        case italic(String)
        case code(String)
        case link(String, href: String)
    }

    /// One line of a list. `level` 0 is the outer list, 1 the list inside
    /// one of its items, and so on; `number` is nil for a bullet.
    public struct ListItem: Equatable, Sendable {
        public let level: Int
        public let number: Int?
        public let spans: [Span]
    }

    /// One block of a reply.
    public enum Block: Equatable, Sendable {
        case heading(level: Int, spans: [Span])
        case paragraph([Span])
        case list([ListItem])
        case table(header: [[Span]], rows: [[[Span]]])
        case rule
        case code(String)
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }
    nonisolated(unsafe) private static let heading = regex(#"^(#{1,3})\s+(.*)$"#)
    nonisolated(unsafe) private static let bullet = regex(#"^(\s*)[-*•]\s+(.*)$"#)
    nonisolated(unsafe) private static let numbered = regex(#"^(\s*)(\d{1,9})[.)]\s+(.*)$"#)
    nonisolated(unsafe) private static let rule = regex(#"^\s*(-{3,}|\*{3,}|_{3,})\s*$"#)
    nonisolated(unsafe) private static let fence = regex(#"^\s*```"#)
    nonisolated(unsafe) private static let tableRow = regex(#"^\s*\|.*\|\s*$"#)
    nonisolated(unsafe) private static let tableDivider = regex(#"^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$"#)
    nonisolated(unsafe) private static let inline = regex(#"(\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`|\[([^\]]+)\]\((https?://[^\s)]+)\)|(?<![\w*])\*([^*\n]+)\*(?![\w*])|(?<![\w_])_([^_\n]+)_(?![\w_]))"#)

    private static func test(_ re: NSRegularExpression, _ line: String) -> Bool {
        re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    /// The capture groups of a whole-line match, or nil.
    private static func groups(_ re: NSRegularExpression, _ line: String) -> [String?]? {
        guard let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: line).map { String(line[$0]) } }
    }

    /// Reads a whole reply into blocks. Plain text comes back as paragraphs, line breaks kept.
    public static func parse(_ text: String) -> [Block] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [Block] = []
        var paragraph: [String] = []

        func flush() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(spans(paragraph.joined(separator: "\n"))))
            paragraph = []
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            if test(fence, line) {
                flush()
                var code: [String] = []
                i += 1
                while i < lines.count && !test(fence, lines[i]) { code.append(lines[i]); i += 1 }
                blocks.append(.code(code.joined(separator: "\n")))
                i += 1
                continue
            }
            if line.trimmingCharacters(in: .whitespaces).isEmpty { flush(); i += 1; continue }
            if test(rule, line) { flush(); blocks.append(.rule); i += 1; continue }
            if let g = groups(heading, line), let marks = g[1], let words = g[2] {
                flush()
                blocks.append(.heading(level: marks.count, spans: spans(words.trimmingCharacters(in: .whitespaces))))
                i += 1
                continue
            }
            if test(tableRow, line), i + 1 < lines.count, test(tableDivider, lines[i + 1]) {
                flush()
                let header = splitRow(line)
                var rows: [[[Span]]] = []
                i += 2
                while i < lines.count && test(tableRow, lines[i]) { rows.append(splitRow(lines[i])); i += 1 }
                blocks.append(.table(header: header, rows: rows))
                continue
            }
            if let first = listLine(line) {
                flush()
                let (items, used) = list(from: lines[i...], first: first)
                blocks.append(.list(items))
                i += used
                continue
            }
            paragraph.append(line)
            i += 1
        }
        flush()
        return blocks
    }

    /// A list line as written: how far in it starts, its number (nil for a
    /// bullet) and its words. Nil when the line isn't one.
    private static func listLine(_ line: String) -> (indent: Int, number: Int?, words: String)? {
        func width(_ space: String) -> Int { space.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } }
        if let g = groups(bullet, line), let space = g[1], let words = g[2] {
            return (width(space), nil, words)
        }
        if let g = groups(numbered, line), let space = g[1], let number = g[2], let words = g[3] {
            return (width(space), Int(number), words)
        }
        return nil
    }

    /// The list starting at `first`, and how many lines it took. A line two
    /// or more spaces further in than the one above opens a list inside it.
    /// Numbers count on from the first one written at their level, so a list
    /// written "1. 1. 1." still reads 1, 2, 3, and one that carries on after
    /// a paragraph keeps its place. At the outer level, bullets after
    /// numbers (or the other way round) start a new list.
    private static func list(from lines: ArraySlice<String>, first: (indent: Int, number: Int?, words: String)) -> ([ListItem], Int) {
        var items: [ListItem] = []
        // The open levels: how far in each starts, and its last number.
        var open: [(indent: Int, number: Int?)] = []
        for line in lines {
            guard let next = listLine(line) else { break }
            while open.count > 1, let last = open.last, next.indent < last.indent { open.removeLast() }
            let deeper = open.last.map { next.indent >= $0.indent + 2 } ?? true
            if deeper {
                open.append((next.indent, next.number))
            } else {
                if open.count == 1, (next.number == nil) != (first.number == nil) { break }
                let before = open[open.count - 1].number
                let number = next.number.map { written in before.map { $0 + 1 } ?? written }
                open[open.count - 1].number = number
            }
            items.append(ListItem(level: open.count - 1, number: open[open.count - 1].number,
                                  spans: spans(next.words.trimmingCharacters(in: .whitespaces))))
        }
        return (items, items.count)
    }

    /// The cells of one "| a | b |" table line.
    private static func splitRow(_ line: String) -> [[Span]] {
        var inner = line.trimmingCharacters(in: .whitespaces)
        if inner.hasPrefix("|") { inner.removeFirst() }
        if inner.hasSuffix("|") { inner.removeLast() }
        return inner.split(separator: "|", omittingEmptySubsequences: false).map { spans($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// Reads bold, italic, code and links out of one run of text.
    public static func spans(_ text: String) -> [Span] {
        var out: [Span] = []
        let ns = text as NSString
        var last = 0
        for m in inline.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last { out.append(.text(ns.substring(with: NSRange(location: last, length: m.range.location - last)))) }
            func g(_ n: Int) -> String? { m.range(at: n).location == NSNotFound ? nil : ns.substring(with: m.range(at: n)) }
            if let bold = g(2) ?? g(3) { out.append(.bold(bold)) }
            else if let code = g(4) { out.append(.code(code)) }
            else if let label = g(5), let href = g(6) { out.append(.link(label, href: href)) }
            else { out.append(.italic(g(7) ?? g(8) ?? "")) }
            last = m.range.location + m.range.length
        }
        if last < ns.length { out.append(.text(ns.substring(from: last))) }
        // Bare web addresses in the plain words become links too (Dylan,
        // 2026-11-25: "links should be clickable in chat on the app").
        return out.flatMap { span -> [Span] in
            guard case .text(let words) = span else { return [span] }
            return autolinked(words)
        }
    }

    /// True for a paragraph whose first line is all bold with words under it
    /// ("**Salmon poke bowl**", then its numbers): the first line reads as a
    /// title and the rest is drawn quieter.
    public static func isTitled(_ spans: [Span]) -> Bool {
        guard spans.count > 1, case .bold = spans[0], case .text(let next) = spans[1] else { return false }
        return next.hasPrefix("\n")
    }

    /// The words without their bold, italic, code and link marks, for places
    /// that can't draw them (Siri).
    public static func plain(_ text: String) -> String {
        spans(text).map { span in
            switch span {
            case .text(let words), .bold(let words), .italic(let words), .code(let words), .link(let words, _): return words
            }
        }.joined()
    }

    /// Plain words with every bare "https://…" address as a link.
    static func autolinked(_ words: String) -> [Span] {
        var out: [Span] = []
        var last = words.startIndex
        for range in bareLinks(in: words) {
            if range.lowerBound > last { out.append(.text(String(words[last..<range.lowerBound]))) }
            let address = String(words[range])
            out.append(.link(address, href: address))
            last = range.upperBound
        }
        if last < words.endIndex { out.append(.text(String(words[last...]))) }
        return out.isEmpty ? [.text(words)] : out
    }

    nonisolated(unsafe) private static let bare = regex(#"https?://[^\s<>"'`]+"#)

    /// Where the bare web addresses are in some words. Punctuation that ends
    /// a sentence is left out ("see https://x.com." links x.com), and so is
    /// a closing bracket the address didn't open.
    public static func bareLinks(in words: String) -> [Range<String.Index>] {
        let ns = words as NSString
        var out: [Range<String.Index>] = []
        for m in bare.matches(in: words, range: NSRange(location: 0, length: ns.length)) {
            guard var range = Range(m.range, in: words) else { continue }
            while range.upperBound > range.lowerBound {
                let last = words[words.index(before: range.upperBound)]
                let candidate = words[range]
                let unopened = (last == ")" && !candidate.contains("(")) || (last == "]" && !candidate.contains("["))
                if ".,;:!?*_".contains(last) || unopened {
                    range = range.lowerBound..<words.index(before: range.upperBound)
                } else {
                    break
                }
            }
            // Just the scheme left ("https://"): not an address.
            if words[range].hasSuffix("//") { continue }
            out.append(range)
        }
        return out
    }
}
