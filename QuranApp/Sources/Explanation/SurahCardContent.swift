import SwiftUI

/// «عن السورة»: fact chips, goal, and collapsible sections (spec 02 §5).
struct SurahCardContent: View {
    let card: SurahCard?
    let loaded: Bool
    let name: String
    let ayahCount: Int
    let size: CGFloat
    var openSurah: (() -> Void)?
    let openSources: () -> Void
    @Environment(\.appColors) private var colors
    @State private var open: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding(28)
                } else if let card {
                    chips(card)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("مقصد السورة").font(AppFont.ui(14, .semibold)).foregroundStyle(colors.primary)
                        Text(card.goal).font(AppFont.reading(size)).foregroundStyle(colors.onSurface).lineSpacing(6)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(colors.primaryContainer.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                    ForEach(card.sections, id: \.self) { section in sectionView(section) }
                    if let openSurah {
                        TonalButton(title: "الانتقال إلى السورة", symbol: "book", action: openSurah)
                    }
                } else {
                    EmptyMessage(text: "تعذّر فتح بطاقة السورة.")
                }
                SourcesLink(action: openSources)
            }
            .padding(20)
        }
    }

    private func chips(_ card: SurahCard) -> some View {
        var facts: [(String, Bool)] = [(card.revelationPlace, true), (ArabicText.ayahs(ayahCount), false)]
        if let w = card.wordCount { facts.append((ArabicText.words(w), false)) }
        if let b = card.beginType { facts.append(("تبدأ ب\(b)", false)) }
        facts.append(("ترتيبها في النزول \(Arabic.digits(card.revelationOrder))", false))
        facts.append(("من \(card.surahClass)", false))
        if !card.sajdahAyahs.isEmpty { facts.append(("سجدة: \(SurahCard.sajdahPlaces(card.sajdahAyahs))", false)) }
        return FlowLayout(spacing: 8) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                Text(f.0).font(AppFont.ui(13, f.1 ? .semibold : .regular))
                    .foregroundStyle(f.1 ? colors.primary : colors.onSurface)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(f.1 ? colors.primary.opacity(0.14) : colors.surfaceVariant, in: Capsule())
            }
        }
    }

    private func sectionView(_ section: SurahCard.Section) -> some View {
        let isOpen = open.contains(section.title)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isOpen { open.remove(section.title) } else { open.insert(section.title) }
                }
            } label: {
                HStack {
                    Text(section.title).font(AppFont.ui(15, .semibold)).foregroundStyle(colors.primary)
                    Spacer()
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 12)).foregroundStyle(colors.primary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOpen ? "طيّ \(section.title)" : "إظهار \(section.title)")
            if isOpen {
                ForEach(Array(section.row.text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated()),
                        id: \.offset) { _, line in lineView(line) }
                NotesToggle(notes: section.row.notes)
            }
            MushafDivider(padding: 2)
        }
    }

    @ViewBuilder
    private func lineView(_ line: String) -> some View {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.range(of: "^\\*([^*\\n]+)\\*$", options: .regularExpression) != nil {
            Text(t.dropFirst().dropLast()).font(AppFont.ui(14, .bold)).foregroundStyle(colors.primary)
        } else if t.range(of: "^\\*(?:\\s*\\*)+$", options: .regularExpression) != nil {
            Text("⁂").foregroundStyle(colors.onSurfaceVariant).frame(maxWidth: .infinity)
        } else if t.hasPrefix("* ") {
            Text(TextFormatting.saadi(String(t.dropFirst(2)), accent: colors.primary, size: size)).bold()
                .lineSpacing(size * 0.5)
        } else {
            Text(TextFormatting.saadi(t, accent: colors.primary, size: size)).lineSpacing(size * 0.5).foregroundStyle(colors.onSurface)
        }
    }
}

/// Wrapping row layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, s.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > bounds.width { x = 0; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
