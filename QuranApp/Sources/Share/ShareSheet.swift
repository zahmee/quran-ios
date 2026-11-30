import Photos
import SwiftUI

/// What is being shared: one ayah, or the page (spec 03 §B1).
struct ShareRequest: Identifiable {
    let page: Int
    let ayah: AyahMarker?
    var id: String { "\(page)-\(ayah?.verseKey ?? "")" }
}

enum ShareText {
    static let storeLink = "https://apps.apple.com/app/natlu"

    static func spanLabel(_ ayahs: [AyahMarker]) -> String {
        guard let first = ayahs.first, let last = ayahs.last else { return "" }
        return ayahs.count == 1 ? "\(first.surahNameAr) • الآية \(Arabic.digits(first.ayahNumber))"
            : "\(first.surahNameAr) • الآيات \(Arabic.digits(first.ayahNumber))–\(Arabic.digits(last.ayahNumber))"
    }

    /// Plain text with the reference in ornate brackets (spec 03 §B2). Nil if any ayah text is blank.
    static func text(ayahs: [AyahMarker]) -> String? {
        guard !ayahs.isEmpty, ayahs.allSatisfy({ !$0.textUthmani.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        let body = ayahs.count == 1 ? ayahs[0].textUthmani.trimmingCharacters(in: .whitespaces)
            : ayahs.map { "\($0.textUthmani.trimmingCharacters(in: .whitespaces)) ﴿\(Arabic.digits($0.ayahNumber))﴾" }.joined(separator: " ")
        return body + "\n﴿" + spanLabel(ayahs) + "﴾"
    }

    static func withAppLink(_ caption: String) -> String { caption + "\n\nتطبيق نتلو: " + storeLink }
}

struct ShareSheet: View {
    let model: ReaderModel
    let request: ShareRequest
    @State private var wholePage: Bool
    /// Last ayah of a multi-ayah run (same surah, ≤ 3 pages); nil = the single ayah.
    @State private var runEnd: Int?
    @State private var paletteId: String
    @State private var framed = true
    @State private var withHeader = true
    @State private var image: UIImage?
    @State private var rendering = false
    @State private var failed = false
    @State private var toast: String?
    @State private var format = 0
    @State private var media: ShareMediaModel
    @Environment(\.appColors) private var colors
    @Environment(\.dismiss) private var dismiss

    init(model: ReaderModel, request: ShareRequest) {
        self.model = model
        self.request = request
        _wholePage = State(initialValue: request.ayah == nil)
        _paletteId = State(initialValue: model.store.themeId)
        _media = State(initialValue: ShareMediaModel(rec: model.recitation))
    }

    /// Ayahs heard in the clip: the ayah, or the page's ayahs of one surah.
    private var audioAyahs: [AyahMarker] {
        if !wholePage, let a = request.ayah { return [a] }
        let surah = request.ayah?.surahNumber ?? pageMarkers.first?.surahNumber
        return pageMarkers.filter { $0.surahNumber == surah }
    }

    private var ayahs: [AyahMarker] {
        guard let a = request.ayah else { return [] }
        guard let end = runEnd, end > a.ayahNumber, let data = model.data else { return [a] }
        return (a.ayahNumber...end).compactMap { data.marker(surah: a.surahNumber, ayah: $0) }
    }

    /// Ayahs the run may extend to: same surah, within 3 pages of the first.
    private var runChoices: [Int] {
        guard let a = request.ayah, let data = model.data, let count = data.surah(a.surahNumber)?.ayahCount else { return [] }
        return (a.ayahNumber...count).filter { (data.marker(surah: a.surahNumber, ayah: $0)?.page ?? .max) < a.page + 3 }
    }
    private var pageMarkers: [AyahMarker] { model.data?.markers(onPage: request.page) ?? [] }

    private var labels: ShareRenderer.Labels {
        if !wholePage, let a = request.ayah, let z = ayahs.last {
            let ref = ayahs.count == 1 ? "\(a.surahNameAr) \(Arabic.digits(a.ayahNumber))"
                : "\(a.surahNameAr) \(Arabic.digits(a.ayahNumber))–\(Arabic.digits(z.ayahNumber))"
            let juz = a.juz == z.juz ? Arabic.digits(a.juz) : "\(Arabic.digits(a.juz))–\(Arabic.digits(z.juz))"
            let page = a.page == z.page ? Arabic.digits(a.page) : "\(Arabic.digits(a.page))–\(Arabic.digits(z.page))"
            return .init(title: "سورة \(a.surahNameAr)", reference: ref, detail: "الجزء \(juz) • صفحة \(page)")
        }
        let surahs = Array(NSOrderedSet(array: pageMarkers.map(\.surahNameAr))) as? [String] ?? []
        let juz = pageMarkers.first.map { "الجزء \(Arabic.digits($0.juz))" }
        return .init(title: nil, reference: "صفحة \(Arabic.digits(request.page))",
                     detail: [surahs.joined(separator: "، "), juz ?? ""].filter { !$0.isEmpty }.joined(separator: " • "))
    }

    private var caption: String {
        if !wholePage, !ayahs.isEmpty { return ShareText.withAppLink("﴿" + ShareText.spanLabel(ayahs) + "﴾") }
        let surahs = (Array(NSOrderedSet(array: pageMarkers.map(\.surahNameAr))) as? [String] ?? []).joined(separator: "، ")
        return ShareText.withAppLink(surahs.isEmpty ? "﴿صفحة \(Arabic.digits(request.page))﴾" : "﴿صفحة \(Arabic.digits(request.page)) • \(surahs)﴾")
    }

    private var renderKey: String { "\(wholePage)-\(paletteId)-\(framed)-\(runEnd ?? 0)-\(withHeader)" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !pageMarkers.isEmpty {
                        Picker("", selection: $format) {
                            Text("صورة").tag(0); Text("صوت").tag(1); Text("فيديو").tag(2)
                        }
                        .pickerStyle(.segmented)
                    }
                    if format == 0 || format == 2 { preview }
                    if format == 2, Set(audioAyahs.map(\.page)).count > 1 {
                        Text("في الفيديو تظهر كل صفحة وحدها حين تصل التلاوة إليها، وهذه أولاها.")
                            .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                    if request.ayah != nil {
                        Text(format == 0 ? "ما في الصورة" : "ما في المقطع").font(AppFont.ui(13, .semibold)).foregroundStyle(colors.onSurfaceVariant)
                        HStack(spacing: 8) {
                            chip("الآية", !wholePage && runEnd == nil) { wholePage = false; runEnd = nil }
                            Menu {
                                ForEach(runChoices.dropFirst(), id: \.self) { n in
                                    Button("حتى الآية \(Arabic.digits(n))") { wholePage = false; runEnd = n }
                                }
                            } label: {
                                Text(runEnd.map { "عدة آيات (حتى \(Arabic.digits($0)))" } ?? "عدة آيات")
                                    .font(AppFont.ui(13, runEnd != nil && !wholePage ? .semibold : .regular))
                                    .foregroundStyle(runEnd != nil && !wholePage ? colors.primary : colors.onSurface)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(runEnd != nil && !wholePage ? colors.primary.opacity(0.14) : colors.surfaceVariant, in: Capsule())
                            }
                            .disabled(runChoices.count < 2)
                            chip(format == 0 ? "الصفحة كاملة" : "آيات الصفحة", wholePage) { wholePage = true }
                        }
                    }
                    if format != 0 {
                        ShareMediaSection(model: model, media: media, ayahs: audioAyahs, video: format == 2,
                                          palette: ReadingPalette.byId(paletteId))
                    }
                    Text("المظهر").font(AppFont.ui(13, .semibold)).foregroundStyle(colors.onSurfaceVariant)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ReadingPalette.all) { p in
                                Button { paletteId = p.id } label: {
                                    HStack(spacing: 6) {
                                        Circle().fill(p.paper).frame(width: 16, height: 16).overlay(Circle().stroke(p.ink.opacity(0.55)))
                                        Text(p.label).font(AppFont.ui(12, p.id == paletteId ? .semibold : .regular))
                                    }
                                    .foregroundStyle(p.id == paletteId ? colors.primary : colors.onSurface)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(p.id == paletteId ? colors.primary.opacity(0.14) : colors.surfaceVariant, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if format == 0, !wholePage, request.ayah != nil {
                        Toggle(isOn: $withHeader) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ترويسة السورة").font(AppFont.ui(15, .semibold))
                                Text("إطار اسم السورة كما في المصحف، فوق الآيات.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                            }
                        }
                        .tint(colors.primary)
                    }
                    if format == 0 { Toggle(isOn: $framed) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("الإطار والمرجع").font(AppFont.ui(15, .semibold))
                            Text("اسم السورة، ورقم الآية والصفحة، واسم التطبيق.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                        }
                    }
                    .tint(colors.primary) }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) { if format == 0 { buttons } }
            .navigationTitle("مشاركة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
            .overlay(alignment: .bottom) { if let toast { ToastView(text: toast) } }
        }
        .task(id: renderKey) { await render() }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(colors.surfaceVariant.opacity(0.5))
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .accessibilityLabel("معاينة الصورة")
            }
            if rendering && image == nil { ProgressView() }
            if failed { Text("تعذّر تجهيز الصورة").foregroundStyle(colors.error) }
        }
        .frame(height: 300)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if let image {
                ShareLink(item: Image(uiImage: image), message: Text(caption),
                          preview: SharePreview(fileName, image: Image(uiImage: image))) {
                    Label("مشاركة", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                Button { save(image) } label: { Image(systemName: "square.and.arrow.down").frame(width: 46, height: 46) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("حفظ")
            }
            if !wholePage, let text = ShareText.text(ayahs: ayahs) {
                ShareLink(item: text) { Text("نص").frame(minWidth: 50, minHeight: 46) }.buttonStyle(.bordered)
            }
        }
        .tint(colors.primary)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(colors.surface)
    }

    private var fileName: String {
        if !wholePage, let a = request.ayah, let z = ayahs.last {
            return ayahs.count == 1 ? "natlu-\(a.surahNumber)-\(a.ayahNumber)" : "natlu-\(a.surahNumber)-\(a.ayahNumber)-\(z.ayahNumber)"
        }
        return "natlu-page-\(request.page)"
    }

    private func render() async {
        rendering = true
        failed = false
        let scope: ShareRenderer.Scope = wholePage || ayahs.isEmpty ? .page(request.page) : .ayahs(ayahs)
        let byPage = Dictionary(grouping: Set(ayahs.map(\.page)).map { ($0, model.data?.markers(onPage: $0) ?? []) }, by: \.0)
            .mapValues { $0.first?.1 ?? [] }
        let pageOnly = pageMarkers
        let page = request.page
        let palette = ReadingPalette.byId(paletteId)
        let framed = framed, labels = labels
        let headerSurah = !wholePage && withHeader ? request.ayah?.surahNumber : nil
        let result = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let text = ShareRenderer.excerpt(scope, pageMarkers: { byPage[$0] ?? ($0 == page ? pageOnly : []) }) else { return nil }
            return ShareRenderer.card(text: ShareRenderer.recolor(text, palette: palette), palette: palette, framed: framed, labels: labels,
                                      header: headerSurah.flatMap(SurahHeaders.image))
        }.value
        guard !Task.isCancelled else { return }
        image = result
        failed = result == nil
        rendering = false
    }

    private func save(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in flash("تعذّر حفظ الصورة") }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAsset(from: image)
            } completionHandler: { ok, _ in
                Task { @MainActor in flash(ok ? "حُفظت الصورة في معرض الصور" : "تعذّر حفظ الصورة") }
            }
        }
    }

    private func flash(_ text: String) {
        toast = text
        Task { try? await Task.sleep(for: .seconds(2)); toast = nil }
    }

    private func chip(_ text: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(AppFont.ui(13, on ? .semibold : .regular))
                .foregroundStyle(on ? colors.primary : colors.onSurface)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(on ? colors.primary.opacity(0.14) : colors.surfaceVariant, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
