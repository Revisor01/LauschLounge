import SwiftUI
import UIKit
import CoreImage
import CryptoKit
import LampionKit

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
        .appending(path: "Lampion/Artwork", directoryHint: .isDirectory)

    private func file(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: digest)
    }

    /// Bytes the covers on disk take up.
    func diskSize() -> Int64 { FolderSize.bytes(at: folder) }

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
        if let stored = try? Data(contentsOf: file) { return stored }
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
        ZStack {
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
        .aspectRatio(1, contentMode: .fit)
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
    /// A small mark in the corner when the item is on the iPhone.
    var marksDownload = true

    var body: some View {
        ArtworkView(
            url: item.thumb.flatMap { model.imageURL(for: $0, size: size) },
            mediaType: item.mediaType,
            cornerRadius: item.mediaType == .artist ? 999 : cornerRadius,
            onColor: onColor
        )
        .overlay(alignment: .bottomTrailing) {
            if marksDownload, model.downloads.record(for: item) != nil {
                DownloadedBadge()
                    .padding(4)
            }
        }
    }
}

/// White arrow on the accent in the corner of a cover.
private struct DownloadedBadge: View {
    var body: some View {
        Image(systemName: "arrow.down")
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(Theme.accent, in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .accessibilityLabel(Text("Downloaded"))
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
