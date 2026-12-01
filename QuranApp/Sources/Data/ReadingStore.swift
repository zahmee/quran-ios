import Foundation
import Observation

/// Header actions, in their fixed order (spec 01 §6.6). Order = bar order = menu order = settings order.
enum HeaderAction: String, CaseIterable, Identifiable, Sendable {
    case search, listen, fawaed, share, bookmark, notes, stats, index, theme, fill, hide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: "البحث"
        case .listen: "الاستماع للتلاوة"
        case .fawaed: "فوائد الصفحة"
        case .share: "مشاركة الصفحة"
        case .bookmark: "العلامات المرجعية"
        case .notes: "ملاحظاتي"
        case .stats: "إحصائيات القراءة"
        case .index: "الفهرس"
        case .theme: "المظهر"
        case .fill: "عرض الصفحة كاملة"
        case .hide: "توسيع مساحة القراءة"
        }
    }

    var body: String {
        switch self {
        case .search: "بحث في نص المصحف وأسماء السور."
        case .listen: "تشغيل التلاوة من أول آية في الصفحة."
        case .fawaed: "ما يُستفاد من آيات الصفحة الحالية، من المختصر في التفسير."
        case .share: "إرسال الصفحة الحالية صورةً كما في المصحف."
        case .bookmark: "اختيار إحدى العلامات الأربع والانتقال إليها."
        case .notes: "ما كتبته على الآيات والسور، في مكان واحد."
        case .stats: "متابعة القراءة والختمة والجلسات."
        case .index: "فتح السور والأجزاء."
        case .theme: "اختيار مظهر المصحف من الأوضاع الستة."
        case .fill: "التبديل بين عرض الصفحة كاملة وملء الشاشة بها."
        case .hide: "إخفاء رأس الصفحة للقراءة بلا مشتتات."
        }
    }

    func symbol(fillOn: Bool) -> String {
        switch self {
        case .search: "magnifyingglass"
        case .listen: "headphones"
        case .fawaed: "lightbulb"
        case .share: "square.and.arrow.up"
        case .bookmark: "bookmark.fill"
        case .notes: "note.text"
        case .stats: "chart.bar"
        case .index: "book"
        case .theme: "paintpalette"
        case .fill: fillOn ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        case .hide: "chevron.up"
        }
    }

    /// Priority when the bar is too narrow: fill, hide, bookmark, then the rest (spec 01 §6.7).
    var barPriority: Int {
        switch self {
        case .fill: 0
        case .hide: 1
        case .bookmark: 2
        default: 3
        }
    }
}

/// A bookmark slot (0 gold … 3 teal).
struct BookmarkSlot: Identifiable, Hashable, Sendable {
    let index: Int
    var verseKey: String?
    var name: String?

    var id: Int { index }

    static let colorNames = ["الذهبية", "البنفسجية", "الحمراء", "الفيروزية"]

    var title: String {
        if let name, !name.isEmpty { return name }
        return "العلامة \(Self.colorNames[index])"
    }

    /// `أُزيلت {name}` style noun phrase.
    var toastName: String {
        title.hasPrefix("العلامة ") ? title : "علامة «\(title)»"
    }
}

/// Reading preferences and bookmarks, persisted in `UserDefaults` under the Android DataStore key names
/// so backups map 1:1 (spec 01 §12, spec 04).
@MainActor
@Observable
final class ReadingStore {
    @ObservationIgnored private let defaults: UserDefaults

    // Position
    var lastPage: Int { didSet { set(lastPage, "last_page") } }

    // Appearance
    var themeId: String { didSet { set(themeId, "theme_id") } }
    var fillScreen: Bool { didSet { set(fillScreen, "fill_screen") } }
    var fillScreenWide: Bool { didSet { set(fillScreenWide, "fill_screen_wide") } }
    var verticalPaging: Bool { didSet { set(verticalPaging, "vertical_paging") } }
    var keepScreenOn: Bool { didSet { set(keepScreenOn, "keep_screen_on") } }
    var edgeMargin: String { didSet { set(edgeMargin, "edge_margin") } }
    var showNoteMarks: Bool { didSet { set(showNoteMarks, "show_note_marks") } }
    var noteMarkOpacity: Int { didSet { set(noteMarkOpacity, "note_mark_opacity") } }

    // Header
    /// Stored with the retired "bookmark2" so the load-time fold (below) leaves «العلامات» hidden.
    var hiddenHeaderButtons: Set<String> { didSet { set(Array(hiddenHeaderButtons.union(["bookmark2"])), "hidden_header_buttons") } }
    var barButtons: Set<String> { didSet { set(Array(barButtons), "bar_buttons") } }
    var buttonColors: [String: String] { didSet { set(buttonColors.map { "\($0)=\($1)" }, "button_colors") } }
    var bigButtons: Bool { didSet { set(bigButtons, "big_buttons") } }
    var showClock: Bool { didSet { set(showClock, "show_clock") } }
    var clockColor: String { didSet { set(clockColor, "clock_color") } }
    var showSessionTimer: Bool { didSet { set(showSessionTimer, "show_session_timer") } }
    var sessionTimerColor: String { didSet { set(sessionTimerColor, "session_timer_color") } }
    var showSurahNumber: Bool { didSet { set(showSurahNumber, "show_surah_number") } }
    var showSurahAyahCount: Bool { didSet { set(showSurahAyahCount, "show_surah_ayah_count") } }
    var showSurahProgress: Bool { didSet { set(showSurahProgress, "show_surah_progress") } }
    var showJuzProgressPercent: Bool { didSet { set(showJuzProgressPercent, "show_juz_progress_percent") } }
    var showJuzProgressPages: Bool { didSet { set(showJuzProgressPages, "show_juz_progress_pages") } }
    var showReadingPosition: Bool { didSet { set(showReadingPosition, "show_reading_position") } }

    // Full-screen button & side indicator
    var showButtonPage: Bool { didSet { set(showButtonPage, "show_button_page") } }
    var buttonPageColor: String { didSet { set(buttonPageColor, "button_page_color") } }
    /// Outline of the page-shaped box around the full-screen page number.
    var pageBoxColor: String { didSet { set(pageBoxColor, "page_box_color") } }
    var showHeaderButtonOpacity: Int { didSet { set(showHeaderButtonOpacity, "show_header_button_opacity") } }
    var buttonPosFraction: Double { didSet { set(buttonPosFraction, "button_pos_fraction") } }
    var showPageSideIndicator: Bool { didSet { set(showPageSideIndicator, "show_page_side_indicator") } }
    var pageSideIndicatorColor: String { didSet { set(pageSideIndicatorColor, "page_side_indicator_color") } }
    var pageSideIndicatorThickness: Int { didSet { set(pageSideIndicatorThickness, "page_side_indicator_thickness") } }
    var pageSideIndicatorLength: Int { didSet { set(pageSideIndicatorLength, "page_side_indicator_length") } }
    var pageSideIndicatorOpacity: Int { didSet { set(pageSideIndicatorOpacity, "page_side_indicator_opacity") } }

    // Progress bars
    var showBottomJuzBar: Bool { didSet { set(showBottomJuzBar, "show_bottom_juz_bar") } }
    var bottomJuzBarColor: String { didSet { set(bottomJuzBarColor, "bottom_juz_bar_color") } }
    var bottomJuzBarThickness: Int { didSet { set(bottomJuzBarThickness, "bottom_juz_bar_thickness") } }
    var bottomJuzBarOpacity: Int { didSet { set(bottomJuzBarOpacity, "bottom_juz_bar_opacity") } }
    /// iOS only: gap between the bottom juz bar and the screen edge, in points (−1 = centred in the home-bar strip).
    var showTopSurahBar: Bool { didSet { set(showTopSurahBar, "show_top_surah_bar") } }
    var topSurahBarColor: String { didSet { set(topSurahBarColor, "top_surah_bar_color") } }
    var topSurahBarThickness: Int { didSet { set(topSurahBarThickness, "top_surah_bar_thickness") } }
    var topSurahBarOpacity: Int { didSet { set(topSurahBarOpacity, "top_surah_bar_opacity") } }

    // Bookmarks
    var bookmarks: [BookmarkSlot] { didSet { saveBookmarks() } }
    var hiddenBookmarks: Set<Int> { didSet { set(hiddenBookmarks.map(String.init), "hidden_bookmarks") } }

    // Khatma progress (backed up)
    var visitedPages: Set<Int> { didSet { set(visitedPages.sorted().map(String.init), "visited_pages") } }
    var readPages: Set<Int> { didSet { set(readPages.sorted().map(String.init), "read_pages") } }
    var khatmaStartedAt: Int64 { didSet { set(khatmaStartedAt, "khatma_started_at") } }

    static let bookmarkKeys = ["bookmarks", "bookmarks2", "bookmarks3", "bookmarks4"]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let d = defaults
        func bool(_ k: String, _ v: Bool) -> Bool { d.object(forKey: k) as? Bool ?? v }
        func int(_ k: String, _ v: Int) -> Int { d.object(forKey: k) as? Int ?? v }
        func str(_ k: String, _ v: String) -> String { d.string(forKey: k) ?? v }
        func strings(_ k: String, _ v: Set<String>) -> Set<String> {
            (d.array(forKey: k) as? [String]).map(Set.init) ?? v
        }

        lastPage = min(max(int("last_page", 1), 1), QuranData.pageCount)
        let legacyDark = d.object(forKey: "theme_id") == nil && bool("dark_theme", false)
        themeId = legacyDark ? "dark" : ReadingPalette.byId(str("theme_id", "light")).id
        fillScreen = bool("fill_screen", true)
        fillScreenWide = d.object(forKey: "fill_screen_wide") as? Bool ?? bool("fill_screen", true)
        verticalPaging = bool("vertical_paging", false)
        keepScreenOn = bool("keep_screen_on", true)
        edgeMargin = str("edge_margin", "auto")
        showNoteMarks = bool("show_note_marks", true)
        noteMarkOpacity = int("note_mark_opacity", 45)

        var hidden = strings("hidden_header_buttons", ["bookmark2"])
        var bar = strings("bar_buttons", ["bookmark", "fill", "hide"])
        // Legacy folding of the retired "bookmark2" action.
        if !hidden.contains("bookmark2") { hidden.remove("bookmark") }
        hidden.remove("bookmark2")
        if bar.remove("bookmark2") != nil { bar.insert("bookmark") }
        hiddenHeaderButtons = hidden
        barButtons = bar
        var colors: [String: String] = [:]
        for entry in d.array(forKey: "button_colors") as? [String] ?? [] {
            let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { colors[parts[0]] = parts[1] }
        }
        buttonColors = colors
        bigButtons = bool("big_buttons", true)
        showClock = bool("show_clock", false)
        clockColor = str("clock_color", "muted")
        showSessionTimer = bool("show_session_timer", true)
        sessionTimerColor = str("session_timer_color", "muted")
        showSurahNumber = bool("show_surah_number", false)
        showSurahAyahCount = bool("show_surah_ayah_count", false)
        showSurahProgress = bool("show_surah_progress", false)
        showJuzProgressPercent = bool("show_juz_progress_percent", false)
        showJuzProgressPages = bool("show_juz_progress_pages", false)
        showReadingPosition = bool("show_reading_position", false)

        showButtonPage = bool("show_button_page", true)
        buttonPageColor = str("button_page_color", "red")
        pageBoxColor = str("page_box_color", "muted")
        showHeaderButtonOpacity = int("show_header_button_opacity", 100)
        buttonPosFraction = d.object(forKey: "button_pos_fraction") as? Double ?? -1
        showPageSideIndicator = bool("show_page_side_indicator", true)
        pageSideIndicatorColor = str("page_side_indicator_color", "green")
        pageSideIndicatorThickness = int("page_side_indicator_thickness", 4)
        pageSideIndicatorLength = int("page_side_indicator_length", 40)
        pageSideIndicatorOpacity = int("page_side_indicator_opacity", 70)

        showBottomJuzBar = bool("show_bottom_juz_bar", true)
        bottomJuzBarColor = str("bottom_juz_bar_color", "red")
        bottomJuzBarThickness = int("bottom_juz_bar_thickness", 4)
        bottomJuzBarOpacity = int("bottom_juz_bar_opacity", 100)
        showTopSurahBar = bool("show_top_surah_bar", true)
        topSurahBarColor = str("top_surah_bar_color", "green")
        topSurahBarThickness = int("top_surah_bar_thickness", 4)
        topSurahBarOpacity = int("top_surah_bar_opacity", 100)

        bookmarks = Self.bookmarkKeys.enumerated().map { i, key in
            BookmarkSlot(index: i,
                         verseKey: (d.array(forKey: key) as? [String])?.first,
                         name: d.string(forKey: "bookmark_name_\(i + 1)"))
        }
        hiddenBookmarks = Set((d.array(forKey: "hidden_bookmarks") as? [String] ?? []).compactMap(Int.init).filter { $0 != 0 })

        func pages(_ k: String) -> Set<Int> {
            Set((d.array(forKey: k) as? [String] ?? []).compactMap(Int.init).filter { (1...QuranData.pageCount).contains($0) })
        }
        readPages = pages("read_pages")
        visitedPages = pages("visited_pages").union(pages("read_pages"))
        khatmaStartedAt = (d.object(forKey: "khatma_started_at") as? NSNumber)?.int64Value ?? 0

        if d.object(forKey: "defaults_version") == nil { d.set(1, forKey: "defaults_version") }
    }

    private func set(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    private func saveBookmarks() {
        for slot in bookmarks {
            set(slot.verseKey.map { [$0] } ?? [], Self.bookmarkKeys[slot.index])
            let key = "bookmark_name_\(slot.index + 1)"
            if let name = slot.name, !name.isEmpty { set(name, key) } else { defaults.removeObject(forKey: key) }
        }
    }

    // MARK: Derived

    var palette: ReadingPalette { ReadingPalette.byId(themeId) }

    func fill(wide: Bool) -> Bool { wide ? fillScreenWide : fillScreen }

    func toggleFill(wide: Bool) {
        if wide { fillScreenWide.toggle() } else { fillScreen.toggle() }
    }

    func isVisible(_ action: HeaderAction) -> Bool { !hiddenHeaderButtons.contains(action.rawValue) }

    func inBar(_ action: HeaderAction) -> Bool { barButtons.contains(action.rawValue) }

    func color(for action: HeaderAction) -> String { buttonColors[action.rawValue] ?? "muted" }

    /// Slots the user can see (gold always; others unless hidden). None when the bookmark action is hidden.
    var visibleBookmarks: [BookmarkSlot] {
        guard isVisible(.bookmark) else { return [] }
        return bookmarks.filter { $0.index == 0 || !hiddenBookmarks.contains($0.index) }
    }

    /// verseKey → slot colour index; the lower slot wins when two share an ayah.
    var bookmarkColorIndex: [String: Int] {
        var map: [String: Int] = [:]
        for slot in visibleBookmarks.reversed() {
            if let key = slot.verseKey { map[key] = slot.index }
        }
        return map
    }

    /// Toggle: clear if the slot already holds this ayah, else move it here. Returns the toast text.
    @discardableResult
    func toggleBookmark(slot index: Int, verseKey: String) -> String {
        if bookmarks[index].verseKey == verseKey {
            bookmarks[index].verseKey = nil
            return "أُزيلت \(bookmarks[index].toastName)"
        }
        bookmarks[index].verseKey = verseKey
        return "حُفظت \(bookmarks[index].toastName) على هذه الآية"
    }

    func renameBookmark(slot index: Int, to name: String) {
        let collapsed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        bookmarks[index].name = collapsed.isEmpty ? nil : String(collapsed.prefix(20))
    }
}
