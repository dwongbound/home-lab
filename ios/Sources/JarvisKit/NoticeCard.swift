// What Jarvis sends unasked (alerts, reminders) sits in a quiet card in
// Chat, so it doesn't run into his answers (Dylan, 2026-12-28: "many jarvis
// messages look sloppy"). Alerts right after each other share one card.
// Here: a message's title, its icon, and where it sits in its card.
import Foundation

public enum NoticeCard {
    /// Where one message sits in its card.
    public struct Place: Equatable, Sendable {
        /// The message above, or below, is in the same card.
        public var joinsAbove = false
        public var joinsBelow = false
        /// False when the title is already up on the card.
        public var showsTitle = true
        public init() {}
    }

    /// What `places` needs to know about one row of the chat.
    public struct Row {
        let model: String
        let text: String
        /// A day line is drawn above this row.
        let dayAbove: Bool
        public init(model: String?, text: String, dayAbove: Bool) {
            self.model = model ?? ""
            self.text = text
            self.dayAbove = dayAbove
        }
    }

    /// The card's title and the words under it. A short first line that ends
    /// in a colon ("Calendar clashes:") is the title; otherwise there's none
    /// and every word stays.
    public static func split(_ text: String) -> (title: String?, words: String) {
        guard let end = text.firstIndex(of: "\n") else { return (nil, text) }
        let first = text[..<end].trimmingCharacters(in: CharacterSet(charactersIn: " *#\r"))
        let words = text[end...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard first.hasSuffix(":"), first.count > 1, first.count <= 40, !words.isEmpty else { return (nil, text) }
        return (String(first.dropLast()), words)
    }

    /// The small icon beside the title.
    public static func symbol(model: String, title: String?) -> String {
        if title?.lowercased().contains("calendar") == true { return "calendar" }
        switch ModelWording.noticeWord(model) {
        case "Reminder": return "bell"
        case "Lookout": return "eye"
        case "Alert": return "exclamationmark.circle"
        case "Finished": return "checkmark.circle"
        default: return "sparkle"
        }
    }

    /// Where every row sits, in order. Two unasked messages from the same
    /// source share a card when nothing comes between them, not even a new day.
    public static func places(_ rows: [Row]) -> [Place] {
        var out = Array(repeating: Place(), count: rows.count)
        for i in rows.indices.dropFirst() {
            let above = rows[i - 1], row = rows[i]
            guard ModelWording.isNotice(row.model), row.model == above.model, !row.dayAbove else { continue }
            out[i - 1].joinsBelow = true
            out[i].joinsAbove = true
            let title = split(row.text).title
            out[i].showsTitle = title != nil && title != split(above.text).title
        }
        return out
    }
}
