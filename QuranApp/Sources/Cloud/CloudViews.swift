import SwiftUI

/// «النسخ السحابي»: the account form, or the signed-in account with its backups (spec 04 §10.5).
struct CloudBackupSection: View {
    let model: ReaderModel
    /// Hands a downloaded backup to the screen's restore dialog.
    let onRestore: (BackupSnapshot, Bool) -> Void
    @Binding var message: (text: String, error: Bool)?

    @State private var creating = false
    @State private var name = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var busy: String?
    @State private var toDelete: CloudBackupInfo?
    @State private var deletingAccount = false
    @Environment(\.appColors) private var colors

    private var cloud: CloudService { model.cloud }

    var body: some View {
        SettingsPanel(symbol: "icloud", title: cloud.username == nil ? "النسخ السحابي" : "النسخ في حسابك",
                      body_: "انتقل بين جوالك وجهازك اللوحي باسم وكلمة مرور.") {
            VStack(alignment: .leading, spacing: 12) {
                if !CloudService.available {
                    Text(CloudError.unavailable.message).font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                } else if let user = cloud.username {
                    signedIn(user)
                } else {
                    form
                }
                if let busy {
                    HStack { ProgressView(); Text(busy).font(AppFont.bodySmall) }
                }
                if let message {
                    Text(message.text).font(AppFont.bodySmall)
                        .foregroundStyle(message.error ? colors.error : colors.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task(id: cloud.username) { if cloud.username != nil { await run("جارٍ تحميل النسخ…", quiet: true) { _ = try await cloud.list(); return nil } } }
        .alert("حذف هذه النسخة؟", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
            Button("حذف", role: .destructive) {
                if let b = toDelete {
                    Task { await run("جارٍ حذف النسخة…") { try await cloud.delete(b); return "حُذفت النسخة من حسابك." } }
                }
            }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("تُحذف من حسابك نهائياً ولا يمكن استرجاعها. بياناتك على هذا الجهاز لا تتأثر.")
        }
        .sheet(isPresented: $deletingAccount) {
            TypedConfirmSheet(
                title: "حذف الحساب نهائياً؟",
                message: "يُحذف حسابك وكل نسخه من الخادم ولا يمكن التراجع. بياناتك على هذا الجهاز لا تتأثر.",
                placeholder: "كلمة المرور للتأكيد", secure: true, actionTitle: "حذف نهائي",
                accepts: { !$0.isEmpty }
            ) { pw in
                Task {
                    await run("جارٍ حذف الحساب…") {
                        try await cloud.deleteAccount(password: pw)
                        return "حُذف حسابك وجميع نسخه من الخادم. بياناتك على هذا الجهاز باقية كما هي."
                    }
                }
            }
            .environment(\.appColors, colors)
            .environment(\.layoutDirection, .rightToLeft)
        }
    }

    // MARK: Signed out

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $creating) {
                Text("لدي حساب").tag(false)
                Text("حساب جديد").tag(true)
            }
            .pickerStyle(.segmented)
            field("الاسم", text: $name, secure: false)
            field("كلمة المرور", text: $password, secure: true)
            if creating {
                field("تأكيد كلمة المرور", text: $confirm, secure: true)
                if !confirm.isEmpty && confirm != password {
                    Text("الكلمتان غير متطابقتين.").font(AppFont.bodySmall).foregroundStyle(colors.error)
                }
                Text("لا نطلب بريداً ولا رقم جوال، لذلك لا يمكن استعادة كلمة المرور إن نُسيت. اكتبها في مكان آمن.")
                    .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TonalButton(title: creating ? "إنشاء الحساب" : "دخول", symbol: creating ? "person.badge.plus" : "person.crop.circle") {
                submit()
            }
            .disabled(busy != nil || (creating && confirm != password))
        }
    }

    private func field(_ label: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure { SecureField(label, text: text) } else { TextField(label, text: text) }
        }
        .arabicInput()
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .textContentType(secure ? (creating ? .newPassword : .password) : .username)
        .padding(.horizontal, 12).frame(minHeight: 46)
        .background(colors.surfaceVariant.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
    }

    private func submit() {
        let n = name, pw = password
        if creating {
            Task {
                await run("جارٍ إنشاء الحساب وحفظ أول نسخة…") {
                    let display = try await cloud.signUp(name: n, password: pw)
                    clearForm()
                    return "أُنشئ حسابك «\(display)» وحُفظت أول نسخة. احفظ كلمة المرور جيداً."
                }
            }
        } else {
            Task {
                await run("جارٍ تسجيل الدخول…") {
                    let display = try await cloud.signIn(name: n, password: pw)
                    clearForm()
                    return cloud.backups.isEmpty ? "مرحباً \(display). لا توجد نسخ في حسابك بعد."
                        : "مرحباً \(display). اختر نسخة لاستعادتها على هذا الجهاز."
                }
            }
        }
    }

    private func clearForm() {
        name = ""
        password = ""
        confirm = ""
    }

    // MARK: Signed in

    @ViewBuilder
    private func signedIn(_ user: String) -> some View {
        HStack {
            Label("مسجّل باسم «\(user)»", systemImage: "person.crop.circle.fill").font(AppFont.ui(15, .semibold))
            Spacer()
            Button("خروج") {
                cloud.signOut()
                message = nil
            }
        }
        ToggleRow(symbol: "clock.arrow.circlepath", title: "نسخ تلقائي يومي",
                  body_: "مرة في اليوم عند توفر الإنترنت، ويُتخطى اليوم الذي لا جديد فيه.",
                  isOn: Binding(get: { cloud.autoBackup }, set: { cloud.autoBackup = $0 }))
        TonalButton(title: "نسخ إلى السحابة الآن", symbol: "icloud.and.arrow.up") {
            Task {
                await run("جارٍ رفع النسخة…") {
                    try await cloud.upload(auto: false)
                    cloud.health.recordSuccess(.backup, now: ReaderModel.nowMs)
                    cloud.refreshProblems()
                    return "حُفظت نسخة جديدة في حسابك."
                }
            }
        }
        .disabled(busy != nil)
        if cloud.backups.isEmpty {
            Text("لا توجد نسخ في حسابك بعد.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
        } else {
            let newest = CloudBackupRetention.newest(cloud.backups)?.id
            ForEach(cloud.backups) { b in backupRow(b, newest: b.id == newest) }
        }
        HStack {
            Button("تحديث القائمة") { Task { await run("جارٍ تحميل النسخ…") { _ = try await cloud.list(); return nil } } }
            Spacer()
        }
        .font(AppFont.ui(14, .semibold))
        Text("تُحفظ نسخ آخر ٧ أيام وتُحذف الأقدم تلقائياً، وتبقى أحدث نسخة من كل جهاز. ولا يمكن حذف أحدث نسخة في حسابك.")
            .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
        Button(role: .destructive) { deletingAccount = true } label: {
            Label("حذف الحساب ونسخه", systemImage: "trash").font(AppFont.ui(14, .semibold))
        }
        .padding(.top, 4)
    }

    private func backupRow(_ b: CloudBackupInfo, newest: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(CloudText.date(b.createdAt)).font(AppFont.ui(15, .semibold))
                Text(b.fromThisDevice ? "\(b.deviceName) (هذا الجهاز)" : b.deviceName)
                    .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                HStack(spacing: 6) {
                    badge(b.auto ? "تلقائية" : "يدوية")
                    if newest { badge("أحدث نسخة", strong: true) }
                }
            }
            Spacer()
            Button {
                Task {
                    await run("جارٍ تنزيل النسخة ودمجها…") {
                        let snap = try await cloud.download(b)
                        onRestore(snap, b.fromThisDevice)
                        return nil
                    }
                }
            } label: { Image(systemName: "arrow.down.circle").font(.system(size: 22)) }
                .accessibilityLabel("استعادة")
            if !newest {
                Button { toDelete = b } label: { Image(systemName: "trash").font(.system(size: 18)).foregroundStyle(colors.error) }
                    .accessibilityLabel("حذف")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(colors.primary)
        .padding(12)
        .background(colors.surfaceVariant.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private func badge(_ text: String, strong: Bool = false) -> some View {
        Text(text).font(AppFont.ui(12, .semibold))
            .foregroundStyle(strong ? colors.onPrimary : colors.primary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(strong ? colors.primary : colors.primary.opacity(0.12), in: Capsule())
    }

    /// Runs one cloud action with a busy label; a non-nil result is shown as success.
    private func run(_ label: String, quiet: Bool = false, _ op: () async throws -> String?) async {
        busy = label
        if !quiet { message = nil }
        defer { busy = nil }
        do {
            if let text = try await op() { message = (text, false) }
        } catch {
            if !quiet { message = ((error as? CloudError)?.message ?? CloudError.generic.message, true) }
        }
    }
}

/// «السجل»: where each device stands, recent bookmarks and khatmas (spec 04 §11.5).
struct CloudHistoryView: View {
    let model: ReaderModel
    @Environment(\.appColors) private var colors
    private var cloud: CloudService { model.cloud }

    var body: some View {
        VStack(spacing: 16) {
            if cloud.username == nil {
                MushafPanel {
                    MushafSectionHeader(symbol: "clock.arrow.2.circlepath", title: "سجل القراءة بين أجهزتك",
                                        body_: "سجّل الدخول من تبويب «النسخ» لتظهر هنا علاماتك وختماتك ومكان وقوفك على كل جهاز.")
                }
            } else {
                syncPanel
                if let h = cloud.history {
                    devices(h)
                    marks(h)
                    khatmas(h)
                }
            }
        }
        .task(id: cloud.username) { await cloud.loadHistory() }
    }

    private var syncPanel: some View {
        SettingsPanel(symbol: "arrow.triangle.2.circlepath", title: "المزامنة بين أجهزتك",
                      body_: "تُرسل العلامة فور وضعها، وإن لم يكن هناك اتصال تُرسل تلقائياً حين يعود. وعند فتح التطبيق يُعرض عليك المكان الأحدث من جهازك الآخر دون أن يضع علامة.") {
            VStack(alignment: .leading, spacing: 10) {
                if cloud.syncing {
                    HStack { ProgressView(); Text("جارٍ المزامنة…").font(AppFont.bodySmall) }
                } else {
                    Text(cloud.lastSyncAt > 0 ? "آخر مزامنة: \(CloudText.relativeTime(cloud.lastSyncAt, now: ReaderModel.nowMs))" : "لم تتم مزامنة بعد")
                        .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                }
                if let e = cloud.syncError {
                    Text(e).font(AppFont.bodySmall).foregroundStyle(colors.error)
                }
                TonalButton(title: "مزامنة الآن", symbol: "arrow.triangle.2.circlepath") { Task { await cloud.loadHistory() } }
                    .disabled(cloud.syncing)
            }
        }
    }

    private func devices(_ h: SyncHistory) -> some View {
        MushafPanel {
            MushafSectionHeader(symbol: "ipad.and.iphone", title: "أين وقفت على أجهزتك")
            if h.devices.isEmpty {
                Text("لم يُسجَّل أي جهاز بعد.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.vertical, 8)
            }
            ForEach(h.devices) { d in
                VStack(alignment: .leading, spacing: 3) {
                    Text(d.deviceId == h.thisDeviceId ? "\(d.deviceName) (هذا الجهاز)" : d.deviceName).font(AppFont.ui(15, .semibold))
                    if d.lastPage == nil && d.bookmark == nil {
                        Text("لا شيء بعد.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                    if let b = d.bookmark { Text("العلامة: \(placeLabel(b))").font(AppFont.bodySmall) }
                    if let p = d.lastPage { Text("آخر صفحة: \(placeLabel(p))").font(AppFont.bodySmall) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        }
    }

    private func marks(_ h: SyncHistory) -> some View {
        MushafPanel {
            MushafSectionHeader(symbol: "bookmark", title: "العلامات المرجعية", body_: "آخر ٧ أيام، وتبقى أحدث علامة من كل جهاز.")
            if h.marks.isEmpty {
                Text("لم تضع علامة منذ تسجيل الدخول.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.vertical, 8)
            }
            ForEach(h.marks) { m in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(placeLabel(PlacePoint(page: m.page, verseKey: m.verseKey, at: m.at))).font(AppFont.ui(15, .semibold))
                        Text("\(m.deviceName) · \(CloudText.relativeTime(m.at, now: ReaderModel.nowMs))")
                            .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if let marker = model.data?.byKey[m.verseKey] {
                        model.closeAll()
                        model.jumpAndFlash(marker)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func khatmas(_ h: SyncHistory) -> some View {
        MushafPanel {
            MushafSectionHeader(symbol: "checkmark.seal", title: "الختمات المكتملة")
            if h.khatmas.isEmpty {
                Text("لا ختمات مكتملة في حسابك بعد.").font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant).padding(.vertical, 8)
            }
            ForEach(h.khatmas, id: \.id) { k in
                VStack(alignment: .leading, spacing: 2) {
                    Text("ختمة \(String(CloudText.date(k.completedAt).prefix(10)))").font(AppFont.ui(15, .semibold))
                    Text("في \(CloudText.arabicCount(max(k.durationDays, 1), one: "يوم", two: "يومين", few: "أيام")) · \(k.deviceName)")
                        .font(AppFont.bodySmall).foregroundStyle(colors.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }
        }
    }

    private func placeLabel(_ p: PlacePoint) -> String { CloudPlace.label(p, data: model.data) }
}

enum CloudPlace {
    /// Bookmark «{surah} {ayah} · ص {p}», page «ص {p} · {surahOfPage}».
    @MainActor
    static func label(_ p: PlacePoint, data: QuranData?) -> String {
        if let key = p.verseKey, let m = data?.byKey[key] {
            return "\(m.surahNameAr) \(Arabic.digits(m.ayahNumber)) · ص \(Arabic.digits(p.page))"
        }
        let surah = data?.markers(onPage: p.page).first?.surahNameAr
        return "ص \(Arabic.digits(p.page))" + (surah.map { " · \($0)" } ?? "")
    }
}

/// «قرأتَ على {device} بعد آخر قراءة هنا»: offered, never applied on its own (spec 04 §11.4).
struct ElsewhereBanner: View {
    let model: ReaderModel
    @Environment(\.appColors) private var colors

    var body: some View {
        if let e = model.cloud.elsewhere {
            VStack(alignment: .leading, spacing: 8) {
                Text("قرأتَ على \(e.deviceName) بعد آخر قراءة هنا").font(AppFont.ui(15, .semibold))
                if let b = e.bookmark { Text("العلامة: \(CloudPlace.label(b, data: model.data))").font(AppFont.bodySmall) }
                if let p = e.lastPage { Text("آخر صفحة: \(CloudPlace.label(p, data: model.data))").font(AppFont.bodySmall) }
                HStack {
                    Button("انتقل") { model.cloud.goElsewhere() }.buttonStyle(.borderedProminent)
                    Button("ليس الآن") { model.cloud.dismissElsewhere() }.buttonStyle(.bordered)
                }
                .font(AppFont.ui(14, .semibold))
            }
            .foregroundStyle(colors.onSurface)
            .padding(14)
            .frame(maxWidth: 420, alignment: .leading)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(colors.outlineVariant))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .padding(.horizontal, 16)
        }
    }
}

/// Cloud alerts that do not fix themselves, with «لاحقاً» / «التفاصيل» / «أعد المحاولة» (spec 04 §11.6).
struct CloudProblemsBar: View {
    let model: ReaderModel
    @State private var details: CloudProblem?
    @Environment(\.appColors) private var colors

    var body: some View {
        let cloud = model.cloud
        if !cloud.problemsHidden, let p = cloud.problems.first {
            VStack(alignment: .leading, spacing: 8) {
                Label(p.title, systemImage: "exclamationmark.icloud").font(AppFont.ui(15, .semibold)).foregroundStyle(colors.error)
                HStack {
                    Button("لاحقاً") { cloud.problemsHidden = true }
                    Button("التفاصيل") { details = p }
                    Spacer()
                    Button("أعد المحاولة") { cloud.retry(p) }.buttonStyle(.borderedProminent)
                }
                .font(AppFont.ui(14, .semibold))
            }
            .padding(14)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(colors.error.opacity(0.4)))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .padding(.horizontal, 16)
            .alert(details?.title ?? "", isPresented: Binding(get: { details != nil }, set: { if !$0 { details = nil } })) {
                Button("حسناً", role: .cancel) {}
            } message: {
                Text(details?.detail(now: ReaderModel.nowMs) ?? "")
            }
        }
    }
}
