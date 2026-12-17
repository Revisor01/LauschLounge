import SwiftUI
import UIKit
import CoreImage
import CryptoKit
import LauschLoungeKit

/// Loads artwork with the account token and keeps recent images in memory.
actor ArtworkLoader {
    static let shared = ArtworkLoader()

    private let cache = NSCache<NSURL, UIImage>()
    private var running: [URL: Task<Data?, Never>] = [:]

    init() {
        cache.countLimit = 300
    }

    /// Covers on disk, so a fresh start does not fetch every image again; the system may clear the folder.
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "\(DataFolder.name)/Artwork", directoryHint: .isDirectory)

    private func file(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: digest)
    }

    /// Bytes the covers on disk take up.
    func diskSize() -> Int64 { FolderSize.bytes(at: folder) }

    static let limitKey = "covers.limitMB"
    static let limitChoices = [100, 200, 500, 1_000, 0]
    /// Megabytes the covers may take; 0 keeps them all.
    static var limitMB: Int { UserDefaults.standard.object(forKey: limitKey) as? Int ?? 500 }
    private var writes = 0

    /// Takes away the covers unused longest once the folder is past its limit.
    func trim() {
        let limit = Int64(Self.limitMB) * 1_000_000
        guard limit > 0 else { return }
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        let files = urls.compactMap { url -> CacheTrim.File? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return CacheTrim.File(url: url, bytes: Int64(values.fileSize ?? 0), used: values.contentModificationDate ?? .distantPast)
        }
        for url in CacheTrim.victims(files, limit: limit) { try? FileManager.default.removeItem(at: url) }
    }

    /// Forgets every stored cover; they load again when shown.
    func clear() {
        cache.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
    }

    /// Raw image bytes for a URL.
    func data(for url: URL, token: String?) async -> Data? {
        // Pictures taken from audio files already lie on the device.
        if url.isFileURL { return try? Data(contentsOf: url) }
        let file = file(for: url)
        if let stored = try? Data(contentsOf: file) {
            // The date of last use decides which covers go first when the folder is full.
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path(percentEncoded: false))
            return stored
        }
        if let task = running[url] { return await task.value }
        let task = Task<Data?, Never> {
            var request = URLRequest(url: url, timeoutInterval: 20)
            // The image proxy may sit behind the same authentication as the API.
            if let token, url.host() != nil { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        }
        running[url] = task
        let data = await task.value
        running[url] = nil
        if let data {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            writes += 1
            if writes % 50 == 0 { trim() }
        }
        return data
    }

    /// A decoded image, cached.
    func image(for url: URL, token: String?) async -> UIImage? {
        if let image = cache.object(forKey: url as NSURL) { return image }
        guard let data = await data(for: url, token: token), let image = UIImage(data: data) else { return nil }
        let prepared = await image.byPreparingForDisplay() ?? image
        cache.setObject(prepared, forKey: url as NSURL)
        return prepared
    }

    /// Shrinks image data for the widget, which has a tight memory budget.
    nonisolated static func downscaled(_ data: Data, maxPixels: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxPixels / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return small.jpegData(compressionQuality: 0.8)
    }

    /// The average color of an image, for the glow behind the player.
    nonisolated static func averageColor(of image: UIImage) -> Color? {
        guard let input = CIImage(image: image) else { return nil }
        let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)
        ])
        guard let output = filter?.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(
            output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8, colorSpace: nil
        )
        return Color(red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
    }
}

/// Square artwork with a quiet placeholder.
struct ArtworkView: View {
    @Environment(AppModel.self) private var model
    let url: URL?
    /// Tried when the first image is missing or fails to load, such as a show's cover for its episode.
    var fallbackURL: URL?
    var mediaType: MediaType = .track
    var cornerRadius: CGFloat = 8
    var onColor: ((Color) -> Void)?

    @State private var image: UIImage?

    var body: some View {
        // A square frame the picture fills, so covers in other shapes do not change the size.
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: mediaType.symbolName)
                                .font(.title2)
                                .foregroundStyle(.tertiary)
                        }
                }
            }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 0.5)
        }
        .task(id: [url, fallbackURL]) {
            var loaded: UIImage?
            for candidate in [url, fallbackURL].compactMap(\.self) where loaded == nil {
                loaded = await ArtworkLoader.shared.image(for: candidate, token: model.token(for: candidate))
            }
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            if let loaded, let onColor, let color = ArtworkLoader.averageColor(of: loaded) { onColor(color) }
        }
        .accessibilityHidden(true)
    }
}

/// Artwork for a media item.
struct ItemArtwork: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var size: Int = 300
    var cornerRadius: CGFloat = 8
    var onColor: ((Color) -> Void)?
    /// Whose cover stands in when the item has none, such as the show for an episode.
    var fallback: MediaItem?
    /// Progress, heard and downloaded marked on the cover itself.
    var showsStatus = true
    /// The source's badge, left out where every cover comes from the same one.
    var showsSource = true

    var body: some View {
        ArtworkView(
            url: (item.thumb ?? fallback?.thumb).flatMap { model.imageURL(for: $0, size: size) },
            fallbackURL: fallback?.thumb.flatMap { model.imageURL(for: $0, size: size) },
            mediaType: item.mediaType,
            cornerRadius: item.mediaType == .artist ? 999 : cornerRadius,
            onColor: onColor
        )
        .overlay {
            if showsStatus { CoverStatus(item: item, cornerRadius: item.mediaType == .artist ? 999 : cornerRadius, showsSource: showsSource) }
        }
    }
}

/// What a cover tells about its item, scaled to the cover: a bar along the bottom while started,
/// at the top left the source, and at the top right a check once heard and an arrow when on the iPhone.
struct CoverStatus: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var cornerRadius: CGFloat = 8
    var showsSource = true

    var body: some View {
        let spoken = item.mediaType == .audiobook || item.mediaType == .podcastEpisode
        let state = spoken ? model.listeningState(of: item) : .unplayed
        let coverage = coverage(of: item)
        let downloaded = coverage != .none
        let sources = showsSource && item.mediaType != .artist ? item.sources.filter { Self.badged.contains($0.kind) } : []
        if state != .unplayed || downloaded || !sources.isEmpty {
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                let badge = min(max(side * 0.14, 14), 26)
                ZStack {
                    if case .inProgress(let fraction) = state {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            ZStack(alignment: .leading) {
                                Rectangle().fill(.black.opacity(0.35))
                                Rectangle().fill(Theme.accent).frame(width: proxy.size.width * fraction)
                            }
                            .frame(height: max(3, side * 0.03))
                        }
                    }
                    HStack(spacing: badge * 0.2) {
                        ForEach(sources.prefix(3)) { SourceBadge(source: $0, size: badge, filled: true) }
                    }
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .padding(min(max(side * 0.05, 3), 10))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    HStack(spacing: badge * 0.25) {
                        if state.isFinished { StatusBadge(symbol: "checkmark", size: badge) }
                        if downloaded { StatusBadge(symbol: "arrow.down", size: badge, partial: coverage == .partial) }
                    }
                    .padding(min(max(side * 0.05, 3), 10))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(accessibility(state, coverage: coverage, sources: sources))
        }
    }

    /// An album or playlist counts by its tracks on the iPhone, anything else by its own file.
    private func coverage(of item: MediaItem) -> CollectionCoverage {
        guard item.mediaType == .album || item.mediaType == .playlist else {
            return model.downloads.record(for: item) == nil ? .none : .complete
        }
        let total = model.trackCounts[item.uri] ?? item.details.tracks
        return CollectionCoverage(downloaded: model.downloads.index.records(in: item).count, total: total)
    }

    /// Sources worth telling apart; built-in and local ones go without a badge.
    private static let badged: Set<MediaSource.Kind> = [.plex, .subsonic, .jellyfin, .spokenWord]

    private func accessibility(_ state: ListeningState, coverage: CollectionCoverage, sources: [MediaSource]) -> Text {
        var parts: [Text] = sources.map { Text(verbatim: $0.name) }
        switch state {
        case .finished: parts.append(Text("Heard"))
        case .inProgress: parts.append(Text("Started"))
        case .unplayed: break
        }
        switch coverage {
        case .complete: parts.append(Text("Downloaded"))
        case .partial: parts.append(Text("Partly Downloaded"))
        case .none: break
        }
        return parts.dropFirst().reduce(parts.first ?? Text(verbatim: "")) { Text("\($0), \($1)") }
    }
}

/// White symbol on the accent, with a thin white ring so it reads on any cover; inverted when only part is there.
private struct StatusBadge: View {
    let symbol: String
    let size: CGFloat
    var partial = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .heavy))
            .foregroundStyle(partial ? Theme.accent : .white)
            .frame(width: size, height: size)
            .background(partial ? .white : Theme.accent, in: Circle())
            .overlay(Circle().stroke(partial ? Theme.accent : .white.opacity(0.85), style: StrokeStyle(lineWidth: partial ? 1.5 : 1, dash: partial ? [2, 2] : [])))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }
}

extension MediaType {
    /// SF Symbol for placeholders.
    var symbolName: String {
        switch self {
        case .artist: "music.mic"
        case .album: "square.stack"
        case .playlist: "music.note.list"
        case .radio: "dot.radiowaves.left.and.right"
        case .audiobook: "book.closed"
        case .podcast, .podcastEpisode: "mic"
        default: "music.note"
        }
    }
}
