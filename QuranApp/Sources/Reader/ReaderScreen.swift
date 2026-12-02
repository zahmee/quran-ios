import SwiftUI

/// Root of the app: the mushaf pager with its header, bars and overlays (spec 01 §1–§9).
struct ReaderScreen: View {
    @Bindable var model: ReaderModel
    @Environment(\.appColors) private var colors
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var backDrag: CGFloat = 0

    private var store: ReadingStore { model.store }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 600
            let singleRow = geo.size.width > geo.size.height || wide
            let fill = store.fill(wide: wide)
            let topInset = geo.safeAreaInsets.top
            // Full screen: where the remaining controls go without covering the page.
            let corner = model.headerVisible ? nil : CornerControls.layout(
                safeTop: topInset, sideInset: min(geo.safeAreaInsets.leading, geo.safeAreaInsets.trailing),
                margin: edgeMargin, screenHeight: geo.size.height + topInset + geo.safeAreaInsets.bottom,
                button: store.bigButtons ? 40 : 32, showsPage: store.showButtonPage, model: DeviceInfo.modelIdentifier)
            let inGutters = corner?.inGutters ?? false

            ZStack {
                colors.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if model.headerVisible {
                        ReaderHeader(model: model, wide: wide, singleRow: singleRow, topInset: topInset,
                                     sideMargin: edgeMargin) { perform($0, wide: wide) }
                            .padding(.leading, edgeMargin + geo.safeAreaInsets.leading)
                            .padding(.trailing, edgeMargin + geo.safeAreaInsets.trailing)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if let corner { Color.clear.frame(height: corner.pageTop) }
                    if store.showTopSurahBar { topSurahBar }
                    pager(fill: fill)
                        .padding(.leading, edgeMargin + geo.safeAreaInsets.leading)
                        .padding(.trailing, edgeMargin + geo.safeAreaInsets.trailing)
                        .padding(.bottom, pageBottomGap(strip: geo.safeAreaInsets.bottom))
                }
                .ignoresSafeArea()

                bottomStrip(strip: geo.safeAreaInsets.bottom)

                if let corner {
                    // In the gutters the controls use the room beside the page, so the row spans the
                    // whole screen; otherwise it keeps to the page's own width.
                    ReaderHeader(model: model, wide: wide, singleRow: singleRow, topInset: topInset,
                                 sideMargin: edgeMargin, corner: corner,
                                 gutter: (leading: edgeMargin + geo.safeAreaInsets.leading,
                                          trailing: edgeMargin + geo.safeAreaInsets.trailing)) { perform($0, wide: wide) }
                        .padding(.leading, inGutters ? 0 : edgeMargin + geo.safeAreaInsets.leading)
                        .padding(.trailing, inGutters ? 0 : edgeMargin + geo.safeAreaInsets.trailing)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .ignoresSafeArea()
                }

                VStack(spacing: 10) {
                    Spacer()
                    if model.overlays.isEmpty {
                        ElsewhereBanner(model: model)
                        CloudProblemsBar(model: model)
                    }
                }
                .padding(.bottom, geo.safeAreaInsets.bottom + 24)
                .animation(.easeInOut(duration: 0.25), value: model.cloud.elsewhere)

                if let selected = model.selected, model.explanation == nil {
                    AyahActionCard(model: model, marker: selected, fill: fill, containerSize: geo.size)
                        .ignoresSafeArea()
                }

                // Screens push in from the trailing side and swipe back from the leading edge, as on iOS.
                ForEach(Array(model.overlays.enumerated()), id: \.offset) { index, overlay in
                    overlayLayer(overlay, top: index == model.overlays.count - 1)
                }

                if model.recitation.active {
                    RecitationBar(rec: model.recitation, surahName: { model.data?.surahName($0) ?? "" },
                                  openRepeat: { model.repeatFrom = model.recitation.current },
                                  openReciters: { model.showReciterPicker = true })
                        .zIndex(6)
                }

                if store.showReadingPosition, model.data?.hizbStars[model.currentPage] == nil,
                   let pos = model.data?.position(onPage: model.currentPage) {
                    VStack { Spacer(); ReadingPositionOverlay(position: pos, token: model.positionToken).padding(.bottom, 40) }
                        .allowsHitTesting(false)
                }

                if model.search.showReturnChip, model.overlays.isEmpty, model.selected == nil, !model.search.query.isEmpty {
                    VStack { Spacer(); SearchReturnChip(model: model).padding(.bottom, 40) }.zIndex(5)
                }

                if let toast = model.toast {
                    VStack { Spacer(); ToastView(text: toast) }.zIndex(20).allowsHitTesting(false)
                }

                if model.data == nil {
                    Text(model.loadError ?? "جارٍ التحميل…")
                        .font(AppFont.bodyMedium)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: model.headerVisible)
            .animation(.easeInOut(duration: 0.25), value: model.overlays)
            .animation(.easeInOut(duration: 0.2), value: model.toast)
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $model.showGoTo) {
            GoToPageSheet(current: model.currentPage) { model.jump(to: $0) }
                .environment(\.palette, palette)
                .environment(\.appColors, AppColors.for(palette))
                .environment(\.layoutDirection, .rightToLeft)
                .tint(AppColors.for(palette).primary)
                .preferredColorScheme(palette.dark ? .dark : .light)
        }
        .task { await model.load() }
        .sheet(item: $model.explanation, onDismiss: { model.selected = nil }) { exp in
            ExplanationSheet(reader: model, model: exp).sheetChrome(palette: palette)
        }
        .onChange(of: model.recitation.current) { _, _ in model.recitationMoved() }
        .alert("بيانات الجوال", isPresented: Binding(get: { model.recitation.mobileDataPrompt },
                                                   set: { if !$0, model.recitation.mobileDataPrompt { model.recitation.answerPrompt(nil) } })) {
            Button("استخدم بيانات الجوال") { model.recitation.answerPrompt(.allow) }
            Button("الشبكة اللاسلكية فقط") { model.recitation.answerPrompt(.wifi) }
            Button("ليس الآن", role: .cancel) { model.recitation.answerPrompt(nil) }
        } message: {
            Text("أنت متصل ببيانات الجوال. تستهلك التلاوة نحو ميغابايت في الدقيقة، وما سُمع من قبل لا يُحمَّل مرة أخرى. يمكنك تغيير هذا من الإعدادات.")
        }
        .sheet(isPresented: $model.showReciterPicker) {
            ReciterPicker(rec: model.recitation).sheetChrome(palette: palette)
        }
        .sheet(item: Binding(get: { model.repeatFrom.map(RepeatTarget.init) }, set: { model.repeatFrom = $0?.ref })) { t in
            RepeatSheet(rec: model.recitation, start: t.ref, surahName: model.data?.surahName(t.ref.surah) ?? "",
                        ayahCount: model.data?.surah(t.ref.surah)?.ayahCount ?? t.ref.ayah, pageEnd: model.pageEnd(for: t.ref))
                .sheetChrome(palette: palette)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $model.share) { req in
            ShareSheet(model: model, request: req).sheetChrome(palette: palette)
        }
        .sheet(isPresented: $model.bookmarkManagerOpen) {
            BookmarkManager(model: model).sheetChrome(palette: palette)
        }
        .sheet(item: $model.noteTarget) { target in
            NoteEditor(target: target, store: model.notes) { model.noteTarget = nil }.sheetChrome(palette: palette)
        }
        .sheet(item: Binding(get: { model.fawaedPage.map(PageID.init) }, set: { model.fawaedPage = $0?.id })) { p in
            StandaloneSheet(title: "فوائد الصفحة \(Arabic.digits(p.id))",
                            subtitle: model.data?.markers(onPage: p.id).first.map { "سورة \($0.surahNameAr)" } ?? "المختصر في التفسير") {
                FawaedSheetBody(page: p.id)
            }
            .sheetChrome(palette: palette)
        }
        .sheet(item: Binding(get: { model.surahCardFor.map(PageID.init) }, set: { model.surahCardFor = $0?.id })) { s in
            let entry = model.data?.surah(s.id)
            StandaloneSheet(title: "سورة \(entry?.nameAr ?? "")",
                            subtitle: "السورة \(Arabic.digits(s.id)) • تبدأ في الصفحة \(Arabic.digits(entry?.firstPage ?? 1))") {
                SurahCardSheetBody(surah: s.id, name: entry?.nameAr ?? "", ayahCount: entry?.ayahCount ?? 0) {
                    model.surahCardFor = nil
                    model.closeAll()
                    model.jump(to: entry?.firstPage ?? 1)
                }
            }
            .sheetChrome(palette: palette)
        }
        .onChange(of: scenePhase, initial: true) { old, phase in
            switch phase {
            case .active:
                model.setActive(true)
                if old != .active { model.cloud.onForeground() }
            case .inactive: model.pauseReading()
            default:
                model.setActive(false)
                model.cloud.onBackground()
            }
            UIApplication.shared.isIdleTimerDisabled = phase == .active && store.keepScreenOn
        }
        .onChange(of: store.keepScreenOn) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onChange(of: store.bookmarks[0].verseKey) { _, key in
            model.cloud.recordGoldBookmark(key: key, page: key.flatMap { model.data?.byKey[$0]?.page })
        }
        .onChange(of: NetworkMonitor.shared.isOnline) { _, online in model.cloud.onNetworkChange(online: online) }
    }

    private var edgeMargin: CGFloat {
        switch store.edgeMargin {
        case "small", "auto": 8
        case "medium": 14
        case "large": 22
        default: 0
        }
    }

    // MARK: Pager (spec 01 §5)

    /// The page to return to while the pager's size is changing. A plain reference: it is read and
    /// written only inside the pager's own callbacks, and must not redraw the screen.
    private final class PendingResize {
        var page: Int?
    }
    @State private var resize = PendingResize()

    /// Every page of the mushaf, each the size of the pager. `top` and `bottom` are kept clear
    /// inside each page, for a pager whose scroll view is taller than the room the page shows in.
    private func pages(fill: Bool, top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        let colorIndex = store.bookmarkColorIndex
        let noteKeys = model.notes.ayahKeys
        return ForEach(1...QuranData.pageCount, id: \.self) { page in
            MushafPageView(
                page: page,
                markers: model.data?.markers(onPage: page) ?? [],
                fillScreen: fill,
                selectedKey: model.selected?.page == page ? model.selected?.verseKey : nil,
                bookmarkColors: colorIndex,
                flash: model.flash.keys.isEmpty ? FlashRequest() : model.flash,
                noteKeys: store.showNoteMarks ? noteKeys : [],
                noteOpacity: Double(store.noteMarkOpacity) / 100,
                recitingKey: model.recitation.current?.verseKey,
                stars: store.showReadingPosition && page == model.currentPage ? (model.data?.hizbStars[page] ?? []) : [],
                starToken: page == model.currentPage ? model.positionToken : 0,
                scrollsInside: !store.verticalPaging
            ) { marker, rect in
                model.selected = marker
                model.selectedScreenRect = rect
            }
            .padding(.top, top)
            .padding(.bottom, bottom)
            // Each page takes its size from the scroll view itself. Paging steps by the scroll view's
            // own size, and that can be a pixel off the size measured around it (386⅓ pt against
            // 386 pt after a change of appearance): sized from outside, the pixel added up page after
            // page, and by page 125 a 41 pt strip of the next page was showing.
            .containerRelativeFrame([.horizontal, .vertical])
            .clipped()
        }
    }

    @ViewBuilder
    private func pager(fill: Bool) -> some View {
        Group {
            if store.verticalPaging {
                // Left to itself, a vertical scroll view reaches past its frame into the safe area
                // above and below, and takes that reach as a content inset that arrives after the
                // first layout: the pages changed height under the pager, and it rested half a page
                // off until the first swipe. So the reach is taken openly from the start. Each page
                // keeps that much clear, to show where it did, and the pager is clipped to its own
                // room so a passing page does not show in the reach.
                GeometryReader { room in
                    let reach = room.safeAreaInsets
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) { pages(fill: fill, top: reach.top, bottom: reach.bottom) }.scrollTargetLayout()
                    }
                    .ignoresSafeArea(.container, edges: .vertical)
                    .clipped()
                }
            } else {
                ScrollView(.horizontal) { LazyHStack(spacing: 0) { pages(fill: fill) }.scrollTargetLayout() }
            }
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $model.pagerPosition)
        .scrollIndicators(.hidden)
        // The screen was turned, or a window resized. The scroll view carries its offset in points
        // across the change, and in a right-to-left pager that offset belongs to another page
        // altogether (page 4 became page 156 on an iPad turned after a finger had been on the page).
        // SwiftUI puts the page back by itself only when nothing had touched it, so put the settled
        // page back.
        .onScrollGeometryChange(for: CGSize.self) { $0.containerSize } action: { old, new in
            // Only along the way the pages run: the other length moves no page.
            let moved = store.verticalPaging ? new.height - old.height : new.width - old.width
            guard old.width > 0, old.height > 0, abs(moved) > 1 else { return }
            resize.page = model.currentPage
            model.pagerPosition = nil
            DispatchQueue.main.async {
                guard let p = resize.page else { return }
                resize.page = nil
                model.pagerPosition = p
            }
        }
        .onScrollPhaseChange { _, phase in
            // Not while a resize is being put right: where the pager rests then is not a page turn.
            if phase == .idle, resize.page == nil, let p = model.pagerPosition { model.onPageSettled(p) }
        }
        .onChange(of: store.verticalPaging) { _, _ in
            let p = model.currentPage
            DispatchQueue.main.async { model.pagerPosition = p }
        }
        // Not into the safe area: in full screen the pager starts inside the top inset, and a
        // background spreading up from there would cover the surah bar above it.
        .background(colors.background, ignoresSafeAreaEdges: [])
    }

    // MARK: Progress bars (spec 01 §8) — both fill from the right

    private var topSurahBar: some View {
        let fraction = model.headerSurah.flatMap { m in
            model.data.map { Double($0.surahProgressPercent(page: model.currentPage, surah: m.surahNumber)) / 100 }
        } ?? 0
        return ProgressLine(fraction: fraction,
                            color: Brand.status(store.topSurahBarColor, muted: colors.onSurfaceVariant),
                            thickness: CGFloat(store.topSurahBarThickness),
                            opacity: Double(store.topSurahBarOpacity) / 100)
    }

    /// This phone's rounded screen corners.
    private var displayCorner: DisplayCorner { .forModel(DeviceInfo.modelIdentifier) }

    /// Room kept under the page: just enough for the rounded corners not to clip the last line at
    /// this side margin, and for the juz bar when it is shown. None without rounded corners.
    private func pageBottomGap(strip: CGFloat) -> CGFloat {
        guard strip > 0 else { return 0 }
        let bar = store.showBottomJuzBar ? CGFloat(store.bottomJuzBarThickness) + 4 : 0
        return max(displayCorner.pageGap(margin: edgeMargin), bar)
    }

    /// The juz bar, right under the page in the bottom gap.
    @ViewBuilder
    private func bottomStrip(strip: CGFloat) -> some View {
        if store.showBottomJuzBar {
            let gap = pageBottomGap(strip: strip)
            let thickness = CGFloat(store.bottomJuzBarThickness)
            bottomJuzBar
                .clipShape(Capsule())
                .padding(.horizontal, strip > 0 ? displayCorner.inset(lift: max(gap - 2 - thickness, 0)) + 6 : 0)
                .padding(.top, gap > thickness + 2 ? 2 : 0)
                .frame(height: max(gap, thickness), alignment: .top)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    private var bottomJuzBar: some View {
        let pos = JuzLayout.position(of: model.currentPage)
        return ProgressLine(fraction: Double(pos.pageInJuz) / Double(pos.pagesInJuz),
                            color: Brand.status(store.bottomJuzBarColor, muted: colors.onSurfaceVariant),
                            thickness: CGFloat(store.bottomJuzBarThickness),
                            opacity: Double(store.bottomJuzBarOpacity) / 100)
    }

    // MARK: Actions

    private func perform(_ action: HeaderAction, wide: Bool) {
        switch action {
        case .index: model.open(.index(tab: 0))
        case .search: model.open(.search)
        case .notes: model.open(.notes)
        case .fawaed: model.fawaedPage = model.currentPage
        case .listen: model.listenFromPage()
        case .share: model.share = ShareRequest(page: model.currentPage, ayah: nil)
        case .stats: model.open(.stats)
        case .fill: store.toggleFill(wide: wide)
        case .hide: model.headerVisible.toggle()
        case .theme, .bookmark: break // menus
        }
    }

    // MARK: Overlays

    private func overlayLayer(_ overlay: ReaderOverlay, top: Bool) -> some View {
        overlayView(overlay)
            .edgeSwipeBack(enabled: top) { backDrag = $0 } onEnd: { close in
                withAnimation(.easeOut(duration: 0.25)) {
                    if close { model.close() }
                    backDrag = 0
                }
            }
            .offset(x: top ? backDrag : 0)
            .shadow(color: .black.opacity(top && backDrag > 0 ? 0.18 : 0), radius: 12)
            .transition(.move(edge: .trailing))
            .zIndex(10)
    }

    @ViewBuilder
    private func overlayView(_ overlay: ReaderOverlay) -> some View {
        switch overlay {
        case .index(let tab): IndexScreen(model: model, initialTab: tab)
        case .settings: SettingsScreen(model: model)
        case .about: AboutScreen(model: model)
        case .sources: SourcesScreen(onBack: model.close)
        case .search: SearchScreen(model: model, session: model.search)
        case .notes: NotesScreen(model: model)
        case .library: TafsirLibraryScreen(onBack: model.close)
        case .stats: StatsScreen(model: model)
        case .khatmaMap: KhatmaMapScreen(model: model)
        case .backup: BackupScreen(model: model)
        }
    }
}

/// Thin progress line, track at 18 % of the bar opacity, filling from the right.
struct ProgressLine: View {
    let fraction: Double
    let color: Color
    let thickness: CGFloat
    let opacity: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .trailing) {
                color.opacity(0.18 * opacity)
                color.opacity(opacity).frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: thickness)
    }
}

struct RepeatTarget: Identifiable {
    let ref: AyahRef
    var id: String { ref.verseKey }
}

/// Bottom label «الجزء N · ربع الحزب N» when the page has no printed star (spec 01 §9.2).
struct ReadingPositionOverlay: View {
    let position: (start: Division, boundary: Division?)
    let token: Int
    @Environment(\.palette) private var palette
    @State private var visible = false

    var body: some View {
        VStack(spacing: 2) {
            Text("الجزء \(Arabic.digits(position.start.juz)) · \(position.start.hizbLabel)").font(AppFont.ui(14, .medium))
            if let b = position.boundary {
                Text(b.juz != position.start.juz ? "بداية الجزء \(Arabic.digits(b.juz)) داخل الصفحة" : "\(b.hizbLabel) يبدأ داخل الصفحة")
                    .font(AppFont.ui(12)).opacity(0.8)
            }
        }
        .foregroundStyle(palette.ink)
        .padding(.horizontal, 18).padding(.vertical, 9)
        .frame(maxWidth: 320)
        .background(palette.paper.mix(with: palette.ink, by: 0.08).opacity(0.97), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.ink.opacity(0.18), lineWidth: 0.5))
        .opacity(visible ? 1 : 0)
        .task(id: token) {
            guard token > 0 else { return }
            withAnimation(.easeIn(duration: 0.16)) { visible = true }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.easeOut(duration: 0.18)) { visible = false }
        }
    }
}
