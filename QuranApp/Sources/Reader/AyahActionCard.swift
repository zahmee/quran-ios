import SwiftUI

/// Card opened by a long press on an ayah (spec 01 §10). Sits above or below the ayah, as wide as the page.
struct AyahActionCard: View {
    let model: ReaderModel
    let marker: AyahMarker
    let fill: Bool
    let containerSize: CGSize

    @Environment(\.appColors) private var colors
    @State private var cardHeight: CGFloat = 0
    @State private var dragTop: CGFloat?
    @State private var baseTop: CGFloat?

    private var store: ReadingStore { model.store }

    var body: some View {
        let boxW = containerSize.width, boxH = containerSize.height
        let pageWidth = fill ? boxW : min(boxW, boxH * QuranData.imageWidth / QuranData.imageHeight)
        let lines = lineCount(boxH: boxH)
        let top = dragTop ?? placement(height: cardHeight, boxH: boxH)

        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture { model.selected = nil }

            card(lines: lines)
                .frame(width: pageWidth - 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                .position(x: boxW / 2, y: top + cardHeight / 2)
                .opacity(cardHeight == 0 ? 0 : 1)
        }
        .frame(width: boxW, height: boxH)
    }

    // MARK: Placement

    private func placement(height h: CGFloat, boxH: CGFloat) -> CGFloat {
        let margin: CGFloat = 10, gap: CGFloat = 10
        let ayah = model.selectedScreenRect
        let above = ayah.minY - h - gap
        var top: CGFloat
        if above >= margin {
            top = above
        } else if ayah.maxY + gap + h <= boxH - margin {
            top = ayah.maxY + gap
        } else {
            top = ayah.minY > boxH - ayah.maxY ? margin : boxH - h - margin
        }
        return min(max(top, margin), max(margin, boxH - h - margin))
    }

    /// Up to three lines of ayah text, fewer until the card fits wholly above or below the ayah.
    private func lineCount(boxH: CGFloat) -> Int {
        let ayah = model.selectedScreenRect
        let room = max(ayah.minY, boxH - ayah.maxY) - 20
        let base: CGFloat = 220
        for n in stride(from: 3, through: 1, by: -1) where base + CGFloat(n) * 32 <= room { return n }
        return 1
    }

    // MARK: Card

    private func card(lines: Int) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Capsule().fill(colors.onSurfaceVariant.opacity(0.3)).frame(width: 36, height: 4).padding(.top, 6)
                let text = marker.textUthmani.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty {
                    Text(text)
                        .font(AppFont.reading(20))
                        .lineSpacing(10)
                        .foregroundStyle(colors.onSurface)
                        .multilineTextAlignment(.center)
                        .lineLimit(lines)
                        .padding(.top, 18)
                }
                HStack(spacing: 8) {
                    Text("\(marker.surahNameAr) • الآية \(Arabic.digits(marker.ayahNumber))")
                        .font(AppFont.ui(16, .semibold))
                        .foregroundStyle(colors.primary)
                    if marker.isSajdah {
                        Text("۩ سجدة").font(AppFont.labelSmall).foregroundStyle(colors.primary)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(colors.primary.opacity(0.15), in: Capsule())
                    }
                }
                .padding(.top, text.isEmpty ? 16 : 6)
                HStack(spacing: 6) {
                    chip("صفحة \(Arabic.digits(marker.page))")
                    chip("الجزء \(Arabic.digits(marker.juz))")
                    chip("الحزب \(Arabic.digits(marker.hizb))")
                }
                .padding(.top, 8).padding(.bottom, 12)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture()
                .onChanged { v in
                    let start = baseTop ?? placement(height: cardHeight, boxH: containerSize.height)
                    if baseTop == nil { baseTop = start }
                    dragTop = min(max(start + v.translation.height, 0), containerSize.height - cardHeight)
                }
                .onEnded { _ in baseTop = dragTop })
            .overlay(alignment: .topTrailing) {
                Button { model.selected = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(colors.onSurfaceVariant)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("إغلاق")
                .padding(.top, 2).padding(.trailing, 4)
            }

            colors.outlineVariant.opacity(0.6).frame(height: 0.5).padding(.horizontal, 14)

            HStack(spacing: 0) {
                action("التفسير", "book", tint: colors.primary) { model.openExplanation(marker) }
                    .accessibilityLabel("التفسير والمعاني")
                listenMenu
                if store.isVisible(.bookmark) { bookmarkAction }
                noteMenu
                action("نسخ", "doc.on.doc", tint: nil) { model.copyAyah(marker) }
                action("مشاركة", "square.and.arrow.up", tint: nil) {
                    model.selected = nil
                    model.share = ShareRequest(page: marker.page, ayah: marker)
                }
            }
            .padding(.horizontal, 8).padding(.top, 8)
        }
        .padding(.bottom, 10)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(colors.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }


    private func chip(_ text: String) -> some View {
        Text(text).font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(colors.onSurface.opacity(0.06), in: Capsule())
    }

    private func actionLabel(_ title: String, _ symbol: String, tint: Color?, menu: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 20))
                .foregroundStyle(tint ?? colors.onSurfaceVariant)
                .frame(width: 44, height: 44)
                .background((tint ?? colors.onSurface).opacity(tint == nil ? 0.06 : 0.12), in: RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 1) {
                Text(title).font(AppFont.labelMedium).lineLimit(1).minimumScaleFactor(0.75)
                if menu { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)) }
            }
            .foregroundStyle(colors.onSurface)
        }
        .frame(maxWidth: .infinity)
    }

    private func action(_ title: String, _ symbol: String, tint: Color?, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { actionLabel(title, symbol, tint: tint) }.buttonStyle(.plain)
    }

    private var noteMenu: some View {
        let hasAyah = model.notes.note(surah: marker.surahNumber, ayah: marker.ayahNumber) != nil
        let hasSurah = model.notes.note(surah: marker.surahNumber, ayah: 0) != nil
        return Menu {
            Button(hasAyah ? "ملاحظتك على هذه الآية" : "ملاحظة على هذه الآية") {
                model.noteTarget = model.noteTarget(for: marker, surahOnly: false)
            }
            Button(hasSurah ? "ملاحظتك على سورة \(marker.surahNameAr)" : "ملاحظة على سورة \(marker.surahNameAr)") {
                model.noteTarget = model.noteTarget(for: marker, surahOnly: true)
            }
        } label: {
            actionLabel("ملاحظة", hasAyah ? "note.text.badge.plus" : "note.text", tint: Brand.note, menu: true)
        }
        .buttonStyle(.plain)
    }

    private var ref: AyahRef { AyahRef(surah: marker.surahNumber, ayah: marker.ayahNumber) }

    private var listenMenu: some View {
        Menu {
            Button("من هذه الآية فما بعدها") { model.selected = nil; model.recitation.playFrom(ref) }
            Button("الآية وحدها") { model.selected = nil; model.recitation.listenTo(ref) }
            Button("التكرار والحفظ") { model.selected = nil; model.repeatFrom = ref }
        } label: {
            actionLabel("استماع", "play.fill", tint: Brand.statusBlue, menu: true)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var bookmarkAction: some View {
        let visible = store.visibleBookmarks
        let holding = visible.first { $0.verseKey == marker.verseKey }
        let tintSlot = holding?.index ?? (visible.count == 1 ? visible[0].index : 0)
        let symbol = holding == nil ? "bookmark" : "bookmark.fill"
        if visible.count == 1 {
            action("علامة", symbol, tint: Brand.bookmarkSlots[tintSlot]) {
                model.showToast(store.toggleBookmark(slot: visible[0].index, verseKey: marker.verseKey))
            }
        } else {
            Menu {
                ForEach(visible) { slot in
                    Button {
                        model.showToast(store.toggleBookmark(slot: slot.index, verseKey: marker.verseKey))
                    } label: {
                        if slot.verseKey == marker.verseKey {
                            Label(slot.title, systemImage: "checkmark")
                        } else {
                            Text(slot.title)
                        }
                    }
                }
                Divider()
                Button { model.selected = nil; model.bookmarkManagerOpen = true } label: { Label("إدارة العلامات", systemImage: "pencil") }
            } label: {
                actionLabel("علامة", symbol, tint: Brand.bookmarkSlots[tintSlot], menu: true)
            }
            .buttonStyle(.plain)
        }
    }
}
