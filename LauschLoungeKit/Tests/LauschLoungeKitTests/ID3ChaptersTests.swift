import Foundation
import Testing
@testable import LauschLoungeKit

struct ID3ChaptersTests {
    private func be(_ value: Int) -> [UInt8] { [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)] }
    private func syncsafe(_ value: Int) -> [UInt8] { [UInt8(value >> 21 & 0x7F), UInt8(value >> 14 & 0x7F), UInt8(value >> 7 & 0x7F), UInt8(value & 0x7F)] }

    private func frame(_ id: String, _ body: [UInt8], version: UInt8) -> [UInt8] {
        Array(id.utf8) + (version == 4 ? syncsafe(body.count) : be(body.count)) + [0, 0] + body
    }

    private func chap(_ id: String, start: Int, end: Int, sub: [UInt8], version: UInt8) -> [UInt8] {
        frame("CHAP", Array(id.utf8) + [0] + be(start) + be(end) + be(-1 & 0xFFFFFFFF) + be(-1 & 0xFFFFFFFF) + sub, version: version)
    }

    private func tag(_ frames: [UInt8], version: UInt8) -> Data {
        Data([0x49, 0x44, 0x33, version, 0, 0] + syncsafe(frames.count) + frames)
    }

    @Test(arguments: [UInt8(3), UInt8(4)])
    func chaptersWithTitleLinkAndPicture(version: UInt8) {
        let picture: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]
        let first = chap("ch0", start: 0, end: 30966, sub:
            frame("TIT2", [3] + Array("Begrüßung".utf8), version: version)
            + frame("APIC", [0] + Array("image/jpeg".utf8) + [0, 3, 0] + picture, version: version), version: version)
        let utf16Title: [UInt8] = [1, 0xFF, 0xFE] + Array("Thema".utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
        let second = chap("ch1", start: 30966, end: 511003, sub:
            frame("TIT2", utf16Title, version: version)
            + frame("WXXX", [0, 0] + Array("https://example.org/thema".utf8), version: version), version: version)
        let data = tag(frame("CTOC", [0, 3, 2], version: version) + second + first, version: version)
        #expect(ID3Chapters.tagLength(header: data.prefix(10)) == data.count)
        let found = ID3Chapters.parse(data)
        #expect(found.map(\.title) == ["Begrüßung", "Thema"])
        #expect(found.map(\.start) == [0, 30.966])
        #expect(found.map(\.end) == [30.966, 511.003])
        #expect(found[0].picture == Data(picture))
        #expect(found[1].url == "https://example.org/thema")
        #expect(found[0].url == nil)
    }

    @Test func noTagNoChapters() {
        #expect(ID3Chapters.tagLength(header: Data([0xFF, 0xFB, 0x90, 0, 0, 0, 0, 0, 0, 0])) == nil)
        #expect(ID3Chapters.parse(Data([0xFF, 0xFB])).isEmpty)
    }

    @Test func aBrokenFrameStopsWithoutCrashing() {
        var bytes = [UInt8](tag(chap("c", start: 0, end: 1000, sub: frame("TIT2", [3, 65], version: 3), version: 3), version: 3))
        bytes[14] = 0x7F
        #expect(ID3Chapters.parse(Data(bytes)).isEmpty)
    }
}
