import SwiftUI

extension ExplanationModel: Identifiable {}

struct PageID: Identifiable { let id: Int }

extension View {
    /// Sheets don't reliably inherit custom environment values: re-apply the theme and RTL.
    func sheetChrome(palette: ReadingPalette) -> some View {
        self
            .environment(\.palette, palette)
            .environment(\.appColors, AppColors.for(palette))
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "ar"))
            .font(AppFont.bodyMedium)
            .tint(AppColors.for(palette).primary)
            .preferredColorScheme(palette.dark ? .dark : .light)
            .presentationDetents([.fraction(0.92), .large])
            .presentationDragIndicator(.visible)
    }
}

/// Frame for the page-fawaed and surah-card sheets opened outside the explanation sheet.
struct StandaloneSheet<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: () -> Content
    @Environment(\.appColors) private var colors
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.ui(17, .bold)).foregroundStyle(colors.onSurface)
                    Text(subtitle).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17)).foregroundStyle(colors.onSurfaceVariant).frame(width: 38, height: 38)
                }
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
            content()
        }
        .background(colors.surface.ignoresSafeArea())
    }
}

struct FawaedSheetBody: View {
    let page: Int
    @State private var fawaed: [String]?
    @State private var showSources = false
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if let fawaed, !fawaed.isEmpty {
                    ShareLink(item: "فوائد الصفحة \(Arabic.digits(page))\n\n" + fawaed.map { "• " + $0 }.joined(separator: "\n") + "\n\n\(Credits.fawaed)",
                              subject: Text("فوائد الصفحة")) {
                        Label("مشاركة", systemImage: "square.and.arrow.up").font(AppFont.ui(13, .medium))
                    }
                    .padding(.horizontal, 16)
                }
            }
            FawaedContent(fawaed: fawaed, size: 18) { showSources = true }
        }
        .task {
            let p = page
            fawaed = await Task.detached { ContentRepository.shared.pageFawaed(p) }.value
        }
        .sheet(isPresented: $showSources) {
            SourcesScreen { showSources = false }.environment(\.appColors, colors).environment(\.layoutDirection, .rightToLeft)
        }
    }
}

struct SurahCardSheetBody: View {
    let surah: Int
    let name: String
    let ayahCount: Int
    let openSurah: () -> Void
    @State private var card: SurahCard?
    @State private var loaded = false
    @State private var showSources = false
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(spacing: 0) {
            if let card {
                HStack {
                    Spacer()
                    ShareLink(item: "عن سورة \(name)\n\n\(card.summary(name: name, ayahCount: ayahCount))\n\n\(Credits.surahCard)",
                              subject: Text("عن سورة \(name)")) {
                        Label("مشاركة", systemImage: "square.and.arrow.up").font(AppFont.ui(13, .medium))
                    }
                    .padding(.horizontal, 16)
                }
            }
            SurahCardContent(card: card, loaded: loaded, name: name, ayahCount: ayahCount, size: 17, openSurah: openSurah) { showSources = true }
        }
        .task {
            let s = surah
            card = await Task.detached { ContentRepository.shared.surahCard(s) }.value
            loaded = true
        }
        .sheet(isPresented: $showSources) {
            SourcesScreen { showSources = false }.environment(\.appColors, colors).environment(\.layoutDirection, .rightToLeft)
        }
    }
}

/// «نتائج البحث: «…»» chip that reopens the search where it was left (spec 02 §6.8).
struct SearchReturnChip: View {
    let model: ReaderModel
    @Environment(\.appColors) private var colors

    var body: some View {
        HStack(spacing: 6) {
            Button { model.open(.search) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    Text("نتائج البحث: «\(model.search.trimmed)»").lineLimit(1)
                }
                .font(AppFont.ui(13, .medium))
            }
            Button { model.search.showReturnChip = false } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                .accessibilityLabel("إخفاء")
        }
        .foregroundStyle(colors.onSurface)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(maxWidth: 260)
        .background(Color(hex: colors.isDark ? 0x51421F : 0xF2E8CE), in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }
}
