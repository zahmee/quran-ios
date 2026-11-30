import SwiftUI

/// «خريطة الختمة»: every page in place, coloured by its state (spec 04 §8.3).
struct KhatmaMapScreen: View {
    let model: ReaderModel
    @State private var pagesOnly = false
    @State private var overrides: [Int: Bool] = [:]
    @Environment(\.appColors) private var colors

    private var store: ReadingStore { model.store }
    private let total = QuranData.pageCount

    var body: some View {
        OverlayScreen(title: "خريطة الختمة", subtitle: "كل صفحة في موضعها، وكل لون له معنى", onBack: model.close) {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("", selection: $pagesOnly) {
                        Text("الأجزاء").tag(false)
                        Text("الصفحات فقط").tag(true)
                    }
                    .pickerStyle(.segmented)
                    hero
                    position
                    legend
                    if pagesOnly { pagesGrid } else { ForEach(1...30, id: \.self) { juzCard($0) } }
                }
                .padding(16)
            }
        }
    }

    private var readCount: Int { store.readPages.count }
    private var visitedCount: Int { store.visitedPages.count }

    private var hero: some View {
        StatPanel(title: "تقدم القراءة") {
            GeometryReader { g in
                ZStack(alignment: .trailing) {
                    Capsule().fill(colors.surfaceContainerHigh)
                    Capsule().fill(colors.primary.opacity(0.35)).frame(width: g.size.width * Double(visitedCount) / Double(total))
                    Capsule().fill(colors.primary).frame(width: g.size.width * Double(readCount) / Double(total))
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            .frame(height: 10)
            HStack(spacing: 10) {
                Metric(label: "مقروءة", value: "\(Arabic.digits(readCount)) صفحة")
                Metric(label: "زرتها فقط", value: "\(Arabic.digits(visitedCount - readCount)) صفحة")
                Metric(label: "المتبقي", value: "\(Arabic.digits(total - visitedCount)) صفحة")
            }
            .padding(.top, 12)
            Text("من أصل \(Arabic.digits(total)) صفحة في المصحف").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.top, 6)
        }
    }

    private var position: some View {
        let next = (1...total).first { !store.visitedPages.contains($0) }
        let pos = JuzLayout.position(of: model.currentPage)
        return StatPanel(title: "موضعك الآن", subtitle: "اضغط أي صفحة في الخريطة للانتقال إليها") {
            HStack(spacing: 10) {
                Metric(label: "الصفحة", value: Arabic.digits(model.currentPage))
                Metric(label: "العلامة", value: model.goldBookmarkPage.map(Arabic.digits) ?? "-")
                Metric(label: "التالي", value: next.map(Arabic.digits) ?? "اكتملت")
            }
            Text("أنت في الجزء \(Arabic.digits(pos.juz))، الصفحة \(Arabic.digits(pos.pageInJuz)) من \(Arabic.digits(pos.pagesInJuz))")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.top, 8)
            Text("انقر صفحة لتعليمها مقروءة أو إلغاء ذلك، واضغط مطولًا للانتقال إليها.")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
        }
    }

    private var legend: some View {
        StatPanel(title: "مفتاح الخريطة", subtitle: "الألوان تساعدك على قراءة التقدم بسرعة") {
            HStack(spacing: 8) {
                pill("مقروءة", colors.primary, colors.onPrimary)
                pill("زرتها", tertiary, colors.onSurface)
                pill("علامة", gold, colors.onSurface)
                pill("باقية", colors.surfaceContainerHigh, colors.onSurface)
            }
        }
    }

    private var tertiary: Color { colors.isDark ? Color(hex: 0x314A3B) : Color(hex: 0xE5ECE7) }
    private var gold: Color { colors.isDark ? Color(hex: 0x51421F) : Color(hex: 0xF2E8CE) }

    private func pill(_ text: String, _ bg: Color, _ fg: Color) -> some View {
        Text(text).font(AppFont.labelMedium).foregroundStyle(fg)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(bg, in: Capsule())
            .overlay(Capsule().stroke(colors.outlineVariant))
    }

    private func juzCard(_ juz: Int) -> some View {
        let range = JuzLayout.range(ofJuz: juz)
        let read = range.filter { store.readPages.contains($0) }.count
        let complete = read == range.count
        let open = overrides[juz] ?? !complete
        return MushafPanel {
            Button { overrides[juz] = !open } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("الجزء \(Arabic.digits(juz))").font(AppFont.ui(15, .semibold)).foregroundStyle(colors.onSurface)
                        Text("صفحات \(Arabic.digits(range.lowerBound))-\(Arabic.digits(range.upperBound)) | \(Arabic.digits(range.count)) صفحة")
                            .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").foregroundStyle(colors.onSurfaceVariant)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? "طي الجزء" : "فتح الجزء")
            ProgressView(value: Double(read), total: Double(range.count)).tint(colors.primary).padding(.vertical, 8)
            if open {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 10), spacing: 4) {
                    ForEach(Array(range), id: \.self) { cell($0) }
                }
            } else {
                Text(complete ? "مكتمل ومطوي - اضغط لعرض الصفحات" : "مطوي - اضغط لعرض الصفحات")
                    .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            }
        }
    }

    private var pagesGrid: some View {
        StatPanel(title: "الصفحات فقط", subtitle: "شبكة واحدة متتابعة لكل صفحات المصحف") {
            Text("المقروء \(Arabic.percent(readCount * 100 / total))، والمفتوح \(Arabic.percent(visitedCount * 100 / total))")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.bottom, 8)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 3)], spacing: 3) {
                ForEach(1...total, id: \.self) { cell($0) }
            }
        }
    }

    private func cell(_ page: Int) -> some View {
        let isGold = model.goldBookmarkPage == page
        let read = store.readPages.contains(page)
        let visited = store.visitedPages.contains(page)
        let (bg, fg): (Color, Color) = isGold ? (gold, colors.onSurface)
            : read ? (colors.primary, colors.onPrimary)
            : visited ? (tertiary, colors.onSurface)
            : (colors.surfaceContainerHigh, colors.onSurfaceVariant)
        let current = page == model.currentPage
        return Text(Arabic.digits(page))
            .font(AppFont.ui(8, .medium))
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(bg, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(current ? colors.primary : colors.outlineVariant, lineWidth: current ? 2 : 1))
            .onTapGesture { model.togglePageRead(page) }
            .onLongPressGesture {
                model.closeAll()
                model.jump(to: page)
            }
    }
}
