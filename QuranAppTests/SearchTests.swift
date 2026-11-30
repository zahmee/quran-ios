import Foundation
import Testing
@testable import QuranApp

@Suite(.serialized)
struct SearchCorpusTests {
    static let indexTask = Task { AyahSearchIndex(markers: try await QuranData.load().markers) }
    static var index: AyahSearchIndex { get async throws { try await indexTask.value } }

    private func counts(_ q: String) async throws -> (surahs: [Int], word: Int, partial: Int, stemmed: Int, first: [String]) {
        let r = try await Self.index.search(q)
        return (r.surahs.map(\.number),
                r.ayahs.filter { $0.tier == .word }.count,
                r.ayahs.filter { $0.tier == .partial }.count,
                r.ayahs.filter { $0.tier == .stemmed }.count,
                r.ayahs.prefix(3).map(\.marker.verseKey))
    }

    // Reference values from docs/port/02-content-search.md §6.9.
    @Test(arguments: [
        ("رب", [], 871, 201, 0),
        ("الملائكة", [], 53, 0, 20),
        ("المقربين", [], 4, 0, 5),
        ("مريم", [19], 31, 0, 0),
        ("الله", [], 1731, 15, 0),
        ("داود", [], 15, 1, 0),
        ("أولئك", [], 187, 2, 0),
        ("الحي القيوم", [], 2, 0, 0),
        ("يا قوم", [], 49, 0, 0),
        ("الرحمن", [55], 48, 0, 11),
    ] as [(String, [Int], Int, Int, Int)])
    func reference(q: String, surahs: [Int], word: Int, partial: Int, stemmed: Int) async throws {
        let c = try await counts(q)
        #expect(c.surahs == surahs)
        #expect(c.word == word)
        #expect(c.partial == partial)
        #expect(c.stemmed == stemmed)
    }

    @Test func verseKey() async throws {
        let r = try await Self.index.search("2:255")
        #expect(r.ayahs.map(\.marker.verseKey) == ["2:255"])
        // The Arabic keyboard types Arabic-Indic digits.
        let arabic = try await Self.index.search("٢:٢٥٥")
        #expect(arabic.ayahs.map(\.marker.verseKey) == ["2:255"])
        #expect(r.ayahs.first?.tier == .verse)
    }

    @Test func firstKeys() async throws {
        #expect(try await counts("رب").first == ["1:2", "2:5", "2:21"])
        #expect(try await counts("الرحمن").first.prefix(2) == ["1:1", "1:3"])
    }

    @Test func rootMatch() {
        let roots = RootSearch(roots: ContentRepository.shared.roots())
        #expect(roots.roots.count == 1720)
        for q in ["رحم", "الرَّحْمَٰن", "رحمة", "ورحمة"] { #expect(roots.match(q).first?.root == "رحم") }
        #expect(roots.match("للكتاب").first?.root == "كتب")
    }
}

struct StemmerTests {
    @Test func stems() {
        for w in ["صابرين", "والصابرين", "بالصابرين", "الصابرون"] { #expect(ArabicText.lightStem(w) == "صابر") }
        #expect(ArabicText.lightStem("كتابهم") == "كتاب")
        #expect(ArabicText.lightStem("الذين امنوا") == "ذين امنوا")
        #expect(ArabicText.lightStem("رب  العلوم") == "رب علوم")
    }
}
