import Foundation
import Testing
@testable import QuranApp

struct BackupTests {
    /// The spec's example backup, gzipped by Python (a different gzip writer than ours).
    static let androidExample = Data(base64Encoded: "H4sIACSDDGsC/3VVy27TQBT9lchrUjl+NGklFm0Rooi2EalggbKY2DfxyI+xxuNCqLJAsOpnsEEsWCA2fEryN9w7tuOxEyxZ8txzH2fuy49WEUSQsncgCy4y63wwejawFiyIy/w6xKPlLu3AZw4MJ+F4MfSYPxqeMdcf2svTpRuMwFmMxxbaBBKYgvBCkY/xmT85dTybHsRYnrcBLPvEcU9ssgnhgQdwy1IgOZ9GIoPByCcoZyu4EmVG7k5tDyXoP+TZCs+PVgFK4XehDwkr1BTV8eA5qKjwQlCRT/gqUuRuyZNkhhSBGChZQkf2nofQyh94wfEm5JICfMCMoFv3GXqf1zw6GAkjHoaQXZZKiUwDc51GaUishRBxymTc8LEqO7C0rla8EomQlTZpPJcQVihftZ5qmkUkPl4lIohRtGRJ0chmUFCm73kKsqs9KyWLbst0oYGODSEXaxY1KT8Ap1KsJHruYa/Lzw0yBRnAgbGpUCfNhN9WRZ0KTHnVHg0a0NV0PqiQaYkVoYQVxu2OoOiySlTdEPXtF3vZ3ka2Fq+QBNSlustZwNWamli3bm0pipeSBTXF4agJJRBM8YqXzEj1wpD2w5nYfcSDOKty6vWwPg2Kdi9yXYpOMNUK97FWus+7YD+YAR2LRamaYW9eZyEPmBJGxLwPHcY9UOlHP1B4A9lKRYTax+CW4pjwOGIqZTPFpLFxXLt5aIZBKjRN8B7VzmjaKgbIq6G/M1YBhCu4YRJ16R6sVKLpjVuhCImNwctqUUvK89sVUA+5HmJnvtF1NUSWc+74fjXUjdzZL4xG4mrV0eR81NX0+pq0Oyu/RHj7Y/dt+2v3ZfuXTvrVDOqh0YqPFqfVOCZxN4H+xJ9MmgRCFnaQs3GDaKtm39aq5vql4hU01yhwacljm9Hg3FD4if4nbOb7IpqcaKwCkeYJ/K+sPca2Z2BNnBdsTU5du8cF/yI6LpWvjlrQBOAn0Wbr6tOnWir4RCGs7ffd0/bngPK6+7r9vf2zezr2rzMplnl4HNvMN/8AByN2QG4HAAA=")!

    @Test func decodesForeignGzip() throws {
        let s = try BackupCodec.decode(Self.androidExample) { _ in 286 }
        #expect(s.backupId == "3f0c5a2e-8d7b-4a51-9a35-0f6f3c1e2b77")
        #expect(s.lastPage == 42)
        #expect(s.bookmarks[0] == ["2:255"])
        #expect(s.bookmarks[2] == ["18:1"])
        #expect(s.bookmarkNames[1] == "الحفظ")
        #expect(s.sessions.count == 1 && s.sessions[0].durationMs == 840_000)
        #expect(s.khatmas.count == 1)
        #expect(s.notes.first?.text == "آية الكرسي")
        #expect(s.visited == [1, 2, 3, 42])
        #expect(s.settings["buttonPosFraction"] as? Double == -1)
        #expect(s.settings["edgeMargin"] as? String == "auto")
    }

    @Test func roundTrips() throws {
        let s = try BackupCodec.decode(Self.androidExample) { _ in 286 }
        let again = try BackupCodec.decode(try BackupCodec.encode(s)) { _ in 286 }
        #expect(again.backupId == s.backupId)
        #expect(again.read == s.read)
        #expect(again.sessions == s.sessions)
        #expect(again.notes == s.notes)
    }

    @Test func rejectsTruncatedFile() {
        let cut = Self.androidExample.prefix(Self.androidExample.count - 6)
        #expect(throws: BackupError.self) { try BackupCodec.decode(Data(cut)) { _ in 286 } }
    }

    /// A number too large for Int is refused like any other bad value, rather than stopping the app.
    @Test func rejectsNumbersBeyondInt() throws {
        var root: [String: Any] = [
            "schemaVersion": 1, "backupId": "x", "createdAt": 1e19, "pageCount": 604,
            "reading": ["settings": ["lastPage": 5, "visitedPages": [], "readPages": [], "hiddenButtons": []],
                        "bookmarks": [], "bookmarks2": []],
            "sessions": [], "khatmas": []
        ]
        let hugeDate = try Gzip.compress(JSONSerialization.data(withJSONObject: root))
        #expect(throws: BackupError.self) { try BackupCodec.decode(hugeDate) { _ in 286 } }

        root["createdAt"] = 1
        root["reading"] = ["settings": ["lastPage": 5, "visitedPages": [1e300], "readPages": [], "hiddenButtons": []],
                           "bookmarks": [], "bookmarks2": []]
        let hugePage = try Gzip.compress(JSONSerialization.data(withJSONObject: root))
        #expect(throws: BackupError.self) { try BackupCodec.decode(hugePage) { _ in 286 } }
    }

    @Test func oldBackupDefaults() throws {
        // A minimal older backup: missing fields take the old meanings (edgeMargin none, bottom bar off).
        let root: [String: Any] = [
            "schemaVersion": 1, "backupId": "x", "createdAt": 1, "pageCount": 604,
            "reading": ["settings": ["lastPage": 5, "visitedPages": [], "readPages": [], "hiddenButtons": []],
                        "bookmarks": [], "bookmarks2": []],
            "sessions": [], "khatmas": [],
        ]
        let gz = try Gzip.compress(JSONSerialization.data(withJSONObject: root))
        let s = try BackupCodec.decode(gz) { _ in 286 }
        #expect(s.settings["edgeMargin"] as? String == "none")
        #expect(s.settings["showBottomJuzBar"] as? Bool == false)
        #expect(s.settings["barButtons"] as? [String] == ["bookmark", "fill", "hide"])
        #expect(s.notes.isEmpty)
    }

    @Test func mergeKeepsBothSidesSessions() throws {
        var local = try BackupCodec.decode(Self.androidExample) { _ in 286 }
        local.sessions = [ReadingSession(id: 3, startedAt: 10, endedAt: 20, startPage: 1, endPage: 1, pagesRead: 1, durationMs: 5)]
        let incoming = try BackupCodec.decode(Self.androidExample) { _ in 286 }
        let merged = BackupMerge.merge(local: local, incoming: incoming, takeDisplaySettings: false)
        #expect(merged.sessions.count == 2)
        #expect(merged.sessions.contains { $0.id == 3 })
        #expect(merged.sessions.contains { $0.id == 0 && $0.durationMs == 840_000 })
        #expect(merged.lastPage == 42)
    }
}
