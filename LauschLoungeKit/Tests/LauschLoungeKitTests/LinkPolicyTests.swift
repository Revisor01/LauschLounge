import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Links")
struct LinkPolicyTests {
    // Im gesperrten Kinderprofil führt kein Link aus der App hinaus.
    @Test func lockedChildProfileOpensNoLink() throws {
        #expect(LinkPolicy.opens(try #require(URL(string: "https://example.org")), locked: true) == false)
        #expect(LinkPolicy.opens(try #require(URL(string: "mailto:a@example.org")), locked: true) == false)
    }

    @Test func otherwiseWebAndMailOpen() throws {
        #expect(LinkPolicy.opens(try #require(URL(string: "https://example.org")), locked: false))
        #expect(LinkPolicy.opens(try #require(URL(string: "HTTP://example.org")), locked: false))
        #expect(LinkPolicy.opens(try #require(URL(string: "mailto:a@example.org")), locked: false))
        #expect(LinkPolicy.opens(try #require(URL(string: "tel:+49123")), locked: false) == false)
        #expect(LinkPolicy.opens(try #require(URL(string: "javascript:alert(1)")), locked: false) == false)
    }

    @Test func webPageOnlyOverHTTP() {
        #expect(LinkPolicy.webPage("https://www.ndr.de/ndr2/")?.host() == "www.ndr.de")
        #expect(LinkPolicy.webPage(" http://example.org ")?.absoluteString == "http://example.org")
        #expect(LinkPolicy.webPage("javascript:alert(1)") == nil)
        #expect(LinkPolicy.webPage("itms-services://?action=download-manifest") == nil)
        #expect(LinkPolicy.webPage("https://") == nil)
        #expect(LinkPolicy.webPage("") == nil)
    }
}
