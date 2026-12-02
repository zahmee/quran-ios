import SwiftUI

/// «إحصائيات القراءة» with the summary, calendar and history tabs (spec 04 §7.2).
struct StatsScreen: View {
    let model: ReaderModel
    @State private var tab = 0
    @Environment(\.appColors) private var colors

    var body: some View {
        OverlayScreen(title: "إحصائيات القراءة", subtitle: "متابعة الورد والختمة والجلسات", onBack: model.close) {
            VStack(spacing: 0) {
                MushafSegmentedTabs(tabs: [.init(id: 0, label: "ملخص"), .init(id: 1, label: "التقويم"), .init(id: 2, label: "السجل")],
                                    selection: $tab)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                ScrollView {
                    VStack(spacing: 14) {
                        let stats = FullStats(sessions: model.stats.sessions, currentPage: model.currentPage,
                                              totalPages: QuranData.pageCount, bookmarkPage: model.goldBookmarkPage)
                        switch tab {
                        case 0: SummaryTab(model: model, stats: stats)
                        case 1: CalendarTab(sessions: model.stats.sessions)
                        default: HistoryTab(sessions: model.stats.sessions)
                        }
                    }
                    .padding(16)
                }
            }
        }
    }
}

// MARK: - Shared bits

struct StatPanel<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: () -> Content
    @Environment(\.appColors) private var colors

    var body: some View {
        MushafPanel {
            Text(title).font(AppFont.ui(16, .semibold)).foregroundStyle(colors.onSurface)
            if let subtitle { Text(subtitle).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant) }
            Spacer().frame(height: 12)
            content()
        }
    }
}

struct Metric: View {
    let label: String
    let value: String
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(AppFont.ui(18, .bold)).foregroundStyle(colors.primary).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(colors.surfaceVariant.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
    }
}

private func pages(_ n: Int, oblique: Bool = false) -> String { ArabicText.pages(n, oblique: oblique) }

// MARK: - ملخص

private struct SummaryTab: View {
    let model: ReaderModel
    let stats: FullStats
    @State private var confirmComplete = false
    @State private var confirmRestart = false
    @State private var khatmaNotSaved = false
    @State private var period = 0
    @State private var wirdMinutes = 10
    @Environment(\.appColors) private var colors

    var body: some View {
        let store = model.store
        let total = QuranData.pageCount
        // 1. Khatma path
        StatPanel(title: "مسار الختمة") {
            HStack(spacing: 10) {
                Metric(label: "الصفحة الحالية", value: Arabic.digits(model.currentPage))
                Metric(label: "المتبقي", value: pages(total - model.currentPage))
            }
            ProgressView(value: Double(stats.khatmaPercent), total: 100).tint(colors.primary).padding(.vertical, 10)
            if let gold = model.goldBookmarkPage, let pct = stats.bookmarkPercent {
                Text("آخر علامة: صفحة \(Arabic.digits(gold)) (\(Arabic.percent(pct)))")
                    .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            }
            Spacer().frame(height: 10)
            TonalButton(title: "افتح خريطة الختمة", symbol: "square.grid.3x3") { model.open(.khatmaMap) }
        }
        // 2. Khatma archive
        StatPanel(title: "سجل الختمات", subtitle: "احفظ ختمتك، أو ابدأ من جديد") {
            let days = Int((ReaderModel.nowMs - store.khatmaStartedAt) / 86_400_000)
            VStack(alignment: .leading, spacing: 4) {
                Text("الختمة الحالية").font(AppFont.ui(14, .semibold)).foregroundStyle(colors.onSurface)
                Text("بدأت \(ArabicDates.hijri(store.khatmaStartedAt))").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                Text("منذ \(ArabicDates.elapsedDays(days, oblique: true))").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            }
            HStack(spacing: 10) {
                TonalButton(title: "أتممت الختمة", symbol: "checkmark.seal") { confirmComplete = true }
                TonalButton(title: "بدء ختمة جديدة", symbol: "arrow.counterclockwise", tint: colors.error) { confirmRestart = true }
            }
            .padding(.vertical, 10)
            Text("الختمات المحفوظة (\(Arabic.digits(model.stats.khatmas.count)))").font(AppFont.ui(14, .semibold))
            if model.stats.khatmas.isEmpty {
                Text("لم تُسجَّل ختمات بعد — أول ختمة تنتظرك.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.top, 4)
            }
            ForEach(Array(model.stats.khatmas.enumerated()), id: \.element.id) { i, k in
                HStack {
                    Text(Arabic.digits(model.stats.khatmas.count - i)).font(AppFont.ui(15, .bold)).foregroundStyle(colors.primary).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ArabicDates.hijri(k.completedAt)).font(AppFont.ui(14, .medium))
                        Text(ArabicDates.gregorian(k.completedAt)).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                    Spacer()
                    Text(ArabicDates.elapsedDays(k.durationDays)).font(AppFont.labelMedium).foregroundStyle(colors.primary)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(colors.primary.opacity(0.12), in: Capsule())
                }
                .padding(.vertical, 6)
            }
        }
        .alert("تسجيل ختمة", isPresented: $confirmComplete) {
            Button("حفظ الختمة") { khatmaNotSaved = !model.completeKhatma() }
            Button("إلغاء", role: .cancel) {}
        } message: {
            let now = ReaderModel.nowMs
            Text("سيُسجَّل إتمام الختمة بتاريخ اليوم:\n\(ArabicDates.hijri(now))\n\(ArabicDates.gregorian(now))\n\nثم تبدأ ختمة جديدة تلقائياً من الصفحة ١. سجل الجلسات لا يتأثر.")
        }
        .alert("تعذّر حفظ الختمة", isPresented: $khatmaNotSaved) {
            Button("حسناً", role: .cancel) {}
        } message: {
            Text("لم تُسجَّل الختمة على الجهاز، فبقي تقدّمك كما هو. حاول مرة أخرى.")
        }
        .alert("بدء ختمة جديدة", isPresented: $confirmRestart) {
            Button("بدء جديدة", role: .destructive) { model.resetCycle() }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("سيُمسح تقدّمك في الصفحات والأجزاء للختمة الحالية لتبدأ من جديد من الصفحة ١. سجل الختمات المحفوظة وسجل الجلسات لن يتأثرا.")
        }
        // 3. Today
        StatPanel(title: "اليوم") {
            HStack(spacing: 10) {
                Metric(label: "صفحات", value: Arabic.digits(stats.todayPages))
                Metric(label: "وقت", value: ArabicDates.duration(stats.todayDurationMs))
                Metric(label: "جلسات", value: Arabic.digits(stats.todaySessions))
            }
            Text("أمس: \(pages(stats.yesterdayPages))").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.top, 8)
            Text(comparison).font(AppFont.ui(13, .medium)).foregroundStyle(colors.primary).padding(.top, 2)
        }
        // 4. Amount
        StatPanel(title: "مقدار القراءة", subtitle: "الصفحات المقروءة حسب المدة") {
            Picker("", selection: $period) {
                Text("أسبوع").tag(0); Text("شهر").tag(1); Text("سنة").tag(2)
            }
            .pickerStyle(.segmented)
            amountChart
        }
        // 5. Wird
        StatPanel(title: "ورد مناسب لوقتك", subtitle: "اختر مدة قصيرة وسيحسب التطبيق الصفحات") {
            HStack(spacing: 8) {
                ForEach([5, 10, 15, 30], id: \.self) { m in
                    Button { wirdMinutes = m } label: {
                        Text("\(Arabic.digits(m)) د").font(AppFont.ui(13, m == wirdMinutes ? .semibold : .regular))
                            .foregroundStyle(m == wirdMinutes ? colors.primary : colors.onSurface)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(m == wirdMinutes ? colors.primary.opacity(0.14) : colors.surfaceVariant, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            let count = max(1, Int((stats.pagesPerMinute * Double(wirdMinutes)).rounded()))
            let from = model.currentPage, to = min(from + count - 1, QuranData.pageCount)
            Text("اقرأ \(pages(count, oblique: true))").font(AppFont.ui(18, .bold)).foregroundStyle(colors.primary).padding(.top, 10)
            Text("من صفحة \(Arabic.digits(from)) إلى صفحة \(Arabic.digits(to))").font(AppFont.bodyMedium)
            Text(stats.paceFromData ? "حسب سرعتك الحالية: \(FullStats.formatPace(stats.pagesPerMinute))" : "تقدير مبدئي يتحسن مع القراءة")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
        }
        // 6. Rhythm
        StatPanel(title: "إيقاع القراءة", subtitle: "مقارنة سريعة للفترات الحالية") {
            HStack(spacing: 10) {
                Metric(label: "الأسبوع", value: Arabic.digits(stats.weekPages))
                Metric(label: "الشهر", value: Arabic.digits(stats.monthPages))
                Metric(label: "السنة", value: Arabic.digits(stats.yearPages))
            }
            Text(ArabicDates.streak(stats.streak))
                .font(AppFont.ui(14, .semibold)).foregroundStyle(colors.primary).padding(.top, 8)
            Text("أيام نشطة هذا الأسبوع: \(Arabic.digits(stats.weekActiveDays)) من ٧").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
        }
        // 7. Key numbers
        StatPanel(title: "الأرقام المهمة", subtitle: "ملخص طويل المدى") {
            row("أفضل يوم", pages(stats.bestDayPages))
            row("أطول جلسة", ArabicDates.duration(stats.longestSessionMs))
            row("أيام القراءة النشطة", Arabic.digits(stats.activeDays))
            MushafDivider(padding: 6)
            row("الجلسات", Arabic.digits(stats.totalSessions))
            row("الصفحات", Arabic.digits(stats.totalPages))
            row("الوقت", ArabicDates.duration(stats.totalDurationMs))
        }
    }

    private var comparison: String {
        let diff = stats.todayPages - stats.weekAvgPages
        if stats.weekAvgPages == 0 && stats.todayPages > 0 { return "بداية طيبة لهذا الأسبوع" }
        if stats.todayPages == 0 { return "لم تسجل قراءة اليوم بعد" }
        if diff > 0 { return "أعلى من معدلك الأسبوعي بمقدار \(pages(diff, oblique: true))" }
        if diff == 0 { return "على مستوى معدلك الأسبوعي" }
        return "تبقى \(pages(-diff)) لبلوغ المعدل"
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
            Spacer()
            Text(value).font(AppFont.ui(14, .semibold)).foregroundStyle(colors.onSurface)
        }
        .padding(.vertical, 4)
    }

    private var amountChart: some View {
        let cal = Calendar.current
        let bars: [(String, Int)]
        let avgLabel: String, avg: Int
        switch period {
        case 0:
            bars = stats.weekDays.map { (Arabic.digits(cal.component(.day, from: $0.day)), $0.pages) }
            avgLabel = "متوسط يومي"; avg = stats.weekPages / 7
        case 1:
            bars = stats.monthDays.map { (Arabic.digits(cal.component(.day, from: $0.day)), $0.pages) }
            let active = max(1, stats.monthDays.filter { $0.sessions > 0 }.count)
            avgLabel = "متوسط يوم القراءة"; avg = stats.monthPages / active
        default:
            bars = stats.yearMonthPages.enumerated().map { (ArabicDates.monthAbbreviations[$0.offset], $0.element) }
            let active = max(1, stats.yearMonthPages.filter { $0 > 0 }.count)
            avgLabel = "متوسط الشهر"; avg = stats.yearPages / active
        }
        let maxValue = max(bars.map(\.1).max() ?? 0, 1)
        let total = bars.map(\.1).reduce(0, +)
        return VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: period == 1 ? 2 : 6) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(bar.1 > 0 ? colors.primary : colors.outlineVariant)
                            .frame(height: CGFloat(bar.1) / CGFloat(maxValue) * 92 + (bar.1 > 0 ? 8 : 3))
                        if period != 1 { Text(bar.0).font(AppFont.ui(9)).foregroundStyle(colors.onSurfaceVariant).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 120, alignment: .bottom)
            HStack(spacing: 10) {
                Metric(label: avgLabel, value: Arabic.digits(avg))
                Metric(label: "المجموع", value: Arabic.digits(total))
                Metric(label: "الأفضل", value: Arabic.digits(bars.map(\.1).max() ?? 0))
            }
        }
        .padding(.top, 10)
    }
}

// MARK: - التقويم

private struct CalendarTab: View {
    let sessions: [ReadingSession]
    @State private var monthOffset = 0
    @State private var selectedDay: Date?
    @Environment(\.appColors) private var colors

    var body: some View {
        let cal = Calendar.current
        let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: .now))!
        let month = cal.date(byAdding: .month, value: monthOffset, to: thisMonth)!
        let days = cal.range(of: .day, in: .month, for: month)!.count
        var byDay: [Date: (pages: Int, ms: Int64, list: [ReadingSession])] = [:]
        for s in sessions {
            let d = cal.startOfDay(for: ArabicDates.date(s.startedAt))
            var e = byDay[d] ?? (0, 0, [])
            e.pages += s.pagesRead; e.ms += s.durationMs; e.list.append(s)
            byDay[d] = e
        }
        let monthDates = (0..<days).map { cal.date(byAdding: .day, value: $0, to: month)! }
        let monthMax = max(monthDates.map { byDay[$0]?.pages ?? 0 }.max() ?? 0, 1)
        let firstCol = cal.component(.weekday, from: month) % 7
        let mid = cal.date(byAdding: .day, value: 14, to: month)!

        return VStack(spacing: 14) {
            MushafPanel {
                HStack {
                    // Each arrow points away from the month name: back is right in this right-to-left layout.
                    Button { monthOffset -= 1; selectedDay = nil } label: { Image(systemName: "chevron.backward") }
                        .accessibilityLabel("الشهر السابق")
                    Spacer()
                    VStack(spacing: 2) {
                        Text(ArabicDates.gregorianMonthYear(month)).font(AppFont.ui(15, .semibold))
                        Text(ArabicDates.hijriMonthYear(Int64(mid.timeIntervalSince1970 * 1000))).font(AppFont.bodySmall)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    Spacer()
                    Button { monthOffset += 1; selectedDay = nil } label: { Image(systemName: "chevron.forward") }
                        .disabled(monthOffset >= 0)
                        .accessibilityLabel("الشهر التالي")
                }
                .foregroundStyle(colors.primary)
                .padding(.bottom, 10)
                let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(["س", "ح", "ن", "ث", "ر", "خ", "ج"], id: \.self) { Text($0).font(AppFont.labelSmall).foregroundStyle(colors.onSurfaceVariant) }
                    ForEach(0..<firstCol, id: \.self) { _ in Color.clear.frame(height: 36) }
                    ForEach(monthDates, id: \.self) { d in
                        let p = byDay[d]?.pages ?? 0
                        let ratio = Double(p) / Double(monthMax)
                        let fill: Color = p == 0 ? colors.surfaceVariant.opacity(0.5)
                            : colors.primary.opacity(ratio <= 0.33 ? 0.28 : ratio <= 0.66 ? 0.55 : ratio <= 0.85 ? 0.8 : 1)
                        Button { selectedDay = d } label: {
                            Text(Arabic.digits(cal.component(.day, from: d)))
                                .font(AppFont.ui(12, .medium))
                                .foregroundStyle(ratio > 0.55 ? colors.onPrimary : colors.onSurface)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(fill, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selectedDay == d ? colors.primary : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 4) {
                    Text("أقل").font(AppFont.labelSmall)
                    ForEach([0.28, 0.55, 0.8, 1.0], id: \.self) { RoundedRectangle(cornerRadius: 3).fill(colors.primary.opacity($0)).frame(width: 14, height: 14) }
                    Text("أكثر").font(AppFont.labelSmall)
                }
                .foregroundStyle(colors.onSurfaceVariant).padding(.top, 8)
            }
            let monthPages = monthDates.map { byDay[$0]?.pages ?? 0 }
            HStack(spacing: 10) {
                Metric(label: "صفحات الشهر", value: Arabic.digits(monthPages.reduce(0, +)))
                Metric(label: "أيام القراءة", value: Arabic.digits(monthDates.filter { byDay[$0] != nil }.count))
                Metric(label: "أفضل يوم", value: Arabic.digits(monthPages.max() ?? 0))
            }
            if let d = selectedDay {
                MushafPanel {
                    if let e = byDay[d], !e.list.isEmpty {
                        let list = e.list
                        Text("\(ArabicText.sessions(list.count)) • \(pages(e.pages)) • \(ArabicDates.duration(e.ms))")
                            .font(AppFont.ui(14, .semibold))
                        ForEach(list.sorted { $0.startedAt < $1.startedAt }) { s in
                            HStack {
                                Text("الساعة \(ArabicDates.time(s.startedAt))").font(AppFont.bodyMedium)
                                Spacer()
                                Text("\(ArabicDates.duration(s.durationMs)) • \(pages(s.pagesRead))").font(AppFont.bodySmall)
                                    .foregroundStyle(colors.onSurfaceVariant)
                            }
                            .padding(.top, 6)
                        }
                    } else {
                        Text("لا جلسات في هذا اليوم.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                }
            } else {
                Text("النقر على يوم يعرض جلساته").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            }
        }
    }
}

// MARK: - السجل

private struct HistoryTab: View {
    let sessions: [ReadingSession]
    @State private var openDays: Set<Date> = []
    @Environment(\.appColors) private var colors

    var body: some View {
        if sessions.isEmpty {
            VStack(spacing: 6) {
                Text("لا توجد جلسات مسجلة بعد").font(AppFont.ui(15, .semibold))
                Text("ابدأ القراءة ثم عد إلى هنا لترى سجل الجلسات.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            }
            .padding(40)
        } else {
            let cal = Calendar.current
            let months = Dictionary(grouping: sessions) { cal.date(from: cal.dateComponents([.year, .month], from: ArabicDates.date($0.startedAt)))! }
            ForEach(months.keys.sorted(by: >), id: \.self) { month in
                let list = months[month]!
                MushafPanel {
                    HStack {
                        Text(ArabicDates.gregorianMonthYear(month)).font(AppFont.ui(15, .semibold))
                        Spacer()
                        Text("\(pages(list.map(\.pagesRead).reduce(0, +))) • \(ArabicDates.duration(list.map(\.durationMs).reduce(0, +)))")
                            .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                    let days = Dictionary(grouping: list) { cal.startOfDay(for: ArabicDates.date($0.startedAt)) }
                    ForEach(days.keys.sorted(by: >), id: \.self) { day in
                        let dl = days[day]!
                        MushafDivider(padding: 4)
                        Button {
                            if openDays.contains(day) { openDays.remove(day) } else { openDays.insert(day) }
                        } label: {
                            HStack {
                                Text(ArabicDates.gregorian(Int64(day.timeIntervalSince1970 * 1000))).font(AppFont.ui(14, .medium))
                                Spacer()
                                Text(ArabicText.sessions(dl.count)).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                                Image(systemName: openDays.contains(day) ? "chevron.up" : "chevron.down").font(.system(size: 11))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(openDays.contains(day) ? "طي الجلسات" : "توسيع الجلسات")
                        if openDays.contains(day) {
                            ForEach(dl) { s in
                                HStack {
                                    Text("الساعة \(ArabicDates.time(s.startedAt))").font(AppFont.bodySmall)
                                    Spacer()
                                    Text("ص \(Arabic.digits(s.startPage))–\(Arabic.digits(s.endPage)) • \(ArabicDates.duration(s.durationMs)) • \(pages(s.pagesRead))")
                                        .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                                }
                                .padding(.leading, 10).padding(.vertical, 2)
                            }
                        }
                    }
                }
            }
        }
    }
}
