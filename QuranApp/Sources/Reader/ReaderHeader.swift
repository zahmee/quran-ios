import SwiftUI

/// Reader header: settings, bar actions, More menu, and the surah / page / juz chips (spec 01 §6).
struct ReaderHeader: View {
    @Bindable var model: ReaderModel
    let wide: Bool
    let singleRow: Bool
    let topInset: CGFloat
    /// The reading edge margin the screen already applied on each side.
    var sideMargin: CGFloat = 0
    /// Full screen: only settings, More, the page number and (but on a turned iPhone) restore stay,
    /// laid out as this says.
    var corner: CornerControls?
    /// Whether full screen offers to bring the header back: not on a turned iPhone, which reads in
    /// full screen only.
    var canShowHeader = true
    /// How far the bar's background reaches past its buttons on each side, to the page's own sides:
    /// on a turned iPhone the page runs nearer the screen's sides than the buttons may go.
    var band: (leading: CGFloat, trailing: CGFloat) = (0, 0)
    let perform: (HeaderAction) -> Void

    @Environment(\.appColors) private var colors
    private var store: ReadingStore { model.store }
    private var btn: CGFloat { store.bigButtons ? 40 : 32 }
    private var icon: CGFloat { store.bigButtons ? 22 : 18 }

    var body: some View {
        switch corner {
        case nil: bar
        case .column(let c): column(c)
        default: corners
        }
    }

    // MARK: Camera strip

    private var cutout: CameraCutout { .forScreen(safeTop: topInset, model: DeviceInfo.modelIdentifier) }

    /// Padding of the camera row: its buttons sit max(8, edge margin) from the screen's side.
    private var rowPad: CGFloat { max(0, 8 - sideMargin) }

    /// Room on each side of the camera for the camera row's buttons, inside `rowPad`. Notch phones are
    /// much tighter than Dynamic Island ones (iPhone 13: 97 pt, iPhone 17 Pro Max: 145 pt).
    private func ear(_ width: CGFloat) -> CGFloat {
        cutout.ear(screenWidth: width + 2 * sideMargin, gap: 4) - sideMargin - rowPad
    }

    /// Full screen: settings on the right, restore + More on the left, and the page number beside the
    /// camera on the side its leaf is on (odd = right leaf, even = left leaf).
    private var corners: some View {
        GeometryReader { geo in
            let rightLeaf = model.currentPage % 2 == 1
            let pageW: CGFloat = store.showButtonPage ? 32 : 0
            let room = cutout.width > 0 ? ear(geo.size.width) : (geo.size.width - 2 * rowPad - 24) / 2
            // The More side holds More, restore and (on even pages) the page number. Frames narrow to
            // 32 pt before restore is dropped; More offers it too («إظهار رأس الصفحة»).
            let pair = (room - pageW) / 2
            let showRestore = canShowHeader && pair >= min(btn, 32)
            let slot = showRestore ? min(btn, pair) : min(btn, room - pageW)
            HStack(spacing: 0) {
                // RTL: the first group is the right one; each page number sits on the camera side.
                HStack(spacing: 0) {
                    settingsButton(width: min(btn, room - pageW))
                    Spacer(minLength: 0)
                    if rightLeaf { cornerPage(width: pageW) }
                }
                .frame(width: max(room, 0))
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    if !rightLeaf { cornerPage(width: pageW) }
                    Spacer(minLength: 0)
                    if showRestore { restoreButton(width: slot) }
                    moreMenu(bar: [], width: slot)
                }
                .frame(width: max(room, 0))
            }
            .padding(.horizontal, rowPad)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: max(topInset - 6, btn))
        .padding(.top, topInset > 0 ? 0 : 4)
    }

    private enum Slot: Hashable { case settings, more, page }

    /// Landscape iPhone: the page runs from the camera to the far side of the screen, so the controls
    /// stand in one column in the room on the camera's side, against the page: as many as fit above
    /// the camera, the rest just below it.
    private func column(_ c: CornerControls.Column) -> some View {
        let slots: [Slot] = [.settings, .more] + (store.showButtonPage ? [.page] : [])
        return ZStack(alignment: .top) {
            VStack(spacing: 0) { ForEach(slots.prefix(c.above), id: \.self) { slot($0) } }
                .padding(.top, CornerControls.topPadding)
            if slots.count > c.above {
                VStack(spacing: 0) { ForEach(slots.dropFirst(c.above), id: \.self) { slot($0) } }
                    .padding(.top, c.belowTop)
            }
        }
        .frame(width: c.width, alignment: c.leading ? .trailing : .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: c.leading ? .topLeading : .topTrailing)
    }

    @ViewBuilder
    private func slot(_ s: Slot) -> some View {
        switch s {
        case .settings: settingsButton()
        case .more: moreMenu(bar: [], width: btn)
        case .page: cornerPage(width: btn)
        }
    }

    /// The page number on a small paper-coloured leaf, its corner folded on the leaf's outer side.
    /// The outline and the number take separate colours, so the number can stand out on a quiet page.
    @ViewBuilder
    private func cornerPage(width: CGFloat) -> some View {
        if store.showButtonPage {
            let a = min(max(Double(store.showHeaderButtonOpacity) / 100, 0.25), 1)
            let box = Brand.status(store.pageBoxColor, muted: colors.onSurfaceVariant).opacity(a)
            let leaf = PageLeafShape(foldOnRight: model.currentPage % 2 == 1)
            Button { model.showGoTo = true } label: {
                Text(Arabic.digits(model.currentPage))
                    .font(AppFont.ui(13, .bold))
                    .foregroundStyle(Brand.status(store.buttonPageColor, muted: colors.onSurfaceVariant).opacity(a))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 2)
                    .padding(.top, 3)
                    .frame(width: min(width - 6, 24), height: 27)
                    .background(leaf.fill(colors.surface))
                    .overlay(leaf.stroke(box, lineWidth: 1.5))
                    .overlay(PageLeafFold(foldOnRight: model.currentPage % 2 == 1).stroke(box, lineWidth: 1.2))
                    // The fold is drawn in screen terms, so the right-to-left layout must not mirror it.
                    .environment(\.layoutDirection, .leftToRight)
                    // Kept clear of the screen's top edge above and the surah bar below.
                    .padding(.top, 4)
                    .frame(width: width, height: btn, alignment: .top)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("صفحة \(Arabic.digits(model.currentPage))")
        }
    }

    private func restoreButton(width: CGFloat) -> some View {
        Button { model.headerVisible = true } label: {
            Image(systemName: "chevron.down").font(.system(size: icon - 2, weight: .semibold))
                .foregroundStyle(colors.primary)
                .frame(width: width, height: btn)
        }
        .accessibilityLabel("إلغاء توسيع مساحة القراءة")
    }

    private var bar: some View {
        GeometryReader { geo in
            let width = geo.size.width
            Group {
                if singleRow { singleRowLayout(width: width) } else { twoRowLayout(width: width) }
            }
        }
        .frame(height: singleRow ? btn + 4 : max(topInset - 6, btn) + chipRowHeight)
        .background(Rectangle().fill(colors.surface.shadow(.drop(color: .black.opacity(0.08), radius: 1, y: 1)))
            .padding(.leading, -band.leading)
            .padding(.trailing, -band.trailing))
    }

    private var chipRowHeight: CGFloat { (store.bigButtons ? 36 : 31) + 8 }

    // MARK: Layouts

    private func twoRowLayout(width: CGFloat) -> some View {
        // With a camera cutout each group keeps to its own side of it; without one they share the row.
        let room = cutout.width > 0 ? ear(width) : width - 2 * rowPad
        // The More side is the tight one: the timer moves beside settings when the clock leaves room
        // there, so the bar keeps its buttons (expand-reading among them).
        let timerAtStart = timerShown && !store.showClock
        let timerAtEnd = timerShown && !timerAtStart
        let endRoom = cutout.width > 0 ? room : room - btn - (store.showClock ? 64 : 0) - 6
        let fit = fitEnd(room: endRoom - (timerAtEnd ? 56 : 0))
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                startGroup(timer: timerAtStart)
                    .frame(maxWidth: max(room, btn), alignment: .leading)
                Spacer(minLength: 0)
                if timerAtEnd { SessionTimerText(model: model) }
                ForEach(fit.bar) { barButton($0, width: fit.slot) }
                moreMenu(bar: fit.bar, width: fit.slot)
            }
            .frame(height: max(topInset - 6, btn), alignment: .bottom)
            .padding(.horizontal, rowPad)
            HStack(spacing: 0) {
                surahChip.frame(maxWidth: .infinity, alignment: .leading)
                pageChip
                juzChip.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .frame(height: chipRowHeight)
        }
    }

    private func singleRowLayout(width: CGFloat) -> some View {
        let endRoom = width / 2 - btn - 8
        let room = endRoom - 112 - 4 - (timerShown ? 76 : 0) - btn
        let bar = fitBar(slots: Int((room + 0.01) / (btn + 4)))
        return HStack(spacing: 4) {
            HStack(spacing: 4) {
                settingsButton()
                if store.showClock { ClockText(color: store.clockColor) }
                surahChip.frame(maxWidth: 160, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            pageChip
            HStack(spacing: 4) {
                juzChip
                if timerShown { SessionTimerText(model: model) }
                ForEach(bar) { barButton($0, width: btn) }
                moreMenu(bar: bar, width: btn)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
    }

    private var timerShown: Bool { store.showSessionTimer && model.sessionStarted }

    /// Settings, then the clock or the timer while they fit beside the camera.
    private func startGroup(timer: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                settingsButton()
                if store.showClock { ClockText(color: store.clockColor) }
                if timer { SessionTimerText(model: model) }
            }
            settingsButton()
        }
    }

    /// Bar buttons that fit `room` beside More. Frames narrow (never the icons) down to 32 pt before
    /// any button moves into More; which ones stay goes by priority (spec 01 §6.7).
    private func fitEnd(room: CGFloat) -> (bar: [HeaderAction], slot: CGFloat) {
        let requested = HeaderAction.allCases.filter { store.isVisible($0) && store.inBar($0) }
        let slot = max(min(btn, room / CGFloat(requested.count + 1)), min(btn, 32))
        return (fitBar(slots: Int((room + 0.01) / slot) - 1), slot)
    }

    /// Bar actions that fit; the rest fall into More (spec 01 §6.7).
    private func fitBar(slots: Int) -> [HeaderAction] {
        let requested = HeaderAction.allCases.filter { store.isVisible($0) && store.inBar($0) }
        guard slots > 0 else { return [] }
        if requested.count <= slots { return requested }
        let kept = Set(requested.enumerated()
            .sorted { ($0.element.barPriority, $0.offset) < ($1.element.barPriority, $1.offset) }
            .prefix(slots).map(\.element))
        return requested.filter(kept.contains)
    }

    // MARK: Buttons

    private func settingsButton(width: CGFloat? = nil) -> some View {
        Button { model.open(.settings) } label: {
            Image(systemName: "gearshape.fill").font(.system(size: icon))
                .foregroundStyle(colors.quiet)
                .frame(width: width ?? btn, height: btn)
        }
        .accessibilityLabel("إعدادات")
    }

    private func defaultTint(_ action: HeaderAction) -> Color {
        switch action {
        case .bookmark: hasBookmark ? Brand.bookmarkGold : colors.quiet
        case .fill: store.fill(wide: wide) ? colors.primary : colors.quiet
        default: colors.quiet
        }
    }

    private var hasBookmark: Bool { store.visibleBookmarks.contains { $0.verseKey != nil } }

    @ViewBuilder
    private func barButton(_ action: HeaderAction, width: CGFloat) -> some View {
        let tint = Brand.status(store.color(for: action), muted: defaultTint(action))
        let label = Image(systemName: action.symbol(fillOn: store.fill(wide: wide)))
            .font(.system(size: icon))
            .frame(width: width, height: btn)
        switch action {
        case .theme:
            Menu { paletteMenu } label: { label.foregroundStyle(tint) }
                .accessibilityLabel(action.title)
        case .bookmark:
            Menu { bookmarkMenu } label: { label.foregroundStyle(hasBookmark ? tint : colors.quiet.opacity(0.38)) }
                .disabled(!hasBookmark)
                .accessibilityLabel(action.title)
        default:
            Button { perform(action) } label: { label.foregroundStyle(tint) }
                .accessibilityLabel(action.title)
        }
    }

    private func moreMenu(bar: [HeaderAction], width: CGFloat) -> some View {
        Menu {
            let rest = HeaderAction.allCases.filter {
                store.isVisible($0) && !bar.contains($0) && ($0 != .hide || canShowHeader)
            }
            ForEach(rest) { action in
                switch action {
                case .theme:
                    Menu { paletteMenu } label: { Label(action.title, systemImage: action.symbol(fillOn: false)) }
                case .bookmark:
                    Menu { bookmarkMenu } label: { Label(action.title, systemImage: "bookmark") }
                        .disabled(!hasBookmark)
                case .hide where !model.headerVisible:
                    Button { perform(action) } label: { Label("إظهار رأس الصفحة", systemImage: "chevron.down") }
                default:
                    Button { perform(action) } label: {
                        Label(action.title, systemImage: action.symbol(fillOn: store.fill(wide: wide)))
                    }
                }
            }
            Divider()
            if let guide = AppLinks.featureGuide {
                Button { openURL(guide) } label: { Label("دليل الميزات", systemImage: "questionmark.circle") }
            }
            Button { model.open(.about) } label: { Label("حول التطبيق", systemImage: "info.circle") }
        } label: {
            Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                .font(.system(size: icon, weight: .semibold))
                .foregroundStyle(colors.quiet)
                .frame(width: width, height: btn)
        }
        .accessibilityLabel("المزيد")
    }

    @Environment(\.openURL) private var openURL

    @ViewBuilder
    private var paletteMenu: some View {
        ForEach(ReadingPalette.all) { p in
            Button {
                store.themeId = p.id
            } label: {
                if p.id == store.themeId {
                    Label(p.label, systemImage: "checkmark")
                } else {
                    Text(p.label)
                }
            }
        }
    }

    @ViewBuilder
    private var bookmarkMenu: some View {
        ForEach(store.visibleBookmarks) { slot in
            Button {
                if let key = slot.verseKey, let m = model.data?.byKey[key] { model.jump(to: m.page) }
            } label: {
                Text(slot.title)
                Text(bookmarkSubtitle(slot))
            }
            .disabled(slot.verseKey == nil)
        }
        Divider()
        Button { model.bookmarkManagerOpen = true } label: { Label("إدارة العلامات", systemImage: "pencil") }
    }

    private func bookmarkSubtitle(_ slot: BookmarkSlot) -> String {
        guard let key = slot.verseKey, let m = model.data?.byKey[key] else { return "غير مستخدمة" }
        return "\(m.surahNameAr) \(Arabic.digits(m.ayahNumber)) · ص \(Arabic.digits(m.page))"
    }

    // MARK: Chips

    @ViewBuilder
    private var surahChip: some View {
        if let text = model.surahChipText() {
            Button { model.open(.index(tab: 0)) } label: {
                Text(text).font(AppFont.labelMedium).foregroundStyle(colors.quiet).lineLimit(1)
                    .padding(.horizontal, 4).padding(.vertical, 3)
            }
            .buttonStyle(.plain)
        } else {
            Color.clear.frame(width: 1, height: 1)
        }
    }

    private var pageChip: some View {
        Button { model.showGoTo = true } label: {
            MushafBadge(page: model.currentPage, big: store.bigButtons)
                .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("صفحة \(Arabic.digits(model.currentPage))")
    }

    private var juzChip: some View {
        let pos = JuzLayout.position(of: model.currentPage)
        return Button { model.open(.index(tab: 1)) } label: {
            HStack(spacing: 5) {
                Text("الجزء \(Arabic.digits(pos.juz))"
                     + (store.showJuzProgressPercent ? " " + Arabic.percent(pos.pageInJuz * 100 / pos.pagesInJuz) : ""))
                    .font(AppFont.labelMedium).foregroundStyle(colors.quiet).lineLimit(1)
                if store.showJuzProgressPages {
                    JuzRing(pageInJuz: pos.pageInJuz, pagesInJuz: pos.pagesInJuz, size: store.bigButtons ? 24 : 21)
                }
            }
            .padding(.horizontal, 4).padding(.vertical, 3)
        }
        .buttonStyle(.plain)
    }
}

/// Tiny open mushaf with the current page on its leaf: odd = right leaf, even = left leaf (spec 01 §6.3).
struct MushafBadge: View {
    let page: Int
    let big: Bool
    @Environment(\.appColors) private var colors

    var body: some View {
        let w: CGFloat = big ? 72 : 64, h: CGFloat = big ? 36 : 31
        let rightLeaf = page % 2 == 1
        ZStack {
            Canvas { ctx, size in
                let stroke: CGFloat = 1.35
                let top: CGFloat = 1.5, ph = size.height - 3
                let half = size.width / 2
                let leaf = CGRect(x: rightLeaf ? half : 0, y: top, width: half, height: ph)
                ctx.fill(Path(roundedRect: leaf.insetBy(dx: 1, dy: 1), cornerRadius: 4), with: .color(colors.primary.opacity(0.13)))
                let outline = CGRect(x: stroke / 2, y: top, width: size.width - stroke, height: ph)
                ctx.stroke(Path(roundedRect: outline, cornerRadius: 4.5), with: .color(colors.quiet.opacity(0.46)), lineWidth: stroke)
                var spine = Path()
                spine.move(to: CGPoint(x: half, y: top + 1))
                spine.addLine(to: CGPoint(x: half, y: top + ph - 1))
                ctx.stroke(spine, with: .color(colors.quiet.opacity(0.62)), lineWidth: stroke)
                for dx in [-3.0, 3.0] {
                    var line = Path()
                    line.move(to: CGPoint(x: half + dx, y: top + 3))
                    line.addLine(to: CGPoint(x: half + dx, y: top + ph - 4))
                    ctx.stroke(line, with: .color(colors.quiet.opacity(0.22)), lineWidth: stroke / 1.6)
                }
            }
            Text(Arabic.digits(page))
                .font(AppFont.ui(big ? 14 : 12, .bold))
                .foregroundStyle(colors.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: w / 2 - 4)
                .offset(x: rightLeaf ? w / 4 : -w / 4)
        }
        .frame(width: w, height: h)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Juz progress ring: arc from 12 o'clock running right→left over the top.
struct JuzRing: View {
    let pageInJuz: Int
    let pagesInJuz: Int
    let size: CGFloat
    @Environment(\.appColors) private var colors

    var body: some View {
        let fraction = Double(pageInJuz) / Double(max(pagesInJuz, 1))
        ZStack {
            Circle().stroke(colors.quiet.opacity(0.2), lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: max(10.0 / 360, fraction))
                .stroke(colors.primary, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .scaleEffect(x: -1, y: 1)
            Text(Arabic.digits(pageInJuz)).font(AppFont.ui(10, .bold)).foregroundStyle(colors.primary)
        }
        .frame(width: size, height: size)
    }
}

struct ClockText: View {
    let color: String
    @Environment(\.appColors) private var colors

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text(Arabic.clock(ctx.date))
                .font(AppFont.ui(12, .semibold))
                .foregroundStyle(Brand.status(color, muted: colors.quiet))
                .padding(.horizontal, 6)
                .lineLimit(1)
        }
    }
}

struct SessionTimerText: View {
    let model: ReaderModel
    @Environment(\.appColors) private var colors

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text(Arabic.duration(model.sessionSeconds(at: ctx.date)))
                .font(AppFont.ui(12, .semibold))
                .monospacedDigit()
                .foregroundStyle(Brand.status(model.store.sessionTimerColor, muted: colors.quiet))
                .padding(.horizontal, 6)
                .lineLimit(1)
        }
    }
}

/// Outline of a mushaf leaf: a rectangle with one top corner folded over.
struct PageLeafShape: Shape {
    var foldOnRight: Bool
    static let fold: CGFloat = 7

    func path(in r: CGRect) -> Path {
        let f = min(Self.fold, r.width / 3), c: CGFloat = 2.5
        var p = Path()
        if foldOnRight {
            p.move(to: CGPoint(x: r.minX + c, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - f, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + f))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
            p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
            p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        } else {
            p.move(to: CGPoint(x: r.maxX - c, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + f, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + f))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
            p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - c), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + c))
            p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        }
        p.closeSubpath()
        return p
    }
}

/// The folded-over flap of `PageLeafShape`'s corner.
struct PageLeafFold: Shape {
    var foldOnRight: Bool

    func path(in r: CGRect) -> Path {
        let f = min(PageLeafShape.fold, r.width / 3)
        var p = Path()
        if foldOnRight {
            p.move(to: CGPoint(x: r.maxX - f, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - f, y: r.minY + f))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + f))
        } else {
            p.move(to: CGPoint(x: r.minX + f, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + f, y: r.minY + f))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + f))
        }
        return p
    }
}
