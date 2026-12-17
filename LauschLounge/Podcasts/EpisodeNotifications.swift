import Foundation
import UserNotifications
import LauschLoungeKit

/// Announces new episodes of the podcasts that want it, and opens the episode a notification was tapped for.
@MainActor
@Observable
final class EpisodeNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = EpisodeNotifications()

    /// The episode to show after a notification was tapped; the tabs present it and clear it.
    var opening: String?

    /// Newest release date seen per podcast, so only later episodes count as new.
    @ObservationIgnored private var marks: [String: Date]
    private static let marksKey = "podcasts.newestSeen"

    override private init() {
        marks = UserDefaults.standard.dictionary(forKey: Self.marksKey) as? [String: Date] ?? [:]
        super.init()
    }

    /// Asks for permission when a podcast first wants notifications; false when the person said no.
    func allow() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    /// Moves every show's mark forward and posts the new episodes of those with notifications on.
    func announce(podcasts: [MediaItem], episodes: (MediaItem) -> [MediaItem], wants: (MediaItem) -> Bool) {
        var posts: [(MediaItem, MediaItem)] = []
        for podcast in podcasts {
            let result = NewEpisodes.since(marks[podcast.uri], in: episodes(podcast))
            if let mark = result.mark { marks[podcast.uri] = mark }
            if wants(podcast) { posts += result.fresh.map { (podcast, $0) } }
        }
        UserDefaults.standard.set(marks, forKey: Self.marksKey)
        for (podcast, episode) in posts { post(episode, of: podcast) }
    }

    private func post(_ episode: MediaItem, of podcast: MediaItem) {
        let content = UNMutableNotificationContent()
        content.title = podcast.name
        content.body = episode.name
        content.sound = .default
        content.threadIdentifier = podcast.uri
        content.userInfo = ["episode": episode.uri]
        let request = UNNotificationRequest(identifier: episode.uri, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let uri = response.notification.request.content.userInfo["episode"] as? String else { return }
        await MainActor.run { opening = uri }
    }
}
