import Observation
import SwiftUI

/// Screens drawn above the reader (spec 01 §2). The reader stays alive underneath.
enum ReaderOverlay: Equatable {
    case index(tab: Int)
    case settings
    case about
    case sources
    case search
    case notes
    case library
    case stats
    case khatmaMap
    case backup
}

@MainActor
@Observable
final class ReaderModel {
    let store: ReadingStore
    let notes = NotesStore()
    let search = SearchSession()
    private(set) var data: QuranData?

    // Sheets
    var explanation: ExplanationModel?
    var noteTarget: NoteTarget?
    var fawaedPage: Int?
    var surahCardFor: Int?
    var loadError: String?

    /// Page the pager is showing (1…604). Bound to the pager's scroll position.
    var pagerPosition: Int?
    /// Last settled page; persisted as `last_page`.
    private(set) var currentPage: Int

    var selected: AyahMarker?
    var selectedScreenRect: CGRect = .zero
    var headerVisible = true
    var overlays: [ReaderOverlay] = []
    var showGoTo = false
    var toast: String?
    var flash = FlashRequest()
    /// Bumped when a page settles, to show the hizb/juz labels for 3 s (spec 01 §9).
    private(set) var positionToken = 0

    // Reading session (spec 04 §4): runs only while the page is visible and nothing covers it.
    let stats = StatsStore()
    let recitation = RecitationController()
    var repeatFrom: AyahRef?
    var share: ShareRequest?
    var showReciterPicker = false
    /// Not observed: it changes every second while reading, and nothing on screen needs that
    /// (the session timer refreshes itself). `sessionStarted` is the one observed fact.
    @ObservationIgnored private var trackerStore: ReadingSessionTracker
    private(set) var sessionStarted = false
    private(set) var tracker: ReadingSessionTracker {
        get { trackerStore }
        set {
            trackerStore = newValue
            let started = newValue.startedAt > 0
            if started != sessionStarted { sessionStarted = started }
        }
    }
    var appActive = true
    var bookmarkManagerOpen = false
    let cloud = CloudService()

    init(store: ReadingStore) {
        self.store = store
        currentPage = store.lastPage
        pagerPosition = store.lastPage
        trackerStore = ReadingSessionTracker(page: store.lastPage)
        if store.khatmaStartedAt == 0 { store.khatmaStartedAt = Self.nowMs }
        cloud.model = self
        CloudService.shared = cloud
        cloud.reconcile()
    }

    static var nowMs: Int64 { Int64(Date.now.timeIntervalSince1970 * 1000) }

    func load() async {
        guard data == nil else { return }
        do {
            data = try await QuranData.load()
            onPageSettled(currentPage)
            configureRecitation()
            Task { [weak self] in
                while let self {
                    self.updateReading()
                    // Only while reading: a mutating call on an idle tracker would still notify
                    // observers and redraw the reader every second.
                    if self.tracker.reading { self.apply(.init(visited: nil, read: self.tracker.tick())) }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        } catch {
            loadError = "تعذّر تحميل بيانات المصحف."
        }
    }

    // MARK: Paging

    func onPageSettled(_ page: Int) {
        guard (1...QuranData.pageCount).contains(page) else { return }
        currentPage = page
        if let selected, selected.page != page, explanation == nil { self.selected = nil }
        if search.showReturnChip, let r = search.returnPage, abs(page - r) > 2 { search.showReturnChip = false }
        if page != store.lastPage { cloud.recordPageTurn() }
        store.lastPage = page
        apply(tracker.pageChanged(page))
        if store.showReadingPosition { positionToken += 1 }
        PageImages.shared.prefetch(pages: [page - 1, page + 1], palette: store.palette)
    }

    func jump(to page: Int) {
        let p = min(max(page, 1), QuranData.pageCount)
        pagerPosition = p
        onPageSettled(p)
    }

    func jumpAndFlash(_ marker: AyahMarker) {
        jump(to: marker.page)
        flash = FlashRequest(keys: [marker.verseKey], token: flash.token + 1)
    }

    // MARK: Overlays

    func open(_ overlay: ReaderOverlay) {
        selected = nil
        overlays.append(overlay)
    }

    func close() { _ = overlays.popLast() }

    func closeAll() { overlays.removeAll() }

    var readerVisible: Bool {
        appActive && overlays.isEmpty && selected == nil && !showGoTo && explanation == nil && noteTarget == nil
            && fawaedPage == nil && surahCardFor == nil && !bookmarkManagerOpen
            && share == nil && repeatFrom == nil && !showReciterPicker && !recitation.mobileDataPrompt
    }

    func openExplanation(_ m: AyahMarker) {
        selected = m
        explanation = ExplanationModel(marker: m)
    }

    func noteTarget(for m: AyahMarker, surahOnly: Bool) -> NoteTarget {
        NoteTarget(surah: m.surahNumber, ayah: surahOnly ? 0 : m.ayahNumber, surahName: m.surahNameAr,
                   quote: surahOnly ? nil : m.textUthmani)
    }

    // MARK: Recitation

    private func configureRecitation() {
        guard let data else { return }
        recitation.surahAyahCount = { data.surah($0)?.ayahCount ?? 0 }
        recitation.surahName = { data.surahName($0) }
        recitation.neighbour = { ref, dir in
            data.marker(surah: ref.surah, ayah: ref.ayah).flatMap { data.neighbour(of: $0, offset: dir) }
                .map { AyahRef(surah: $0.surahNumber, ayah: $0.ayahNumber) }
        }
        RecitationDownloads.shared.reciterLookup = { [weak self] id in self?.recitation.reciters.first { $0.id == id } }
    }

    func listenFromPage() {
        guard let first = data?.markers(onPage: currentPage).first else { return }
        recitation.playFrom(AyahRef(surah: first.surahNumber, ayah: first.ayahNumber))
    }

    /// Recitation moved to another ayah: turn the page with it (spec 03 §A8).
    func recitationMoved() {
        guard recitation.followPage, let cur = recitation.current,
              let page = data?.marker(surah: cur.surah, ayah: cur.ayah)?.page, page != currentPage else { return }
        pagerPosition = page
        onPageSettled(page)
    }

    /// Last ayah of `ref`'s surah on the page where `ref` sits.
    func pageEnd(for ref: AyahRef) -> Int? {
        guard let page = data?.marker(surah: ref.surah, ayah: ref.ayah)?.page else { return nil }
        return data?.markers(onPage: page).filter { $0.surahNumber == ref.surah }.map(\.ayahNumber).max()
    }

    // MARK: Reading session


    func sessionSeconds(at _: Date) -> Int { Int(tracker.durationMs() / 1000) }

    func updateReading() {
        let can = readerVisible && data != nil
        if can != tracker.reading { apply(tracker.setReading(can)) }
    }

    private func apply(_ events: ReadingSessionTracker.Events) {
        if let v = events.visited { store.visitedPages.insert(v) }
        for p in events.read {
            store.readPages.insert(p)
            store.visitedPages.insert(p)
        }
    }

    /// Ends the session (app to background, before a backup).
    func commitSession() {
        if let s = tracker.finish() {
            stats.insertSession(startedAt: s.startedAt, endedAt: s.endedAt, startPage: s.startPage, endPage: s.endPage,
                                pages: s.pages, durationMs: s.durationMs)
        }
    }

    /// Control Center, the app switcher or a call banner: pause, but keep the session (spec 04 §4.1).
    func pauseReading() {
        appActive = false
        apply(tracker.setReading(false))
    }

    func setActive(_ active: Bool) {
        appActive = active
        if !active {
            apply(tracker.setReading(false))
            commitSession()
        } else {
            updateReading()
        }
    }

    // MARK: Khatma

    /// Gold bookmark page (only slot 0 feeds statistics and the khatma map).
    var goldBookmarkPage: Int? {
        store.bookmarks[0].verseKey.flatMap { data?.byKey[$0]?.page }
    }

    /// Records the khatma and starts the next. False when it could not be recorded: the progress
    /// it stands for is then kept, not cleared.
    @discardableResult
    func completeKhatma() -> Bool {
        let now = Self.nowMs
        let started = store.khatmaStartedAt
        guard stats.insertKhatma(completedAt: now, startedAt: started, durationDays: Int((now - started) / 86_400_000),
                                 pagesRead: QuranData.pageCount) else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return false
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        resetCycle(now: now)
        cloud.requestPush()
        return true
    }

    func resetCycle(now: Int64 = nowMs) {
        store.visitedPages = []
        store.readPages = []
        store.khatmaStartedAt = now
        tracker.resetPage(1)
        jump(to: 1)
    }

    func togglePageRead(_ page: Int) {
        if store.readPages.contains(page) {
            store.readPages.remove(page)
            store.visitedPages.remove(page)
        } else {
            store.readPages.insert(page)
            store.visitedPages.insert(page)
        }
    }

    func resetTracker(page: Int) { tracker.reset(page: page) }

    func clearAllStats() {
        stats.deleteAllSessions()
        store.visitedPages = []
        store.readPages = []
        tracker.reset(page: currentPage)
    }

    // MARK: Toast

    /// Every toast confirms something the reader just did, so it also gets the light tap iOS
    /// uses for confirmations.
    func showToast(_ text: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(2))
            if toast == text { toast = nil }
        }
    }

    // MARK: Header data

    var headerSurah: AyahMarker? { data?.markers(onPage: currentPage).first }

    func surahChipText() -> String? {
        guard let first = headerSurah, let data else { return nil }
        var text = ""
        if store.showSurahNumber { text += Arabic.digits(first.surahNumber) + " " }
        text += first.surahNameAr
        if store.showSurahAyahCount, let count = data.surah(first.surahNumber)?.ayahCount, count > 0 {
            text += " (\(Arabic.digits(count)))"
        }
        if store.showSurahProgress {
            text += " " + Arabic.percent(data.surahProgressPercent(page: currentPage, surah: first.surahNumber))
        }
        return text
    }

    func copyAyah(_ m: AyahMarker) {
        let text = m.textUthmani.trimmingCharacters(in: .whitespaces)
        let ref = "﴿\(m.surahNameAr) • آية \(Arabic.digits(m.ayahNumber))﴾"
        UIPasteboard.general.string = text.isEmpty ? ref : "\(text)\n\(ref)"
        showToast("تم نسخ الآية")
    }
}

/// Orange flash over ayahs opened from search / notes (spec 01 §4.3).
struct FlashRequest: Equatable {
    var keys: Set<String> = []
    var token = 0
}
