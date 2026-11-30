import Foundation

/// Folded text split into single-space separated words, with UTF-16 word starts (spec 02 §6.2).
struct FoldedWords: @unchecked Sendable {
    let text: String
    let ns: NSString
    let starts: [Int]

    init(_ text: String) {
        self.text = text
        ns = text as NSString
        var s = [0]
        for (i, u) in text.utf16.enumerated() where u == 0x20 { s.append(i + 1) }
        starts = s
    }

    var wordCount: Int { text.isEmpty ? 0 : starts.count }

    func contains(_ q: String) -> Bool { ns.range(of: q, options: .literal).location != NSNotFound }

    func wordAt(_ offset: Int) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    func wordEnd(_ w: Int) -> Int { w + 1 < starts.count ? starts[w + 1] - 1 : ns.length }

    /// Every (overlapping) occurrence: first word, last word, and whether it sits on whole-word boundaries.
    func forEachMatch(_ q: String, _ body: (Int, Int, Bool) -> Void) {
        let qLen = (q as NSString).length
        guard qLen > 0 else { return }
        var from = 0
        while from <= ns.length - qLen {
            let r = ns.range(of: q, options: .literal, range: NSRange(location: from, length: ns.length - from))
            if r.location == NSNotFound { break }
            let start = r.location, end = start + qLen
            let first = wordAt(start), last = wordAt(end - 1)
            let prefix = ns.substring(with: NSRange(location: starts[first], length: start - starts[first]))
            let suffix = ns.substring(with: NSRange(location: end, length: wordEnd(last) - end))
            body(first, last, AyahSearchIndex.wordPrefixes.contains(prefix) && AyahSearchIndex.wordEndings.contains(suffix))
            from = start + 1
        }
    }
}

enum SearchTier: Int, Sendable {
    case verse, word, partial, stemmed, root
}

struct SearchHit: Identifiable, Sendable {
    let marker: AyahMarker
    let tier: SearchTier
    /// UTF-16 ranges in `marker.textUthmani`.
    let highlights: [NSRange]
    var id: String { marker.verseKey }
}

struct SurahHit: Identifiable, Sendable {
    let number: Int
    let nameAr: String
    let firstPage: Int
    var id: Int { number }
}

/// Search over the 6236 ayahs in both orthographies (spec 02 §6.2–6.3).
final class AyahSearchIndex: Sendable {
    static let wordPrefixes: Set<String> = [
        "", "و", "ف", "ب", "ك", "ل", "س", "ال", "وال", "فال", "بال", "كال", "لل", "ولل", "فلل",
        "وب", "فب", "ول", "فل", "وك", "فك", "وس", "فس",
    ]
    static let singleEndings = ["ه", "ها", "هم", "هما", "هن", "ك", "كم", "كما", "كن", "نا", "ني", "ي",
                                "ون", "ين", "ان", "ات", "وا", "ت", "تم", "تن", "تما", "ا"]
    static let wordEndings: Set<String> = {
        var s: Set<String> = [""]
        for a in singleEndings {
            s.insert(a)
            for b in singleEndings { s.insert(a + b) }
        }
        return s
    }()

    struct Entry: Sendable {
        let marker: AyahMarker
        let uthmani: FoldedWords
        let uthmaniSpans: [Int]
        let imlaei: FoldedWords
        let stemmed: FoldedWords
        let imlaeiToUthmani: [Int]?
    }

    struct Surah: Sendable {
        let number: Int
        let nameAr: String
        let folded: String
        let firstPage: Int
    }

    let entries: [Entry]
    let surahs: [Surah]
    private let byKey: [String: Int]

    init(markers: [AyahMarker]) {
        var entries: [Entry] = []
        var surahs: [Surah] = []
        entries.reserveCapacity(markers.count)
        for m in markers {
            if surahs.last?.number != m.surahNumber {
                surahs.append(Surah(number: m.surahNumber, nameAr: m.surahNameAr,
                                    folded: ArabicText.foldPhrase(m.surahNameAr), firstPage: m.page))
            }
            // Tokenize on ' ' keeping empty tokens; spans are UTF-16 offsets into the original text.
            let units = Array(m.textUthmani.utf16)
            var words: [String] = [], spans: [Int] = []
            var start = 0
            for i in 0...units.count where i == units.count || units[i] == 0x20 {
                let token = String(utf16CodeUnits: Array(units[start..<i]), count: i - start)
                let folded = ArabicText.normalize(token)
                if !folded.isEmpty { words.append(folded); spans.append(start); spans.append(i) }
                start = i + 1
            }
            let imlaeiWords = ArabicText.foldWords(m.textImlaei)
            let imlaei = FoldedWords(imlaeiWords.joined(separator: " "))
            entries.append(Entry(
                marker: m,
                uthmani: FoldedWords(words.joined(separator: " ")),
                uthmaniSpans: spans,
                imlaei: imlaei,
                stemmed: FoldedWords(ArabicText.lightStem(imlaei.text)),
                imlaeiToUthmani: ArabicText.alignWords(imlaeiWords, words)
            ))
        }
        self.entries = entries
        self.surahs = surahs
        byKey = Dictionary(entries.enumerated().map { ($1.marker.verseKey, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private struct Marks {
        var whole: [Bool]
        var part: [Bool]
        var anyWhole = false

        init(_ n: Int) { whole = Array(repeating: false, count: n); part = whole }

        mutating func add(_ f: Int, _ l: Int, _ isWhole: Bool) {
            if isWhole { anyWhole = true }
            guard f <= l else { return }
            for w in f...l where w >= 0 && w < whole.count {
                if isWhole { whole[w] = true } else { part[w] = true }
            }
        }

        mutating func addImlaei(_ map: [Int]?, _ first: Int, _ last: Int, _ isWhole: Bool) {
            guard let map, 2 * last + 1 < map.count else {
                if isWhole { anyWhole = true }
                return
            }
            add(map[2 * first], map[2 * last + 1], isWhole)
        }
    }

    private func spans(_ entry: Entry, _ marked: [Bool]) -> [NSRange] {
        var result: [NSRange] = []
        var w = 0
        while w < marked.count {
            guard marked[w] else { w += 1; continue }
            var last = w
            while last + 1 < marked.count && marked[last + 1] { last += 1 }
            let s = entry.uthmaniSpans[2 * w], e = entry.uthmaniSpans[2 * last + 1]
            result.append(NSRange(location: s, length: e - s))
            w = last + 1
        }
        return result
    }

    // swiftlint:disable:next force_try
    nonisolated(unsafe) private static let verseKeyRegex = try! NSRegularExpression(pattern: "^\\s*([0-9]{1,3})\\s*[:：]\\s*([0-9]{1,3})\\s*$")

    func search(_ query: String, limit: Int = .max) -> (surahs: [SurahHit], ayahs: [SearchHit]) {
        let raw = ArabicText.ktTrim(query)
        guard !raw.isEmpty, limit > 0 else { return ([], []) }

        // The Arabic keyboard types «٢:٢٥٥»; read it as 2:255.
        let western = String(raw.unicodeScalars.map { s -> Character in
            switch s.value {
            case 0x0660...0x0669: Character(Unicode.Scalar(0x30 + s.value - 0x0660)!)
            case 0x06F0...0x06F9: Character(Unicode.Scalar(0x30 + s.value - 0x06F0)!)
            default: Character(s)
            }
        })
        let ns = western as NSString
        if let m = Self.verseKeyRegex.firstMatch(in: western, range: NSRange(location: 0, length: ns.length)) {
            let key = "\(ns.substring(with: m.range(at: 1))):\(ns.substring(with: m.range(at: 2)))"
            if let i = byKey[key] { return ([], [SearchHit(marker: entries[i].marker, tier: .verse, highlights: [])]) }
        }

        let q = ArabicText.foldPhrase(raw)
        guard !q.isEmpty else { return ([], []) }

        let surahHits = surahs.filter { $0.folded.contains(q) }
            .map { SurahHit(number: $0.number, nameAr: $0.nameAr, firstPage: $0.firstPage) }

        var word: [SearchHit] = [], partial: [SearchHit] = []
        var reached = [Bool](repeating: false, count: entries.count)
        for (i, e) in entries.enumerated() {
            let inImlaei = e.imlaei.contains(q), inUthmani = e.uthmani.contains(q)
            guard inImlaei || inUthmani else { continue }
            reached[i] = true
            var marks = Marks(e.uthmani.wordCount)
            if inImlaei { e.imlaei.forEachMatch(q) { f, l, w in marks.addImlaei(e.imlaeiToUthmani, f, l, w) } }
            if inUthmani { e.uthmani.forEachMatch(q) { f, l, w in marks.add(f, l, w) } }
            if marks.anyWhole {
                word.append(SearchHit(marker: e.marker, tier: .word, highlights: spans(e, marks.whole)))
            } else {
                partial.append(SearchHit(marker: e.marker, tier: .partial, highlights: spans(e, marks.part)))
            }
        }

        var stemmed: [SearchHit] = []
        let sq = ArabicText.lightStem(q)
        if !sq.isEmpty, word.count + partial.count < limit {
            for (i, e) in entries.enumerated() where !reached[i] && e.stemmed.contains(sq) {
                var marks = Marks(e.uthmani.wordCount)
                e.stemmed.forEachMatch(sq) { f, l, _ in marks.addImlaei(e.imlaeiToUthmani, f, l, false) }
                stemmed.append(SearchHit(marker: e.marker, tier: .stemmed, highlights: spans(e, marks.part)))
            }
        }
        return (surahHits, Array((word + partial + stemmed).prefix(limit)))
    }

    /// Ayahs holding the given Uthmani word indices (root search).
    func hits(at words: [String: Set<Int>]) -> [SearchHit] {
        entries.compactMap { e in
            guard let set = words[e.marker.verseKey] else { return nil }
            var marked = [Bool](repeating: false, count: e.uthmani.wordCount)
            for w in set where w >= 0 && w < marked.count { marked[w] = true }
            return SearchHit(marker: e.marker, tier: .root, highlights: spans(e, marked))
        }
    }
}

// MARK: - Root search (spec 02 §6.6)

struct QuranRoot: Identifiable, Hashable, Sendable {
    struct Form: Hashable, Sendable { let text: String; let count: Int }
    let id: Int
    let root: String
    let wordCount: Int
    let ayahCount: Int
    let forms: [Form]
}

final class RootSearch: Sendable {
    let roots: [QuranRoot]
    private let byRoot: [String: [QuranRoot]]
    private let byForm: [String: [QuranRoot]]

    init(roots: [QuranRoot]) {
        self.roots = roots
        var r: [String: [QuranRoot]] = [:], f: [String: [QuranRoot]] = [:]
        for root in roots {
            r[ArabicText.normalize(root.root), default: []].append(root)
            for form in root.forms {
                let key = ArabicText.normalize(form.text).replacingOccurrences(of: " ", with: "")
                if !(f[key]?.contains(root) ?? false) { f[key, default: []].append(root) }
            }
        }
        byRoot = r
        byForm = f
    }

    static func parseForms(_ raw: String) -> [QuranRoot.Form] {
        raw.split(separator: "\n").compactMap { line in
            guard let tab = line.firstIndex(of: "\t"), tab > line.startIndex,
                  let count = Int(line[line.index(after: tab)...]) else { return nil }
            return QuranRoot.Form(text: String(line[..<tab]), count: count)
        }
    }

    private static let prefixes = ["وال", "فال", "بال", "كال", "ولل", "فلل", "لل", "ال", "و", "ف", "ب", "ك", "ل"]

    func match(_ query: String) -> [QuranRoot] {
        let q = ArabicText.normalize(ArabicText.ktTrim(query))
        guard q.utf16.count >= 2, !q.contains(" ") else { return [] }
        var found: [QuranRoot] = []
        func add(_ list: [QuranRoot]?) {
            for r in (list ?? []).sorted(by: { $0.wordCount > $1.wordCount }) where !found.contains(r) { found.append(r) }
        }
        add(byRoot[q])
        add(byForm[q])
        if found.isEmpty {
            for p in Self.prefixes {
                guard q.hasPrefix(p), q.utf16.count - p.utf16.count >= 2 else { continue }
                let rest = String(q.utf16.dropFirst(p.utf16.count))!
                add(byForm[rest])
                if p.hasSuffix("لل") { add(byForm["ال" + rest]) }
                if !found.isEmpty { break }
            }
            return Array(found.sorted { $0.wordCount > $1.wordCount }.prefix(3))
        }
        return Array(found.prefix(3))
    }

    /// `ayahKey:word:form` items → verseKey → word indices (optionally one form only).
    static func words(fromOccurrences raw: String, form: Int?) -> [String: Set<Int>] {
        var map: [String: Set<Int>] = [:]
        for item in raw.split(separator: " ") {
            let parts = item.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 3 else { continue }
            if let form, parts[2] != form { continue }
            map["\(parts[0] / 1000):\(parts[0] % 1000)", default: []].insert(parts[1])
        }
        return map
    }
}
