// The quiet line over a reply in Chat (Dylan, 2026-12-25: "smoother and more
// modern"): what Jarvis looked at before he wrote it, "Checked forecast,
// calendar". Made from the labels he sends while he looks ("Checking the
// forecast."). Only looking counts: a label for something he did ("Adding
// dinner") never reads as something he checked.
import Foundation

public enum CheckedLine {
    /// The ways his labels say he's looking at something; longer ones first,
    /// so "Looking up" isn't read as "Looking".
    private static let looking = [
        "looking through ", "looking into ", "looking for ", "looking up ", "looking at ", "going through ",
        "searching for ", "searching ", "checking on ", "checking ", "reading through ", "reading ",
        "finding ", "getting ", "fetching ", "opening ", "pulling up ", "reviewing ",
    ]
    /// Small words dropped from the front of what he looked at.
    private static let small = ["the ", "your ", "my ", "a ", "an "]
    /// Longer than this reads as a sentence, not a name.
    private static let longest = 32
    /// How many names are written out before "+2".
    private static let most = 3

    /// What one label looked at ("Checking the forecast." → "forecast"), or
    /// nil when it isn't about looking.
    static func thing(_ label: String) -> String? {
        var words = live(label)
        guard let verb = looking.first(where: { words.lowercased().hasPrefix($0) }) else { return nil }
        words = String(words.dropFirst(verb.count))
        while let word = small.first(where: { words.lowercased().hasPrefix($0) }) { words = String(words.dropFirst(word.count)) }
        return words.isEmpty || words.count > longest ? nil : words
    }

    /// The label while he's still looking, without its full stop.
    public static func live(_ label: String) -> String {
        label.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".…")))
    }

    /// "Checked forecast, calendar" for the labels so far, each once, in
    /// order; nil when he looked at nothing.
    public static func settled(_ labels: [String]) -> String? {
        var things: [String] = []
        for thing in labels.compactMap(thing) where !things.contains(where: { $0.lowercased() == thing.lowercased() }) {
            things.append(thing)
        }
        guard !things.isEmpty else { return nil }
        let more = things.count - most
        return "Checked " + things.prefix(most).joined(separator: ", ") + (more > 0 ? " +\(more)" : "")
    }
}
