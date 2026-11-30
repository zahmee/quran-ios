import Foundation
import Testing
@testable import QuranApp

struct StatsMathTests {
    private func session(daysAgo: Int, pages: Int, minutes: Int = 5, now: Date) -> ReadingSession {
        let start = Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!
        let ms = Int64(start.timeIntervalSince1970 * 1000)
        return ReadingSession(id: 0, startedAt: ms, endedAt: ms + Int64(minutes) * 60_000, startPage: 1, endPage: 1,
                              pagesRead: pages, durationMs: Int64(minutes) * 60_000)
    }

    @Test func streakSkipsEmptyTodayAndCountsBack() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 12))!
        let s = [1, 2, 3, 5].map { session(daysAgo: $0, pages: 2, now: now) }
        let stats = FullStats(sessions: s, currentPage: 302, totalPages: 604, bookmarkPage: nil, now: now)
        #expect(stats.streak == 3)
        #expect(stats.todayPages == 0)
        #expect(stats.yesterdayPages == 2)
        #expect(stats.weekPages == 8)
        #expect(stats.khatmaPercent == 50)
    }

    @Test func paceFromLongSessions() {
        let now = Date.now
        let stats = FullStats(sessions: [session(daysAgo: 0, pages: 10, minutes: 10, now: now)], currentPage: 1,
                              totalPages: 604, bookmarkPage: nil, now: now)
        #expect(stats.paceFromData)
        #expect(stats.pagesPerMinute == 1.0)
        #expect(FullStats.formatPace(0.5) == "صفحة كل ٢ دقيقة")
    }

    @Test func labels() {
        #expect(ArabicDates.elapsedDays(0) == "أقل من يوم")
        #expect(ArabicDates.elapsedDays(2) == "يومان")
        #expect(ArabicDates.elapsedDays(11) == "١١ يوماً")
        #expect(ArabicDates.duration(90 * 60_000) == "١ ساعة و ٣٠ دقيقة")
    }
}

struct TrackerTests {
    @Test func shortSessionIsDropped() {
        var t = ReadingSessionTracker(page: 5)
        _ = t.setReading(true)
        #expect(t.finish() == nil)
    }

    @Test func visitsPagesOnlyWhileReading() {
        var t = ReadingSessionTracker(page: 5)
        #expect(t.pageChanged(6).visited == nil)
        #expect(t.setReading(true).visited == 6)
        #expect(t.pageChanged(7).visited == 7)
    }
}
