import Testing
@testable import LauschLoungeKit

struct DataFolderTests {
    // Downloads und Speicher von 1.0.0 liegen unter diesem Namen; ein anderer ließe sie nach dem Update verschwinden.
    @Test func theDataFolderKeepsTheNameOfVersionOne() {
        #expect(DataFolder.name == "Lampion")
    }
}
