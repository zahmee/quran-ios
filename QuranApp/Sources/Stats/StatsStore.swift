import Foundation
import Observation

struct ReadingSession: Identifiable, Hashable, Sendable {
    let id: Int64
    let startedAt: Int64
    let endedAt: Int64
    let startPage: Int
    let endPage: Int
    let pagesRead: Int
    let durationMs: Int64
}

struct Khatma: Identifiable, Hashable, Sendable {
    let id: Int64
    let completedAt: Int64
    let startedAt: Int64
    let durationDays: Int
    let pagesRead: Int
}

/// Tracks the current reading session (spec 04 §4). Durations use a monotonic clock.
struct ReadingSessionTracker {
    static let readDwellMs: Int64 = 20_000
    static let minSessionMs: Int64 = 1_000

    private(set) var startedAt: Int64 = 0
    private(set) var startPage = 1
    private(set) var accumulatedMs: Int64 = 0
    private(set) var reading = false
    private(set) var currentPage: Int
    private var resumedAt: Double?
    private var visited: [Int] = []
    private var visitedSet = Set<Int>()
    private var lastReadPage = 1
    private var lastReadAt: Int64 = 0
    private var pageDwellMs: Int64 = 0
    private var credited = Set<Int>()

    init(page: Int) { currentPage = page }

    private static var uptime: Double { ProcessInfo.processInfo.systemUptime }
    private static var wallNow: Int64 { Int64(Date.now.timeIntervalSince1970 * 1000) }

    /// Live duration including the running stretch.
    func durationMs() -> Int64 {
        accumulatedMs + (resumedAt.map { Int64((Self.uptime - $0) * 1000) } ?? 0)
    }

    /// Folds the running stretch into the totals; returns a page that just earned read credit.
    private mutating func checkpoint() -> Int? {
        guard let r = resumedAt else { return nil }
        let now = Self.uptime
        let delta = Int64((now - r) * 1000)
        accumulatedMs += delta
        pageDwellMs += delta
        resumedAt = now
        lastReadAt = Self.wallNow
        if pageDwellMs >= Self.readDwellMs, credited.insert(currentPage).inserted { return currentPage }
        return nil
    }

    private mutating func visit(_ page: Int) -> Int {
        if visitedSet.insert(page).inserted { visited.append(page) }
        lastReadPage = page
        return page
    }

    struct Events {
        var visited: Int?
        var read: [Int] = []
    }

    mutating func setReading(_ on: Bool) -> Events {
        var events = Events()
        if on, !reading {
            reading = true
            resumedAt = Self.uptime
            if startedAt == 0 { startedAt = Self.wallNow; startPage = currentPage }
            events.visited = visit(currentPage)
        } else if !on, reading {
            if let p = checkpoint() { events.read.append(p) }
            reading = false
            resumedAt = nil
        }
        return events
    }

    mutating func pageChanged(_ page: Int) -> Events {
        var events = Events()
        guard page != currentPage else { return events }
        if let p = checkpoint() { events.read.append(p) }
        currentPage = page
        pageDwellMs = 0
        if reading { events.visited = visit(page) }
        return events
    }

    /// Called periodically so a page earns credit without a page change.
    mutating func tick() -> [Int] {
        guard reading, let p = checkpoint() else { return [] }
        return [p]
    }

    /// New khatma: keep the time, but the page you leave earns no credit.
    mutating func resetPage(_ page: Int) {
        if let r = resumedAt {
            accumulatedMs += Int64((Self.uptime - r) * 1000)
            resumedAt = Self.uptime
        }
        currentPage = page
        pageDwellMs = 0
        credited.removeAll()
    }

    /// Ends the session; returns it if it lasted at least a second.
    mutating func finish() -> (startedAt: Int64, endedAt: Int64, startPage: Int, endPage: Int, pages: Int, durationMs: Int64)? {
        _ = checkpoint()
        defer {
            let wasReading = reading
            self = ReadingSessionTracker(page: currentPage)
            if wasReading { _ = setReading(true) }
        }
        guard accumulatedMs >= Self.minSessionMs, startedAt > 0 else { return nil }
        return (startedAt, max(lastReadAt, startedAt + accumulatedMs), startPage, lastReadPage, visited.count, accumulatedMs)
    }

    mutating func reset(page: Int) {
        let wasReading = reading
        self = ReadingSessionTracker(page: page)
        if wasReading { _ = setReading(true) }
    }
}

/// Sessions and the khatma archive, in the same SQLite file as notes (Android Room v4 shape).
@MainActor
@Observable
final class StatsStore {
    private(set) var sessions: [ReadingSession] = []
    private(set) var khatmas: [Khatma] = []
    @ObservationIgnored private let db: SQLiteDB?

    init() {
        db = try? SQLiteDB(writable: URL.applicationSupportDirectory.appending(path: "natlu.sqlite"))
        _ = try? db?.query("""
            CREATE TABLE IF NOT EXISTS sessions (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, startedAt INTEGER NOT NULL,
              endedAt INTEGER NOT NULL, startPage INTEGER NOT NULL, endPage INTEGER NOT NULL, pagesRead INTEGER NOT NULL,
              durationMs INTEGER NOT NULL DEFAULT 0)
            """)
        _ = try? db?.query("""
            CREATE TABLE IF NOT EXISTS khatmas (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, completedAt INTEGER NOT NULL,
              startedAt INTEGER NOT NULL, durationDays INTEGER NOT NULL, pagesRead INTEGER NOT NULL)
            """)
        reload()
    }

    func reload() {
        let s: [SQLiteDB.Row] = ((try? db?.query("SELECT id, startedAt, endedAt, startPage, endPage, pagesRead, durationMs FROM sessions ORDER BY startedAt DESC")) ?? nil) ?? []
        sessions = s.map { ReadingSession(id: Int64($0[0].int), startedAt: Int64($0[1].int), endedAt: Int64($0[2].int),
                                          startPage: $0[3].int, endPage: $0[4].int, pagesRead: $0[5].int, durationMs: Int64($0[6].int)) }
        let k: [SQLiteDB.Row] = ((try? db?.query("SELECT id, completedAt, startedAt, durationDays, pagesRead FROM khatmas ORDER BY completedAt DESC")) ?? nil) ?? []
        khatmas = k.map { Khatma(id: Int64($0[0].int), completedAt: Int64($0[1].int), startedAt: Int64($0[2].int),
                                 durationDays: $0[3].int, pagesRead: $0[4].int) }
    }

    func insertSession(startedAt: Int64, endedAt: Int64, startPage: Int, endPage: Int, pages: Int, durationMs: Int64) {
        _ = try? db?.query("INSERT INTO sessions (startedAt, endedAt, startPage, endPage, pagesRead, durationMs) VALUES (?, ?, ?, ?, ?, ?)",
                           [.int(startedAt), .int(endedAt), .i(startPage), .i(endPage), .i(pages), .int(durationMs)])
        reload()
    }

    /// False when the khatma was not written, so the caller keeps the progress it stands for.
    @discardableResult
    func insertKhatma(completedAt: Int64, startedAt: Int64, durationDays: Int, pagesRead: Int) -> Bool {
        let ok = (try? db?.query("INSERT INTO khatmas (completedAt, startedAt, durationDays, pagesRead) VALUES (?, ?, ?, ?)",
                                 [.int(completedAt), .int(startedAt), .i(durationDays), .i(pagesRead)])) != nil
        reload()
        return ok
    }

    /// False when nothing was written: the database is missing, or `body` threw and was rolled back.
    @discardableResult
    func runInTransaction(_ body: (SQLiteDB) throws -> Void) -> Bool {
        (try? db?.transaction(body)) != nil
    }

    func deleteAllSessions() {
        _ = try? db?.query("DELETE FROM sessions")
        reload()
    }
}
