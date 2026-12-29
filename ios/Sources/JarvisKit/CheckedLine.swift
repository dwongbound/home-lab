// The quiet line over a reply in Chat (Dylan, 2026-12-25: "smoother and more
// modern"): what Jarvis looked at before he wrote it, "Checked calendar,
// forecast". Made from the kind he sends with each lookup, never from its
// label: labels are free text and can hold names, places or search words, so
// they only show while he's looking.
import Foundation

public enum CheckedLine {
    /// The word for each kind of lookup. A kind that isn't here (an action
    /// such as "code", or one newer than this build) adds nothing.
    private static let words: [String: String] = [
        "web": "web", "page": "web",
        "calendar": "calendar",
        "email": "email", "read_email": "email",
        "weather": "forecast",
        "drive": "traffic",
        "preflight": "aviation weather",
        "lookout": "what's ahead",
        "money": "accounts",
        "meals": "meals",
        "vff": "flying club",
        "tapworship": "TapWorship",
        "files": "files",
        "fantasy": "fantasy team",
        "other": "an app",
    ]

    /// "Checked calendar, forecast" for the lookups so far, each word once,
    /// in order; nil when there's nothing to say. The web or files alone are
    /// searched, not checked.
    public static func settled(_ kinds: [String]) -> String? {
        var things: [String] = []
        for word in kinds.compactMap({ words[$0] }) where !things.contains(word) { things.append(word) }
        if things.isEmpty { return nil }
        if things == ["web"] { return "Searched the web" }
        if things == ["files"] { return "Searched files" }
        return "Checked " + things.joined(separator: ", ")
    }

    /// A label while he's still looking, without its full stop.
    public static func live(_ label: String) -> String {
        label.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".…")))
    }
}
