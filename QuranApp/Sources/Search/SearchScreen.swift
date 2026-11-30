import Observation
import SwiftUI

/// Search state kept while the app runs, so reopening returns to the same results (spec 02 §6.8).
@MainActor
@Observable
final class SearchSession {
    var query = ""
    private(set) var answeredQuery: String?
    private(set) var surahs: [SurahHit] = []
    private(set) var ayahs: [SearchHit] = []
    private(set) var roots: [QuranRoot] = []
    private(set) var searching = false
    var openRoot: QuranRoot?
    var rootForm: Int?
    private(set) var rootResults: [SearchHit] = []
    var openedKey: String?
    var returnPage: Int?
    var showReturnChip = false

    @ObservationIgnored private var index: AyahSearchIndex?
    @ObservationIgnored private var rootSearch: RootSearch?
    @ObservationIgnored private var job: Task<Void, Never>?

    var trimmed: String { ArabicText.ktTrim(query) }

    func queryChanged(data: QuranData?) {
        job?.cancel()
        let q = trimmed
        guard q.count >= 2, let data else { return }
        guard q != answeredQuery else { return }
        searching = true
        job = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            let (index, roots) = await ensureIndex(data)
            let result = await Task.detached(priority: .userInitiated) {
                (index.search(q), roots.match(q))
            }.value
            guard !Task.isCancelled, q == trimmed else { return }
            surahs = result.0.surahs
            ayahs = result.0.ayahs
            self.roots = result.1
            answeredQuery = q
            searching = false
        }
    }

    private func ensureIndex(_ data: QuranData) async -> (AyahSearchIndex, RootSearch) {
        if let index, let rootSearch { return (index, rootSearch) }
        let built = await Task.detached(priority: .userInitiated) {
            (AyahSearchIndex(markers: data.markers), RootSearch(roots: ContentRepository.shared.roots()))
        }.value
        index = built.0
        rootSearch = built.1
        return built
    }

    func reset() {
        job?.cancel()
        query = ""
        answeredQuery = nil
        surahs = []; ayahs = []; roots = []
        searching = false
        openRoot = nil
        openedKey = nil
    }

    func open(root: QuranRoot, form: Int?) {
        openRoot = root
        rootForm = form
        guard let index else { return }
        Task {
            let words = await Task.detached { RootSearch.words(fromOccurrences: ContentRepository.shared.rootOccurrences(root.id), form: form) }.value
            rootResults = index.hits(at: words)
        }
    }
}

struct SearchScreen: View {
    let model: ReaderModel
    @Bindable var session: SearchSession
    @FocusState private var focused: Bool
    @Environment(\.appColors) private var colors

    var body: some View {
        if let root = session.openRoot {
            rootView(root)
        } else {
            OverlayScreen(title: "البحث", onBack: model.close) {
                VStack(spacing: 0) {
                    field
                    content
                }
            }
            .onAppear { if session.query.isEmpty { focused = true } }
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(colors.onSurfaceVariant)
            TextField("ابحث عن آية أو سورة", text: $session.query)
                .font(AppFont.bodyLarge)
                .foregroundStyle(colors.onSurface)
                .arabicInput()
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { focused = false }
                .onChange(of: session.query) { _, _ in session.queryChanged(data: model.data) }
            if !session.query.isEmpty {
                Button { session.reset(); focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(colors.onSurfaceVariant)
                }
                .accessibilityLabel("مسح البحث")
            }
        }
        .padding(.horizontal, 14).frame(height: 48)
        .background(colors.surfaceVariant, in: RoundedRectangle(cornerRadius: 14))
        .padding(12)
    }

    @ViewBuilder
    private var content: some View {
        let q = session.trimmed
        if q.isEmpty {
            message("اكتب كلمة للبحث في نص المصحف أو اسم السورة")
        } else if q.count < 2 {
            message("اكتب حرفين على الأقل")
        } else if session.searching && session.answeredQuery != q {
            Spacer(); ProgressView(); Spacer()
        } else if session.surahs.isEmpty && session.ayahs.isEmpty && session.roots.isEmpty {
            message("لا توجد نتائج")
        } else {
            results
        }
    }

    private func message(_ text: String) -> some View {
        VStack { Spacer(); Text(text).font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant).multilineTextAlignment(.center); Spacer() }
            .padding(24)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            List {
                Color.clear.frame(height: 0).id("top").listRowBackground(Color.clear)
                if !session.roots.isEmpty {
                    header("البحث بالجذر", note: "كل الكلمات المشتقة من الجذر، بكل صيغها")
                    ForEach(session.roots) { root in
                        ResultRow(title: "جذر «\(root.root)»", meta: ArabicText.places(root.wordCount),
                                  supporting: Text("في \(ArabicText.ayahs(root.ayahCount, mod100: false)) • منه: \(root.forms.prefix(4).map(\.text).joined(separator: "، "))"),
                                  selected: false) { session.open(root: root, form: nil) }
                    }
                }
                if !session.surahs.isEmpty {
                    header("السور", count: ArabicText.surahs(session.surahs.count))
                    ForEach(session.surahs) { s in
                        ResultRow(title: "سورة \(s.nameAr)", meta: "صفحة \(Arabic.digits(s.firstPage))", supporting: nil,
                                  selected: session.openedKey == "surah:\(s.number)") {
                            session.openedKey = "surah:\(s.number)"
                            go(page: s.firstPage, marker: nil)
                        }
                    }
                }
                ForEach(Array(groupedAyahs.enumerated()), id: \.offset) { _, group in
                    if let title = tierTitle(group.tier) {
                        header(title.0, note: title.1, count: ArabicText.ayahs(group.hits.count, mod100: false))
                    }
                    ForEach(group.hits) { hit in ayahRow(hit, keyPrefix: "ayah") }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: session.answeredQuery) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
    }

    private var groupedAyahs: [(tier: SearchTier, hits: [SearchHit])] {
        var groups: [(tier: SearchTier, hits: [SearchHit])] = []
        for hit in session.ayahs {
            if groups.last?.tier == hit.tier { groups[groups.count - 1].hits.append(hit) } else { groups.append((hit.tier, [hit])) }
        }
        return groups
    }

    private func tierTitle(_ tier: SearchTier) -> (String, String?)? {
        switch tier {
        case .word: (session.trimmed.contains(" ") ? "العبارة نفسها" : "الكلمة نفسها", nil)
        case .partial: ("ضمن كلمات أخرى", "الحروف التي كتبتها جزء من كلمة مختلفة")
        case .stemmed: ("نتائج قريبة", "مشتقة من الكلمة نفسها، وقد لا تطابق ما تبحث عنه تمامًا")
        default: nil
        }
    }

    private func header(_ title: String, note: String? = nil, count: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(AppFont.ui(14, .semibold)).foregroundStyle(colors.primary)
                Spacer()
                if let count { Text(count).font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant) }
            }
            if let note { Text(note).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant) }
        }
        .padding(.top, 10)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func ayahRow(_ hit: SearchHit, keyPrefix: String) -> some View {
        let m = hit.marker
        let key = "\(keyPrefix):\(m.verseKey)"
        return ResultRow(
            title: "\(m.surahNameAr) • آية \(Arabic.digits(m.ayahNumber))",
            meta: "صفحة \(Arabic.digits(m.page))",
            supporting: Text(TextFormatting.snippet(m.textUthmani, highlights: hit.highlights, accent: colors.primary, size: 17)),
            selected: session.openedKey == key
        ) {
            session.openedKey = key
            go(page: m.page, marker: m)
        }
    }

    private func go(page: Int, marker: AyahMarker?) {
        session.returnPage = page
        session.showReturnChip = true
        model.close()
        if let marker { model.jumpAndFlash(marker) } else { model.jump(to: page) }
    }

    // MARK: Root view

    private func rootView(_ root: QuranRoot) -> some View {
        OverlayScreen(title: "جذر «\(root.root)»", onBack: { session.openRoot = nil }) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(ArabicText.places(root.wordCount)) في \(ArabicText.ayahs(root.ayahCount, mod100: false))، على \(ArabicText.forms(root.forms.count))")
                    .font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                    .padding(.horizontal, 16).padding(.top, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("الكل", on: session.rootForm == nil) { session.open(root: root, form: nil) }
                        ForEach(Array(root.forms.enumerated()), id: \.offset) { i, form in
                            chip("\(form.text) (\(Arabic.digits(form.count)))", on: session.rootForm == i) {
                                session.open(root: root, form: session.rootForm == i ? nil : i)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                Text(ArabicText.ayahs(session.rootResults.count, mod100: false))
                    .font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant).padding(.horizontal, 16)
                List(session.rootResults) { hit in ayahRow(hit, keyPrefix: "root-ayah") }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
            }
        }
    }

    private func chip(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(AppFont.ui(13, on ? .semibold : .regular))
                .foregroundStyle(on ? colors.primary : colors.onSurface)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(on ? colors.primary.opacity(0.14) : colors.surfaceVariant, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct ResultRow: View {
    let title: String
    let meta: String
    let supporting: Text?
    let selected: Bool
    let action: () -> Void
    @Environment(\.appColors) private var colors

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Capsule().fill(selected ? colors.primary : .clear).frame(width: 3, height: 34)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(title).font(AppFont.ui(15, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? colors.primary : colors.onSurface)
                        Spacer()
                        Text(meta).font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant)
                    }
                    if let supporting {
                        supporting.foregroundStyle(colors.onSurface).lineLimit(2).lineSpacing(6)
                    }
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(selected ? colors.primaryContainer.opacity(0.58) : Color.clear)
        .listRowSeparatorTint(colors.outlineVariant)
    }
}
