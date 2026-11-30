import CoreGraphics
import Foundation

// MARK: - Models (spec 01 §3.3)

struct AyahRect: Codable, Hashable, Sendable {
    let x: CGFloat
    let y: CGFloat
    let w: CGFloat
    let h: CGFloat

    var cgRect: CGRect { CGRect(x: x, y: y, width: w, height: h) }

    func contains(_ px: CGFloat, _ py: CGFloat) -> Bool {
        px >= x && px <= x + w && py >= y && py <= y + h
    }

    /// Squared distance from a point to the rect (0 inside).
    func distanceSquared(_ px: CGFloat, _ py: CGFloat) -> CGFloat {
        let dx = max(x - px, 0, px - (x + w))
        let dy = max(y - py, 0, py - (y + h))
        return dx * dx + dy * dy
    }
}

struct AyahMarker: Codable, Hashable, Identifiable, Sendable {
    let page: Int
    let verseKey: String
    let surahNumber: Int
    let surahNameAr: String
    let surahNameEn: String
    let ayahNumber: Int
    let textUthmani: String
    let textImlaei: String
    let juz: Int
    let hizb: Int
    let rub: Int
    let isSajdah: Bool
    let sajdahNumber: Int?
    let centerX: CGFloat
    let centerY: CGFloat
    let rects: [AyahRect]

    var id: String { verseKey }

    enum CodingKeys: String, CodingKey {
        case page, juz, hizb, rub, rects
        case verseKey = "verse_key"
        case surahNumber = "surah_number"
        case surahNameAr = "surah_name_ar"
        case surahNameEn = "surah_name_en"
        case ayahNumber = "ayah_number"
        case textUthmani = "text_uthmani"
        case textImlaei = "text_imlaei"
        case isSajdah = "is_sajdah"
        case sajdahNumber = "sajdah_number"
        case centerX = "center_x"
        case centerY = "center_y"
    }

    /// Union of the line bands, in image pixels.
    var bounds: CGRect {
        rects.map(\.cgRect).reduce(CGRect.null) { $0.union($1) }
    }
}

struct HizbMarker: Hashable, Sendable {
    let page: Int
    let verseKey: String
    let juz: Int
    let hizb: Int
    let quarter: Int
    let bounds: AyahRect
}

struct SurahEntry: Identifiable, Hashable, Sendable {
    let number: Int
    let nameAr: String
    let firstPage: Int
    let lastPage: Int
    let ayahCount: Int
    var id: Int { number }
}

struct JuzEntry: Identifiable, Hashable, Sendable {
    let number: Int
    let firstPage: Int
    let ayahCount: Int
    var id: Int { number }
}

/// A printed division (juz / hizb / quarter of hizb).
struct Division: Hashable, Sendable {
    let juz: Int
    let hizb: Int
    let quarter: Int

    var hizbLabel: String {
        let n = Arabic.digits(hizb)
        switch quarter {
        case 2: return "ربع الحزب \(n)"
        case 3: return "نصف الحزب \(n)"
        case 4: return "ثلاثة أرباع الحزب \(n)"
        default: return "الحزب \(n)"
        }
    }
}

// MARK: - Store

/// Everything read from `Mushaf/data/*.json`, loaded once off the main thread.
final class QuranData: Sendable {
    static let pageCount = 604
    static let imageWidth: CGFloat = 1106
    static let imageHeight: CGFloat = 1789

    let markers: [AyahMarker]
    let byPage: [Int: [AyahMarker]]
    let byKey: [String: AyahMarker]
    let orderIndex: [String: Int]
    let surahs: [SurahEntry]
    let juzs: [JuzEntry]
    let hizbStars: [Int: [HizbMarker]]

    init(markers: [AyahMarker], hizbStars: [Int: [HizbMarker]]) {
        self.markers = markers
        byPage = Dictionary(grouping: markers, by: \.page)
        byKey = Dictionary(markers.map { ($0.verseKey, $0) }, uniquingKeysWith: { a, _ in a })
        orderIndex = Dictionary(markers.enumerated().map { ($1.verseKey, $0) }, uniquingKeysWith: { a, _ in a })
        self.hizbStars = hizbStars

        var surahMap: [Int: (name: String, first: Int, last: Int, count: Int)] = [:]
        for m in markers {
            var e = surahMap[m.surahNumber] ?? (m.surahNameAr, m.page, m.page, 0)
            e.first = min(e.first, m.page)
            e.last = max(e.last, m.page)
            e.count = max(e.count, m.ayahNumber)
            surahMap[m.surahNumber] = e
        }
        surahs = surahMap.keys.sorted().map { n in
            let e = surahMap[n]!
            return SurahEntry(number: n, nameAr: e.name, firstPage: e.first, lastPage: e.last, ayahCount: e.count)
        }

        var juzMap: [Int: (first: Int, count: Int)] = [:]
        for m in markers {
            var e = juzMap[m.juz] ?? (m.page, 0)
            e.first = min(e.first, m.page)
            e.count += 1
            juzMap[m.juz] = e
        }
        juzs = juzMap.keys.sorted().map { JuzEntry(number: $0, firstPage: juzMap[$0]!.first, ayahCount: juzMap[$0]!.count) }
    }

    func markers(onPage page: Int) -> [AyahMarker] { byPage[page] ?? [] }

    func surah(_ number: Int) -> SurahEntry? {
        guard number >= 1, number <= surahs.count else { return nil }
        return surahs[number - 1]
    }

    func surahName(_ number: Int) -> String { surah(number)?.nameAr ?? Arabic.digits(number) }

    func marker(surah: Int, ayah: Int) -> AyahMarker? { byKey["\(surah):\(ayah)"] }

    /// Previous/next ayah in mushaf order (crosses surahs).
    func neighbour(of marker: AyahMarker, offset: Int) -> AyahMarker? {
        guard let i = orderIndex[marker.verseKey] else { return nil }
        let j = i + offset
        return markers.indices.contains(j) ? markers[j] : nil
    }

    /// `pos*100/span` within the surah's page range (spec 01 §3.7).
    func surahProgressPercent(page: Int, surah number: Int) -> Int {
        guard let s = surah(number) else { return 0 }
        let span = s.lastPage - s.firstPage + 1
        let pos = min(max(page - s.firstPage + 1, 1), span)
        return pos * 100 / span
    }

    /// Divisions starting on / inside the page (spec 01 §3.6).
    func position(onPage page: Int) -> (start: Division, boundary: Division?)? {
        let ayahs = markers(onPage: page).sorted { ($0.surahNumber, $0.ayahNumber) < ($1.surahNumber, $1.ayahNumber) }
        var divisions: [Division] = []
        for a in ayahs {
            guard (1...30).contains(a.juz), (1...60).contains(a.hizb), (1...240).contains(a.rub),
                  (a.hizb - 1) / 2 + 1 == a.juz, (a.rub - 1) / 4 + 1 == a.hizb else { return nil }
            let d = Division(juz: a.juz, hizb: a.hizb, quarter: (a.rub - 1) % 4 + 1)
            if divisions.last != d, !divisions.contains(d) { divisions.append(d) }
        }
        guard let first = divisions.first else { return nil }
        return (first, divisions.count > 1 ? divisions[1] : nil)
    }

    // MARK: Loading

    static func load() async throws -> QuranData {
        try await Task.detached(priority: .userInitiated) {
            let base = Bundle.main.url(forResource: "Mushaf", withExtension: nil)!
            let regionsURL = base.appending(path: "data/ayah_regions.json")
            let regions = try JSONDecoder().decode(RegionsFile.self, from: Data(contentsOf: regionsURL))
            let stars = (try? loadHizbStars(base.appending(path: "data/hizb_markers.json"), markers: regions.records)) ?? [:]
            return QuranData(markers: regions.records, hizbStars: stars)
        }.value
    }

    private struct RegionsFile: Decodable {
        let records: [AyahMarker]
    }

    private struct StarsFile: Decodable {
        struct Record: Decodable {
            let page: Int
            let verse_key: String
            let juz: Int
            let hizb: Int
            let rub: Int
            let x, y, w, h: CGFloat
        }
        let records: [Record]
    }

    /// Strict validation; any mismatch drops the whole file (spec 01 §3.4).
    private static func loadHizbStars(_ url: URL, markers: [AyahMarker]) throws -> [Int: [HizbMarker]] {
        let file = try JSONDecoder().decode(StarsFile.self, from: Data(contentsOf: url))
        var firstOfRub: [Int: AyahMarker] = [:]
        for m in markers where firstOfRub[m.rub] == nil { firstOfRub[m.rub] = m }
        var seen = Set<String>()
        var result: [Int: [HizbMarker]] = [:]
        for r in file.records {
            guard let a = firstOfRub[r.rub], a.verseKey == r.verse_key, seen.insert(r.verse_key).inserted,
                  a.page == r.page, a.juz == r.juz, a.hizb == r.hizb,
                  r.w > 0, r.h > 0, r.x >= 0, r.y >= 0, r.x + r.w <= imageWidth, r.y + r.h <= imageHeight
            else { throw CocoaError(.fileReadCorruptFile) }
            let star = HizbMarker(page: r.page, verseKey: r.verse_key, juz: r.juz, hizb: r.hizb,
                                  quarter: (r.rub - 1) % 4 + 1, bounds: AyahRect(x: r.x, y: r.y, w: r.w, h: r.h))
            result[r.page, default: []].append(star)
        }
        return result
    }
}

// MARK: - Even juz layout (spec 01 §3.5 — deliberately even, do not "fix")

enum JuzLayout {
    static func position(of page: Int) -> (juz: Int, pageInJuz: Int, pagesInJuz: Int) {
        let p = min(max(page, 1), QuranData.pageCount)
        if p <= 21 { return (1, p, 21) }
        if p >= 582 { return (30, p - 581, 23) }
        let juz = 2 + (p - 22) / 20
        let start = 22 + (juz - 2) * 20
        return (juz, p - start + 1, 20)
    }

    static func range(ofJuz juz: Int) -> ClosedRange<Int> {
        switch juz {
        case 1: return 1...21
        case 30: return 582...604
        default:
            let start = 22 + (juz - 2) * 20
            return start...(start + 19)
        }
    }
}
