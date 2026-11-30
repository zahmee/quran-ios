import CryptoKit
import Foundation

// Pure cloud rules, ported from Android's `CloudUsername`, `CloudBackupRetention`, `CloudFailures`,
// `ReadingSync` and `CloudHealth` (spec 04 §10–§11). No Firebase types, so tests pin every rule.

/// The name a reader picks → the sign-in identity Firebase understands (spec 04 §10.4).
/// The folding is frozen: never change `canonical` for existing users.
enum CloudUsername {
    static let minLength = 3
    static let maxLength = 24
    static let minPassword = 8
    static let maxPassword = 128
    private static let domain = "natlu.example.com"
    private static let separators: Set<Character> = ["_", ".", "-"]

    static func problem(with name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let length = trimmed.unicodeScalars.count
        if length < minLength { return "اكتب اسماً من \(Arabic.digits(minLength)) أحرف على الأقل." }
        if length > maxLength { return "الاسم أطول من \(Arabic.digits(maxLength)) حرفاً." }
        if trimmed.unicodeScalars.contains(where: { $0.properties.isWhitespace }) {
            return "لا يقبل الاسم المسافات؛ استعمل _ أو - بدلاً منها."
        }
        let allowed = trimmed.unicodeScalars.allSatisfy { s in
            isLetter(s) || isDigit(s) || separators.contains(Character(s)) || isMark(s)
        }
        if !allowed { return "يقبل الاسم الحروف والأرقام و _ . - فقط." }
        if !trimmed.unicodeScalars.contains(where: isLetter) { return "يجب أن يحتوي الاسم على حرف واحد على الأقل." }
        return nil
    }

    static func problem(withPassword password: String) -> String? {
        if password.utf16.count < minPassword { return "كلمة المرور قصيرة؛ اكتب \(Arabic.digits(minPassword)) أحرف على الأقل." }
        if password.utf16.count > maxPassword { return "كلمة المرور أطول من الحد المسموح." }
        return nil
    }

    static func canonical(_ name: String) -> String {
        let nfkc = name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping
        var out = String.UnicodeScalarView()
        for s in nfkc.unicodeScalars {
            switch s.value {
            case 0x0660...0x0669: out.append(Unicode.Scalar(0x30 + s.value - 0x0660)!)
            case 0x06F0...0x06F9: out.append(Unicode.Scalar(0x30 + s.value - 0x06F0)!)
            case 0x0623, 0x0625, 0x0622, 0x0671: out.append("\u{0627}")
            case 0x0649, 0x0626: out.append("\u{064A}")
            case 0x0624: out.append("\u{0648}")
            case 0x0629: out.append("\u{0647}")
            case 0x0640: break
            default: if !isMark(s) { out.append(s) }
            }
        }
        return String(out).lowercased()
    }

    static func email(_ name: String) -> String {
        let digest = SHA256.hash(data: Data(canonical(name).utf8))
        return String(digest.map { String(format: "%02x", $0) }.joined().prefix(40)) + "@" + domain
    }

    private static func isMark(_ s: Unicode.Scalar) -> Bool { s.properties.generalCategory == .nonspacingMark }
    private static func isLetter(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }
    private static func isDigit(_ s: Unicode.Scalar) -> Bool { s.properties.generalCategory == .decimalNumber }
}

/// One backup in the account, as listed.
struct CloudBackupInfo: Identifiable, Hashable, Sendable {
    let id: String
    let createdAt: Int64
    let deviceId: String
    let deviceName: String
    let appVersion: String
    let sizeBytes: Int64
    let auto: Bool
    let fromThisDevice: Bool
}

/// Which copies stay: the last 7 days, and always each device's newest (spec 04 §10.5).
enum CloudBackupRetention {
    static let keepDays: Int64 = 7
    static let maxPerDevice = 30
    private static let dayMs: Int64 = 86_400_000

    static func stale(_ backups: [CloudBackupInfo], now: Int64) -> [CloudBackupInfo] {
        let cutoff = now - keepDays * dayMs
        return Dictionary(grouping: backups, by: \.deviceId).values.flatMap { group in
            group.sorted { $0.createdAt > $1.createdAt }.enumerated()
                .filter { i, b in i > 0 && (b.createdAt < cutoff || i >= maxPerDevice) }
                .map(\.element)
        }
    }

    static func newest(_ backups: [CloudBackupInfo]) -> CloudBackupInfo? { backups.max { $0.createdAt < $1.createdAt } }
}

/// Whether a failed call passes by itself or is the server saying no (spec 04 §11.6).
enum CloudFailures {
    enum Verdict { case transient, refused }

    static let transientFirestoreCodes: Set<String> = [
        "CANCELLED", "UNKNOWN", "DEADLINE_EXCEEDED", "RESOURCE_EXHAUSTED", "ABORTED", "INTERNAL", "UNAVAILABLE",
    ]

    static func verdict(networkFailure: Bool, workingInternet: Bool, firestoreCode: String?, tooManyRequests: Bool = false) -> Verdict {
        if networkFailure || !workingInternet || tooManyRequests { return .transient }
        if let firestoreCode, transientFirestoreCodes.contains(firestoreCode) { return .transient }
        return .refused
    }
}

// MARK: - Reading sync

struct PlacePoint: Hashable, Sendable {
    let page: Int
    let verseKey: String?
    let at: Int64
}

struct DevicePlace: Identifiable, Hashable, Sendable {
    let deviceId: String
    let deviceName: String
    let lastPage: PlacePoint?
    let bookmark: PlacePoint?
    var seenAt: Int64 = 0
    var id: String { deviceId }
}

struct ElsewherePlace: Hashable, Sendable {
    let deviceId: String
    let deviceName: String
    let lastPage: PlacePoint?
    let bookmark: PlacePoint?
    var at: Int64 { max(lastPage?.at ?? 0, bookmark?.at ?? 0) }
    var key: String { "\(deviceId)@\(at)" }
}

struct MarkRecord: Identifiable, Hashable, Sendable {
    let id: String
    let verseKey: String
    let page: Int
    let at: Int64
    let deviceId: String
    let deviceName: String
}

struct KhatmaRecord: Hashable, Sendable {
    let completedAt: Int64
    let startedAt: Int64
    let durationDays: Int
    let pagesRead: Int
    let deviceId: String
    let deviceName: String
    var id: String { khatmaId(completedAt, startedAt) }
}

func khatmaId(_ completedAt: Int64, _ startedAt: Int64) -> String { "k-\(completedAt)-\(startedAt)" }

enum ReadingSync {
    static let keepMarkDays: Int64 = 7
    private static let dayMs: Int64 = 86_400_000

    static func elsewhere(thisDeviceId: String, localLatestAt: Int64, currentPage: Int, localBookmarkKey: String?,
                          devices: [DevicePlace], dismissedKey: String?) -> ElsewherePlace? {
        let offers: [ElsewherePlace] = devices.filter { $0.deviceId != thisDeviceId }.compactMap { d in
            let page = d.lastPage.flatMap { $0.at > localLatestAt && $0.page != currentPage ? $0 : nil }
            let bookmark = d.bookmark.flatMap { $0.at > localLatestAt && $0.verseKey != nil && $0.verseKey != localBookmarkKey ? $0 : nil }
            if page == nil && bookmark == nil { return nil }
            let samePlace = page != nil && bookmark != nil && page?.page == bookmark?.page
            return ElsewherePlace(deviceId: d.deviceId, deviceName: d.deviceName, lastPage: samePlace ? nil : page, bookmark: bookmark)
        }
        guard let newest = offers.max(by: { $0.at < $1.at }) else { return nil }
        return newest.key == dismissedKey ? nil : newest
    }

    static func staleMarks(_ marks: [MarkRecord], now: Int64) -> [MarkRecord] {
        let cutoff = now - keepMarkDays * dayMs
        return Dictionary(grouping: marks, by: \.deviceId).values.flatMap { group in
            group.sorted { $0.at > $1.at }.dropFirst().filter { $0.at < cutoff }
        }
    }

    static func clockOffset(sentAt: Int64, receivedAt: Int64, serverAt: Int64) -> Int64 {
        serverAt - (sentAt + (receivedAt - sentAt) / 2)
    }
}

// MARK: - Health

enum CloudFeature: String, Sendable { case sync, backup }

struct CloudProblem: Hashable, Sendable {
    enum Kind: Sendable { case refused, stalled }
    let feature: CloudFeature
    let kind: Kind
    let since: Int64
    var message: String?
    var waiting = 0

    var title: String {
        switch (feature, kind) {
        case (.sync, .refused): "تعذّرت مزامنة القراءة"
        case (.sync, .stalled): "علامات لم تصل إلى جهازك الآخر"
        case (.backup, .refused): "تعذّر النسخ السحابي"
        case (.backup, .stalled): "لم يكتمل النسخ التلقائي"
        }
    }

    func detail(now: Int64) -> String {
        let when = CloudText.relativeTime(since, now: now)
        switch (feature, kind) {
        case (_, .refused): return "\(message ?? "رفض الخادم العملية.") بدأت المشكلة \(when)."
        case (.sync, .stalled):
            let count = switch waiting {
            case 1: "علامة واحدة"
            case 2: "علامتان"
            case 3...10: "\(Arabic.digits(waiting)) علامات"
            default: "\(Arabic.digits(waiting)) علامة"
            }
            return "\(count) لم تُرسل بعد، أقدمها \(when). تحقّق من اتصالك بالإنترنت."
        case (.backup, .stalled): return "آخر نسخة ناجحة \(when). تحقّق من اتصالك بالإنترنت، أو انسخ الآن."
        }
    }
}

enum CloudHealth {
    private static let hourMs: Int64 = 3_600_000
    static let syncStallMs = 24 * hourMs
    static let backupStallMs = 72 * hourMs

    struct Input {
        var signedIn: Bool
        var syncRefusedAt: Int64 = 0
        var syncRefusedMessage: String?
        var backupRefusedAt: Int64 = 0
        var backupRefusedMessage: String?
        var outbox: [Int64] = []
        var autoBackup = false
        var backupLastOkAt: Int64 = 0
        var lastUploadAt: Int64 = 0
    }

    static func problems(_ input: Input, now: Int64) -> [CloudProblem] {
        guard input.signedIn else { return [] }
        var out: [CloudProblem] = []
        if input.syncRefusedAt > 0 {
            out.append(CloudProblem(feature: .sync, kind: .refused, since: input.syncRefusedAt, message: input.syncRefusedMessage))
        } else if let oldest = input.outbox.min(), now - oldest >= syncStallMs {
            out.append(CloudProblem(feature: .sync, kind: .stalled, since: oldest, waiting: input.outbox.count))
        }
        if input.backupRefusedAt > 0 {
            out.append(CloudProblem(feature: .backup, kind: .refused, since: input.backupRefusedAt, message: input.backupRefusedMessage))
        } else if input.autoBackup {
            let lastOk = max(input.backupLastOkAt, input.lastUploadAt)
            if lastOk > 0 && now - lastOk >= backupStallMs {
                out.append(CloudProblem(feature: .backup, kind: .stalled, since: lastOk))
            }
        }
        return out
    }
}

enum CloudText {
    /// 1 → one, 2 → two, 3…10 → «n few», else «n one» (spec 04 §11.5).
    static func arabicCount(_ n: Int, one: String, two: String, few: String) -> String {
        switch n {
        case 1: one
        case 2: two
        case 3...10: "\(Arabic.digits(n)) \(few)"
        default: "\(Arabic.digits(n)) \(one)"
        }
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    static func date(_ ms: Int64) -> String { Arabic.digits(stamp.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))) }

    static func relativeTime(_ at: Int64, now: Int64) -> String {
        let minutes = (now - at) / 60_000
        if minutes < 1 { return "الآن" }
        if minutes < 60 { return "قبل " + arabicCount(Int(minutes), one: "دقيقة", two: "دقيقتين", few: "دقائق") }
        let hours = minutes / 60
        if hours < 24 { return "قبل " + arabicCount(Int(hours), one: "ساعة", two: "ساعتين", few: "ساعات") }
        let days = hours / 24
        if days < 7 { return "قبل " + arabicCount(Int(days), one: "يوم", two: "يومين", few: "أيام") }
        return date(at)
    }
}
