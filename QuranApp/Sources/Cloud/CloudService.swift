import BackgroundTasks
import CryptoKit
@preconcurrency import FirebaseAuth
import FirebaseCore
@preconcurrency import FirebaseFirestore
import Foundation
import Observation
import UIKit

/// Resumes a continuation only once, whichever of the call and the deadline ends first.
@MainActor
private final class DeadlineFlag {
    var done = false
}

/// A cloud failure in the reader's words. `offline` failures pass by themselves.
struct CloudError: LocalizedError {
    let message: String
    var offline = false
    var errorDescription: String? { message }

    static let generic = CloudError(message: "تعذر إكمال العملية. أعد المحاولة بعد قليل.")
    static let offlineDefault = CloudError(message: "تعذر الاتصال بالخادم. تأكد من اتصالك بالإنترنت ثم أعد المحاولة.", offline: true)
    static let unavailable = CloudError(message: "النسخ السحابي غير متاح في هذه النسخة من التطبيق.")
    static let noUser = CloudError(message: "انتهت جلسة الدخول؛ سجّل الدخول من جديد.")
}

struct SyncHistory: Sendable {
    let thisDeviceId: String
    let devices: [DevicePlace]
    let marks: [MarkRecord]
    let khatmas: [KhatmaRecord]
}

/// The reader's own Firebase account: backups, and reading sync between devices (spec 04 §10–§11).
/// Same Firestore layout and rules as Android, so one account serves both apps.
@MainActor
@Observable
final class CloudService {
    static let taskId = "com.zahmee.QuranApp.cloud-backup"
    static let maxPayload = 900_000
    private static let timeout: Double = 30
    private static let dayMs: Int64 = 86_400_000

    /// False when the build carries no GoogleService-Info.plist.
    static let available: Bool = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil

    @ObservationIgnored let prefs = CloudPrefs(defaults: .standard)
    @ObservationIgnored let syncStore = CloudSyncStore(defaults: UserDefaults(suiteName: "cloud_sync") ?? .standard)
    @ObservationIgnored let health = CloudHealthStore(defaults: UserDefaults(suiteName: "cloud_health") ?? .standard)
    @ObservationIgnored weak var model: ReaderModel?

    private(set) var username: String?
    var autoBackup: Bool {
        didSet {
            guard oldValue != autoBackup else { return }
            prefs.autoBackup = autoBackup
            if autoBackup { scheduleBackup(after: 24 * 3600) } else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskId) }
        }
    }
    private(set) var backups: [CloudBackupInfo] = []
    private(set) var elsewhere: ElsewherePlace?
    private(set) var history: SyncHistory?
    private(set) var syncing = false
    private(set) var syncError: String?
    private(set) var lastSyncAt: Int64 = 0
    private(set) var problems: [CloudProblem] = []
    var problemsHidden = false

    @ObservationIgnored private var pushRunning = false
    @ObservationIgnored private var pushAgain = false
    @ObservationIgnored private var pushPending = false

    static func configure() {
        guard available, FirebaseApp.app() == nil else { return }
        FirebaseApp.configure()
        let settings = Firestore.firestore().settings
        settings.cacheSettings = MemoryCacheSettings()
        Firestore.firestore().settings = settings
    }

    init() {
        autoBackup = prefs.autoBackup
        username = prefs.username
        lastSyncAt = syncStore.lastSyncAt
    }

    var signedIn: Bool { Self.available && Auth.auth().currentUser != nil && username != nil }
    private var deviceName: String { DeviceInfo.name }
    private static var now: Int64 { Int64(Date.now.timeIntervalSince1970 * 1000) }

    /// At launch: forget an account Firebase no longer holds, and sign out a Keychain session
    /// that survived a reinstall (UserDefaults did not).
    func reconcile() {
        guard Self.available else { return }
        let user = Auth.auth().currentUser
        if prefs.username != nil && user == nil {
            prefs.setAccount(nil)
            syncStore.forgetAccount()
        } else if prefs.username == nil && user != nil {
            try? Auth.auth().signOut()
        }
        username = prefs.username
        autoBackup = prefs.autoBackup
        refreshProblems()
    }

    // MARK: Remote plumbing

    private func remote<T: Sendable>(_ op: @escaping @MainActor () async throws -> T) async throws -> T {
        guard Self.available else { throw CloudError.unavailable }
        guard NetworkMonitor.shared.isOnline else { throw CloudError.offlineDefault }
        do {
            return try await withDeadline(op)
        } catch let e as CloudError {
            throw e
        } catch {
            throw describe(error)
        }
    }

    /// With no connection Firestore keeps writes pending instead of failing; never wait forever.
    private func withDeadline<T: Sendable>(_ op: @escaping @MainActor () async throws -> T) async throws -> T {
        let once = DeadlineFlag()
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
            Task { @MainActor in
                do {
                    let v = try await op()
                    if !once.done { once.done = true; c.resume(returning: v) }
                } catch {
                    if !once.done { once.done = true; c.resume(throwing: error) }
                }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(Self.timeout))
                if !once.done { once.done = true; c.resume(throwing: CloudError.offlineDefault) }
            }
        }
    }

    private func describe(_ error: Error) -> CloudError {
        let ns = error as NSError
        let firestoreCode: String? = ns.domain == FirestoreErrorDomain ? Self.firestoreName(ns.code) : nil
        let authCode = ns.domain == AuthErrorDomain ? AuthErrorCode(rawValue: ns.code) : nil
        let network = ns.domain == NSURLErrorDomain || authCode == .networkError
            || (ns.userInfo[NSUnderlyingErrorKey] as? NSError)?.domain == NSURLErrorDomain
        let tooMany = authCode == .tooManyRequests
        switch CloudFailures.verdict(networkFailure: network, workingInternet: NetworkMonitor.shared.isOnline,
                                     firestoreCode: firestoreCode, tooManyRequests: tooMany) {
        case .transient:
            if tooMany { return CloudError(message: "محاولات كثيرة متتالية؛ انتظر قليلاً ثم أعد المحاولة.", offline: true) }
            if firestoreCode == "RESOURCE_EXHAUSTED" { return CloudError(message: "الخدمة مشغولة حالياً؛ أعد المحاولة لاحقاً.", offline: true) }
            return .offlineDefault
        case .refused:
            switch authCode {
            case .emailAlreadyInUse: return CloudError(message: "هذا الاسم مستخدم من قبل؛ اختر اسماً آخر.")
            case .weakPassword: return CloudError(message: "كلمة المرور ضعيفة؛ اختر كلمة أطول.")
            case .wrongPassword, .invalidCredential, .userNotFound, .invalidEmail:
                return CloudError(message: "الاسم أو كلمة المرور غير صحيحة.")
            case .requiresRecentLogin: return CloudError(message: "سجّل الخروج ثم الدخول من جديد، وأعد المحاولة.")
            case .operationNotAllowed: return CloudError(message: "الدخول بكلمة مرور غير مفعّل في مشروع فايربيس.")
            default: break
            }
            if firestoreCode == "PERMISSION_DENIED" || firestoreCode == "UNAUTHENTICATED" {
                return CloudError(message: "رفض الخادم العملية. سجّل الدخول من جديد ثم أعد المحاولة.")
            }
            return .generic
        }
    }

    private static func firestoreName(_ code: Int) -> String {
        switch FirestoreErrorCode.Code(rawValue: code) {
        case .cancelled: "CANCELLED"
        case .unknown: "UNKNOWN"
        case .invalidArgument: "INVALID_ARGUMENT"
        case .deadlineExceeded: "DEADLINE_EXCEEDED"
        case .notFound: "NOT_FOUND"
        case .alreadyExists: "ALREADY_EXISTS"
        case .permissionDenied: "PERMISSION_DENIED"
        case .resourceExhausted: "RESOURCE_EXHAUSTED"
        case .failedPrecondition: "FAILED_PRECONDITION"
        case .aborted: "ABORTED"
        case .outOfRange: "OUT_OF_RANGE"
        case .unimplemented: "UNIMPLEMENTED"
        case .internal: "INTERNAL"
        case .unavailable: "UNAVAILABLE"
        case .dataLoss: "DATA_LOSS"
        case .unauthenticated: "UNAUTHENTICATED"
        default: "OK"
        }
    }

    private func requireUser() throws -> User {
        guard let u = Auth.auth().currentUser else { throw CloudError.noUser }
        return u
    }

    private func userDoc(_ user: User) -> DocumentReference { Firestore.firestore().collection("users").document(user.uid) }

    // MARK: Account

    func signUp(name: String, password: String) async throws -> String {
        let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let p = CloudUsername.problem(with: display) { throw CloudError(message: p) }
        if let p = CloudUsername.problem(withPassword: password) { throw CloudError(message: p) }
        try await remote {
            let result = try await Auth.auth().createUser(withEmail: CloudUsername.email(display), password: password)
            try await self.userDoc(result.user).setData(["username": display, "createdAt": Self.now])
        }
        setAccount(display)
        _ = try await upload(auto: false)
        health.recordSuccess(.backup, now: Self.now)
        _ = try? await list()
        await sync(userAsked: false)
        return display
    }

    func signIn(name: String, password: String) async throws -> String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty || password.isEmpty { throw CloudError(message: "اكتب الاسم وكلمة المرور.") }
        let display: String = try await remote {
            let result = try await Auth.auth().signIn(withEmail: CloudUsername.email(typed), password: password)
            let stored = try? await self.userDoc(result.user).getDocument(source: .server).get("username") as? String
            return stored.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? typed
        }
        setAccount(display)
        _ = try? await list()
        await sync(userAsked: false)
        return display
    }

    private func setAccount(_ name: String) {
        syncStore.forgetAccount()
        prefs.setAccount(name)
        username = name
        autoBackup = true
        scheduleBackup(after: 6 * 3600)
    }

    func signOut() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskId)
        if Self.available { try? Auth.auth().signOut() }
        forget()
    }

    private func forget() {
        prefs.setAccount(nil)
        syncStore.forgetAccount()
        health.clear()
        username = nil
        autoBackup = false
        backups = []
        history = nil
        elsewhere = nil
        lastSyncAt = 0
        refreshProblems()
    }

    /// Erases every backup and synced record, then the account. Asks for the password first.
    func deleteAccount(password: String) async throws {
        try await remote {
            let user = try self.requireUser()
            guard let email = user.email else { throw CloudError.generic }
            try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: email, password: password))
            let doc = self.userDoc(user)
            let ids = try await doc.collection("backups").getDocuments(source: .server).documents.map(\.documentID)
            try await self.erase(doc, ids: ids)
            for name in ["devices", "marks", "khatmas"] {
                let refs = try await doc.collection(name).getDocuments(source: .server).documents.map(\.reference)
                for chunk in stride(from: 0, to: refs.count, by: 400).map({ Array(refs[$0..<min($0 + 400, refs.count)]) }) {
                    let batch = Firestore.firestore().batch()
                    chunk.forEach { batch.deleteDocument($0) }
                    try await batch.commit()
                }
            }
            try await doc.delete()
            try await user.delete()
        }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskId)
        forget()
    }

    // MARK: Backups

    @discardableResult
    func list() async throws -> [CloudBackupInfo] {
        let all: [CloudBackupInfo] = try await remote {
            let doc = self.userDoc(try self.requireUser())
            let all = try await self.fetchBackups(doc)
            let gone = Set(await self.prune(doc, all: all).map(\.id))
            return all.filter { !gone.contains($0.id) }
        }
        backups = all
        return all
    }

    func delete(_ backup: CloudBackupInfo) async throws {
        try await remote {
            let doc = self.userDoc(try self.requireUser())
            if CloudBackupRetention.newest(try await self.fetchBackups(doc))?.id == backup.id {
                throw CloudError(message: "لا يمكن حذف أحدث نسخة في حسابك.")
            }
            try await self.erase(doc, ids: [backup.id])
        }
        backups.removeAll { $0.id == backup.id }
    }

    /// Uploads this device's data. An automatic upload with nothing new is skipped (returns nil).
    @discardableResult
    func upload(auto: Bool) async throws -> CloudBackupInfo? {
        guard let model else { throw CloudError.generic }
        let info: CloudBackupInfo? = try await remote {
            let user = try self.requireUser()
            model.commitSession()
            let snapshot = model.localSnapshot()
            let fingerprint = try Self.fingerprint(snapshot)
            let doc = self.userDoc(user)
            if auto && fingerprint == self.prefs.fingerprint {
                if let all = try? await self.fetchBackups(doc) { _ = await self.prune(doc, all: all) }
                return nil
            }
            let bytes = try BackupCodec.encode(snapshot)
            guard bytes.count <= Self.maxPayload else {
                throw CloudError(message: "النسخة أكبر من حد الحفظ السحابي. احفظها في ملف بدلاً من ذلك.")
            }
            let info = CloudBackupInfo(id: snapshot.backupId, createdAt: snapshot.createdAt, deviceId: self.prefs.deviceId,
                                       deviceName: String(snapshot.deviceName.prefix(80)), appVersion: String(snapshot.appVersion.prefix(40)),
                                       sizeBytes: Int64(bytes.count), auto: auto, fromThisDevice: true)
            let batch = Firestore.firestore().batch()
            batch.setData([
                "createdAt": info.createdAt, "deviceId": info.deviceId, "deviceName": info.deviceName,
                "appVersion": info.appVersion, "schemaVersion": BackupCodec.schemaVersion,
                "sizeBytes": info.sizeBytes, "auto": info.auto,
            ], forDocument: doc.collection("backups").document(info.id))
            batch.setData(["data": bytes], forDocument: doc.collection("payloads").document(info.id))
            try await batch.commit()
            self.prefs.setUploaded(at: info.createdAt, fingerprint: fingerprint)
            if let all = try? await self.fetchBackups(doc) { _ = await self.prune(doc, all: all) }
            return info
        }
        if let info { backups = ([info] + backups.filter { $0.id != info.id }).sorted { $0.createdAt > $1.createdAt } }
        refreshProblems()
        return info
    }

    func download(_ backup: CloudBackupInfo) async throws -> BackupSnapshot {
        guard let model else { throw CloudError.generic }
        let bytes: Data = try await remote {
            let snap = try await self.userDoc(try self.requireUser()).collection("payloads").document(backup.id).getDocument(source: .server)
            guard let data = snap.get("data") as? Data else { throw CloudError(message: "لم تعد هذه النسخة موجودة في حسابك.") }
            return data
        }
        return try model.readBackup(bytes)
    }

    private func fetchBackups(_ doc: DocumentReference) async throws -> [CloudBackupInfo] {
        let me = prefs.deviceId
        return try await doc.collection("backups").getDocuments(source: .server).documents.compactMap { d in
            guard let createdAt = (d.get("createdAt") as? NSNumber)?.int64Value else { return nil }
            let device = d.get("deviceId") as? String ?? ""
            return CloudBackupInfo(id: d.documentID, createdAt: createdAt, deviceId: device,
                                   deviceName: d.get("deviceName") as? String ?? "جهاز غير معروف",
                                   appVersion: d.get("appVersion") as? String ?? "",
                                   sizeBytes: (d.get("sizeBytes") as? NSNumber)?.int64Value ?? 0,
                                   auto: d.get("auto") as? Bool ?? false, fromThisDevice: device == me)
        }.sorted { $0.createdAt > $1.createdAt }
    }

    /// Erases what retention no longer keeps; a failure just keeps a copy a little longer.
    private func prune(_ doc: DocumentReference, all: [CloudBackupInfo]) async -> [CloudBackupInfo] {
        let stale = CloudBackupRetention.stale(all, now: Self.now)
        do {
            try await erase(doc, ids: stale.map(\.id))
            return stale
        } catch {
            return []
        }
    }

    private func erase(_ doc: DocumentReference, ids: [String]) async throws {
        for start in stride(from: 0, to: ids.count, by: 200) {
            let batch = Firestore.firestore().batch()
            for id in ids[start..<min(start + 200, ids.count)] {
                batch.deleteDocument(doc.collection("backups").document(id))
                batch.deleteDocument(doc.collection("payloads").document(id))
            }
            try await batch.commit()
        }
    }

    /// Digest of the content alone; the id, time and labels differ on every snapshot.
    static func fingerprint(_ s: BackupSnapshot) throws -> String {
        var content = s
        content.backupId = "-"
        content.createdAt = 1
        content.appVersion = ""
        content.deviceName = ""
        return SHA256.hash(data: try BackupCodec.encode(content)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Daily auto backup (spec 04 §10.6)

    static func registerBackgroundTask() {
        // On the main queue: the handler is main-actor code, and the system would otherwise call it
        // from a background queue (a Swift 6 isolation crash on the first daily backup).
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: .main) { task in
            let report = BackgroundReport(task)
            // The system gives a refresh task well under a minute and an upload can take longer.
            // When the time runs out the task is reported at once, as the system asks; whatever
            // of the upload is left carries on until the app is suspended.
            task.expirationHandler = { report.finish(false) }
            Task { @MainActor in
                // Tomorrow's run first, so the chain holds even if this one is cut short.
                CloudService.shared?.scheduleBackup(after: 24 * 3600)
                let ok = await CloudService.shared?.runAutoBackup() ?? true
                report.finish(ok)
            }
        }
    }

    /// Reports a background task's result once: when the work ends, or when the system says the
    /// time is up, whichever comes first.
    private final class BackgroundReport: @unchecked Sendable {
        private let lock = NSLock()
        private var task: BGTask?

        init(_ task: BGTask) { self.task = task }

        func finish(_ ok: Bool) {
            lock.lock()
            let pending = task
            task = nil
            lock.unlock()
            pending?.setTaskCompleted(success: ok)
        }
    }

    static weak var shared: CloudService?

    func scheduleBackup(after seconds: TimeInterval) {
        guard Self.available, signedIn || username != nil, autoBackup else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.taskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: seconds)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Returns false only when the upload failed for a passing reason, so the system may retry.
    @discardableResult
    func runAutoBackup() async -> Bool {
        guard signedIn, autoBackup else { return true }
        do {
            try await upload(auto: true)
            health.recordSuccess(.backup, now: Self.now)
            refreshProblems()
            await pushNow()
            return true
        } catch let e as CloudError {
            if !e.offline { health.recordRefused(.backup, message: e.message, now: Self.now) }
            refreshProblems()
            return !e.offline
        } catch {
            return true
        }
    }

    // MARK: Foreground

    /// On every foreground: quiet sync, and the daily backup if the system did not run it.
    func onForeground() {
        problemsHidden = false
        refreshProblems()
        guard signedIn else { return }
        Task {
            await sync(userAsked: false)
            let last = max(health.backupLastOkAt, prefs.lastUploadAt)
            if autoBackup && Self.now - last >= Self.dayMs { await runAutoBackup() }
        }
    }

    func onBackground() {
        guard signedIn else { return }
        BackgroundTime.run { await self.pushNow() }
    }

    func onNetworkChange(online: Bool) {
        if online && pushPending { requestPush() }
    }

    // MARK: Reading sync (spec 04 §11)

    func recordPageTurn() { syncStore.setPageAt(Self.now) }

    func recordGoldBookmark(key: String?, page: Int?) {
        syncStore.recordBookmark(verseKey: key, page: page, at: Self.now)
        requestPush()
        refreshProblems()
    }

    func requestPush() {
        guard signedIn else { return }
        guard NetworkMonitor.shared.isOnline else { pushPending = true; return }
        Task { await pushNow() }
    }

    /// Serialised: a change during a run is followed by another run.
    private func pushNow() async {
        guard signedIn else { return }
        if pushRunning { pushAgain = true; return }
        pushRunning = true
        defer { pushRunning = false }
        repeat {
            pushAgain = false
            do {
                try await remote { try await self.push(self.userDoc(try self.requireUser())) }
                pushPending = false
                health.recordSuccess(.sync, now: Self.now)
            } catch let e as CloudError {
                if e.offline { pushPending = true } else { health.recordRefused(.sync, message: e.message, now: Self.now) }
                break
            } catch {
                break
            }
        } while pushAgain
        refreshProblems()
    }

    private func push(_ doc: DocumentReference) async throws {
        try await measureClock(doc)
        try await pushPlace(doc)
        try await pushOutbox(doc)
        try await pushKhatmas(doc)
    }

    func sync(userAsked: Bool) async {
        guard signedIn, let model else { return }
        syncing = true
        if userAsked { syncError = nil }
        defer { syncing = false }
        do {
            let devices: [DevicePlace] = try await remote {
                let doc = self.userDoc(try self.requireUser())
                try await self.push(doc)
                try await self.pullKhatmas(doc)
                return try await self.fetchDevices(doc)
            }
            let now = Self.now
            syncStore.setLastSyncAt(now)
            lastSyncAt = now
            elsewhere = ReadingSync.elsewhere(
                thisDeviceId: prefs.deviceId, localLatestAt: syncStore.latestAt, currentPage: model.currentPage,
                localBookmarkKey: model.store.bookmarks[0].verseKey, devices: devices, dismissedKey: syncStore.dismissedKey)
            health.recordSuccess(.sync, now: now)
        } catch let e as CloudError {
            if !e.offline { health.recordRefused(.sync, message: e.message, now: Self.now) }
            if userAsked { syncError = e.message.isEmpty ? "تعذرت المزامنة. أعد المحاولة بعد قليل." : e.message }
        } catch {
            if userAsked { syncError = "تعذرت المزامنة. أعد المحاولة بعد قليل." }
        }
        refreshProblems()
    }

    func dismissElsewhere() {
        if let e = elsewhere { syncStore.setDismissed(e.key) }
        elsewhere = nil
    }

    /// Goes to the other device's place; never sets a bookmark.
    func goElsewhere() {
        guard let e = elsewhere, let model else { return }
        dismissElsewhere()
        if let b = e.bookmark, let key = b.verseKey, let m = model.data?.byKey[key] {
            model.closeAll()
            model.jumpAndFlash(m)
        } else if let p = e.lastPage {
            model.closeAll()
            model.jump(to: p.page)
        }
    }

    func loadHistory() async {
        guard signedIn else { return }
        await sync(userAsked: true)
        do {
            history = try await remote {
                let doc = self.userDoc(try self.requireUser())
                let marks = try await doc.collection("marks").getDocuments(source: .server).documents.compactMap(Self.mark)
                let stale = ReadingSync.staleMarks(marks, now: Self.now + self.syncStore.clockOffset)
                do {
                    for start in stride(from: 0, to: stale.count, by: 400) {
                        let batch = Firestore.firestore().batch()
                        stale[start..<min(start + 400, stale.count)].forEach { batch.deleteDocument(doc.collection("marks").document($0.id)) }
                        try await batch.commit()
                    }
                } catch {}
                let staleIds = Set(stale.map(\.id))
                return SyncHistory(
                    thisDeviceId: self.prefs.deviceId,
                    devices: try await self.fetchDevices(doc),
                    marks: marks.filter { !staleIds.contains($0.id) }.sorted { $0.at > $1.at },
                    khatmas: try await doc.collection("khatmas").getDocuments(source: .server).documents.compactMap(Self.khatma)
                        .sorted { $0.completedAt > $1.completedAt })
            }
        } catch let e as CloudError {
            syncError = e.message
        } catch {}
    }

    private func measureClock(_ doc: DocumentReference) async throws {
        let ref = doc.collection("devices").document(prefs.deviceId)
        let sentAt = Self.now
        try await ref.setData(["deviceName": deviceName, "seenAt": FieldValue.serverTimestamp()], merge: true)
        let receivedAt = Self.now
        guard let ts = try await ref.getDocument(source: .server).get("seenAt") as? Timestamp else { return }
        let serverAt = Int64(ts.dateValue().timeIntervalSince1970 * 1000)
        syncStore.setClockOffset(ReadingSync.clockOffset(sentAt: sentAt, receivedAt: receivedAt, serverAt: serverAt))
    }

    private func pushPlace(_ doc: DocumentReference) async throws {
        guard let model else { return }
        let s = syncStore
        var fields: [String: Any] = ["deviceName": deviceName, "seenAt": FieldValue.serverTimestamp()]
        if s.pageAt > 0 {
            fields["page"] = model.store.lastPage
            fields["pageAt"] = s.pageAt + s.clockOffset
        }
        if s.bookmarkAt > 0 {
            fields["bookmarkKey"] = s.bookmarkKey.map { $0 as Any } ?? NSNull()
            fields["bookmarkPage"] = s.bookmarkPage.map { $0 as Any } ?? NSNull()
            fields["bookmarkAt"] = s.bookmarkAt + s.clockOffset
        }
        try await doc.collection("devices").document(prefs.deviceId).setData(fields, merge: true)
    }

    private func pushOutbox(_ doc: DocumentReference) async throws {
        let s = syncStore
        let outbox = s.outbox
        guard !outbox.isEmpty else { return }
        let batch = Firestore.firestore().batch()
        for m in outbox {
            batch.setData(["verseKey": m.verseKey, "page": m.page, "at": m.at + s.clockOffset,
                           "deviceId": prefs.deviceId, "deviceName": deviceName],
                          forDocument: doc.collection("marks").document(m.id))
        }
        try await batch.commit()
        s.removeFromOutbox(Set(outbox.map(\.id)))
    }

    private func pushKhatmas(_ doc: DocumentReference) async throws {
        guard let model else { return }
        let uploaded = syncStore.uploadedKhatmas
        let fresh = model.stats.khatmas.filter { !uploaded.contains(khatmaId($0.completedAt, $0.startedAt)) }
        guard !fresh.isEmpty else { return }
        let batch = Firestore.firestore().batch()
        for k in fresh {
            batch.setData(["completedAt": k.completedAt, "startedAt": k.startedAt, "durationDays": k.durationDays,
                           "pagesRead": k.pagesRead, "deviceId": prefs.deviceId, "deviceName": deviceName],
                          forDocument: doc.collection("khatmas").document(khatmaId(k.completedAt, k.startedAt)))
        }
        try await batch.commit()
        syncStore.addUploadedKhatmas(Set(fresh.map { khatmaId($0.completedAt, $0.startedAt) }))
    }

    private func pullKhatmas(_ doc: DocumentReference) async throws {
        guard let model else { return }
        let remote = try await doc.collection("khatmas").getDocuments(source: .server).documents.compactMap(Self.khatma)
        let local = Set(model.stats.khatmas.map { khatmaId($0.completedAt, $0.startedAt) })
        for k in remote where !local.contains(k.id) {
            model.stats.insertKhatma(completedAt: k.completedAt, startedAt: k.startedAt, durationDays: k.durationDays, pagesRead: k.pagesRead)
        }
        syncStore.addUploadedKhatmas(Set(remote.map(\.id)))
    }

    private func fetchDevices(_ doc: DocumentReference) async throws -> [DevicePlace] {
        try await doc.collection("devices").getDocuments(source: .server).documents.map { d in
            let page = (d.get("page") as? NSNumber)?.intValue
            let pageAt = (d.get("pageAt") as? NSNumber)?.int64Value
            let key = d.get("bookmarkKey") as? String
            let bPage = (d.get("bookmarkPage") as? NSNumber)?.intValue
            let bAt = (d.get("bookmarkAt") as? NSNumber)?.int64Value
            let seen = (d.get("seenAt") as? Timestamp).map { Int64($0.dateValue().timeIntervalSince1970 * 1000) } ?? 0
            return DevicePlace(
                deviceId: d.documentID, deviceName: d.get("deviceName") as? String ?? "جهاز غير معروف",
                lastPage: page.flatMap { p in pageAt.map { PlacePoint(page: p, verseKey: nil, at: $0) } },
                bookmark: (key != nil && bPage != nil && bAt != nil) ? PlacePoint(page: bPage!, verseKey: key, at: bAt!) : nil,
                seenAt: seen)
        }
    }

    private nonisolated static func mark(_ d: QueryDocumentSnapshot) -> MarkRecord? {
        guard let key = d.get("verseKey") as? String, let page = (d.get("page") as? NSNumber)?.intValue,
              let at = (d.get("at") as? NSNumber)?.int64Value else { return nil }
        return MarkRecord(id: d.documentID, verseKey: key, page: page, at: at, deviceId: d.get("deviceId") as? String ?? "",
                          deviceName: d.get("deviceName") as? String ?? "جهاز غير معروف")
    }

    private nonisolated static func khatma(_ d: QueryDocumentSnapshot) -> KhatmaRecord? {
        guard let c = (d.get("completedAt") as? NSNumber)?.int64Value, let s = (d.get("startedAt") as? NSNumber)?.int64Value else { return nil }
        return KhatmaRecord(completedAt: c, startedAt: s, durationDays: (d.get("durationDays") as? NSNumber)?.intValue ?? 0,
                            pagesRead: (d.get("pagesRead") as? NSNumber)?.intValue ?? 0,
                            deviceId: d.get("deviceId") as? String ?? "", deviceName: d.get("deviceName") as? String ?? "جهاز غير معروف")
    }

    // MARK: Health

    func refreshProblems() {
        problems = CloudHealth.problems(CloudHealth.Input(
            signedIn: username != nil,
            syncRefusedAt: health.syncRefusedAt, syncRefusedMessage: health.syncRefusedMessage,
            backupRefusedAt: health.backupRefusedAt, backupRefusedMessage: health.backupRefusedMessage,
            outbox: syncStore.outbox.map(\.at), autoBackup: autoBackup,
            backupLastOkAt: health.backupLastOkAt, lastUploadAt: prefs.lastUploadAt), now: Self.now)
    }

    func retry(_ problem: CloudProblem) {
        Task {
            switch problem.feature {
            case .sync: await sync(userAsked: true)
            case .backup:
                do {
                    try await upload(auto: false)
                    health.recordSuccess(.backup, now: Self.now)
                } catch let e as CloudError {
                    if !e.offline { health.recordRefused(.backup, message: e.message, now: Self.now) }
                } catch {}
                refreshProblems()
            }
        }
    }
}
