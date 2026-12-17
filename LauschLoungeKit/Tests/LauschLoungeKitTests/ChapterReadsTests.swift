import Foundation
import Testing
@testable import LauschLoungeKit

struct ChapterReadsTests {
    let page = URL(string: "https://example.org/folge.mp3")!
    let played = URL(string: "https://cdn.example.org/fassung-mit-werbung.mp3")!

    // Dieselbe Datei wird je Folge nur einmal gelesen.
    @Test func readsEachFileOnce() {
        var reads = ChapterReads()
        #expect(reads.begin("folge", audio: page) == true)
        #expect(reads.begin("folge", audio: page) == false)
    }

    // Spielt der Player eine andere Fassung, wird diese neu gelesen.
    @Test func readsTheFileThatPlaysAgain() {
        var reads = ChapterReads()
        #expect(reads.begin("folge", audio: page) == true)
        #expect(reads.begin("folge", audio: played) == true)
    }

    // Kommt das Ergebnis der Folgenseite erst nach dem der laufenden Fassung an, gilt das der laufenden.
    @Test func onlyTheLatestReadCounts() {
        var reads = ChapterReads()
        _ = reads.begin("folge", audio: page)
        _ = reads.begin("folge", audio: played)
        #expect(reads.accepts("folge", audio: page) == false)
        #expect(reads.accepts("folge", audio: played) == true)
    }

    // Ein gescheiterter Versuch darf wiederholt werden.
    @Test func aFailedReadMayBeTriedAgain() {
        var reads = ChapterReads()
        _ = reads.begin("folge", audio: played)
        reads.failed("folge", audio: played)
        #expect(reads.begin("folge", audio: played) == true)
    }

    // Ohne Adresse wird einmal je Folge geschaut.
    @Test func withoutAudioOncePerEpisode() {
        var reads = ChapterReads()
        #expect(reads.begin("folge", audio: nil) == true)
        #expect(reads.begin("folge", audio: nil) == false)
        #expect(reads.accepts("folge", audio: nil) == true)
    }
}
