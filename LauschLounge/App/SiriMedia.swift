import Intents
import UIKit
import LauschLoungeKit

/// Hands Siri's play requests to the handler; the system asks only apps that support several scenes.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent ? SiriMediaHandler() : nil
    }
}

/// „Play … in Listen Lounge“: finds the item in the profile's own library and plays it, in the car as on the phone.
final class SiriMediaHandler: NSObject, INPlayMediaIntentHandling {
    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        let request = SpokenRequest(intent.mediaSearch)
        let found = await SiriMedia.find(request)
        guard !found.isEmpty else { return [INPlayMediaMediaItemResolutionResult.unsupported()] }
        return INPlayMediaMediaItemResolutionResult.successes(with: found.map { item in
            INMediaItem(identifier: item.uri, title: item.name, type: item.siriType, artwork: nil, artist: item.subtitle.isEmpty ? nil : item.subtitle)
        })
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let uris = intent.mediaItems?.compactMap(\.identifier) ?? []
        let played = await SiriMedia.play(uris, request: SpokenRequest(intent.mediaSearch))
        return INPlayMediaIntentResponse(code: played ? .success : .failure, userActivity: nil)
    }
}

/// The library side of Siri's requests, on the main actor where the model lives.
@MainActor
enum SiriMedia {
    /// What the last request found, so playing it does not ask the servers again.
    private static var found: [String: MediaItem] = [:]

    static func find(_ request: SpokenRequest) async -> [MediaItem] {
        let model = AppModel.shared
        if request.resumes, let current = model.player.item { return remember([current]) }
        let candidates: [MediaItem]
        if let text = request.searchText {
            candidates = await searched(text, for: request, in: model)
        } else {
            candidates = await suggested(for: request, in: model)
        }
        return remember(request.pick(from: candidates))
    }

    static func play(_ uris: [String], request: SpokenRequest) async -> Bool {
        let model = AppModel.shared
        var row = uris.compactMap { found[$0] }
        if row.isEmpty { row = await find(request) }
        guard let first = row.first else { return false }
        if request.resumes, model.player.item?.uri == first.uri {
            model.transport(.play)
            return true
        }
        switch first.mediaType {
        case .album, .playlist:
            guard let tracks = try? await model.music.tracks(of: first), !tracks.isEmpty else { return false }
            model.play(collection: first, tracks: tracks)
        case .podcast:
            let episodes = model.feeds.episodes(of: first)
            guard let episode = episodes.first(where: { !model.listeningState(of: $0).isFinished }) ?? episodes.first else { return false }
            model.play(episode)
        default:
            if row.count == 1 { model.play(first) } else { model.play(row) }
        }
        return true
    }

    private static func remember(_ items: [MediaItem]) -> [MediaItem] {
        found = Dictionary(items.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
        return items
    }

    private static func searched(_ text: String, for request: SpokenRequest, in model: AppModel) async -> [MediaItem] {
        let types = Set(request.types)
        var lists: [[MediaItem]] = []
        if model.showsMusic, !types.isDisjoint(with: [.album, .playlist, .track]) {
            let music = await model.music.search(text)
            lists += [music.albums, music.playlists, music.tracks]
        }
        if model.showsAudiobooks, types.contains(.audiobook) {
            // Siri may start the app in the background, before the books were ever loaded.
            if model.books.books.isEmpty { await model.books.load() }
            lists.append(BookSearch.matches(text, in: model.books.books, series: model.books.series))
            lists.append(await model.books.search(text))
        }
        if model.showsPodcasts, !types.isDisjoint(with: [.podcast, .podcastEpisode]) {
            let shows = model.feeds.podcasts
            lists.append(shows)
            lists.append(shows.flatMap { model.feeds.episodes(of: $0) })
        }
        if model.showsRadio, types.contains(.radio) {
            lists.append(model.radio.favorites + model.radio.recent)
        }
        return lists.flatMap { $0 }
    }

    /// With nothing named, what the tabs show first: the book under way, the newest episode, the last album.
    private static func suggested(for request: SpokenRequest, in model: AppModel) async -> [MediaItem] {
        var lists: [[MediaItem]] = []
        if model.showsAudiobooks {
            if model.books.books.isEmpty { await model.books.load() }
            lists.append(model.books.continueListening)
        }
        if model.showsPodcasts { lists.append(model.feeds.latestEpisodes) }
        if model.showsMusic {
            if model.music.home == nil { await model.music.loadHome() }
            lists.append((model.music.home?.recentlyPlayed ?? []) + (model.music.home?.playlists ?? []))
        }
        if model.showsRadio { lists.append(model.radio.favorites + model.radio.recent) }
        return lists.flatMap { $0 }
    }
}

extension SpokenRequest {
    init(_ search: INMediaSearch?) {
        let kind: Kind = switch search?.mediaType ?? .unknown {
        case .song: .song
        case .album: .album
        case .artist: .artist
        case .playlist: .playlist
        case .audioBook: .audiobook
        case .podcastShow, .podcastPlaylist, .podcastStation: .podcast
        case .podcastEpisode: .episode
        case .radioStation, .station: .radio
        case .music, .musicStation, .algorithmicRadioStation, .genre: .music
        default: .any
        }
        self.init(kind: kind, name: search?.mediaName ?? search?.albumName, artist: search?.artistName)
    }
}

private extension MediaItem {
    var siriType: INMediaItemType {
        switch mediaType {
        case .track: .song
        case .album: .album
        case .playlist: .playlist
        case .audiobook: .audioBook
        case .podcast: .podcastShow
        case .podcastEpisode: .podcastEpisode
        case .radio: .radioStation
        case .artist: .artist
        default: .unknown
        }
    }
}
