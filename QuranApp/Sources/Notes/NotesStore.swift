import Foundation
import Observation

struct Note: Identifiable, Hashable, Sendable {
    let surah: Int
    /// 0 = a note on the whole surah.
    let ayah: Int
    var text: String
    let createdAt: Int64
    var updatedAt: Int64

    var id: String { "\(surah):\(ayah)" }
    static let maxText = 10_000
}

/// Notes kept in a local SQLite table with the same shape as Android's Room `notes` (spec 02 §8).
@MainActor
@Observable
final class NotesStore {
    private(set) var notes: [String: Note] = [:]
    @ObservationIgnored private let db: SQLiteDB?

    init() {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        db = try? SQLiteDB(writable: dir.appending(path: "natlu.sqlite"))
        _ = try? db?.query("""
            CREATE TABLE IF NOT EXISTS notes (surah INTEGER NOT NULL, ayah INTEGER NOT NULL, text TEXT NOT NULL,
              createdAt INTEGER NOT NULL, updatedAt INTEGER NOT NULL, PRIMARY KEY(surah, ayah))
            """)
        reload()
    }

    func runInTransaction(_ body: (SQLiteDB) throws -> Void) {
        try? db?.transaction(body)
    }

    func reloadAll() { reload() }

    private func reload() {
        let rows: [SQLiteDB.Row] = ((try? db?.query("SELECT surah, ayah, text, createdAt, updatedAt FROM notes ORDER BY surah, ayah")) ?? nil) ?? []
        notes = Dictionary(rows.map { r in
            let n = Note(surah: r[0].int, ayah: r[1].int, text: r[2].string, createdAt: Int64(r[3].int), updatedAt: Int64(r[4].int))
            return (n.id, n)
        }, uniquingKeysWith: { a, _ in a })
    }

    var sorted: [Note] { notes.values.sorted { ($0.surah, $0.ayah) < ($1.surah, $1.ayah) } }

    func note(surah: Int, ayah: Int) -> Note? { notes["\(surah):\(ayah)"] }

    static func clean(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Note.maxText))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Empty text deletes; otherwise upsert keeping the original creation time.
    func save(surah: Int, ayah: Int, text: String) {
        let clean = Self.clean(text)
        guard !clean.isEmpty else { delete(surah: surah, ayah: ayah); return }
        let now = Int64(Date.now.timeIntervalSince1970 * 1000)
        let created = note(surah: surah, ayah: ayah)?.createdAt ?? now
        _ = try? db?.query("INSERT OR REPLACE INTO notes (surah, ayah, text, createdAt, updatedAt) VALUES (?, ?, ?, ?, ?)",
                           [.i(surah), .i(ayah), .s(clean), .int(created), .int(now)])
        reload()
    }

    func delete(surah: Int, ayah: Int) {
        _ = try? db?.query("DELETE FROM notes WHERE surah = ? AND ayah = ?", [.i(surah), .i(ayah)])
        reload()
    }

    /// Ayah keys with a note, for the page marks.
    var ayahKeys: Set<String> { Set(notes.values.filter { $0.ayah > 0 }.map(\.id)) }

    // MARK: Relative time (spec 02 §8)

    static func relativeTime(_ millis: Int64, now: Date = .now) -> String {
        let seconds = now.timeIntervalSince1970 - Double(millis) / 1000
        func phrase(_ n: Int, _ one: String, _ two: String, _ few: String, _ many: String) -> String {
            switch n {
            case 1: "قبل \(one)"
            case 2: "قبل \(two)"
            case 3...10: "قبل \(Arabic.digits(n)) \(few)"
            default: "قبل \(Arabic.digits(n)) \(many)"
            }
        }
        if seconds < 60 { return "الآن" }
        if seconds < 3600 { return phrase(Int(seconds / 60), "دقيقة", "دقيقتين", "دقائق", "دقيقة") }
        if seconds < 86400 { return phrase(Int(seconds / 3600), "ساعة", "ساعتين", "ساعات", "ساعة") }
        if seconds < 7 * 86400 { return phrase(Int(seconds / 86400), "يوم", "يومين", "أيام", "يوم") }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
    }
}
