import SwiftUI

/// What the note editor is writing on.
struct NoteTarget: Identifiable, Hashable {
    let surah: Int
    let ayah: Int
    let surahName: String
    let quote: String?
    var id: String { "\(surah):\(ayah)" }

    var placeTitle: String {
        ayah == 0 ? "سورة \(surahName)" : "الآية \(Arabic.digits(ayah)) من سورة \(surahName)"
    }

    var editorTitle: String {
        ayah == 0 ? "ملاحظة على سورة \(surahName)" : "ملاحظة على الآية \(Arabic.digits(ayah)) من سورة \(surahName)"
    }
}

/// Note editor (spec 02 §8). Dismissing by swipe saves when the text changed; «إلغاء» discards.
struct NoteEditor: View {
    let target: NoteTarget
    let store: NotesStore
    let onClose: () -> Void

    @Environment(\.appColors) private var colors
    @State private var text = ""
    @State private var original = ""
    @State private var confirmDelete = false
    @State private var discarded = false
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var scenePhase

    private var existing: Note? { store.note(surah: target.surah, ayah: target.ayah) }

    private func saveIfChanged() {
        guard !discarded, NotesStore.clean(text) != NotesStore.clean(original) else { return }
        store.save(surah: target.surah, ayah: target.ayah, text: text)
        original = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("إلغاء") { discarded = true; onClose() }
                Spacer()
                Text(target.editorTitle).font(AppFont.ui(15, .semibold)).lineLimit(1)
                Spacer()
                Button("حفظ") {
                    store.save(surah: target.surah, ayah: target.ayah, text: text)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    discarded = true
                    onClose()
                }
                    .font(AppFont.ui(15, .semibold))
            }
            if let quote = target.quote, !quote.isEmpty {
                Text(quote.trimmingCharacters(in: .whitespaces))
                    .font(AppFont.reading(18)).foregroundStyle(colors.primary)
                    .multilineTextAlignment(.center).lineLimit(3).frame(maxWidth: .infinity)
            }
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("اكتب ملاحظتك أو تأملك هنا").foregroundStyle(colors.onSurfaceVariant).padding(.top, 8).padding(.leading, 5)
                }
                TextEditor(text: $text)
                    .font(AppFont.reading(17))
                    .foregroundStyle(colors.onSurface)
                    .arabicInput()
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .onChange(of: text) { _, v in if v.count > Note.maxText { text = String(v.prefix(Note.maxText)) } }
            }
            .padding(8)
            .frame(minHeight: 160)
            .background(colors.surfaceVariant.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            if let existing {
                HStack {
                    Text("آخر تعديل \(NotesStore.relativeTime(existing.updatedAt))")
                        .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    Spacer()
                    Button("حذف", role: .destructive) { confirmDelete = true }.foregroundStyle(colors.error)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(colors.surface.ignoresSafeArea())
        .onAppear {
            text = existing?.text ?? ""
            original = text
            if existing == nil { focused = true }
        }
        .onDisappear(perform: saveIfChanged)
        // iOS may end the app while it is in the background; keep what was typed.
        .onChange(of: scenePhase) { _, phase in if phase != .active { saveIfChanged() } }
        .alert("حذف الملاحظة؟", isPresented: $confirmDelete) {
            Button("حذف", role: .destructive) {
                store.delete(surah: target.surah, ayah: target.ayah)
                discarded = true
                onClose()
            }
            Button("إبقاء", role: .cancel) {}
        } message: {
            Text("ستُحذف الملاحظة على \(target.placeTitle) ولا يمكن استرجاعها إلا من نسخة احتياطية.")
        }
    }
}

/// «ملاحظاتي»: every note, searchable, in mushaf order or newest first.
struct NotesScreen: View {
    let model: ReaderModel
    @Environment(\.appColors) private var colors
    @State private var query = ""
    @State private var newestFirst = false

    private var store: NotesStore { model.notes }

    var body: some View {
        OverlayScreen(title: "ملاحظاتي", subtitle: "\(Arabic.digits(store.notes.count)) ملاحظة", onBack: model.close) {
            if store.notes.isEmpty {
                VStack {
                    Spacer()
                    Text("لم تكتب ملاحظة بعد.\nاضغط مطولًا على آية، ثم «ملاحظة» لتكتب على الآية أو على سورتها.")
                        .multilineTextAlignment(.center).foregroundStyle(colors.onSurfaceVariant).padding(24)
                    Spacer()
                }
            } else {
                VStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(colors.onSurfaceVariant)
                        TextField("ابحث في ملاحظاتك", text: $query)
                            .foregroundStyle(colors.onSurface)
                            .arabicInput()
                    }
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(colors.surfaceVariant, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 12).padding(.top, 10)
                    HStack(spacing: 8) {
                        chip("ترتيب المصحف", on: !newestFirst) { newestFirst = false }
                        chip("الأحدث", on: newestFirst) { newestFirst = true }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    list
                }
            }
        }
    }

    private var filtered: [Note] {
        let needle = ArabicText.normalize(ArabicText.ktTrim(query)).lowercased()
        let base = needle.isEmpty ? store.sorted : store.sorted.filter {
            ArabicText.normalize($0.text).lowercased().contains(needle)
                || ArabicText.normalize(model.data?.surahName($0.surah) ?? "").contains(needle)
        }
        return newestFirst ? base.sorted { $0.updatedAt > $1.updatedAt } : base
    }

    @ViewBuilder
    private var list: some View {
        let notes = filtered
        if notes.isEmpty {
            Spacer()
            Text("لا توجد ملاحظة تطابق البحث.").foregroundStyle(colors.onSurfaceVariant)
            Spacer()
        } else {
            List {
                if newestFirst {
                    ForEach(notes) { row($0, place: target(for: $0).placeTitle) }
                } else {
                    ForEach(Dictionary(grouping: notes, by: \.surah).keys.sorted(), id: \.self) { surah in
                        Section {
                            ForEach(notes.filter { $0.surah == surah }) { n in
                                row(n, place: n.ayah == 0 ? "على السورة كاملة" : "الآية \(Arabic.digits(n.ayah))")
                            }
                        } header: {
                            Text("سورة \(model.data?.surahName(surah) ?? "")").font(AppFont.ui(14, .semibold)).foregroundStyle(colors.primary)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func target(for n: Note) -> NoteTarget {
        NoteTarget(surah: n.surah, ayah: n.ayah, surahName: model.data?.surahName(n.surah) ?? "",
                   quote: model.data?.marker(surah: n.surah, ayah: n.ayah)?.textUthmani)
    }

    private func row(_ n: Note, place: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(place).font(AppFont.ui(14, .semibold)).foregroundStyle(colors.onSurface)
                    Spacer()
                    Text(NotesStore.relativeTime(n.updatedAt)).font(AppFont.labelSmall).foregroundStyle(colors.onSurfaceVariant)
                }
                Text(n.text).font(AppFont.reading(15)).foregroundStyle(colors.onSurface).lineLimit(3)
            }
            Button { model.noteTarget = target(for: n) } label: {
                Image(systemName: "pencil").foregroundStyle(colors.primary).frame(width: 36, height: 36)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("تعديل الملاحظة")
        }
        .contentShape(Rectangle())
        .onTapGesture {
            let page = n.ayah > 0 ? model.data?.marker(surah: n.surah, ayah: n.ayah)?.page : model.data?.surah(n.surah)?.firstPage
            model.close()
            if n.ayah > 0, let m = model.data?.marker(surah: n.surah, ayah: n.ayah) { model.jumpAndFlash(m) } else if let page { model.jump(to: page) }
        }
        .listRowBackground(Color.clear)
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
