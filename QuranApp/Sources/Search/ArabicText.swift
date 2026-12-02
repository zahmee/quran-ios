import Foundation

/// Arabic folding, light stemming and word alignment (spec 02 §6.1, §6.4, §6.5).
/// All work happens on UTF-16 units, exactly like the Kotlin original.
enum ArabicText {
    /// Removes diacritics / Quranic annotation marks and unifies letter variants.
    static func normalize(_ s: String) -> String {
        var out: [UInt16] = []
        out.reserveCapacity(s.utf16.count)
        for u in s.utf16 {
            switch u {
            case 0x064B...0x0655, 0x06D6...0x06ED, 0x0670, 0x0640: continue
            case 0x0623, 0x0625, 0x0622, 0x0671: out.append(0x0627)
            case 0x0649, 0x0626: out.append(0x064A)
            case 0x0624: out.append(0x0648)
            case 0x0629: out.append(0x0647)
            default: out.append(u)
            }
        }
        return String(utf16CodeUnits: out, count: out.count)
    }

    static func foldWords(_ s: String) -> [String] {
        normalize(s).split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    }

    static func foldPhrase(_ s: String) -> String { foldWords(s).joined(separator: " ") }

    /// Kotlin `trim()`: strips every char ≤ U+0020 from both ends.
    static func ktTrim(_ s: String) -> String {
        let u = Array(s.utf16)
        var a = 0, b = u.count
        while a < b, u[a] <= 0x20 { a += 1 }
        while b > a, u[b - 1] <= 0x20 { b -= 1 }
        return String(utf16CodeUnits: Array(u[a..<b]), count: b - a)
    }

    // MARK: Light stemmer

    private static let suffixes = ["هما", "كما", "هم", "هن", "كم", "كن", "نا", "ها", "ون", "ين", "ات", "ان", "وا", "ه", "ي"]
    private static let articlePrefixes = ["وال", "فال", "بال", "كال", "لل", "ال"]
    private static let particlePrefixes = ["و", "ف", "ب", "ك", "ل"]

    static func lightStem(_ text: String) -> String {
        text.split(separator: " ", omittingEmptySubsequences: true).map { stemWord(String($0)) }.joined(separator: " ")
    }

    static func stemWord(_ word: String) -> String {
        var w = word
        for s in suffixes where w.hasSuffix(s) {
            if w.utf16.count - s.utf16.count >= 4 { w = String(w.utf16.dropLast(s.utf16.count))! }
            break
        }
        for p in articlePrefixes where w.hasPrefix(p) {
            return w.utf16.count - p.utf16.count >= 3 ? String(w.utf16.dropFirst(p.utf16.count))! : w
        }
        for p in particlePrefixes where w.hasPrefix(p) {
            return w.utf16.count - p.utf16.count >= 4 ? String(w.utf16.dropFirst(p.utf16.count))! : w
        }
        return w
    }

    // MARK: Word alignment (imlaa'i → Uthmani)

    /// For each imlaa'i word i: map[2i] = first Uthmani word, map[2i+1] = last. nil when it fails (72:16).
    static func alignWords(_ imlaei: [String], _ uthmani: [String]) -> [Int]? {
        func skeleton(_ w: String) -> String {
            String(String.UnicodeScalarView(w.unicodeScalars.filter { !["ا", "و", "ي", "ء"].contains(Character($0)) }))
        }
        let si = imlaei.map(skeleton), su = uthmani.map(skeleton)
        let n = si.count, m = su.count
        var map = [Int](repeating: 0, count: 2 * n)
        func pair(_ a: Int, _ first: Int, _ last: Int) { map[2 * a] = first; map[2 * a + 1] = last }
        func nextAgrees(_ a: Int, _ b: Int) -> Bool {
            (a >= n || b >= m) ? (a >= n && b >= m) : si[a] == su[b]
        }
        func concat(_ arr: [String], _ from: Int, _ k: Int) -> String { arr[from..<(from + k)].joined() }

        var a = 0, b = 0
        outer: while a < n && b < m {
            if si[a] == su[b] { pair(a, b, b); a += 1; b += 1; continue }
            let extra = (n - a) - (m - b)
            for k in 2...3 {
                if a + k > n || concat(si, a, k) != su[b] { continue }
                if extra < k - 1 && !nextAgrees(a + k, b + 1) { continue }
                for t in 0..<k { pair(a + t, b, b) }
                a += k; b += 1
                continue outer
            }
            for k in 2...3 {
                if b + k > m || si[a] != concat(su, b, k) { continue }
                if -extra < k - 1 && !nextAgrees(a + 1, b + k) { continue }
                pair(a, b, b + k - 1)
                a += 1; b += k
                continue outer
            }
            pair(a, b, b); a += 1; b += 1
        }
        return (a == n && b == m) ? map : nil
    }

    // MARK: Arabic count phrases

    static func count(_ n: Int, one: String, two: String, few: String, many: String, mod100: Bool = true) -> String {
        let r = mod100 ? n % 100 : n
        switch n {
        case 1: return one
        case 2: return two
        default: return (3...10).contains(r) ? "\(Arabic.digits(n)) \(few)" : "\(Arabic.digits(n)) \(many)"
        }
    }

    static func ayahs(_ n: Int, mod100: Bool = true) -> String {
        count(n, one: "آية واحدة", two: "آيتان", few: "آيات", many: "آية", mod100: mod100)
    }

    static func words(_ n: Int) -> String { count(n, one: "كلمة واحدة", two: "كلمتان", few: "كلمات", many: "كلمة") }
    static func surahs(_ n: Int) -> String { count(n, one: "سورة واحدة", two: "سورتان", few: "سور", many: "سورة", mod100: false) }
    static func places(_ n: Int) -> String { count(n, one: "موضع واحد", two: "موضعان", few: "مواضع", many: "موضعًا") }
    static func forms(_ n: Int) -> String { count(n, one: "صيغة واحدة", two: "صيغتين", few: "صيغ", many: "صيغة") }

    /// `oblique` is the dual after a verb or a preposition: «اقرأ صفحتين», against «تبقى صفحتان».
    static func pages(_ n: Int, oblique: Bool = false) -> String {
        count(n, one: "صفحة واحدة", two: oblique ? "صفحتين" : "صفحتان", few: "صفحات", many: "صفحة")
    }

    static func sessions(_ n: Int) -> String { count(n, one: "جلسة واحدة", two: "جلستان", few: "جلسات", many: "جلسة") }
    static func notes(_ n: Int) -> String { count(n, one: "ملاحظة واحدة", two: "ملاحظتان", few: "ملاحظات", many: "ملاحظة") }

    /// `bare` drops «واحدة», for a part of a longer phrase: «ساعة و٥ دقائق».
    static func minutes(_ n: Int, bare: Bool = false) -> String {
        count(n, one: bare ? "دقيقة" : "دقيقة واحدة", two: "دقيقتان", few: "دقائق", many: "دقيقة")
    }

    static func hours(_ n: Int, bare: Bool = false) -> String {
        count(n, one: bare ? "ساعة" : "ساعة واحدة", two: "ساعتان", few: "ساعات", many: "ساعة")
    }
}
