import Foundation
import UIKit

extension ReadingStore {
    /// Settings in the backup's JSON field names (spec 04 §9.4).
    func backupSettings() -> [String: Any] {
        [
            "lastPage": lastPage, "themeId": themeId, "fillScreen": fillScreen, "fillScreenWide": fillScreenWide,
            "visitedPages": Array(visitedPages), "readPages": Array(readPages),
            "hiddenButtons": Array(hiddenHeaderButtons.union(["bookmark2"])), "barButtons": Array(barButtons),
            "buttonColors": buttonColors.map { "\($0)=\($1)" }.sorted(),
            "bigButtons": bigButtons, "showClock": showClock, "showSessionTimer": showSessionTimer,
            "showSurahNumber": showSurahNumber, "showSurahAyahCount": showSurahAyahCount, "showSurahProgress": showSurahProgress,
            "showJuzProgressPercent": showJuzProgressPercent, "showJuzProgressPages": showJuzProgressPages,
            "showReadingPosition": showReadingPosition, "clockColor": clockColor, "sessionTimerColor": sessionTimerColor,
            "showButtonPage": showButtonPage, "buttonPageColor": buttonPageColor, "pageBoxColor": pageBoxColor, "showHeaderButtonOpacity": showHeaderButtonOpacity,
            "buttonPosFraction": buttonPosFraction,
            "showBottomJuzBar": showBottomJuzBar, "bottomJuzBarColor": bottomJuzBarColor,
            "bottomJuzBarThickness": bottomJuzBarThickness, "bottomJuzBarOpacity": bottomJuzBarOpacity,
            "showTopSurahBar": showTopSurahBar, "topSurahBarColor": topSurahBarColor,
            "topSurahBarThickness": topSurahBarThickness, "topSurahBarOpacity": topSurahBarOpacity,
            "showPageSideIndicator": showPageSideIndicator, "pageSideIndicatorColor": pageSideIndicatorColor,
            "pageSideIndicatorThickness": pageSideIndicatorThickness, "pageSideIndicatorLength": pageSideIndicatorLength,
            "pageSideIndicatorOpacity": pageSideIndicatorOpacity, "khatmaStartedAt": khatmaStartedAt,
            "verticalPaging": verticalPaging, "keepScreenOn": keepScreenOn, "edgeMargin": edgeMargin,
            "showNoteMarks": showNoteMarks, "noteMarkOpacity": noteMarkOpacity,
            "hiddenBookmarks": hiddenBookmarks.sorted(),
        ]
    }

    /// Applies a restored (already merged and validated) settings object.
    func applyBackupSettings(_ s: [String: Any]) {
        func b(_ k: String) -> Bool? { s[k] as? Bool }
        func i(_ k: String) -> Int? { s[k] as? Int }
        func t(_ k: String) -> String? { s[k] as? String }
        if let v = t("themeId") { themeId = ReadingPalette.byId(v).id }
        if let v = b("fillScreen") { fillScreen = v }
        if let v = b("fillScreenWide") { fillScreenWide = v }
        if let v = s["hiddenButtons"] as? [String] {
            var hidden = Set(v)
            if !hidden.contains("bookmark2") { hidden.remove("bookmark") }
            hidden.remove("bookmark2")
            hiddenHeaderButtons = hidden
        }
        if let v = s["barButtons"] as? [String] {
            var bar = Set(v)
            if bar.remove("bookmark2") != nil { bar.insert("bookmark") }
            barButtons = bar
        }
        if let v = s["buttonColors"] as? [String] {
            var map: [String: String] = [:]
            for e in v {
                let p = e.split(separator: "=", maxSplits: 1).map(String.init)
                if p.count == 2 { map[p[0]] = p[1] }
            }
            buttonColors = map
        }
        if let v = b("bigButtons") { bigButtons = v }
        if let v = b("showClock") { showClock = v }
        if let v = b("showSessionTimer") { showSessionTimer = v }
        if let v = b("showSurahNumber") { showSurahNumber = v }
        if let v = b("showSurahAyahCount") { showSurahAyahCount = v }
        if let v = b("showSurahProgress") { showSurahProgress = v }
        if let v = b("showJuzProgressPercent") { showJuzProgressPercent = v }
        if let v = b("showJuzProgressPages") { showJuzProgressPages = v }
        if let v = b("showReadingPosition") { showReadingPosition = v }
        if let v = t("clockColor") { clockColor = v }
        if let v = t("sessionTimerColor") { sessionTimerColor = v }
        if let v = b("showButtonPage") { showButtonPage = v }
        if let v = t("buttonPageColor") { buttonPageColor = v }
        if let v = t("pageBoxColor") { pageBoxColor = v }
        if let v = i("showHeaderButtonOpacity") { showHeaderButtonOpacity = v }
        if let v = s["buttonPosFraction"] as? Double { buttonPosFraction = v }
        if let v = b("showBottomJuzBar") { showBottomJuzBar = v }
        if let v = t("bottomJuzBarColor") { bottomJuzBarColor = v }
        if let v = i("bottomJuzBarThickness") { bottomJuzBarThickness = v }
        if let v = i("bottomJuzBarOpacity") { bottomJuzBarOpacity = v }
        if let v = b("showTopSurahBar") { showTopSurahBar = v }
        if let v = t("topSurahBarColor") { topSurahBarColor = v }
        if let v = i("topSurahBarThickness") { topSurahBarThickness = v }
        if let v = i("topSurahBarOpacity") { topSurahBarOpacity = v }
        if let v = b("showPageSideIndicator") { showPageSideIndicator = v }
        if let v = t("pageSideIndicatorColor") { pageSideIndicatorColor = v }
        if let v = i("pageSideIndicatorThickness") { pageSideIndicatorThickness = v }
        if let v = i("pageSideIndicatorLength") { pageSideIndicatorLength = v }
        if let v = i("pageSideIndicatorOpacity") { pageSideIndicatorOpacity = v }
        if let v = b("verticalPaging") { verticalPaging = v }
        if let v = b("keepScreenOn") { keepScreenOn = v }
        if let v = t("edgeMargin") { edgeMargin = v }
        if let v = b("showNoteMarks") { showNoteMarks = v }
        if let v = i("noteMarkOpacity") { noteMarkOpacity = v }
        if let v = s["hiddenBookmarks"] as? [Int] { hiddenBookmarks = Set(v.filter { (1...3).contains($0) }) }
    }
}

extension StatsStore {
    @discardableResult
    func replaceAll(sessions: [ReadingSession], khatmas: [Khatma]) -> Bool {
        let rows = sessions
        let ks = khatmas
        let ok = runInTransaction { db in
            try db.query("DELETE FROM sessions")
            try db.query("DELETE FROM khatmas")
            for s in rows {
                try db.query("INSERT INTO sessions (\(s.id > 0 ? "id, " : "")startedAt, endedAt, startPage, endPage, pagesRead, durationMs) VALUES (\(s.id > 0 ? "?, " : "")?, ?, ?, ?, ?, ?)",
                             (s.id > 0 ? [.int(s.id)] : []) + [.int(s.startedAt), .int(s.endedAt), .i(s.startPage), .i(s.endPage), .i(s.pagesRead), .int(s.durationMs)])
            }
            for k in ks {
                try db.query("INSERT INTO khatmas (\(k.id > 0 ? "id, " : "")completedAt, startedAt, durationDays, pagesRead) VALUES (\(k.id > 0 ? "?, " : "")?, ?, ?, ?)",
                             (k.id > 0 ? [.int(k.id)] : []) + [.int(k.completedAt), .int(k.startedAt), .i(k.durationDays), .i(k.pagesRead)])
            }
        }
        reload()
        return ok
    }
}

extension NotesStore {
    @discardableResult
    func replaceAll(_ notes: [Note]) -> Bool {
        let ok = runInTransaction { db in
            try db.query("DELETE FROM notes")
            for n in notes {
                try db.query("INSERT INTO notes (surah, ayah, text, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?)",
                             [.i(n.surah), .i(n.ayah), .s(n.text), .int(n.createdAt), .int(n.updatedAt)])
            }
        }
        reloadAll()
        return ok
    }
}

@MainActor
enum DeviceInfo {
    static var name: String {
        let model = UIDevice.current.model
        return machine.isEmpty ? "جهاز iOS" : String("\(model) (\(machine))".prefix(80))
    }

    /// Hardware identifier, e.g. "iPhone14,5" ("arm64" on the simulator).
    nonisolated static let machine: String = {
        var u = utsname()
        uname(&u)
        return withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    /// The model being run, also on the simulator, which reports the model it imitates.
    nonisolated static let modelIdentifier: String =
        ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine

    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "غير معروف" }
}

extension ReaderModel {
    func localSnapshot() -> BackupSnapshot {
        BackupSnapshot(
            backupId: UUID().uuidString.lowercased(), createdAt: Self.nowMs,
            appVersion: DeviceInfo.appVersion, deviceName: DeviceInfo.name,
            settings: store.backupSettings(),
            bookmarks: store.bookmarks.map { $0.verseKey.map { [$0] } ?? [] },
            bookmarkNames: store.bookmarks.map { $0.name ?? "" },
            sessions: stats.sessions, khatmas: stats.khatmas, notes: notes.sorted
        )
    }

    /// Ends the session first so it is included (spec 04 §10.1 `checkpointForBackup`).
    func makeBackup() throws -> Data {
        commitSession()
        return try BackupCodec.encode(localSnapshot())
    }

    func readBackup(_ data: Data) throws -> BackupSnapshot {
        try BackupCodec.decode(data) { [data = self.data] s in data?.surah(s)?.ayahCount ?? 286 }
    }

    /// Merges `incoming` into what is on this device, then applies it. False when the database
    /// did not take it: settings, bookmarks and the page are then left alone. A merge only adds,
    /// so whatever part was written loses nothing and a second try finishes it.
    @discardableResult
    func restore(_ incoming: BackupSnapshot, takeDisplaySettings: Bool) -> Bool {
        commitSession()
        let merged = BackupMerge.merge(local: localSnapshot(), incoming: incoming, takeDisplaySettings: takeDisplaySettings)
        guard stats.replaceAll(sessions: merged.sessions, khatmas: merged.khatmas), notes.replaceAll(merged.notes) else { return false }
        store.applyBackupSettings(merged.settings)
        store.khatmaStartedAt = merged.khatmaStartedAt == 0 ? Self.nowMs : merged.khatmaStartedAt
        store.readPages = merged.read
        store.visitedPages = merged.visited.union(merged.read)
        for i in 0..<4 {
            store.bookmarks[i].verseKey = merged.bookmarks[i].first
            store.renameBookmark(slot: i, to: merged.bookmarkNames[i])
        }
        let page = min(max(merged.lastPage, 1), QuranData.pageCount)
        resetTracker(page: page)
        jump(to: page)
        return true
    }
}
