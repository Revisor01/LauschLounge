import Foundation
import LauschLoungeKit

/// How far the skip buttons jump in audiobooks and podcasts.
enum SkipSetting {
    static let backKey = "skip.back"
    static let forwardKey = "skip.forward"
    static let backChoices = [10, 15, 30]
    static let forwardChoices = [15, 30, 45, 60]

    static var back: Int { stored(backKey, choices: backChoices, fallback: 15) }
    static var forward: Int { stored(forwardKey, choices: forwardChoices, fallback: 30) }

    /// The symbols exist only for these steps, so anything else falls back to the default.
    private static func stored(_ key: String, choices: [Int], fallback: Int) -> Int {
        let value = ActiveProfile.defaults.integer(forKey: key)
        return choices.contains(value) ? value : fallback
    }
}

/// From which share an audiobook or episode counts as heard.
enum FinishSetting {
    // New keys: the earlier ones held seconds before the end.
    static let audiobookKey = "finish.audiobook.percent"
    static let episodeKey = "finish.episode.percent"

    static func percent(for type: MediaType) -> Int {
        let key = type == .audiobook ? audiobookKey : episodeKey
        let value = ActiveProfile.defaults.integer(forKey: key)
        return FinishRule.choices.contains(value) ? value : 100
    }
}
