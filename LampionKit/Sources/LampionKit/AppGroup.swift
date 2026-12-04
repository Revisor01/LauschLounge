import Foundation

/// Shared identifiers of the app and its widget.
public enum AppGroup {
    /// The App Group shared by app and extensions.
    public static let identifier = "group.de.godsapp.lampion"

    /// Defaults shared with the extensions.
    public static var defaults: UserDefaults { UserDefaults(suiteName: identifier) ?? .standard }

    /// The shared container directory.
    public static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            ?? FileManager.default.temporaryDirectory
    }
}
