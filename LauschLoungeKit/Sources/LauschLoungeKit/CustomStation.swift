import Foundation
import CryptoKit

/// A station the listener added by its stream address, outside the radio directory.
public enum CustomStation {
    public static let uriPrefix = "radio://custom/"

    public static func item(name: String, stream: URL) -> MediaItem {
        let id = SHA256.hash(data: Data(stream.absoluteString.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return MediaItem(
            itemId: id, provider: RadioBrowser.provider, name: trimmed.isEmpty ? stream.host() ?? stream.absoluteString : trimmed,
            uri: uriPrefix + id, mediaType: .radio,
            providerMappings: [ProviderMapping(itemId: id, providerDomain: RadioBrowser.provider, providerInstance: "custom", url: stream.absoluteString)]
        )
    }

    public static func isCustom(_ item: MediaItem) -> Bool { item.uri.hasPrefix(uriPrefix) }

    /// Playlist files name the stream inside; HLS is a stream the player opens itself.
    public static func isPlaylist(_ url: URL, contentType: String?) -> Bool {
        let type = contentType?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        if ["audio/x-scpls", "audio/scpls", "audio/x-mpegurl", "audio/mpegurl"].contains(type) { return true }
        return ["pls", "m3u"].contains(url.pathExtension.lowercased())
    }

    /// The first address in a .pls or .m3u file.
    public static func firstStream(inPlaylist text: String) -> URL? {
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("file"), let equals = line.firstIndex(of: "=") {
                line = String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            }
            guard !line.hasPrefix("#"), let url = URL(string: line), let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https", url.host() != nil else { continue }
            return url
        }
        return nil
    }
}
