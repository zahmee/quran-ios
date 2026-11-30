import Foundation

// MARK: - Models (spec 02 §3)

enum TafsirRowKind: Sendable {
    case surahTitle, revelationPlace, basmala, quranText, ayahTafsir, supplement, divider, prose

    static func from(_ source: String) -> Self {
        switch source {
        case "اسم السورة": .surahTitle
        case "مكان نزول السورة": .revelationPlace
        case "البسملة": .basmala
        case "المقطع": .quranText
        case "تفسير آية", "تكملة تفسير الآية": .ayahTafsir
        case "تكملة من الموسوعة": .supplement
        case "نجوم": .divider
        default: .prose
        }
    }
}

struct TafsirPassageRow: Hashable, Sendable {
    let kind: TafsirRowKind
    let fromAyah: Int
    let toAyah: Int
    let text: String
    let notes: [String]

    func covers(_ ayah: Int) -> Bool { fromAyah >= 1 && fromAyah <= ayah && ayah <= toAyah }

    var plainText: String {
        text.replacingOccurrences(of: "⟦\\d+⟧", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseNotes(_ raw: String) -> [String] {
        raw.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

struct TafsirPassage: Sendable {
    let rows: [TafsirPassageRow]
    let ayah: Int

    var focusRows: [Int] {
        rows.indices.filter { (rows[$0].kind == .ayahTafsir || rows[$0].kind == .supplement) && rows[$0].covers(ayah) }
    }

    var hasOwnTafsir: Bool { !focusRows.isEmpty }

    var focusIndex: Int {
        focusRows.first ?? rows.firstIndex { $0.kind == .quranText && $0.covers(ayah) } ?? 0
    }

    var shareRows: [TafsirPassageRow] {
        hasOwnTafsir ? focusRows.map { rows[$0] } : rows.filter { [.ayahTafsir, .supplement, .prose].contains($0.kind) }
    }

    var shareText: String { shareRows.map(\.plainText).joined(separator: "\n\n") }
    var sharesSupplement: Bool { shareRows.contains { $0.kind == .supplement } }
}

struct GharibMeaning: Hashable, Sendable {
    let word: String
    let meaning: String
}

struct AyahExplanation: Sendable {
    let muyassar: String?
    let meanings: [GharibMeaning]
    let saadi: TafsirPassage?
    let mukhtasar: String?
    let nozool: TafsirPassageRow?
}

struct SurahCard: Sendable {
    struct Section: Hashable, Sendable { let title: String; let row: TafsirPassageRow }
    let revelationPlace: String
    let revelationOrder: Int
    let surahClass: String
    let sajdahAyahs: [Int]
    let goal: String
    let sections: [Section]
    let beginType: String?
    let wordCount: Int?

    static func sajdahPlaces(_ list: [Int]) -> String {
        list.map { "الآية \(Arabic.digits($0))" }.joined(separator: "، و")
    }

    func summary(name: String, ayahCount: Int) -> String {
        var s = "سورة \(name): \(revelationPlace)، \(ArabicText.ayahs(ayahCount))، ترتيبها في النزول \(Arabic.digits(revelationOrder))، ومن \(surahClass)."
        if !sajdahAyahs.isEmpty { s += "\nفيها سجدة تلاوة: \(Self.sajdahPlaces(sajdahAyahs))." }
        s += "\nمقصدها: \(goal)"
        return s
    }
}

struct TajweedNote: Sendable {
    let fromAyah: Int
    let toAyah: Int
    let text: String
}

enum MukhtasarText {
    static func plain(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_([^_\n]+)_", with: "$1", options: .regularExpression)
    }
}

enum SharedText {
    static func limit(_ text: String, max: Int = 30_000) -> String {
        guard text.count > max else { return text }
        var cut = String(text.prefix(max))
        if let i = cut.lastIndex(where: { $0 == " " || $0 == "\n" }), cut.distance(from: cut.startIndex, to: i) > max / 2 {
            cut = String(cut[..<i])
        }
        while cut.last?.isWhitespace == true { cut.removeLast() }
        return cut + " … (مقتطع)"
    }
}

// MARK: - Repository

/// Reads the two bundled content databases (opened read-only, immutable).
final class ContentRepository: Sendable {
    static let shared = ContentRepository()

    private let quran: SQLiteDB?
    private let extras: SQLiteDB?

    private init() {
        let base = Bundle.main.url(forResource: "Mushaf", withExtension: nil)!.appending(path: "databases")
        quran = try? SQLiteDB(readOnly: base.appending(path: "quran_content_v4.db"))
        extras = try? SQLiteDB(readOnly: base.appending(path: "center_extras_v4.db"))
    }

    func explanation(surah: Int, ayah: Int) throws -> AyahExplanation {
        guard let db = quran else { throw CocoaError(.fileReadNoSuchFile) }
        let key = "\(surah):\(ayah)"
        let muyassar = (try db.query("SELECT text_html FROM tafsir_ayah WHERE verse_key = ?", [.s(key)]).first?[0].string)
            .map { $0.replacingOccurrences(of: "\u{FD61}", with: "\u{FD3F}").replacingOccurrences(of: "\u{FD60}", with: "\u{FD3E}") }
        let meanings = try db.query("""
            SELECT entry.word, entry.meaning FROM gharib_entry AS entry
            JOIN gharib_ayah_map AS ayah_map ON ayah_map.entry_id = entry.id
            WHERE ayah_map.verse_key = ? ORDER BY ayah_map.sort_order ASC, entry.id ASC
            """, [.s(key)]).map { GharibMeaning(word: $0[0].string, meaning: $0[1].string) }
        let saadiRows = try passageRows(db, source: "saadi", key: key)
        let mukhtasar = try passageRows(db, source: "mukhtasar", key: key).first?.text
        let nozool = try db.query("SELECT text, notes FROM ayah_nozool WHERE verse_key = ?", [.s(key)]).first.map {
            TafsirPassageRow(kind: .prose, fromAyah: ayah, toAyah: ayah, text: $0[0].string, notes: TafsirPassageRow.parseNotes($0[1].string))
        }
        return AyahExplanation(
            muyassar: muyassar, meanings: meanings,
            saadi: saadiRows.isEmpty ? nil : TafsirPassage(rows: saadiRows, ayah: ayah),
            mukhtasar: mukhtasar, nozool: nozool
        )
    }

    private func passageRows(_ db: SQLiteDB, source: String, key: String) throws -> [TafsirPassageRow] {
        try db.query("""
            SELECT kind, from_ayah, to_ayah, text, notes FROM tafsir_passage
            WHERE source_id = ? AND group_id = (SELECT group_id FROM tafsir_ayah_group WHERE source_id = ? AND verse_key = ?)
            ORDER BY row_id ASC
            """, [.s(source), .s(source), .s(key)]).map {
            TafsirPassageRow(kind: .from($0[0].string), fromAyah: $0[1].int, toAyah: $0[2].int,
                             text: $0[3].string, notes: TafsirPassageRow.parseNotes($0[4].string))
        }
    }

    func pageFawaed(_ page: Int) -> [String] {
        (try? extras?.query("SELECT text FROM page_fawaed WHERE page = ? ORDER BY position", [.i(page)]))?.map { $0[0].string } ?? []
    }

    func tajweed(surah: Int, ayah: Int) -> TajweedNote? {
        (try? extras?.query("SELECT from_ayah, to_ayah, text FROM ayah_tajweed WHERE surah_number = ? AND from_ayah <= ? AND to_ayah >= ? LIMIT 1",
                            [.i(surah), .i(ayah), .i(ayah)]))?.first.map { TajweedNote(fromAyah: $0[0].int, toAyah: $0[1].int, text: $0[2].string) }
    }

    func surahCard(_ surah: Int) -> SurahCard? {
        guard let db = extras,
              let info = try? db.query("SELECT revelation_place, revelation_order, surah_class, sajdah_ayahs, goal FROM surah_info WHERE surah_number = ?", [.i(surah)]).first
        else { return nil }
        var sections = ((try? db.query("SELECT title, text, notes FROM surah_section WHERE surah_number = ? ORDER BY position", [.i(surah)])) ?? []).map {
            SurahCard.Section(title: $0[0].string, row: TafsirPassageRow(kind: .prose, fromAyah: 0, toAyah: 0, text: $0[1].string,
                                                                        notes: TafsirPassageRow.parseNotes($0[2].string)))
        }
        let stats = try? db.query("SELECT begin_type, name_topic, word_count, char_count, repeated_ayahs, longest_words, missing_letters FROM surah_stats WHERE surah_number = ?", [.i(surah)]).first
        if let s = stats {
            var lines = ["• عدد حروفها: \(Arabic.digits(s[3].int))، وعدد كلماتها: \(Arabic.digits(s[2].int))."]
            if !s[1].string.isEmpty { lines.append("• موضوع اسمها: \(s[1].string).") }
            let repeated = s[4].string.split(separator: ",").map { Arabic.digits(String($0)) }
            if !repeated.isEmpty { lines.append("• آيات يتكرر نصها فيها: \(repeated.joined(separator: "، ")).") }
            let longest = s[5].string.split(separator: "\n").map { "{\($0)}" }
            if !longest.isEmpty { lines.append("• أطول كلماتها: \(longest.joined(separator: "، ")).") }
            let missing = s[6].string.map(String.init)
            if !missing.isEmpty { lines.append("• حروف هجاء لم ترد فيها: \(missing.joined(separator: " ")).") }
            sections.append(.init(title: "إحصاءات", row: TafsirPassageRow(kind: .prose, fromAyah: 0, toAyah: 0, text: lines.joined(separator: "\n"), notes: [])))
        }
        let begin = stats?[0].string
        return SurahCard(
            revelationPlace: info[0].string, revelationOrder: info[1].int, surahClass: info[2].string,
            sajdahAyahs: info[3].string.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) },
            goal: info[4].string, sections: sections,
            beginType: (begin?.isEmpty ?? true) ? nil : begin, wordCount: stats?[2].int
        )
    }

    func roots() -> [QuranRoot] {
        ((try? extras?.query("SELECT id, root, word_count, ayah_count, forms FROM root ORDER BY id")) ?? [])?.map {
            QuranRoot(id: $0[0].int, root: $0[1].string, wordCount: $0[2].int, ayahCount: $0[3].int, forms: RootSearch.parseForms($0[4].string))
        } ?? []
    }

    func rootOccurrences(_ id: Int) -> String {
        (try? extras?.query("SELECT occurrences FROM root WHERE id = ? LIMIT 1", [.i(id)]))?.first?[0].string ?? ""
    }
}
