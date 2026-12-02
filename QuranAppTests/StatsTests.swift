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
        #expect(FullStats.formatPace(0.5) == "صفحة كل دقيقتين")
        #expect(FullStats.formatPace(0.2) == "صفحة كل ٥ دقائق")
        #expect(FullStats.formatPace(0.8) == "صفحة كل دقيقة")
        #expect(FullStats.formatPace(1.2) == "صفحة واحدة في الدقيقة")
        #expect(FullStats.formatPace(3) == "٣ صفحات في الدقيقة")
    }

    @Test func labels() {
        #expect(ArabicDates.elapsedDays(0) == "أقل من يوم")
        #expect(ArabicDates.elapsedDays(2) == "يومان")
        #expect(ArabicDates.elapsedDays(2, oblique: true) == "يومين")
        #expect(ArabicDates.elapsedDays(7) == "٧ أيام")
        #expect(ArabicDates.elapsedDays(11) == "١١ يوماً")
        #expect(ArabicDates.elapsedDays(100) == "١٠٠ يوم")
        #expect(ArabicDates.elapsedDays(105) == "١٠٥ أيام")
    }

    /// The noun follows its number: one and two have their own words, three to ten take the
    /// plural, and the rest the singular.
    @Test func countedNouns() {
        #expect(ArabicText.pages(0) == "٠ صفحة")
        #expect(ArabicText.pages(1) == "صفحة واحدة")
        #expect(ArabicText.pages(2) == "صفحتان")
        #expect(ArabicText.pages(2, oblique: true) == "صفحتين")
        #expect(ArabicText.pages(9) == "٩ صفحات")
        #expect(ArabicText.pages(11) == "١١ صفحة")
        #expect(ArabicText.pages(604) == "٦٠٤ صفحات")
        #expect(ArabicText.sessions(5) == "٥ جلسات")
        #expect(ArabicText.sessions(12) == "١٢ جلسة")
        #expect(ArabicText.notes(3) == "٣ ملاحظات")
        #expect(ArabicText.ayahs(7) == "٧ آيات")
        #expect(ArabicText.ayahs(286) == "٢٨٦ آية")
    }

    @Test func durations() {
        #expect(ArabicDates.duration(30_000) == "أقل من دقيقة")
        #expect(ArabicDates.duration(60_000) == "دقيقة واحدة")
        #expect(ArabicDates.duration(2 * 60_000) == "دقيقتان")
        #expect(ArabicDates.duration(5 * 60_000) == "٥ دقائق")
        #expect(ArabicDates.duration(45 * 60_000) == "٤٥ دقيقة")
        #expect(ArabicDates.duration(120 * 60_000) == "ساعتان")
        #expect(ArabicDates.duration(65 * 60_000) == "ساعة و٥ دقائق")
        #expect(ArabicDates.duration(90 * 60_000) == "ساعة و٣٠ دقيقة")
        #expect(ArabicDates.duration(181 * 60_000) == "٣ ساعات ودقيقة")
    }

    @Test func streakWording() {
        #expect(ArabicDates.streak(0) == "القراءة المتتالية: لم تبدأ بعد")
        #expect(ArabicDates.streak(1) == "القراءة المتتالية: يوم واحد")
        #expect(ArabicDates.streak(2) == "القراءة المتتالية: يومان")
        #expect(ArabicDates.streak(5) == "القراءة المتتالية: ٥ أيام")
        #expect(ArabicDates.streak(40) == "القراءة المتتالية: ٤٠ يوماً")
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
