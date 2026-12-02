import SwiftUI
import UniformTypeIdentifiers

/// The gzip backup file as a document for `.fileExporter`.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.gzip, .data] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// «النسخ الاحتياطي»: save to a file, restore from a file (spec 04 §10.1).
struct BackupScreen: View {
    let model: ReaderModel
    @State private var exportDoc: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var busy: String?
    @State private var message: (text: String, error: Bool)?
    /// Cloud results show in the cloud panel, next to the button that caused them.
    @State private var cloudMessage: (text: String, error: Bool)?
    @State private var pendingFromCloud = false
    @State private var pending: BackupSnapshot?
    @State private var takeDisplay = true
    @State private var tab = 0
    @AppStorage("last_backup_at") private var lastBackupAt: Double = 0
    @AppStorage("last_backup_name") private var lastBackupName = ""
    @Environment(\.appColors) private var colors

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmm"
        return f
    }()

    private static let shown: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    private var fileName: String { "mushaf-backup-\(Self.stamp.string(from: .now)).json.gz" }

    var body: some View {
        OverlayScreen(title: "النسخ الاحتياطي", subtitle: "في حسابك السحابي أو في ملف تختاره", onBack: model.close) {
            ScrollView {
                VStack(spacing: 16) {
                    if CloudService.available {
                        MushafSegmentedTabs(tabs: [.init(id: 0, label: "النسخ"), .init(id: 1, label: "السجل")], selection: $tab)
                    }
                    if tab == 1 {
                        CloudHistoryView(model: model)
                    } else {
                    SettingsPanel(symbol: "doc.zipper", title: "النسخ في ملف",
                                  body_: "نسخة تحمل موضع القراءة والعلامات والتقدّم والجلسات والختمات والملاحظات والإعدادات، تحفظها حيث تشاء وتسترجعها على هذا الجهاز أو غيره، ولو كان أندرويد.") {
                        VStack(spacing: 10) {
                            TonalButton(title: "حفظ نسخة إلى ملف", symbol: "square.and.arrow.down") { export() }
                            TonalButton(title: "استعادة من ملف", symbol: "square.and.arrow.up") { importing = true }
                        }
                        Text(lastBackupAt > 0 ? "آخر نسخة: \(Arabic.digits(Self.shown.string(from: Date(timeIntervalSince1970: lastBackupAt / 1000))))"
                             : "لم تُحفظ نسخة بعد")
                            .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.top, 10)
                        if let busy {
                            HStack { ProgressView(); Text(busy).font(AppFont.bodySmall) }.padding(.top, 6)
                        }
                        if let message {
                            Text(message.text).font(AppFont.bodySmall)
                                .foregroundStyle(message.error ? colors.error : colors.primary).padding(.top, 6)
                        }
                    }
                    CloudBackupSection(model: model, onRestore: { snap, _ in pendingFromCloud = true; pending = snap }, message: $cloudMessage)
                    }
                }
                .padding(16)
            }
        }
        .onChange(of: exporting) { _, open in if !open { busy = nil } }
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .gzip, defaultFilename: fileName) { result in
            busy = nil
            if case .failure(let e) = result, (e as? CocoaError)?.code == .userCancelled { return }
            switch result {
            case .success(let url):
                lastBackupAt = Double(ReaderModel.nowMs)
                lastBackupName = url.lastPathComponent
                message = ("حُفظت النسخة في «\(url.lastPathComponent)».", false)
            case .failure:
                message = ("تعذر حفظ النسخة في الموقع المحدد. اختر موقعاً آخر ثم أعد المحاولة.", true)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.gzip, .data, .item]) { result in
            guard case .success(let url) = result else { return }
            read(url)
        }
        .alert("استعادة هذه النسخة؟", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("استعادة مع إعدادات العرض") { restore(display: true) }
            Button("استعادة دون إعدادات العرض") { restore(display: false) }
            Button("إلغاء", role: .cancel) { pendingFromCloud = false }
        } message: {
            if let p = pending {
                Text("نسخة \(Arabic.digits(Self.shown.string(from: Date(timeIntervalSince1970: Double(p.createdAt) / 1000)))) (\(p.deviceName)).\n\nتُضاف جلسات القراءة والختمات إلى ما على هذا الجهاز دون حذف شيء، وتنتقل إلى موضع القراءة والعلامات المحفوظة في النسخة.\n\nإعدادات العرض: الألوان وأزرار الشريط وطريقة عرض الصفحة.")
            }
        }
    }

    private func export() {
        message = nil
        busy = "جارٍ ضغط البيانات وحفظها…"
        do {
            exportDoc = BackupDocument(data: try model.makeBackup())
            exporting = true
        } catch {
            busy = nil
            message = ((error as? BackupError)?.message ?? "تعذر إكمال العملية. أعد المحاولة باختيار الملف مرة أخرى.", true)
        }
    }

    private func read(_ url: URL) {
        message = nil
        busy = "جارٍ التحقق من الملف واستعادته…"
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        defer { busy = nil }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            message = ("تعذر فتح الملف المحدد للقراءة.", true)
            return
        }
        guard size <= BackupCodec.maxCompressed else {
            message = ("حجم الملف المحدد أكبر من الحد الآمن للنسخ الاحتياطي.", true)
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            message = ("تعذر قراءة الملف المحدد. تأكد أنه ملف نسخة احتياطية من هذا التطبيق.", true)
            return
        }
        do {
            pendingFromCloud = false
            pending = try model.readBackup(data)
        } catch {
            message = ((error as? BackupError)?.message ?? BackupError.unreadable.message, true)
        }
    }

    private func restore(display: Bool) {
        guard let p = pending else { return }
        pending = nil
        guard model.restore(p, takeDisplaySettings: display) else {
            let failed: (String, Bool) = ("تعذّر حفظ النسخة المستعادة على الجهاز. بياناتك الحالية لم تُحذف؛ حاول مرة أخرى.", true)
            if pendingFromCloud { cloudMessage = failed } else { message = failed }
            pendingFromCloud = false
            return
        }
        let done: (String, Bool) = ("اكتملت الاستعادة من نسخة \(Arabic.digits(Self.shown.string(from: Date(timeIntervalSince1970: Double(p.createdAt) / 1000)))) (\(p.deviceName)).", false)
        if pendingFromCloud { cloudMessage = done } else { message = done }
        pendingFromCloud = false
    }
}
