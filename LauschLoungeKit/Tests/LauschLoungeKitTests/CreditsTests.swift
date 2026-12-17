import Foundation
import Testing
@testable import LauschLoungeKit

struct CreditsTests {
    private let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized

    // Jede fremde Bibliothek im Projekt braucht einen Eintrag auf der Lizenzseite.
    @Test func everyLibraryIsCredited() throws {
        let project = try String(contentsOf: root.appending(path: "LauschLounge.xcodeproj/project.pbxproj"), encoding: .utf8)
        let manifest = try String(contentsOf: root.appending(path: "LauschLoungeKit/Package.swift"), encoding: .utf8)
        let remote = project.matches(of: /repositoryURL = "([^"]+)"/).map { String($0.1) }
        let packages = manifest.matches(of: /\.package\(\s*url:\s*"([^"]+)"/).map { String($0.1) }
        let used = Set((remote + packages).map { URL(string: $0)?.deletingPathExtension().lastPathComponent ?? $0 })
        #expect(used.subtracting(Credits.libraries.map(\.name)).isEmpty)
    }

    // Jedes Bild in der App braucht einen Nachweis.
    @Test func everyPictureIsCredited() throws {
        let assets = root.appending(path: "LauschLounge/Resources/Assets.xcassets")
        let names = try FileManager.default.contentsOfDirectory(atPath: assets.path())
            .filter { $0.hasSuffix(".imageset") || $0.hasSuffix(".appiconset") }
            .map { ($0 as NSString).deletingPathExtension }
        #expect(!names.isEmpty)
        #expect(Set(names).subtracting(Credits.pictures).isEmpty)
    }

    // Heute kommt kein fremder Code mit; die Seite sagt das so.
    @Test func noLibrariesToday() {
        #expect(Credits.libraries.isEmpty)
        #expect(Credits.pictures == ["AppIcon"])
    }
}
