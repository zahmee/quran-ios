import Foundation

/// Account keys in the main settings store (spec 04 §2.3), Android DataStore names.
struct CloudPrefs {
    let defaults: UserDefaults

    var username: String? {
        get { defaults.string(forKey: "cloud_username").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        nonmutating set { defaults.set(newValue, forKey: "cloud_username") }
    }
    var autoBackup: Bool {
        get { defaults.bool(forKey: "cloud_auto_backup") }
        nonmutating set { defaults.set(newValue, forKey: "cloud_auto_backup") }
    }
    var lastUploadAt: Int64 {
        get { (defaults.object(forKey: "cloud_last_upload_at") as? NSNumber)?.int64Value ?? 0 }
        nonmutating set { defaults.set(NSNumber(value: newValue), forKey: "cloud_last_upload_at") }
    }
    var fingerprint: String? {
        get { defaults.string(forKey: "cloud_fingerprint") }
        nonmutating set { defaults.set(newValue, forKey: "cloud_fingerprint") }
    }

    /// Identifies this install in the cloud; created on first use and kept across sign-outs.
    var deviceId: String {
        if let id = defaults.string(forKey: "cloud_device_id"), !id.isEmpty { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: "cloud_device_id")
        return id
    }

    /// Signs the account in (`name`) or out (`nil`). Keeps the device id.
    func setAccount(_ name: String?) {
        if let name {
            username = name
            autoBackup = true
        } else {
            for k in ["cloud_username", "cloud_auto_backup", "cloud_last_upload_at", "cloud_fingerprint"] { defaults.removeObject(forKey: k) }
        }
    }

    func setUploaded(at: Int64, fingerprint: String) {
        lastUploadAt = at
        self.fingerprint = fingerprint
    }
}

/// This device's side of reading sync (spec 04 §2.4). Device-local, never part of a backup.
struct CloudSyncStore {
    let defaults: UserDefaults
    static let maxOutbox = 100

    struct PendingMark: Hashable, Sendable {
        let id: String
        let verseKey: String
        let page: Int
        let at: Int64
        var encoded: String { "\(id)|\(verseKey)|\(page)|\(at)" }

        static func decode(_ s: String) -> PendingMark? {
            let p = s.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard p.count == 4, let page = Int(p[2]), let at = Int64(p[3]) else { return nil }
            return PendingMark(id: p[0], verseKey: p[1], page: page, at: at)
        }
    }

    private func long(_ k: String) -> Int64 { (defaults.object(forKey: k) as? NSNumber)?.int64Value ?? 0 }
    private func setLong(_ v: Int64, _ k: String) { defaults.set(NSNumber(value: v), forKey: k) }
    private func stringSet(_ k: String) -> Set<String> { Set(defaults.stringArray(forKey: k) ?? []) }

    var pageAt: Int64 { long("page_at") }
    var bookmarkAt: Int64 { long("bookmark_at") }
    var bookmarkKey: String? { defaults.string(forKey: "bookmark_key") }
    var bookmarkPage: Int? { defaults.object(forKey: "bookmark_page") as? Int }
    var clockOffset: Int64 { long("clock_offset") }
    var lastSyncAt: Int64 { long("last_sync_at") }
    var outbox: [PendingMark] { stringSet("outbox").compactMap(PendingMark.decode).sorted { $0.at < $1.at } }
    var uploadedKhatmas: Set<String> { stringSet("uploaded_khatmas") }
    var dismissedKey: String? { defaults.string(forKey: "dismissed") }

    /// This device's latest activity on the server's clock; 0 when none.
    var latestAt: Int64 {
        let m = max(pageAt, bookmarkAt)
        return m > 0 ? m + clockOffset : 0
    }

    func setPageAt(_ at: Int64) { setLong(at, "page_at") }
    func setClockOffset(_ v: Int64) { setLong(v, "clock_offset") }
    func setLastSyncAt(_ v: Int64) { setLong(v, "last_sync_at") }
    func setDismissed(_ key: String?) { defaults.set(key, forKey: "dismissed") }

    func recordBookmark(verseKey: String?, page: Int?, at: Int64) {
        setLong(at, "bookmark_at")
        if let verseKey, let page {
            defaults.set(verseKey, forKey: "bookmark_key")
            defaults.set(page, forKey: "bookmark_page")
            let kept = outbox.sorted { $0.at > $1.at }.prefix(Self.maxOutbox - 1)
            let mark = PendingMark(id: UUID().uuidString.lowercased(), verseKey: verseKey, page: page, at: at)
            defaults.set((kept + [mark]).map(\.encoded), forKey: "outbox")
        } else {
            defaults.removeObject(forKey: "bookmark_key")
            defaults.removeObject(forKey: "bookmark_page")
        }
    }

    func removeFromOutbox(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        defaults.set(outbox.filter { !ids.contains($0.id) }.map(\.encoded), forKey: "outbox")
    }

    func addUploadedKhatmas(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        defaults.set(Array(uploadedKhatmas.union(ids)), forKey: "uploaded_khatmas")
    }

    /// Signing out must not carry unsent marks or "already uploaded" across accounts.
    func forgetAccount() {
        for k in ["outbox", "uploaded_khatmas", "dismissed", "last_sync_at"] { defaults.removeObject(forKey: k) }
    }
}

/// Where cloud failures are kept until fixed (spec 04 §2.5).
struct CloudHealthStore {
    let defaults: UserDefaults

    private func long(_ k: String) -> Int64 { (defaults.object(forKey: k) as? NSNumber)?.int64Value ?? 0 }

    var syncRefusedAt: Int64 { long("sync_refused_at") }
    var syncRefusedMessage: String? { defaults.string(forKey: "sync_refused_message") }
    var backupRefusedAt: Int64 { long("backup_refused_at") }
    var backupRefusedMessage: String? { defaults.string(forKey: "backup_refused_message") }
    var backupLastOkAt: Int64 { long("backup_last_ok_at") }

    func recordSuccess(_ f: CloudFeature, now: Int64) {
        defaults.removeObject(forKey: "\(f.rawValue)_refused_at")
        defaults.removeObject(forKey: "\(f.rawValue)_refused_message")
        if f == .backup { defaults.set(NSNumber(value: now), forKey: "backup_last_ok_at") }
    }

    /// Keeps the first refusal's time, so the alert says how long it has lasted.
    func recordRefused(_ f: CloudFeature, message: String, now: Int64) {
        if long("\(f.rawValue)_refused_at") <= 0 { defaults.set(NSNumber(value: now), forKey: "\(f.rawValue)_refused_at") }
        defaults.set(message, forKey: "\(f.rawValue)_refused_message")
    }

    func clear() {
        for k in ["sync_refused_at", "sync_refused_message", "backup_refused_at", "backup_refused_message", "backup_last_ok_at"] {
            defaults.removeObject(forKey: k)
        }
    }
}
