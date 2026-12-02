import SwiftUI

/// Bottom sheet with the tafsir sources for one ayah (spec 02 §4.3).
struct ExplanationSheet: View {
    let reader: ReaderModel
    @Bindable var model: ExplanationModel
    @Environment(\.appColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var showSources = false
    @State private var showLibrary = false
    @State private var packs = PackStore.shared
    @State private var toast: String?
    @State private var nozoolOpen = false

    private var m: AyahMarker { model.marker }

    /// The sheet's own height (the «سبب النزول» panel takes up to 40% of it).
    @State private var sheetHeight: CGFloat = 700

    var body: some View {
        VStack(spacing: 0) {
            header
            sourceBar.padding(.horizontal, 14).padding(.bottom, 8)
            if case .loaded(let e) = model.state, let nozool = e.nozool,
               model.source != .builtIn(.pageFawaed), model.source != .builtIn(.surahCard) {
                nozoolBar(nozool)
            }
            GeometryReader { geo in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(model.pages) { s in
                            page(for: s).frame(width: geo.size.width, height: geo.size.height).id(s)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollIndicators(.hidden)
                .scrollPosition(id: Binding(get: { model.source }, set: { if let v = $0 { model.source = v } }))
            }
            .id(m.verseKey)
            stepBar
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
        .background(colors.surface.ignoresSafeArea())
        .overlay(alignment: .bottom) { if let toast { ToastView(text: toast) } }
        .sheet(isPresented: $showLibrary) {
            TafsirLibraryScreen { showLibrary = false }
                .environment(\.appColors, colors)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .sheet(isPresented: $showSources) {
            SourcesScreen { showSources = false }
                .environment(\.appColors, colors)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("\(m.surahNameAr) • الآية \(Arabic.digits(m.ayahNumber))")
                        .font(AppFont.ui(17, .bold)).foregroundStyle(colors.onSurface).lineLimit(1)
                    if m.isSajdah {
                        Text("۩ سجدة").font(AppFont.labelSmall).foregroundStyle(colors.primary)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(colors.primary.opacity(0.15), in: Capsule())
                    }
                }
                Text("صفحة \(Arabic.digits(m.page)) • الجزء \(Arabic.digits(m.juz))")
                    .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            }
            Spacer()
            let share = model.shareText(surahAyahCount: reader.data?.surah(m.surahNumber)?.ayahCount ?? 0)
            Menu {
                Button { model.stepScale(1) } label: { Label("تكبير الخط", systemImage: "plus") }
                    .disabled(model.textScale == ExplanationModel.textScales.last)
                Text(Arabic.percent(model.textScale))
                Button { model.stepScale(-1) } label: { Label("تصغير الخط", systemImage: "minus") }
                    .disabled(model.textScale == ExplanationModel.textScales.first)
            } label: { toolIcon("textformat.size") }
            Button {
                UIPasteboard.general.string = share
                flash("تم النسخ")
            } label: { toolIcon("doc.on.doc") }
                .disabled(share == nil)
                .accessibilityLabel("نسخ \(model.shareTitle)")
            ShareLink(item: share ?? "", subject: Text(model.shareTitle)) { toolIcon("square.and.arrow.up") }
                .disabled(share == nil)
                .accessibilityLabel("مشاركة \(model.shareTitle)")
            Button { dismiss() } label: { toolIcon("xmark") }.accessibilityLabel("إغلاق")
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)
    }

    private func toolIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(colors.onSurfaceVariant).frame(width: 38, height: 38)
    }

    private func flash(_ text: String) {
        toast = text
        Task { try? await Task.sleep(for: .seconds(2)); toast = nil }
    }

    // MARK: Source bar

    private var sourceBar: some View {
        let pages = model.pages
        let i = pages.firstIndex(of: model.source) ?? 0
        return HStack(spacing: 0) {
            if pages.count > 1 {
                arrow("chevron.backward", enabled: i > 0, label: "المصدر السابق") { model.source = pages[i - 1] }
            }
            Menu {
                let all = ExplanationSource.allCases.map(SourceRef.builtIn)
                    + packs.installed.keys.sorted { PackCatalog.sortKey($0) < PackCatalog.sortKey($1) }.map(SourceRef.pack)
                Section("ثبّت بالدبوس ما تريد التنقّل بينه بالسحب") {
                    ForEach(all) { s in
                        Button { model.source = s } label: {
                            Label(model.title(of: s), systemImage: s == model.source ? "checkmark" : (model.pinned.contains(s) ? "pin.fill" : ""))
                        }
                    }
                }
                Section("التثبيت") {
                    ForEach(all) { s in
                        Button {
                            if let msg = model.togglePin(s) { flash(msg) }
                        } label: {
                            Label(model.pinned.contains(s) ? "إلغاء تثبيت \(model.title(of: s))" : "تثبيت \(model.title(of: s))",
                                  systemImage: model.pinned.contains(s) ? "pin.slash" : "pin")
                        }
                    }
                }
                Button { showLibrary = true } label: { Label("تنزيل تفاسير أخرى", systemImage: "arrow.down.circle") }
            } label: {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Text(model.title(of: model.source)).font(AppFont.ui(15, .semibold)).foregroundStyle(colors.onSurface)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(colors.onSurfaceVariant)
                    }
                    if pages.count > 1 {
                        HStack(spacing: 4) {
                            ForEach(pages) { p in
                                Capsule().fill(colors.primary.opacity(p == model.source ? 1 : 0.3))
                                    .frame(width: p == model.source ? 16 : 6, height: 6)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            if pages.count > 1 {
                arrow("chevron.forward", enabled: i < pages.count - 1, label: "المصدر التالي") { model.source = pages[i + 1] }
            }
        }
        .background(colors.surfaceVariant.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
        .animation(.easeInOut(duration: 0.2), value: model.source)
    }

    private func arrow(_ symbol: String, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(colors.onSurfaceVariant.opacity(enabled ? 1 : 0.3))
                .frame(width: 44, height: 48)
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    // MARK: Nozool

    private func nozoolBar(_ row: TafsirPassageRow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation { nozoolOpen.toggle() } } label: {
                HStack {
                    Text("سبب النزول").font(AppFont.ui(14, .semibold)).foregroundStyle(colors.primary)
                    Spacer()
                    Image(systemName: nozoolOpen ? "chevron.up" : "chevron.down").font(.system(size: 12)).foregroundStyle(colors.primary)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            if nozoolOpen {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(row.text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, p in
                            Text(TextFormatting.saadi(p, accent: colors.primary, size: model.fontSize)).lineSpacing(8)
                        }
                        NotesToggle(notes: row.notes)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 10)
                }
                .frame(maxHeight: sheetHeight * 0.4)
            }
            colors.outlineVariant.frame(height: 0.5)
        }
    }

    // MARK: Pages

    @ViewBuilder
    private func page(for ref: SourceRef) -> some View {
        switch ref {
        case .pack(let id): packPage(id)
        case .builtIn(let s): builtInPage(s)
        }
    }

    @ViewBuilder
    private func packPage(_ id: String) -> some View {
        if packs.installed[id] == nil {
            VStack(spacing: 14) {
                Text("هذا الكتاب لم يعد منزَّلًا على الجهاز.\nيمكنك تنزيله من جديد من مكتبة التفاسير، أو اختيار مصدر آخر من قائمة «المصادر».")
                    .multilineTextAlignment(.center).foregroundStyle(colors.onSurfaceVariant)
                TonalButton(title: "مكتبة التفاسير", symbol: "books.vertical") { showLibrary = true }.frame(maxWidth: 240)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let state = model.packPassage(id)
            Group {
                if !state.loaded {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let passage = state.passage {
                    PackContent(passage: passage, lead: packs.installed[id].map { $0.author.isEmpty ? $0.title : $0.author } ?? "",
                                size: model.fontSize) { showSources = true }
                } else {
                    ScrollView { VStack { EmptyMessage(text: "لا يتوفر نص لهذه الآية في هذا الكتاب."); SourcesLink { showSources = true } }.padding(20) }
                }
            }
            .onAppear { model.loadPack(id) }
        }
    }

    @ViewBuilder
    private func builtInPage(_ s: ExplanationSource) -> some View {
        switch s {
        case .pageFawaed: FawaedContent(fawaed: model.fawaed, size: model.fontSize) { showSources = true }
        case .surahCard: SurahCardContent(card: model.surahCard, loaded: model.surahCardLoaded, name: m.surahNameAr,
                                          ayahCount: reader.data?.surah(m.surahNumber)?.ayahCount ?? 0, size: model.fontSize) { showSources = true }
        case .tajweed: tajweedPage
        default:
            switch model.state {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                VStack(spacing: 12) {
                    Text("تعذر فتح المحتوى. حاول مرة أخرى.").foregroundStyle(colors.onSurfaceVariant)
                    Button("إعادة المحاولة") { model.load() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let e): loadedPage(s, e)
            }
        }
    }

    @ViewBuilder
    private func loadedPage(_ s: ExplanationSource, _ e: AyahExplanation) -> some View {
        let size = model.fontSize
        switch s {
        case .saadi: SaadiContent(passage: e.saadi, size: size) { showSources = true }
        case .mukhtasar:
            singleText(e.mukhtasar.map { TextFormatting.mukhtasar($0, accent: colors.primary, size: size) })
        case .muyassar:
            singleText(e.muyassar.map { TextFormatting.muyassar($0, accent: colors.primary, size: size) })
        case .meanings: meaningsPage(e.meanings)
        default: EmptyView()
        }
    }

    private func singleText(_ text: AttributedString?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let text {
                    Text(text).lineSpacing(model.fontSize * 0.55).foregroundStyle(colors.onSurface)
                        .textSelection(.enabled)
                } else {
                    EmptyMessage(text: "لا يتوفر تفسير لهذه الآية.")
                }
                SourcesLink { showSources = true }
            }
            .padding(20)
        }
    }

    private func meaningsPage(_ meanings: [GharibMeaning]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if meanings.isEmpty { EmptyMessage(text: "لا توجد كلمات غريبة مسجّلة لهذه الآية.") }
                ForEach(meanings, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(g.word).font(AppFont.reading(model.fontSize + 2, bold: true)).foregroundStyle(colors.primary)
                        Text(g.meaning).font(AppFont.reading(model.fontSize)).foregroundStyle(colors.onSurface)
                            .lineSpacing(6)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(colors.surfaceVariant.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
                }
                SourcesLink { showSources = true }
            }
            .padding(16)
        }
    }

    private var tajweedPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !model.tajweedLoaded {
                    ProgressView().frame(maxWidth: .infinity).padding(28)
                } else if let t = model.tajweed {
                    if t.toAyah > t.fromAyah {
                        Text("ملاحظة واحدة على الآيات \(Arabic.digits(t.fromAyah))–\(Arabic.digits(t.toAyah))")
                            .font(AppFont.labelLarge).foregroundStyle(colors.onSurfaceVariant)
                    }
                    ForEach(Array(t.text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated()),
                            id: \.offset) { _, p in
                        Text(TextFormatting.saadi(p, accent: colors.primary, size: model.fontSize))
                            .lineSpacing(model.fontSize * 0.5)
                            .padding(.leading, p.hasPrefix("•") ? 8 : 0)
                    }
                } else {
                    EmptyMessage(text: "لا ملاحظات تجويد لهذه الآية.")
                }
                SourcesLink { showSources = true }
            }
            .padding(20)
        }
    }

    // MARK: Step bar

    private var stepBar: some View {
        let prev = reader.data?.neighbour(of: m, offset: -1)
        let next = reader.data?.neighbour(of: m, offset: 1)
        return VStack(spacing: 0) {
            colors.outlineVariant.frame(height: 0.5)
            HStack {
                if let prev { stepButton("السابقة", prev, alignment: .leading) }
                Spacer()
                if let next { stepButton("التالية", next, alignment: .trailing) }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
    }

    /// Previous sits on the right and next on the left (the reader is right to left), each in its
    /// own framed button with an arrow pointing outward: gold for back, green for forward, so the
    /// two directions never look alike. The frame keeps the bright tint; the words and the arrow
    /// take a shade of it that reads in the theme (the bright one is 2.2 to 3.4 to 1 on light paper).
    private func stepButton(_ caption: String, _ target: AyahMarker, alignment: HorizontalAlignment) -> some View {
        let forward = alignment == .trailing
        let tint = forward ? Brand.statusGreen : Brand.statusGold
        let words = colors.legible(forward ? Brand.statusGreenHex : Brand.statusGoldHex)
        let arrow = Image(systemName: forward ? "chevron.left" : "chevron.right")
            .font(.system(size: 15, weight: .bold)).foregroundStyle(words)
        return Button {
            model.show(target)
            reader.selected = target
            if reader.currentPage != target.page { reader.jump(to: target.page) }
        } label: {
            HStack(spacing: 8) {
                if !forward { arrow }
                VStack(alignment: alignment, spacing: 1) {
                    Text(caption).font(AppFont.labelSmall).foregroundStyle(colors.onSurfaceVariant)
                    Text(target.surahNumber == m.surahNumber ? "الآية \(Arabic.digits(target.ayahNumber))"
                         : "\(target.surahNameAr) \(Arabic.digits(target.ayahNumber))")
                        .font(AppFont.ui(14, .semibold)).foregroundStyle(words)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                if forward { arrow }
            }
            .padding(.vertical, 6).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(forward ? "الآية التالية" : "الآية السابقة")
    }
}

// MARK: - Shared pieces

struct EmptyMessage: View {
    let text: String
    @Environment(\.appColors) private var colors
    var body: some View {
        Text(text).font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 28)
    }
}

struct SourcesLink: View {
    let action: () -> Void
    @Environment(\.appColors) private var colors
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text("المصادر والتراخيص")
            }
            .font(AppFont.ui(13, .medium)).foregroundStyle(colors.primary)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }
}

/// Sa'di: the whole passage, scrolled to the row that explains this ayah.
struct SaadiContent: View {
    let passage: TafsirPassage?
    let size: CGFloat
    let openSources: () -> Void
    @Environment(\.appColors) private var colors

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let passage {
                        if !passage.hasOwnTafsir {
                            Text("لم يُفرد السعدي هذه الآية بتفسير مستقل، وهذا تفسير المقطع الذي تقع فيه.")
                                .font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                        }
                        let focus = Set(passage.focusRows)
                        ForEach(Array(passage.rows.enumerated()), id: \.offset) { i, row in
                            rowView(row, focused: focus.contains(i)).id(i)
                        }
                    } else {
                        EmptyMessage(text: "لا يتوفر تفسير لهذه الآية.")
                    }
                    SourcesLink(action: openSources)
                }
                .padding(20)
            }
            .onAppear {
                if let passage, passage.hasOwnTafsir { proxy.scrollTo(passage.focusIndex, anchor: .top) }
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: TafsirPassageRow, focused: Bool) -> some View {
        switch row.kind {
        case .surahTitle:
            Text(row.text).font(AppFont.ui(17, .bold)).foregroundStyle(colors.primary).frame(maxWidth: .infinity)
        case .revelationPlace:
            VStack(spacing: 4) {
                Text(TextFormatting.saadi(row.text, accent: colors.primary, size: size * 0.8)).foregroundStyle(colors.onSurfaceVariant)
                NotesToggle(notes: row.notes)
            }
            .frame(maxWidth: .infinity)
        case .basmala:
            Text(row.text).font(AppFont.reading(size)).foregroundStyle(colors.primary).frame(maxWidth: .infinity)
        case .divider:
            Text(row.text).foregroundStyle(colors.onSurfaceVariant).frame(maxWidth: .infinity)
        case .quranText:
            Text(row.text).font(AppFont.reading(size)).foregroundStyle(colors.primary).lineSpacing(size * 0.6)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.surfaceVariant.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
        default:
            VStack(alignment: .leading, spacing: 8) {
                if row.kind == .supplement {
                    Text("تكملة من موسوعة القرآن الكريم، غير موجودة في نسخة مركز تفسير:")
                        .font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant)
                }
                Text(TextFormatting.saadi(row.text, accent: colors.primary, size: size))
                    .lineSpacing(size * 0.55).foregroundStyle(colors.onSurface).textSelection(.enabled)
                NotesToggle(notes: row.notes)
            }
            .padding(focused ? 14 : 0)
            .background {
                if focused {
                    RoundedRectangle(cornerRadius: 16).fill(colors.primary.opacity(0.07))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(colors.primary.opacity(0.3), lineWidth: 1))
                }
            }
        }
    }
}

struct FawaedContent: View {
    let fawaed: [String]?
    let size: CGFloat
    let openSources: () -> Void
    @Environment(\.appColors) private var colors

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let fawaed {
                    if fawaed.isEmpty {
                        EmptyMessage(text: "لا فوائد مسجّلة لهذه الصفحة.")
                    } else {
                        Text("ما يُستفاد من آيات الصفحة، من «المختصر في التفسير»")
                            .font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                        ForEach(Array(fawaed.enumerated()), id: \.offset) { _, f in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Circle().fill(colors.primary).frame(width: 7, height: 7)
                                Text(TextFormatting.ornate(f, accent: colors.primary, size: size))
                                    .lineSpacing(size * 0.5).foregroundStyle(colors.onSurface)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(28)
                }
                SourcesLink(action: openSources)
            }
            .padding(20)
        }
    }
}

/// A downloaded book: rows split into paragraphs, scrolled to the row that explains this ayah.
struct PackContent: View {
    let passage: TafsirPassage
    let lead: String
    let size: CGFloat
    let openSources: () -> Void
    @Environment(\.appColors) private var colors

    private struct Item: Identifiable {
        let id: Int
        let row: Int
        let header: String?
        let text: String
        let notes: [String]
    }

    private var items: [Item] {
        var out: [Item] = []
        for (r, row) in passage.rows.enumerated() {
            let paragraphs = row.text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            for (i, p) in paragraphs.enumerated() {
                let header = i == 0 && row.toAyah > row.fromAyah && row.fromAyah > 0
                    ? "تفسير الآيات (\(Arabic.digits(row.fromAyah))–\(Arabic.digits(row.toAyah)))" : nil
                out.append(Item(id: out.count, row: r, header: header, text: p, notes: i == paragraphs.count - 1 ? row.notes : []))
            }
        }
        return out
    }

    var body: some View {
        let items = items
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if !passage.hasOwnTafsir {
                        Text("لم يُفرد \(lead) هذه الآية بتفسير مستقل، وهذا تفسير الموضع الذي تقع فيه.")
                            .font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                    }
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            if let header = item.header {
                                Text(header).font(AppFont.labelLarge).foregroundStyle(colors.onSurfaceVariant)
                            }
                            Text(TextFormatting.saadi(item.text, accent: colors.primary, size: size))
                                .lineSpacing(size * 0.55).foregroundStyle(colors.onSurface)
                            NotesToggle(notes: item.notes)
                        }
                        .id(item.id)
                    }
                    SourcesLink(action: openSources)
                }
                .padding(20)
            }
            .onAppear {
                if passage.rows.count > 1, passage.hasOwnTafsir, let first = items.first(where: { $0.row == passage.focusIndex }) {
                    proxy.scrollTo(first.id, anchor: .top)
                }
            }
        }
    }
}
