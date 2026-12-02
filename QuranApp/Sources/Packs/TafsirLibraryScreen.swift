import SwiftUI

/// «مكتبة التفاسير»: download, update and delete the optional books (spec 02 §7.5).
struct TafsirLibraryScreen: View {
    let onBack: () -> Void
    @State private var store = PackStore.shared
    @State private var askCellular: CatalogPack?
    @State private var confirmDelete: String?
    @Environment(\.appColors) private var colors

    var body: some View {
        OverlayScreen(title: "مكتبة التفاسير", onBack: onBack) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("كتب تُنزَّل مرة واحدة ثم تُقرأ دون اتصال من قائمة «المصادر» في نافذة التفسير. لا يُنزَّل شيء إلا حين تطلبه.")
                        .font(AppFont.bodyMedium).foregroundStyle(colors.onSurfaceVariant)
                    if store.offline && !store.catalog.isEmpty {
                        Text("لا اتصال الآن، فهذه القائمة من آخر مرة. يحتاج التنزيل إلى اتصال.")
                            .font(AppFont.bodySmall).foregroundStyle(colors.error)
                    }
                    if store.entryIds.isEmpty {
                        if store.loadingCatalog {
                            ProgressView().frame(maxWidth: .infinity).padding(40)
                        } else {
                            Text("تعذر جلب قائمة الكتب. تحقق من الاتصال ثم افتح المكتبة مرة أخرى.")
                                .foregroundStyle(colors.onSurfaceVariant).frame(maxWidth: .infinity).padding(40)
                        }
                    }
                    ForEach(store.entryIds, id: \.self) { id in entry(id) }
                    Text("تُنزَّل الكتب من مستودع التطبيق على GitHub، ونصوصها من قاعدة بيانات مركز تفسير للدراسات القرآنية. لا يرسل التطبيق عنك شيئاً، لكن خادم التنزيل يرى عنوان اتصالك كما يراه أي موقع.")
                        .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                }
                .padding(16)
            }
        }
        .task { await store.fetchCatalog() }
        .alert("التنزيل ببيانات الجوال؟", isPresented: Binding(get: { askCellular != nil }, set: { if !$0 { askCellular = nil } }),
               presenting: askCellular) { pack in
            Button("نزّل الآن") { store.download(pack, allowExpensive: true) }
            Button("انتظر الواي فاي") { store.download(pack, allowExpensive: false) }
            Button("إلغاء", role: .cancel) {}
        } message: { pack in
            Text("أنت متصل ببيانات الجوال، وحجم \(pack.title) \(ByteSize.format(pack.compressedBytes)). يمكنك تنزيله الآن، أو تركه في الانتظار حتى تتصل بشبكة واي فاي.")
        }
        .alert(confirmTitle, isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("حذف", role: .destructive) { if let id = confirmDelete { store.delete(id) } }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("سيُحذف من الجهاز، ويمكنك تنزيله مرة أخرى متى شئت.")
        }
    }

    private var confirmTitle: String {
        let id = confirmDelete ?? ""
        return "حذف \(store.installed[id]?.title ?? store.catalogEntry(id)?.title ?? "")؟"
    }

    private func start(_ pack: CatalogPack) {
        let policy = MobileDataPolicy.current.rawValue
        if store.isExpensiveNetwork {
            switch policy {
            case "allow": store.download(pack, allowExpensive: true)
            case "wifi": store.download(pack, allowExpensive: false)
            default: askCellular = pack
            }
        } else {
            store.download(pack, allowExpensive: policy != "wifi")
        }
    }

    private func entry(_ id: String) -> some View {
        let cat = store.catalogEntry(id)
        let inst = store.installed[id]
        let title = inst?.title ?? cat?.title ?? id
        let subtitle = [inst?.work ?? cat?.work ?? "", inst?.author ?? cat?.author ?? ""]
            .filter { !$0.isEmpty && $0 != title }.joined(separator: " — ")
        return MushafPanel {
            HStack(alignment: .top, spacing: 12) {
                MushafIconBadge(symbol: "book.closed")
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.ui(16, .semibold)).foregroundStyle(colors.onSurface)
                    if !subtitle.isEmpty { Text(subtitle).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant) }
                    if let cat {
                        Text("التنزيل \(ByteSize.format(cat.compressedBytes)) • على الجهاز \(ByteSize.format(inst?.bytes ?? cat.installedBytes))")
                            .font(AppFont.labelMedium).foregroundStyle(colors.onSurfaceVariant).padding(.top, 2)
                    }
                }
            }
            Spacer().frame(height: 12)
            stateView(id: id, cat: cat, inst: inst)
        }
    }

    @ViewBuilder
    private func stateView(id: String, cat: CatalogPack?, inst: InstalledPack?) -> some View {
        switch store.states[id] {
        case .downloading(let done, let total):
            ProgressView(value: Double(done), total: Double(max(total, 1))).tint(colors.primary)
            HStack {
                Text("\(ByteSize.format(done)) من \(ByteSize.format(total))").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                Spacer()
                Button("إلغاء") { store.cancel(id) }
            }
        case .verifying:
            ProgressView().tint(colors.primary).frame(maxWidth: .infinity)
            Text("يتحقق من الملف ويجهّزه…").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
        case .queued(let wifi, let failed):
            HStack {
                Text(wifi ? "بانتظار شبكة واي فاي" : failed > 0 ? "تعذّر الاتصال، ستُعاد المحاولة تلقائيًا…" : "في الانتظار…")
                    .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                Spacer()
                Button("إلغاء") { store.cancel(id) }
            }
        case .failed(let error):
            Text(error == .space ? "لا توجد مساحة كافية على الجهاز." : error == .corrupt ? "وصل الملف تالفاً، فلم يُحفظ." : "تعذر التنزيل. تحقق من الاتصال ثم أعد المحاولة.")
                .font(AppFont.bodySmall).foregroundStyle(colors.error)
            if let cat { TonalButton(title: "إعادة المحاولة", symbol: "arrow.clockwise") { start(cat) } }
            if inst != nil {
                TonalButton(title: "حذف", symbol: "trash", tint: colors.error) { confirmDelete = id }
            }
        case nil:
            if let inst {
                let newer = cat.map { $0.version > inst.version && !$0.needsNewerApp } ?? false
                Text(newer ? "تتوفر نسخة أحدث منه." : "منزّل على الجهاز.")
                    .font(AppFont.ui(13, newer ? .bold : .regular)).foregroundStyle(colors.onSurfaceVariant)
                HStack(spacing: 10) {
                    if newer, let cat { TonalButton(title: "تحديث", symbol: "arrow.down.circle") { start(cat) } }
                    TonalButton(title: "حذف", symbol: "trash", tint: colors.error) { confirmDelete = id }
                }
            } else if let cat {
                if cat.needsNewerApp {
                    Text("يتطلب إصداراً أحدث من التطبيق.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                } else {
                    TonalButton(title: "تنزيل", symbol: "arrow.down.circle") { start(cat) }
                }
            }
        }
    }
}
