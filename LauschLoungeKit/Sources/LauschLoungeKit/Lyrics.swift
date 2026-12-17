import Foundation

public extension Transcript {
    /// LRC lyrics: lines with one or more [mm:ss.xx] stamps; tags such as [ar:] and [offset:] are read or left out.
    static func lrc(_ text: String) -> Transcript {
        var offset = 0.0
        var cues: [Cue] = []
        var untimed: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            var line = Substring(raw.trimmingCharacters(in: .whitespaces))
            var stamps: [Double] = []
            while line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let tag = line[line.index(after: line.startIndex)..<close]
                if let seconds = clock(String(tag)) {
                    stamps.append(seconds)
                } else if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
                line = line[line.index(after: close)...]
            }
            let words = line.trimmingCharacters(in: .whitespaces)
            if stamps.isEmpty {
                if !words.isEmpty, !raw.hasPrefix("[") { untimed.append(words) }
            } else {
                for stamp in stamps { cues.append(Cue(start: stamp, end: nil, speaker: nil, text: words)) }
            }
        }
        guard !cues.isEmpty else { return Transcript(cues: untimed.map { Cue(start: nil, end: nil, speaker: nil, text: $0) }) }
        // The offset moves the words earlier when positive, as players read it.
        cues = cues.map { Cue(start: max(0, ($0.start ?? 0) - offset), end: nil, speaker: nil, text: $0.text) }
            .sorted { ($0.start ?? 0) < ($1.start ?? 0) }
        // An empty stamped line ends the words before it; it stays out of the list.
        return Transcript(cues: cues.filter { !$0.text.isEmpty })
    }

    /// Plain lyrics, one line each.
    static func lines(_ text: String) -> Transcript {
        Transcript(cues: text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { Cue(start: nil, end: nil, speaker: nil, text: $0) })
    }
}

/// Song words from LRCLIB, a free, open collection; asked only when the person opens the words of a song.
public enum LRCLib {
    public static func request(artist: String, title: String, album: String?, duration: Double?) -> URLRequest? {
        guard var parts = URLComponents(string: "https://lrclib.net/api/get") else { return nil }
        var query = [URLQueryItem(name: "artist_name", value: artist), URLQueryItem(name: "track_name", value: title)]
        if let album, !album.isEmpty { query.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration, duration > 0 { query.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        parts.queryItems = query
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("LauschLounge/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Synced words when there are any; an instrumental gives an empty transcript, nothing found gives nil.
    public static func parse(_ data: Data) -> Transcript? {
        struct Answer: Decodable { let instrumental: Bool?; let plainLyrics: String?; let syncedLyrics: String? }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        if answer.instrumental == true { return Transcript(cues: []) }
        if let synced = answer.syncedLyrics, !synced.isEmpty { return Transcript.lrc(synced) }
        if let plain = answer.plainLyrics, !plain.isEmpty { return Transcript.lines(plain) }
        return nil
    }

    public static func lyrics(artist: String, title: String, album: String?, duration: Double?, session: URLSession = .shared) async -> Transcript? {
        guard let request = request(artist: artist, title: title, album: album, duration: duration),
              let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }
}

public extension Plex {
    /// The lyrics stream of a track in the metadata, as Plex lists it with includeLyrics.
    static func lyricsKey(from data: Data) -> (key: String, format: String)? {
        struct Answer: Decodable {
            struct Container: Decodable { let Metadata: [Item]? }
            struct Item: Decodable { let Media: [Media]? }
            struct Media: Decodable { let Part: [Part]? }
            struct Part: Decodable { let Stream: [Stream]? }
            struct Stream: Decodable { let streamType: Int?; let key: String?; let format: String?; let codec: String? }
            let MediaContainer: Container
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        let streams = (answer.MediaContainer.Metadata ?? []).flatMap { $0.Media ?? [] }.flatMap { $0.Part ?? [] }.flatMap { $0.Stream ?? [] }
        let lyrics = streams.filter { $0.streamType == 4 && $0.key != nil }
        guard let best = lyrics.first(where: { ($0.format ?? $0.codec) == "lrc" }) ?? lyrics.first, let key = best.key else { return nil }
        return (key, (best.format ?? best.codec ?? "txt").lowercased())
    }
}

public extension PlexMusicClient {
    /// The words of a track as Plex has them, from its lyrics provider or a file beside the track; nil when there are none.
    func lyrics(ratingKey: String) async throws -> Transcript? {
        let metadata = try await load("/library/metadata/\(ratingKey)", ["includeLyrics": "1"])
        guard let stream = Plex.lyricsKey(from: metadata), var request = request(stream.key, [:]) else { return nil }
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let text = String(decoding: try await send(request), as: UTF8.self)
        let words = stream.format == "lrc" ? Transcript.lrc(text) : Transcript.lines(text)
        return words.cues.isEmpty ? nil : words
    }
}
