import Foundation

/// Which addresses the app hands to the system; a locked child's profile hands none, so no link leads out of the app.
public enum LinkPolicy {
    public static let schemes: Set<String> = ["http", "https", "mailto"]

    public static func opens(_ url: URL, locked: Bool) -> Bool {
        guard !locked, let scheme = url.scheme?.lowercased() else { return false }
        return schemes.contains(scheme)
    }

    /// A web page named by a feed or a station: only http and https, with a host.
    public static func webPage(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host()?.isEmpty == false else { return nil }
        return url
    }
}
