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

            ZStack {
                colors.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if model.headerVisible {
                        ReaderHeader(model: model, wide: wide, singleRow: singleRow, topInset: topInset) { perform($0, wide: wide) }
                            .padding(.leading, edgeMargin + geo.safeAreaInsets.leading)
                            .padding(.trailing, edgeMargin + geo.safeAreaInsets.trailing)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if !model.headerVisible { Color.clear.frame(height: Self.cutoutBottom(safeTop: topInset)) }
                    if store.showTopSurahBar { topSurahBar }
                    pager(fill: fill)
                        .padding(.leading, edgeMargin + geo.safeAreaInsets.leading)
                        .padding(.trailing, edgeMargin + geo.safeAreaInsets.trailing)
                        .padding(.bottom, pageBottomGap(strip: geo.safeAreaInsets.bottom))
                }
                .ignoresSafeArea()

                bottomStrip(strip: geo.safeAreaInsets.bottom)

                if !model.headerVisible {
                    if store.showPageSideIndicator { PageSideIndicator(page: model.currentPage, store: store) }
                    ReaderHeader(model: model, wide: wide, singleRow: singleRow, topInset: topInset, cornersOnly: true) { perform($0, wide: wide) }
                        .padding(.leading, edgeMargin + geo.safeAreaInsets.leading)
                        .padding(.trailing, edgeMargin + geo.safeAreaInsets.trailing)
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

    @ViewBuilder
    private func pager(fill: Bool) -> some View {
        GeometryReader { geo in
            let colorIndex = store.bookmarkColorIndex
            let noteKeys = model.notes.ayahKeys
            let pages = ForEach(1...QuranData.pageCount, id: \.self) { page in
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
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
            Group {
                if store.verticalPaging {
                    ScrollView(.vertical) { LazyVStack(spacing: 0) { pages }.scrollTargetLayout() }
                } else {
                    ScrollView(.horizontal) { LazyHStack(spacing: 0) { pages }.scrollTargetLayout() }
                }
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $model.pagerPosition)
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, phase in
                if phase == .idle, let p = model.pagerPosition { model.onPageSettled(p) }
            }
            .onChange(of: store.verticalPaging) { _, _ in
                let p = model.currentPage
                DispatchQueue.main.async { model.pagerPosition = p }
            }
        }
        .background(colors.background)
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

    /// Room kept under the page: enough for the juz bar at its top and for the corner curve not to
    /// clip the last line (page text starts ~16 pt from the sides, where an r ≈ 55 corner rises ~16 pt)
    /// — never more than the home-bar strip.
    private func pageBottomGap(strip: CGFloat) -> CGFloat {
        guard strip > 0 else { return 0 }
        let bar = store.showBottomJuzBar ? CGFloat(store.bottomJuzBarThickness) + 4 : 0
        return min(strip, max(18, bar))
    }

    /// The juz bar, right under the page in the bottom gap.
    @ViewBuilder
    private func bottomStrip(strip: CGFloat) -> some View {
        if store.showBottomJuzBar {
            let gap = pageBottomGap(strip: strip)
            let thickness = CGFloat(store.bottomJuzBarThickness)
            bottomJuzBar
                .clipShape(Capsule())
                .padding(.horizontal, strip > 0 ? Self.cornerClearance(lift: max(gap - 2 - thickness, 0)) : 0)
                .padding(.top, gap > thickness + 2 ? 2 : 0)
                .frame(height: max(gap, thickness), alignment: .top)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    /// How far from each side a bar `lift` pt above the edge must start to stay clear of the rounded
    /// display corners (Face ID iPhones ≈ 55 pt radius): the corner curve is r − √(r² − (r − d)²) high at d.
    /// Bottom edge of the camera cutout, which sits higher than the safe-area line.
    /// The Dynamic Island ends 48–51pt from the top on every model; a notch ends 30–34pt.
    /// No cutout (or landscape): the full inset.
    static func cutoutBottom(safeTop: CGFloat) -> CGFloat {
        if safeTop >= 55 { return min(safeTop - 10, 52) }
        if safeTop >= 40 { return min(safeTop - 12, 34) }
        return safeTop
    }

    static func cornerClearance(lift: CGFloat) -> CGFloat {
        let r: CGFloat = 55
        let y = min(max(lift, 0), r)
        return r - (r * r - (r - y) * (r - y)).squareRoot() + 6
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

/// Bar on the screen edge of the current page's side: odd → right, even → left (spec 01 §7.2).
struct PageSideIndicator: View {
    let page: Int
    let store: ReadingStore
    @Environment(\.appColors) private var colors

    var body: some View {
        let t = CGFloat(store.pageSideIndicatorThickness)
        let right = page % 2 == 1
        HStack(spacing: 0) {
            if right { Spacer() }
            UnevenRoundedRectangle(
                topLeadingRadius: right ? t / 2 : 0, bottomLeadingRadius: right ? t / 2 : 0,
                bottomTrailingRadius: right ? 0 : t / 2, topTrailingRadius: right ? 0 : t / 2
            )
            .fill(Brand.status(store.pageSideIndicatorColor, muted: colors.onSurfaceVariant)
                .opacity(Double(store.pageSideIndicatorOpacity) / 100))
            .frame(width: t, height: CGFloat(store.pageSideIndicatorLength))
            if !right { Spacer() }
        }
        .environment(\.layoutDirection, .leftToRight)
        .ignoresSafeArea()
        .allowsHitTesting(false)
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
