import Foundation

/// What the credits page names: third-party code shipped in the app and the pictures in it, checked against the project by tests.
public enum Credits {
    public struct Library: Sendable, Equatable {
        public let name: String
        public let license: String
        public let text: String
    }

    public static let libraries: [Library] = []

    /// Asset names with a credit on the page; the app icon is the author's own work.
    public static let pictures: Set<String> = ["AppIcon"]
}
