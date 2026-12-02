import Foundation

/// Dates as the Android app shows them (spec 04 §6).
enum ArabicDates {
    static let hijriMonths = ["محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة",
                              "رجب", "شعبان", "رمضان", "شوال", "ذو القعدة", "ذو الحجة"]
    static let gregorianMonths = ["يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو",
                                  "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"]
    static let monthAbbreviations = ["ينا", "فبر", "مار", "أبر", "ماي", "يون", "يول", "أغس", "سبت", "أكت", "نوف", "ديس"]

    static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    static func hijri(_ ms: Int64) -> String {
        let c = Calendar(identifier: .islamicUmmAlQura).dateComponents([.day, .month, .year], from: date(ms))
        let m = c.month ?? 1
        return "\(Arabic.digits(c.day ?? 1)) \(hijriMonths[m - 1]) (\(Arabic.digits(m))) \(Arabic.digits(c.year ?? 0))هـ"
    }

    static func hijriMonthYear(_ ms: Int64) -> String {
        let c = Calendar(identifier: .islamicUmmAlQura).dateComponents([.month, .year], from: date(ms))
        let m = c.month ?? 1
        return "\(hijriMonths[m - 1]) (\(Arabic.digits(m))) \(Arabic.digits(c.year ?? 0))هـ"
    }

    static func gregorian(_ ms: Int64) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.day, .month, .year], from: date(ms))
        let m = c.month ?? 1
        return "\(Arabic.digits(c.day ?? 1)) \(gregorianMonths[m - 1]) (\(Arabic.digits(m))) \(Arabic.digits(c.year ?? 0))م"
    }

    static func gregorianMonthYear(_ d: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .year], from: d)
        let m = c.month ?? 1
        return "\(gregorianMonths[m - 1]) (\(Arabic.digits(m))) \(Arabic.digits(c.year ?? 0))"
    }

    static func time(_ ms: Int64) -> String { Arabic.clock(date(ms)) }

    /// «أقل من دقيقة» / «٥ دقائق» / «ساعتان» / «ساعة و٣٠ دقيقة»: each noun agrees with its number.
    static func duration(_ ms: Int64) -> String {
        let minutes = Int(ms / 60_000)
        if minutes < 1 { return "أقل من دقيقة" }
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return ArabicText.minutes(m) }
        if m == 0 { return ArabicText.hours(h) }
        return "\(ArabicText.hours(h, bare: true)) و\(ArabicText.minutes(m, bare: true))"
    }

    /// `oblique` is the dual after a preposition: «منذ يومين», against «يومان» on its own.
    static func elapsedDays(_ days: Int, oblique: Bool = false) -> String {
        switch (days, days % 100) {
        case (...0, _): "أقل من يوم"
        case (1, _): "يوم واحد"
        case (2, _): oblique ? "يومين" : "يومان"
        case (_, 3...10): "\(Arabic.digits(days)) أيام"
        case (_, 11...99): "\(Arabic.digits(days)) يوماً"
        default: "\(Arabic.digits(days)) يوم"
        }
    }

    /// Days read in a row. Said as a length after a label, so every count reads right, one included.
    static func streak(_ days: Int) -> String {
        "القراءة المتتالية: " + (days > 0 ? elapsedDays(days) : "لم تبدأ بعد")
    }
}

struct DayStat: Hashable {
    let day: Date
    var pages = 0
    var durationMs: Int64 = 0
    var sessions = 0
}

/// Everything the statistics screen shows, computed from all sessions (spec 04 §7.1).
struct FullStats {
    var todayPages = 0, todayDurationMs: Int64 = 0, todaySessions = 0, yesterdayPages = 0
    var weekPages = 0, weekDurationMs: Int64 = 0, weekActiveDays = 0, weekAvgPages = 0
    var weekDays: [DayStat] = []
    var monthPages = 0, monthDurationMs: Int64 = 0, monthDays: [DayStat] = []
    var yearPages = 0, yearMonthPages = [Int](repeating: 0, count: 12)
    var streak = 0, bestDayPages = 0, longestSessionMs: Int64 = 0, activeDays = 0
    var totalSessions = 0, totalPages = 0, totalDurationMs: Int64 = 0
    var khatmaPercent = 0, bookmarkPercent: Int?
    var pagesPerMinute = 0.7, paceFromData = false

    init(sessions: [ReadingSession], currentPage: Int, totalPages total: Int, bookmarkPage: Int?, now: Date = .now) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var byDay: [Date: DayStat] = [:]
        for s in sessions {
            let d = cal.startOfDay(for: ArabicDates.date(s.startedAt))
            var stat = byDay[d] ?? DayStat(day: d)
            stat.pages += s.pagesRead
            stat.durationMs += s.durationMs
            stat.sessions += 1
            byDay[d] = stat
            longestSessionMs = max(longestSessionMs, s.durationMs)
            totalPages += s.pagesRead
            totalDurationMs += s.durationMs
        }
        totalSessions = sessions.count
        activeDays = byDay.count
        bestDayPages = byDay.values.map(\.pages).max() ?? 0
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: today)! }

        let t = byDay[today]
        todayPages = t?.pages ?? 0
        todayDurationMs = t?.durationMs ?? 0
        todaySessions = t?.sessions ?? 0
        yesterdayPages = byDay[day(-1)]?.pages ?? 0

        weekDays = (-6...0).map { byDay[day($0)] ?? DayStat(day: day($0)) }
        weekPages = weekDays.map(\.pages).reduce(0, +)
        weekDurationMs = weekDays.map(\.durationMs).reduce(0, +)
        weekActiveDays = weekDays.filter { $0.sessions > 0 }.count
        weekAvgPages = weekPages / 7

        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: today))!
        let days = cal.range(of: .day, in: .month, for: monthStart)!.count
        monthDays = (0..<days).map { i in
            let d = cal.date(byAdding: .day, value: i, to: monthStart)!
            return byDay[d] ?? DayStat(day: d)
        }
        monthPages = monthDays.map(\.pages).reduce(0, +)
        monthDurationMs = monthDays.map(\.durationMs).reduce(0, +)

        let year = cal.component(.year, from: today)
        for (d, stat) in byDay where cal.component(.year, from: d) == year {
            yearMonthPages[cal.component(.month, from: d) - 1] += stat.pages
        }
        yearPages = yearMonthPages.reduce(0, +)

        var cursor = (byDay[today]?.sessions ?? 0) > 0 ? today : day(-1)
        while (byDay[cursor]?.sessions ?? 0) > 0 {
            streak += 1
            cursor = cal.date(byAdding: .day, value: -1, to: cursor)!
        }

        func percent(_ p: Int) -> Int { min(max(p, 0), total) * 100 / max(total, 1) }
        khatmaPercent = percent(bookmarkPage ?? currentPage)
        bookmarkPercent = bookmarkPage.map(percent)

        let paced = sessions.filter { $0.durationMs >= 20_000 && $0.pagesRead > 0 }
        let minutes = Double(paced.map(\.durationMs).reduce(0, +)) / 60_000
        if minutes >= 1 {
            pagesPerMinute = min(max(Double(paced.map(\.pagesRead).reduce(0, +)) / minutes, 0.2), 4.0)
            paceFromData = true
        }
    }

    static func formatPace(_ p: Double) -> String {
        if p >= 1 { return "\(ArabicText.pages(Int(p.rounded()))) في الدقيقة" }
        let n = Int((1 / p).rounded())
        return "صفحة كل " + (n <= 1 ? "دقيقة" : n == 2 ? "دقيقتين" : ArabicText.minutes(n))
    }
}
