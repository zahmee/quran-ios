import SwiftUI

/// «العلامات المرجعية»: name, show/hide, go to or clear each of the four slots (spec 04 §5).
struct BookmarkManager: View {
    let model: ReaderModel
    @State private var names: [String] = []
    @State private var hidden: Set<Int> = []
    @Environment(\.appColors) private var colors
    @Environment(\.dismiss) private var dismiss

    private var store: ReadingStore { model.store }

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.bookmarks) { slot in
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: slot.verseKey == nil ? "bookmark" : "bookmark.fill")
                                .foregroundStyle(Brand.bookmarkSlots[slot.index])
                            TextField("العلامة \(BookmarkSlot.colorNames[slot.index])", text: binding(slot.index))
                                .font(AppFont.ui(15, .semibold))
                                .arabicInput()
                        }
                        Text(place(slot)).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                        if slot.index == 0 {
                            Text("تظهر دائمًا، فالإحصاءات والمزامنة تتبعها").font(AppFont.bodySmall).foregroundStyle(colors.primary)
                        } else {
                            Toggle("إظهار في القوائم والصفحة", isOn: Binding(
                                get: { !hidden.contains(slot.index) },
                                set: { if $0 { hidden.remove(slot.index) } else { hidden.insert(slot.index) } }
                            ))
                            .tint(colors.primary)
                        }
                        if let key = slot.verseKey {
                            HStack {
                                Button("انتقال") {
                                    if let m = model.data?.byKey[key] { model.jump(to: m.page) }
                                    dismiss()
                                }
                                .buttonStyle(.borderless)
                                Spacer()
                                Button("إزالة", role: .destructive) { store.bookmarks[slot.index].verseKey = nil }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .navigationTitle("العلامات المرجعية")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
        }
        .onAppear {
            names = store.bookmarks.map { $0.name ?? "" }
            hidden = store.hiddenBookmarks
        }
        .onDisappear {
            for (i, n) in names.enumerated() { store.renameBookmark(slot: i, to: n) }
            store.hiddenBookmarks = hidden.filter { (1...3).contains($0) }
        }
    }

    private func binding(_ i: Int) -> Binding<String> {
        Binding(get: { names.indices.contains(i) ? names[i] : "" },
                set: { if names.indices.contains(i) { names[i] = String($0.prefix(20)) } })
    }

    private func place(_ slot: BookmarkSlot) -> String {
        guard let key = slot.verseKey, let m = model.data?.byKey[key] else { return "غير مستخدمة" }
        return "\(m.surahNameAr) \(Arabic.digits(m.ayahNumber)) · ص \(Arabic.digits(m.page))"
    }
}

/// Danger panel «سجل القراءة» with its typed confirmation (spec 01 §13 tab 4).
struct ClearHistoryPanel: View {
    let model: ReaderModel
    @State private var confirming = false
    @Environment(\.appColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "trash").foregroundStyle(colors.error)
                    .frame(width: 42, height: 42).background(colors.error.opacity(0.1), in: Circle())
                Text("سجل القراءة").font(AppFont.ui(16, .semibold))
            }
            Text("سجل الجلسات محفوظ دائماً. المسح نهائي ويتطلب تأكيداً بكتابة كلمة «مسح». سجل الختمات لا يتأثر.")
                .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
            TonalButton(title: "مسح سجل القراءة", tint: colors.error) { confirming = true }
        }
        .padding(18)
        .background(colors.errorContainer.opacity(0.28), in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(colors.error.opacity(0.16)))
        .sheet(isPresented: $confirming) {
            TypedConfirmSheet(
                title: "مسح سجل القراءة",
                message: "سيُحذف سجل الجلسات وتقدّم الختمة الحالية نهائياً. لا يمكن التراجع. سجل الختمات المحفوظة لن يتأثر.\n\nللتأكيد، اكتب كلمة «مسح» في الحقل:",
                placeholder: "مسح", actionTitle: "مسح نهائي",
                accepts: { $0.trimmingCharacters(in: .whitespaces) == "مسح" }
            ) { _ in
                model.clearAllStats()
                model.showToast("مُسح سجل القراءة")
            }
            .environment(\.appColors, colors)
            .environment(\.layoutDirection, .rightToLeft)
        }
    }
}
