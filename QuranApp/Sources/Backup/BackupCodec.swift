import Foundation

/// Everything a backup carries (spec 04 §9). `settings` uses the JSON field names.
struct BackupSnapshot {
    var backupId: String
    var createdAt: Int64
    var appVersion: String
    var deviceName: String
    var settings: [String: Any]
    var bookmarks: [[String]]          // 4 slots, each 0…1 verse key
    var bookmarkNames: [String]        // 4 entries, "" = no name
    var sessions: [ReadingSession]
    var khatmas: [Khatma]
    var notes: [Note]

    var lastPage: Int { settings["lastPage"] as? Int ?? 1 }
    var visited: Set<Int> { Set(settings["visitedPages"] as? [Int] ?? []) }
    var read: Set<Int> { Set(settings["readPages"] as? [Int] ?? []) }
    var khatmaStartedAt: Int64 { settings["khatmaStartedAt"] as? Int64 ?? 0 }
}

struct BackupError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    static let unreadable = BackupError(message: "تعذر قراءة النسخة الاحتياطية أو أنها غير مكتملة.")
}

enum BackupCodec {
    static let schemaVersion = 1
    static let maxCompressed = 5 * 1024 * 1024
    static let maxExpanded = 25 * 1024 * 1024

    // MARK: Settings schema (decode defaults describe what an OLDER backup meant, not install defaults)

    private enum Field {
        case bool(String, Bool)
        case int(String, Int, ClosedRange<Int>)
        case text(String, String)
    }

    private static let fields: [Field] = [
        .bool("fillScreen", false), .bool("bigButtons", false), .bool("showClock", false), .bool("showSessionTimer", false),
        .bool("showSurahNumber", false), .bool("showSurahAyahCount", false), .bool("showSurahProgress", false),
        .bool("showJuzProgressPercent", false), .bool("showJuzProgressPages", false), .bool("showReadingPosition", false),
        .text("clockColor", "muted"), .text("sessionTimerColor", "muted"),
        .bool("showButtonPage", true), .text("buttonPageColor", "red"), .text("pageBoxColor", "muted"), .int("showHeaderButtonOpacity", 100, 25...100),
        .bool("showBottomJuzBar", false), .text("bottomJuzBarColor", "blue"),
        .int("bottomJuzBarThickness", 4, 1...24), .int("bottomJuzBarOpacity", 100, 0...100),
        .bool("showTopSurahBar", false), .text("topSurahBarColor", "green"),
        .int("topSurahBarThickness", 4, 1...24), .int("topSurahBarOpacity", 100, 0...100),
        .bool("showPageSideIndicator", true), .text("pageSideIndicatorColor", "green"),
        .int("pageSideIndicatorThickness", 4, 1...24), .int("pageSideIndicatorLength", 40, 8...240),
        .int("pageSideIndicatorOpacity", 70, 0...100),
        .bool("verticalPaging", false), .bool("keepScreenOn", true), .text("edgeMargin", "none"),
        .bool("showNoteMarks", true), .int("noteMarkOpacity", 45, 10...100),
    ]

    // MARK: Encode

    static func encode(_ s: BackupSnapshot) throws -> Data {
        var settings = s.settings
        settings["visitedPages"] = (s.settings["visitedPages"] as? [Int] ?? []).sorted()
        settings["readPages"] = (s.settings["readPages"] as? [Int] ?? []).sorted()
        let root: [String: Any] = [
            "schemaVersion": schemaVersion,
            "backupId": s.backupId,
            "createdAt": s.createdAt,
            "appVersion": String(s.appVersion.prefix(40)),
            "deviceName": String(s.deviceName.prefix(80)),
            "pageCount": QuranData.pageCount,
            "reading": [
                "settings": settings,
                "bookmarks": s.bookmarks[0].sorted(), "bookmarks2": s.bookmarks[1].sorted(),
                "bookmarks3": s.bookmarks[2].sorted(), "bookmarks4": s.bookmarks[3].sorted(),
                "bookmarkNames": s.bookmarkNames,
            ] as [String: Any],
            "sessions": s.sessions.sorted { $0.startedAt > $1.startedAt }.map {
                ["id": $0.id, "startedAt": $0.startedAt, "endedAt": $0.endedAt, "startPage": $0.startPage,
                 "endPage": $0.endPage, "pagesRead": $0.pagesRead, "durationMs": $0.durationMs] as [String: Any]
            },
            "khatmas": s.khatmas.sorted { $0.completedAt > $1.completedAt }.map {
                ["id": $0.id, "completedAt": $0.completedAt, "startedAt": $0.startedAt,
                 "durationDays": $0.durationDays, "pagesRead": $0.pagesRead] as [String: Any]
            },
            "notes": s.notes.sorted { ($0.surah, $0.ayah) < ($1.surah, $1.ayah) }.map {
                ["surah": $0.surah, "ayah": $0.ayah, "text": $0.text, "createdAt": $0.createdAt, "updatedAt": $0.updatedAt] as [String: Any]
            },
        ]
        let json = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        guard json.count <= maxExpanded else { throw BackupError(message: "حجم النسخة الاحتياطية أكبر من الحد المدعوم حالياً.") }
        let gz = try Gzip.compress(json)
        guard gz.count <= maxCompressed else { throw BackupError(message: "حجم النسخة الاحتياطية أكبر من الحد المدعوم حالياً.") }
        return gz
    }

    // MARK: Decode

    static func decode(_ gz: Data, ayahCount: (Int) -> Int) throws -> BackupSnapshot {
        guard (1...maxCompressed).contains(gz.count) else { throw BackupError(message: "حجم ملف النسخة الاحتياطية غير صالح.") }
        let json: Data
        do { json = try Gzip.decompress(gz, limit: maxExpanded) } catch let e as CocoaError where e.code == .fileReadTooLarge {
            throw BackupError(message: "محتوى النسخة الاحتياطية أكبر من الحد الآمن.")
        } catch { throw BackupError.unreadable }
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { throw BackupError.unreadable }

        guard int(root["schemaVersion"]) == schemaVersion else {
            throw BackupError(message: "إصدار النسخة الاحتياطية غير مدعوم في هذا الإصدار من التطبيق.")
        }
        guard let id = root["backupId"] as? String, !id.trimmingCharacters(in: .whitespaces).isEmpty, id.count <= 100 else {
            throw BackupError(message: "معرّف النسخة الاحتياطية غير صالح.")
        }
        guard let createdAt = long(root["createdAt"]), createdAt > 0 else { throw BackupError(message: "تاريخ النسخة الاحتياطية غير صالح.") }
        guard int(root["pageCount"]) == QuranData.pageCount else {
            throw BackupError(message: "عدد صفحات النسخة لا يطابق نسخة المصحف المثبتة.")
        }
        guard let reading = root["reading"] as? [String: Any], let rawSettings = reading["settings"] as? [String: Any] else {
            throw BackupError.unreadable
        }
        let n = QuranData.pageCount
        var settings: [String: Any] = [:]

        guard let last = int(rawSettings["lastPage"]), (1...n).contains(last) else { throw BackupError(message: "موضع القراءة في النسخة غير صالح.") }
        settings["lastPage"] = last
        let dark = rawSettings["darkTheme"] as? Bool ?? false
        settings["themeId"] = safeText(rawSettings["themeId"], dark ? "dark" : "light")
        for f in fields {
            switch f {
            case .bool(let k, let d): settings[k] = rawSettings[k] as? Bool ?? d
            case .int(let k, let d, let r): settings[k] = min(max(int(rawSettings[k]) ?? d, r.lowerBound), r.upperBound)
            case .text(let k, let d): settings[k] = safeText(rawSettings[k], d)
            }
        }
        settings["fillScreenWide"] = rawSettings["fillScreenWide"] as? Bool ?? settings["fillScreen"] as? Bool ?? false
        let pos = (rawSettings["buttonPosFraction"] as? NSNumber)?.doubleValue ?? -1
        settings["buttonPosFraction"] = min(max(pos, -1), 1)
        let read = try pages(rawSettings["readPages"], n)
        settings["readPages"] = Array(read)
        settings["visitedPages"] = Array(try pages(rawSettings["visitedPages"], n).union(read))
        guard let hidden = rawSettings["hiddenButtons"] else { throw BackupError.unreadable }
        settings["hiddenButtons"] = try strings(hidden, max: 100)
        settings["barButtons"] = try rawSettings["barButtons"].map { try strings($0, max: 32) } ?? ["bookmark", "fill", "hide"]
        settings["buttonColors"] = try rawSettings["buttonColors"].map { try strings($0, max: 40) } ?? []
        let started = rawSettings["khatmaStartedAt"].flatMap(long) ?? 0
        guard started >= 0 else { throw BackupError(message: "تاريخ بداية الختمة غير صالح.") }
        settings["khatmaStartedAt"] = started
        settings["hiddenBookmarks"] = ((rawSettings["hiddenBookmarks"] as? [Any]) ?? []).compactMap(int).filter { (1...3).contains($0) }

        var bookmarks: [[String]] = []
        for (i, key) in ["bookmarks", "bookmarks2", "bookmarks3", "bookmarks4"].enumerated() {
            guard let raw = reading[key] else {
                if i < 2 { throw BackupError.unreadable }
                bookmarks.append([])
                continue
            }
            guard let list = raw as? [String], list.count <= 16,
                  list.allSatisfy({ $0.range(of: "^[0-9]{1,3}:[0-9]{1,3}$", options: .regularExpression) != nil }) else {
                throw BackupError(message: "تحتوي النسخة على علامة مرجعية غير صالحة.")
            }
            bookmarks.append(list)
        }
        var names = (reading["bookmarkNames"] as? [String] ?? []).map(cleanName)
        while names.count < 4 { names.append("") }

        let sessions = try (root["sessions"] as? [[String: Any]] ?? { throw BackupError.unreadable }()).map { o -> ReadingSession in
            guard let id = long(o["id"]), id >= 0 else { throw BackupError(message: "معرّف جلسة القراءة غير صالح.") }
            guard let s = long(o["startedAt"]), let e = long(o["endedAt"]), s >= 0, e >= 0,
                  let sp = int(o["startPage"]), let ep = int(o["endPage"]), (1...n).contains(sp), (1...n).contains(ep),
                  let pr = int(o["pagesRead"]), (0...n).contains(pr) else { throw BackupError(message: "تحتوي النسخة على جلسة قراءة غير صالحة.") }
            let d = o["durationMs"].flatMap(long) ?? max(0, e - s)
            guard d >= 0, d <= max(0, e - s) else { throw BackupError(message: "تحتوي النسخة على جلسة قراءة غير صالحة.") }
            return ReadingSession(id: id, startedAt: s, endedAt: e, startPage: sp, endPage: ep, pagesRead: pr, durationMs: d)
        }
        guard sessions.count <= 100_000 else { throw BackupError(message: "تحتوي النسخة على بيانات أكثر من الحد المتوقع.") }

        let khatmas = try (root["khatmas"] as? [[String: Any]] ?? { throw BackupError.unreadable }()).map { o -> Khatma in
            guard let id = long(o["id"]), id >= 0 else { throw BackupError(message: "معرّف الختمة غير صالح.") }
            guard let c = long(o["completedAt"]), let s = long(o["startedAt"]), c >= 0, s >= 0,
                  let dd = int(o["durationDays"]), dd >= 0, let pr = int(o["pagesRead"]), (0...n).contains(pr)
            else { throw BackupError(message: "تحتوي النسخة على سجل ختمة غير صالح.") }
            return Khatma(id: id, completedAt: c, startedAt: s, durationDays: dd, pagesRead: pr)
        }
        guard khatmas.count <= 10_000 else { throw BackupError(message: "تحتوي النسخة على بيانات أكثر من الحد المتوقع.") }

        let rawNotes = root["notes"] as? [[String: Any]] ?? []
        guard rawNotes.count <= 6236 + 114 else { throw BackupError(message: "عدد الملاحظات في النسخة كبير جداً.") }
        var seen = Set<String>()
        let notes = try rawNotes.map { o -> Note in
            guard let s = int(o["surah"]), (1...114).contains(s), let a = int(o["ayah"]), a >= 0, a <= ayahCount(s),
                  let t = o["text"] as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, t.count <= Note.maxText,
                  let c = long(o["createdAt"]), let u = long(o["updatedAt"]), c >= 0, u >= 0
            else { throw BackupError(message: "تحتوي النسخة على ملاحظة غير صالحة.") }
            guard seen.insert("\(s):\(a)").inserted else { throw BackupError(message: "تحتوي النسخة على ملاحظتين في الموضع نفسه.") }
            return Note(surah: s, ayah: a, text: t, createdAt: c, updatedAt: u)
        }

        return BackupSnapshot(backupId: id, createdAt: createdAt,
                              appVersion: String(((root["appVersion"] as? String) ?? "غير معروف").prefix(40)),
                              deviceName: String(((root["deviceName"] as? String) ?? "جهاز غير معروف").prefix(80)),
                              settings: settings, bookmarks: bookmarks, bookmarkNames: Array(names.prefix(4)),
                              sessions: sessions, khatmas: khatmas, notes: notes)
    }

    // MARK: Helpers

    static func cleanName(_ s: String) -> String {
        let collapsed = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(20)).trimmingCharacters(in: .whitespaces)
    }

    private static func int(_ v: Any?) -> Int? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        // `exactly`: nil for a fraction, and for a number too large for Int, which `Int(d)` traps on.
        return Int(exactly: n.doubleValue)
    }

    private static func long(_ v: Any?) -> Int64? { int(v).map(Int64.init) }

    private static func safeText(_ v: Any?, _ fallback: String) -> String {
        guard let s = v as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty, s.count <= 32 else { return fallback }
        return s
    }

    private static func pages(_ v: Any?, _ n: Int) throws -> Set<Int> {
        guard let list = v as? [Any] else { throw BackupError.unreadable }
        guard list.count <= n else { throw BackupError(message: "عدد الصفحات في النسخة غير صالح.") }
        return Set(try list.map { item in
            guard let p = int(item), (1...n).contains(p) else { throw BackupError(message: "تحتوي النسخة على رقم صفحة غير صالح.") }
            return p
        })
    }

    private static func strings(_ v: Any, max: Int) throws -> [String] {
        guard let list = v as? [String] else { throw BackupError.unreadable }
        guard list.count <= max else { throw BackupError(message: "تحتوي النسخة على بيانات أكثر من الحد المتوقع.") }
        guard list.allSatisfy({ $0.count <= 100 }) else { throw BackupError(message: "تحتوي النسخة على نص غير صالح.") }
        return list
    }
}

// MARK: - Merge (spec 04 §9.7)

enum BackupMerge {
    static func merge(local: BackupSnapshot, incoming: BackupSnapshot, takeDisplaySettings: Bool) -> BackupSnapshot {
        var sessions = local.sessions
        let localSessionKeys = Set(local.sessions.map { "\($0.startedAt)|\($0.endedAt)" })
        for s in incoming.sessions where !localSessionKeys.contains("\(s.startedAt)|\(s.endedAt)") {
            sessions.append(ReadingSession(id: 0, startedAt: s.startedAt, endedAt: s.endedAt, startPage: s.startPage,
                                           endPage: s.endPage, pagesRead: s.pagesRead, durationMs: s.durationMs))
        }
        var khatmas = local.khatmas
        let localKhatmaKeys = Set(local.khatmas.map { "\($0.completedAt)|\($0.startedAt)" })
        for k in incoming.khatmas where !localKhatmaKeys.contains("\(k.completedAt)|\(k.startedAt)") {
            khatmas.append(Khatma(id: 0, completedAt: k.completedAt, startedAt: k.startedAt, durationDays: k.durationDays, pagesRead: k.pagesRead))
        }
        var notes: [String: Note] = Dictionary(local.notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for n in incoming.notes where (notes[n.id]?.updatedAt ?? -1) < n.updatedAt { notes[n.id] = n }

        var settings = takeDisplaySettings ? incoming.settings : local.settings
        settings["lastPage"] = incoming.lastPage
        let progress = mergeProgress(local: local, incoming: incoming, lastCompletion: khatmas.map(\.completedAt).max() ?? 0)
        settings["visitedPages"] = Array(progress.visited)
        settings["readPages"] = Array(progress.read)
        settings["khatmaStartedAt"] = progress.startedAt

        return BackupSnapshot(
            backupId: incoming.backupId, createdAt: incoming.createdAt, appVersion: incoming.appVersion, deviceName: incoming.deviceName,
            settings: settings,
            bookmarks: (0..<4).map { incoming.bookmarks[$0].isEmpty ? local.bookmarks[$0] : incoming.bookmarks[$0] },
            bookmarkNames: (0..<4).map { incoming.bookmarkNames[$0].trimmingCharacters(in: .whitespaces).isEmpty ? local.bookmarkNames[$0] : incoming.bookmarkNames[$0] },
            sessions: sessions.sorted { $0.startedAt > $1.startedAt },
            khatmas: khatmas.sorted { $0.completedAt > $1.completedAt },
            notes: notes.values.sorted { ($0.surah, $0.ayah) < ($1.surah, $1.ayah) }
        )
    }

    static func mergeProgress(local: BackupSnapshot, incoming: BackupSnapshot, lastCompletion: Int64)
        -> (visited: Set<Int>, read: Set<Int>, startedAt: Int64) {
        let l = (visited: local.visited, read: local.read, startedAt: local.khatmaStartedAt)
        let i = (visited: incoming.visited, read: incoming.read, startedAt: incoming.khatmaStartedAt)
        if i.visited.isEmpty && i.read.isEmpty { return l }
        if l.visited.isEmpty && l.read.isEmpty { return i }
        let localFinished = l.startedAt > 0 && l.startedAt < lastCompletion
        let incomingFinished = i.startedAt > 0 && i.startedAt < lastCompletion
        if localFinished && !incomingFinished { return i }
        if incomingFinished && !localFinished { return l }
        let read = l.read.union(i.read)
        let starts = [l.startedAt, i.startedAt].filter { $0 > 0 }
        return (l.visited.union(i.visited).union(read), read, starts.min() ?? 0)
    }
}
