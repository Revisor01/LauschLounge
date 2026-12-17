import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Audiobookshelf")
struct AudiobookshelfTests {
    // Antwort von GET /api/items/{id} am 04.12.2026 gegen Audiobookshelf mitgeschnitten, auf die gelesenen Felder gekürzt.
    @Test func readsTheBookFile() throws {
        let files = try AudiobookshelfClient.audioFiles(from: fixture("abs_item"))
        #expect(files.count == 1)
        #expect(files[0].ino == "244230")
        #expect(files[0].ext == "m4b")
        #expect(files[0].size == 53_790_161)
        #expect(files[0].mimeType == "audio/mp4")
    }

    @Test func accountNameFromMe() throws {
        #expect(try AudiobookshelfClient.userName(from: fixture("abs_me")) == "hoerer")
        #expect(throws: (any Error).self) { try AudiobookshelfClient.userName(from: Data(#"{"id":"u"}"#.utf8)) }
    }

    @Test func downloadRequestCarriesTheKey() throws {
        let file = try #require(try AudiobookshelfClient.audioFiles(from: fixture("abs_item")).first)
        let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "geheim")
        let request = client.downloadRequest(itemId: "c7b5", file: file)
        #expect(request.url?.absoluteString == "https://abs.example/api/items/c7b5/file/244230/download")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer geheim")
    }

    @Test func bookKnowsItsServerAndId() throws {
        let book = MediaItem(
            itemId: "2087", provider: "library", name: "Buch", uri: "library://audiobook/2087", mediaType: .audiobook,
            images: [MediaImage(type: "thumb", path: "https://abs.example:13378/api/items/c7b5/cover?token=x&ts=1", provider: "audiobookshelf--a1", remotelyAccessible: false, proxyId: nil)],
            providerMappings: [ProviderMapping(itemId: "c7b5", providerDomain: "audiobookshelf", providerInstance: "audiobookshelf--a1")]
        )
        #expect(book.audiobookshelfId == "c7b5")
        #expect(book.audiobookshelfServer?.absoluteString == "https://abs.example:13378")
        let podcast = MediaItem(itemId: "1", provider: "library", name: "P", uri: "library://podcast_episode/1", mediaType: .podcastEpisode,
                                providerMappings: [ProviderMapping(itemId: "x", providerDomain: "audiobookshelf", providerInstance: "audiobookshelf--a1")])
        #expect(podcast.audiobookshelfId == nil)
    }

    @Test func formatOverridesAMissingExtension() {
        let item = MediaItem(itemId: "1", provider: "library", name: "B", uri: "library://audiobook/1", mediaType: .audiobook)
        let name = DownloadRecord.fileName(for: item, source: URL(string: "https://abs.example/api/items/1/file/2/download")!, format: "m4b")
        #expect(name.hasSuffix(".m4b"))
    }
}
