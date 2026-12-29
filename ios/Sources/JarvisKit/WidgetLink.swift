import Foundation

/// Where a tapped Home Screen widget takes the app (Dylan, 2026-12-08: "i
/// want iphone widgets to open the page of what they're referring to ie
/// sleep should open the full screen sleep info"). Each widget sends
/// `jarvis://<screen>`; the app opens that screen over Home.
public enum WidgetLink: String, Equatable, Sendable {
    /// The notices list (the orb and Jarvis widgets).
    case notices
    /// Home itself (the Today widget's agenda lives there).
    case today
    case sleep
    case diet
    /// The Home drawer with every device.
    case home
    /// The PC breakdown drawer.
    case system
    case claude
    case activity

    /// The screen a `jarvis://` link names; nil for any other link.
    public static func from(_ url: URL) -> WidgetLink? {
        guard url.scheme == "jarvis", let host = url.host?.lowercased() else { return nil }
        return WidgetLink(rawValue: host)
    }
}
