import Foundation

/// Where an episode's transcript lies and in which format.
public struct TranscriptLink: Codable, Sendable, Hashable {
    public var url: URL
    public var type: String

    public init(url: URL, type: String) {
        self.url = url
        self.type = type.lowercased()
    }

    /// Timed formats first, so the text can follow the playback.
    var rank: Int {
        switch type {
        case "text/vtt": 4
        case "application/json": 3
        case "application/x-subrip", "application/srt", "text/srt": 2
        case "text/html": 1
        default: 0
        }
    }
}

/// An episode's words, in passages with their time where the file gives one.
public struct Transcript: Sendable, Equatable {
    public struct Cue: Sendable, Equatable, Identifiable {
        public var start: Double?
        public var end: Double?
        public var speaker: String?
        public var text: String

        public var id: String { "\(start ?? -1)|\(text.prefix(24))" }

        /// The speaker as worth showing; numbered placeholders such as "Speaker 0" tell nothing.
        public var shownSpeaker: String? {
            guard let speaker, !speaker.isEmpty, !Transcript.isPlaceholder(speaker) else { return nil }
            return speaker
        }
    }

    public var cues: [Cue]

    public var isTimed: Bool { cues.contains { $0.start != nil } }

    /// The passage being spoken at a time.
    public func cue(at seconds: Double) -> Cue? {
        cues.last { ($0.start ?? .infinity) <= seconds }
    }

    /// The times of the audio that plays, when ads were inserted after the transcript was made.
    public func shifted(_ shifts: [TimeShift]) -> Transcript {
        guard !shifts.isEmpty else { return self }
        // A passage often starts a moment before the chapter mark it belongs to.
        func moved(_ time: Double?) -> Double? {
            time.map { time in time + (shifts.last { $0.from <= time + ChapterMerge.tolerance }?.by ?? 0) }
        }
        return Transcript(cues: cues.map { Cue(start: moved($0.start), end: moved($0.end), speaker: $0.speaker, text: $0.text) })
    }

    public static func parse(_ data: Data, type: String) -> Transcript {
        let text = String(decoding: data, as: UTF8.self)
        switch type.lowercased() {
        case "text/vtt", "application/x-subrip", "application/srt", "text/srt": return timed(text)
        case "application/json": return json(data) ?? plain(text)
        case "text/html": return plain(text.plainText)
        default:
            return text.contains("-->") ? timed(text) : plain(text)
        }
    }

    // MARK: Formats

    static func isPlaceholder(_ label: String) -> Bool {
        label.range(of: #"^((speaker|sprecher(in)?|track|spk|voice|s)[ _-]*\d+|unknown( speaker)?)$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Some services write the placeholder before the words instead of naming the speaker.
    static func leadingPlaceholder(_ text: String) -> (speaker: String, text: String)? {
        guard let colon = text.firstIndex(of: ":"), text.distance(from: text.startIndex, to: colon) <= 16 else { return nil }
        let label = String(text[..<colon]).trimmingCharacters(in: .whitespaces)
        guard isPlaceholder(label) else { return nil }
        return (label, String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }

    /// WebVTT and SubRip share the timing line; VTT names speakers as <v Name>.
    static func timed(_ text: String) -> Transcript {
        var cues: [Cue] = []
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let timing = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let ends = lines[timing].components(separatedBy: "-->")
            guard ends.count == 2, let start = clock(ends[0]) else { continue }
            let end = clock(ends[1].split(separator: " ").first.map(String.init) ?? "")
            var words = lines[(timing + 1)...].joined(separator: " ")
            var speaker: String?
            if let open = words.range(of: "<v "), let close = words.range(of: ">", range: open.upperBound..<words.endIndex) {
                speaker = String(words[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            words = words.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if let lead = leadingPlaceholder(words) {
                speaker = speaker ?? lead.speaker
                words = lead.text
            }
            guard !words.isEmpty else { continue }
            cues.append(Cue(start: start, end: end, speaker: speaker, text: words))
        }
        return Transcript(cues: merged(cues))
    }

    /// The Podcasting 2.0 JSON: segments with startTime, endTime, body and speaker; some hosts send a bare list with start, end and text.
    static func json(_ data: Data) -> Transcript? {
        struct Segment: Decodable {
            let start: Double?, end: Double?, body: String?, speaker: String?
            enum Keys: String, CodingKey { case startTime, endTime, body, speaker, start, end, text }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                start = try c.decodeIfPresent(Double.self, forKey: .startTime) ?? c.decodeIfPresent(Double.self, forKey: .start)
                end = try c.decodeIfPresent(Double.self, forKey: .endTime) ?? c.decodeIfPresent(Double.self, forKey: .end)
                body = try c.decodeIfPresent(String.self, forKey: .body) ?? c.decodeIfPresent(String.self, forKey: .text)
                speaker = try c.decodeIfPresent(String.self, forKey: .speaker)
            }
        }
        struct File: Decodable { let segments: [Segment] }
        let decoder = JSONDecoder()
        guard let segments = (try? decoder.decode(File.self, from: data).segments) ?? (try? decoder.decode([Segment].self, from: data)) else { return nil }
        let cues = segments.compactMap { segment -> Cue? in
            guard var body = segment.body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty else { return nil }
            var speaker = segment.speaker
            if let lead = leadingPlaceholder(body) {
                speaker = speaker ?? lead.speaker
                body = lead.text
            }
            guard !body.isEmpty else { return nil }
            return Cue(start: segment.start, end: segment.end, speaker: speaker, text: body)
        }
        return Transcript(cues: merged(cues))
    }

    static func plain(_ text: String) -> Transcript {
        let paragraphs = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
            .map { $0.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return Transcript(cues: paragraphs.map { paragraph in
            let lead = leadingPlaceholder(paragraph)
            return Cue(start: nil, end: nil, speaker: lead?.speaker, text: lead?.text ?? paragraph)
        })
    }

    /// Word-by-word files become readable passages: one speaker's words join until a sentence ends after some length.
    static func merged(_ cues: [Cue]) -> [Cue] {
        var result: [Cue] = []
        for cue in cues {
            if var last = result.last, last.speaker == cue.speaker,
               last.text.count < 200, !(last.text.count >= 60 && ".?!…".contains(last.text.last ?? " ")) {
                last.text += " " + cue.text
                last.end = cue.end ?? last.end
                result[result.count - 1] = last
            } else {
                result.append(cue)
            }
        }
        return result
    }

    /// 01:02:03.456, 02:03,456 or 3.5 as seconds.
    static func clock(_ value: String) -> Double? {
        let parts = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var seconds = 0.0
        for part in parts {
            guard let number = Double(part) else { return nil }
            seconds = seconds * 60 + number
        }
        return seconds
    }
}

public extension MediaItem {
    var transcriptLink: TranscriptLink? {
        guard let link = details.links.first(where: { $0.type.hasPrefix(ItemLink.transcriptPrefix) }), let url = URL(string: link.url) else { return nil }
        return TranscriptLink(url: url, type: String(link.type.dropFirst(ItemLink.transcriptPrefix.count)))
    }
}
