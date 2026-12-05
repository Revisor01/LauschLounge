import Foundation
import Observation
import LampionKit

/// Radio stations from the open radio directory: favorites and recent ones stay on this iPhone.
@MainActor
@Observable
final class RadioStore {
    private(set) var favorites: [MediaItem] = []
    private(set) var recent: [MediaItem] = []
    private(set) var top: [MediaItem] = []
    private(set) var topError: String?
    /// Stations the directory tags for children, offered in a child's profile.
    private(set) var children: [MediaItem] = []

    @ObservationIgnored private let directory = RadioBrowserClient()
    @ObservationIgnored private let folder: URL
    /// Hears of every change to the favorites, so the other devices learn of it.
    @ObservationIgnored var cloud: CloudSync?

    private static let recentLimit = 20

    init() {
        let base = ActiveProfile.support
        folder = base.appending(path: "Radio", directoryHint: .isDirectory)
        favorites = Self.read(folder.appending(path: "favorites.json"))
        recent = Self.read(folder.appending(path: "recent.json"))
    }

    func isFavorite(_ station: MediaItem) -> Bool { favorites.contains { $0.uri == station.uri } }

    func toggleFavorite(_ station: MediaItem) {
        let removing = isFavorite(station)
        if removing {
            favorites.removeAll { $0.uri == station.uri }
        } else {
            favorites.append(station)
        }
        cloud?.station(station, isFavorite: !removing)
        write(favorites, to: "favorites.json")
    }

    /// Favorites from another device: the own order stays, new ones come at the end.
    func applyFavorites(_ wanted: [MediaItem], removed: Set<String>) {
        var next = favorites.filter { !removed.contains($0.uri) }
        for station in wanted where !next.contains(where: { $0.uri == station.uri }) { next.append(station) }
        guard next != favorites else { return }
        favorites = next
        write(favorites, to: "favorites.json")
    }

    func moveFavorites(from source: IndexSet, to destination: Int) {
        favorites.move(fromOffsets: source, toOffset: destination)
        write(favorites, to: "favorites.json")
    }

    /// Keeps the station among the recent ones and counts the play in the directory, as it asks of apps.
    func played(_ station: MediaItem) {
        recent.removeAll { $0.uri == station.uri }
        recent.insert(station, at: 0)
        recent = Array(recent.prefix(Self.recentLimit))
        write(recent, to: "recent.json")
        Task { [directory] in try? await directory.click(uuid: station.itemId) }
    }

    /// The most liked stations of the country the iPhone is set to.
    func loadTop() async {
        guard top.isEmpty else { return }
        let country = Locale.current.region?.identifier ?? "DE"
        do {
            top = try await directory.top(countryCode: country, limit: 60)
            topError = nil
        } catch {
            topError = error.localizedDescription
        }
    }

    func loadChildren() async {
        guard children.isEmpty else { return }
        var found: [MediaItem] = []
        for tag in Self.childrenTags {
            for station in (try? await directory.stations(tag: tag, limit: 40)) ?? [] where !found.contains(where: { $0.uri == station.uri }) {
                found.append(station)
            }
        }
        children = found
    }

    private static let childrenTags = ["kinder", "kids", "children"]

    /// The owner's favorites, for taking over into a child's profile.
    static func ownerFavorites() -> [MediaItem] {
        read(ProfileScope.folder(.applicationSupportDirectory, for: ListenerProfile.mainId).appending(path: "Radio/favorites.json"))
    }

    func search(_ name: String) async throws -> [MediaItem] {
        try await directory.search(name, limit: 60)
    }

    private static func read(_ url: URL) -> [MediaItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([MediaItem].self, from: data)) ?? []
    }

    private func write(_ stations: [MediaItem], to name: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(stations).write(to: folder.appending(path: name), options: .atomic)
    }
}
