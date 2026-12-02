import SwiftUI

/// Settings → «التلاوة» (spec 03 §A4, §A5, §A10).
struct RecitationSettingsTab: View {
    let model: ReaderModel
    @Bindable var rec: RecitationController
    @State private var downloads = RecitationDownloads.shared
    @State private var net = NetworkMonitor.shared
    @State private var policy = MobileDataPolicy.current
    @State private var confirmMushaf = false
    @State private var showPicker = false
    @State private var showSurahPicker = false
    @State private var confirmDeleteReciter: Int?
    @State private var confirmDeleteItem: RecitationDownloads.Item?
    @State private var openReciters: Set<Int> = []
    @Environment(\.appColors) private var colors

    var body: some View {
        let r = rec.reciter
        MushafPanel {
            MushafSectionHeader(symbol: "person.wave.2", title: r?.name ?? "لم يُختر قارئ بعد", body_: r?.rewaya.isEmpty == false ? r!.rewaya : "القارئ")
            Spacer().frame(height: 12)
            TonalButton(title: "تغيير القارئ", symbol: "arrow.left.arrow.right") { showPicker = true }
        }
        .task { await rec.loadReciters() }
        .sheet(isPresented: $showPicker) { ReciterPicker(rec: rec).sheetChrome(palette: model.store.palette) }

        SettingsPanel(symbol: "play.circle", title: "التشغيل", body_: "سلوك الصفحة وشريط التلاوة أثناء الاستماع.") {
            ToggleRow(symbol: "book.pages", title: "قلب الصفحة مع التلاوة",
                      body_: "أوقفه لتتصفح صفحات أخرى والتلاوة مستمرة؛ تبقى الآية مظلّلة في صفحتها.", isOn: $rec.followPage)
            Text("ينطوي شريط التلاوة بعد ثوانٍ إلى زر صغير على حافة الشاشة؛ «معتم» يُبقيه ظاهراً تماماً.")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            ChoiceRow(label: "وضوح زر التلاوة المطويّ", options: SettingChoices.opacity, selection: $rec.handleOpacity)
        }

        SettingsPanel(symbol: "antenna.radiowaves.left.and.right", title: "بيانات الجوال",
                      body_: "التلاوة نحو ميغابايت في الدقيقة. ما سُمع أو نُزِّل لا يُحمَّل مرة أخرى.") {
            ChoiceRow(label: "عند الاتصال ببيانات الجوال", options: MobileDataPolicy.allCases.map { ($0, $0.label) }, selection: $policy)
                .onChange(of: policy) { _, p in
                    MobileDataPolicy.current = p
                    downloads.policyChanged()
                }
        }

        if let r {
            SettingsPanel(symbol: "arrow.down.circle", title: "التنزيل للاستماع دون اتصال", body_: "بصوت \(r.name)") {
                let page = model.currentPage
                if let first = model.data?.markers(onPage: page).first {
                    ActionRow(symbol: "arrow.down", title: "تنزيل سورة \(first.surahNameAr)", body_: "") {
                        downloads.download(r, surahs: [first.surahNumber])
                    }
                    let juz = first.juz
                    ActionRow(symbol: "square.stack", title: "تنزيل الجزء \(Arabic.digits(juz))",
                              body_: "يشمل السور التي فيه كاملة، فالتلاوة ملف لكل سورة.") {
                        downloads.download(r, surahs: surahs(inJuz: juz))
                    }
                }
                ActionRow(symbol: "books.vertical", title: "تنزيل المصحف كاملاً", body_: "") { confirmMushaf = true }
                ActionRow(symbol: "checklist", title: "اختيار سور للتنزيل", body_: "") { showSurahPicker = true }
                if downloads.waitingForNetwork {
                    Label(MobileDataPolicy.current == .allow ? "التنزيلات تنتظر الاتصال بالإنترنت."
                          : "التنزيلات تنتظر الاتصال بشبكة لاسلكية. يمكنك السماح ببيانات الجوال أعلاه.", systemImage: "icloud.slash")
                        .font(AppFont.bodySmall).foregroundStyle(colors.error)
                }
            }
            .alert("تنزيل المصحف كاملاً", isPresented: $confirmMushaf) {
                Button("تنزيل") { downloads.download(r, surahs: Array(1...114)) }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("ستُنزَّل ١١٤ سورة بصوت \(r.name). قد يتجاوز الحجم غيغابايتاً واحداً، فيُفضّل التنزيل عبر شبكة لاسلكية.")
            }
            .sheet(isPresented: $showSurahPicker) {
                SurahDownloadPicker(model: model, reciter: r).sheetChrome(palette: model.store.palette)
            }
        }

        storagePanel
    }

    private func surahs(inJuz juz: Int) -> [Int] {
        guard let data = model.data, let first = data.juzs.first(where: { $0.number == juz })?.firstPage else { return [] }
        let end = data.juzs.first { $0.number == juz + 1 }?.firstPage ?? QuranData.pageCount + 1
        return Array(Set((first..<end).flatMap { data.markers(onPage: $0).map(\.surahNumber) })).sorted()
    }

    private var storagePanel: some View {
        MushafPanel {
            MushafSectionHeader(symbol: "internaldrive", title: "على الجهاز: \(ByteSize.format(downloads.totalBytes))")
            if downloads.items.isEmpty {
                Text("لا توجد تنزيلات بعد.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.top, 8)
            }
            ForEach(downloads.byReciter, id: \.reciterId) { group in
                let name = rec.reciterNames[group.reciterId] ?? "القارئ \(Arabic.digits(group.reciterId))"
                let done = group.items.filter { $0.status == .done }
                let size = done.map(downloads.size).reduce(0, +)
                MushafDivider(padding: 6)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(AppFont.ui(14, .semibold))
                        Text((done.count == group.items.count ? "اكتمل تنزيل \(ArabicText.surahs(group.items.count))"
                              : "اكتمل \(Arabic.digits(done.count)) من \(ArabicText.surahs(group.items.count))") + " • \(ByteSize.format(size))")
                            .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                    Spacer()
                    Button(openReciters.contains(group.reciterId) ? "إخفاء السور" : "عرض السور") {
                        if openReciters.contains(group.reciterId) { openReciters.remove(group.reciterId) } else { openReciters.insert(group.reciterId) }
                    }
                    .font(AppFont.ui(12, .medium))
                    Button { confirmDeleteReciter = group.reciterId } label: { Image(systemName: "trash").foregroundStyle(colors.error) }
                        .accessibilityLabel("حذف التنزيلات")
                }
                if openReciters.contains(group.reciterId) {
                    ForEach(group.items) { item in downloadRow(item) }
                }
            }
        }
        .alert("حذف التنزيلات", isPresented: Binding(get: { confirmDeleteReciter != nil }, set: { if !$0 { confirmDeleteReciter = nil } })) {
            Button("حذف", role: .destructive) { if let id = confirmDeleteReciter { downloads.removeReciter(id) } }
            Button("إلغاء", role: .cancel) {}
        } message: {
            let id = confirmDeleteReciter ?? 0
            Text("تُحذف كل السور المنزّلة بصوت \(rec.reciterNames[id] ?? "هذا القارئ") من الجهاز.")
        }
        .alert("حذف السورة؟", isPresented: Binding(get: { confirmDeleteItem != nil }, set: { if !$0 { confirmDeleteItem = nil } }),
               presenting: confirmDeleteItem) { item in
            Button("حذف", role: .destructive) { downloads.remove(item) }
            Button("إلغاء", role: .cancel) {}
        } message: { item in
            Text("تُحذف سورة \(model.data?.surahName(item.surah) ?? "") بصوت \(rec.reciterNames[item.reciterId] ?? "هذا القارئ") من الجهاز، ويمكنك تنزيلها مرة أخرى.")
        }
    }

    private func downloadRow(_ item: RecitationDownloads.Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("سورة \(model.data?.surahName(item.surah) ?? "")").font(AppFont.bodyMedium)
                Spacer()
                switch item.status {
                case .done: Text("منزّلة • \(ByteSize.format(downloads.size(item)))").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                case .downloading:
                    Text(item.percent >= 0 ? "جارٍ التنزيل \(Arabic.percent(item.percent))" : "جارٍ التنزيل").font(AppFont.bodySmall)
                case .queued: Text("في الانتظار").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                case .failed:
                    Text("تعذّر التنزيل").font(AppFont.bodySmall).foregroundStyle(colors.error)
                    Button("إعادة التنزيل") { downloads.retry(item) }.font(AppFont.ui(12))
                }
                // A finished download is the reader's file, so removing it asks first; one still on
                // its way is only cancelled.
                Button { if item.status == .done { confirmDeleteItem = item } else { downloads.remove(item) } } label: {
                    Image(systemName: "xmark.circle").foregroundStyle(colors.onSurfaceVariant)
                }
                .accessibilityLabel(item.status == .done ? "حذف السورة" : "إلغاء التنزيل")
            }
            if item.status == .downloading, item.percent >= 0 {
                ProgressView(value: Double(item.percent), total: 100).tint(colors.primary)
            }
        }
        .padding(.leading, 8).padding(.vertical, 2)
    }
}

/// «اختيار سور للتنزيل»: pick several surahs at once.
struct SurahDownloadPicker: View {
    let model: ReaderModel
    let reciter: Reciter
    @State private var query = ""
    @State private var picked: Set<Int> = []
    @State private var downloads = RecitationDownloads.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appColors) private var colors

    private var surahs: [SurahEntry] {
        let all = model.data?.surahs ?? []
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        if let n = Arabic.parseInt(q) { return all.filter { $0.number == n } }
        let f = ArabicText.normalize(q)
        return all.filter { ArabicText.normalize($0.nameAr).contains(f) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(surahs) { s in
                        let item = downloads.items["\(reciter.id):\(s.number)"]
                        Button {
                            guard item == nil || item?.status == .failed else { return }
                            if picked.contains(s.number) { picked.remove(s.number) } else { picked.insert(s.number) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(Arabic.digits(s.number)). سورة \(s.nameAr)").foregroundStyle(colors.onSurface)
                                    Text(item?.status == .done ? "منزّلة • \(ByteSize.format(downloads.size(item!)))" : ArabicText.ayahs(s.ayahCount))
                                        .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                                }
                                Spacer()
                                if item?.status == .done {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(colors.primary)
                                } else if item?.status == .downloading || item?.status == .queued {
                                    Image(systemName: "arrow.down.circle").foregroundStyle(colors.primary)
                                } else {
                                    Image(systemName: picked.contains(s.number) ? "checkmark.square.fill" : "square").foregroundStyle(colors.primary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("بصوت \(reciter.name). ما نُزِّل من قبل مُعلَّم ولا يُنزَّل مرة أخرى.")
                }
            }
            .searchable(text: $query, prompt: "ابحث باسم السورة أو رقمها")
            .navigationTitle("اختيار سور للتنزيل")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    HStack {
                        Button(query.isEmpty ? "تحديد الكل" : "تحديد النتائج") {
                            picked.formUnion(surahs.map(\.number).filter { downloads.items["\(reciter.id):\($0)"] == nil })
                        }
                        Button("إلغاء التحديد") { picked.removeAll() }
                        Spacer()
                        Button(picked.isEmpty ? "اختر سوراً للتنزيل" : "تنزيل \(ArabicText.surahs(picked.count))") {
                            downloads.download(reciter, surahs: picked.sorted())
                            dismiss()
                        }
                        .disabled(picked.isEmpty)
                        .bold()
                    }
                }
            }
        }
    }
}
