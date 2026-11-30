import SwiftUI

/// Surah and juz index (spec 01 §16). The current row is scrolled to second from the top.
struct IndexScreen: View {
    let model: ReaderModel
    @State private var tab: Int
    @Environment(\.appColors) private var colors

    init(model: ReaderModel, initialTab: Int) {
        self.model = model
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        OverlayScreen(title: "الفهرس", onBack: model.close) {
            Button { model.open(.about) } label: {
                Image(systemName: "info.circle").font(.system(size: 19)).frame(width: 48, height: 48)
            }
            .accessibilityLabel("حول التطبيق")
        } content: {
            VStack(spacing: 0) {
                MushafSegmentedTabs(tabs: [.init(id: 0, label: "السور"), .init(id: 1, label: "الأجزاء")], selection: $tab)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                if let data = model.data {
                    if tab == 0 { surahList(data) } else { juzList(data) }
                } else {
                    Spacer()
                    Text("جارٍ التحميل…").foregroundStyle(colors.onSurfaceVariant)
                    Spacer()
                }
            }
        }
    }

    private func currentIndex<T>(_ items: [T], firstPage: (T) -> Int) -> Int {
        items.lastIndex { firstPage($0) <= model.currentPage } ?? 0
    }

    private func surahList(_ data: QuranData) -> some View {
        let current = currentIndex(data.surahs, firstPage: \.firstPage)
        return ScrollViewReader { proxy in
            List(data.surahs) { s in
                IndexRow(
                    title: "\(Arabic.digits(s.number)).  سورة \(s.nameAr) (\(Arabic.digits(s.ayahCount)) آية)",
                    meta: "صفحة \(Arabic.digits(s.firstPage))",
                    selected: s.number - 1 == current,
                    info: { model.surahCardFor = s.number },
                    infoLabel: "عن سورة \(s.nameAr)"
                ) { go(s.firstPage) }
                .id(s.number - 1)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onAppear { proxy.scrollTo(max(current - 1, 0), anchor: .top) }
        }
    }

    private func juzList(_ data: QuranData) -> some View {
        let current = currentIndex(data.juzs, firstPage: \.firstPage)
        return ScrollViewReader { proxy in
            List(data.juzs) { j in
                IndexRow(
                    title: "الجزء \(Arabic.digits(j.number)) (\(Arabic.digits(j.ayahCount)) آية)",
                    meta: "صفحة \(Arabic.digits(j.firstPage))",
                    selected: j.number - 1 == current
                ) { go(j.firstPage) }
                .id(j.number - 1)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onAppear { proxy.scrollTo(max(current - 1, 0), anchor: .top) }
        }
    }

    private func go(_ page: Int) {
        model.close()
        model.jump(to: page)
    }
}

private struct IndexRow: View {
    let title: String
    let meta: String
    let selected: Bool
    var info: (() -> Void)?
    var infoLabel = ""
    let action: () -> Void
    @Environment(\.appColors) private var colors

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Capsule().fill(selected ? colors.primary : .clear).frame(width: 3, height: 34)
                Text(title)
                    .font(AppFont.ui(16, selected ? .semibold : .regular))
                    .foregroundStyle(selected ? colors.primary : colors.onSurface)
                Spacer(minLength: 8)
                Text(meta).font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant)
                if let info {
                    Button(action: info) {
                        Image(systemName: "info.circle").font(.system(size: 18)).foregroundStyle(colors.primary)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(infoLabel)
                }
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(selected ? colors.primaryContainer.opacity(0.58) : Color.clear)
        .listRowSeparatorTint(colors.outlineVariant)
    }
}
