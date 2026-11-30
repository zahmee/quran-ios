import Foundation
import Testing
@testable import QuranApp

struct PackCatalogTests {
    @Test func bundledCatalogParses() throws {
        let url = Bundle.main.url(forResource: "Mushaf", withExtension: nil)!.appending(path: "packs/catalog.json")
        let packs = try #require(PackCatalog.parse(Data(contentsOf: url)))
        #expect(packs.map(\.id) == ["ibn_kathir", "tabari", "baghawi", "qurtubi", "shawkani", "ibn_ashur", "irab"])
        #expect(packs.allSatisfy { !$0.needsNewerApp })
    }

    @Test func rejectsBadEntriesAndSchema() {
        let bad = #"{"schema":2,"packs":[]}"#
        #expect(PackCatalog.parse(Data(bad.utf8)) == nil)
        let mixed = #"{"schema":1,"packs":[{"id":"Bad-Id","kind":"tafsir"},{"id":"ok","kind":"tafsir","version":1,"schema":1,"title":"t","url":"https://x/y.gz","sha256":"\#(String(repeating: "a", count: 64))","compressedBytes":1,"installedBytes":2}]}"#
        #expect(PackCatalog.parse(Data(mixed.utf8))?.map(\.id) == ["ok"])
    }

    @Test func byteSizes() {
        #expect(ByteSize.format(5_477_613) == "٥ ميغابايت")
        #expect(ByteSize.format(500) == "١ كيلوبايت")
    }
}
