import Foundation
@testable import QuranApp
import Testing

/// Cloud rules ported from Android (spec 04 §14: CloudUsername, Retention, Failures, Health, ReadingSync).
struct CloudTests {
    // MARK: Username — frozen, must match Android bit-for-bit

    @Test func frozenEmailVector() {
        #expect(CloudUsername.email("1") == "6b86b273ff34fce19d6b804eff5a3f5747ada4ea@natlu.example.com")
    }

    @Test func foldingMatchesAndroid() {
        #expect(CloudUsername.email("أحمد") == CloudUsername.email("احمد"))
        #expect(CloudUsername.email("مُحَمَّد") == CloudUsername.email("محمد"))
        #expect(CloudUsername.email("فاطمة") == CloudUsername.email("فاطمه"))
        #expect(CloudUsername.email("  Ahmed ") == CloudUsername.email("ahmed"))
        #expect(CloudUsername.email("قارئ١٢٣") == CloudUsername.email("قارئ123"))
        #expect(CloudUsername.email("مـحـمـد") == CloudUsername.email("محمد"))
        #expect(CloudUsername.email("موسى") == CloudUsername.email("موسي"))
    }

    @Test func nameValidation() {
        #expect(CloudUsername.problem(with: "ab") == "اكتب اسماً من ٣ أحرف على الأقل.")
        #expect(CloudUsername.problem(with: String(repeating: "a", count: 25)) == "الاسم أطول من ٢٤ حرفاً.")
        #expect(CloudUsername.problem(with: "ab cd") == "لا يقبل الاسم المسافات؛ استعمل _ أو - بدلاً منها.")
        #expect(CloudUsername.problem(with: "ab@cd") == "يقبل الاسم الحروف والأرقام و _ . - فقط.")
        #expect(CloudUsername.problem(with: "1234") == "يجب أن يحتوي الاسم على حرف واحد على الأقل.")
        #expect(CloudUsername.problem(with: "مُحَمَّد_1") == nil)
        #expect(CloudUsername.problem(withPassword: "1234567") == "كلمة المرور قصيرة؛ اكتب ٨ أحرف على الأقل.")
        #expect(CloudUsername.problem(withPassword: "12345678") == nil)
    }

    // MARK: Retention

    private static let day: Int64 = 86_400_000

    private func backup(_ id: String, device: String, daysAgo: Int64, now: Int64) -> CloudBackupInfo {
        CloudBackupInfo(id: id, createdAt: now - daysAgo * Self.day, deviceId: device, deviceName: device,
                        appVersion: "", sizeBytes: 1, auto: true, fromThisDevice: false)
    }

    @Test func retentionKeepsWeekAndEachDevicesNewest() {
        let now: Int64 = 100 * Self.day
        let all = [
            backup("p0", device: "phone", daysAgo: 30, now: now),   // phone's newest: kept although old
            backup("p1", device: "phone", daysAgo: 40, now: now),   // stale
            backup("t0", device: "tablet", daysAgo: 0, now: now),
            backup("t1", device: "tablet", daysAgo: 6, now: now),   // within 7 days
            backup("t2", device: "tablet", daysAgo: 8, now: now),   // stale
        ]
        #expect(Set(CloudBackupRetention.stale(all, now: now).map(\.id)) == ["p1", "t2"])
        #expect(CloudBackupRetention.newest(all)?.id == "t0")
    }

    @Test func retentionCapsThirtyPerDevice() {
        let now: Int64 = 100 * Self.day
        let all = (0..<35).map { i in
            CloudBackupInfo(id: "b\(i)", createdAt: now - Int64(i) * 1000, deviceId: "d", deviceName: "d",
                            appVersion: "", sizeBytes: 1, auto: false, fromThisDevice: true)
        }
        #expect(CloudBackupRetention.stale(all, now: now).map(\.id).sorted() == (30..<35).map { "b\($0)" }.sorted())
    }

    // MARK: Failures

    @Test func failureClassification() {
        #expect(CloudFailures.verdict(networkFailure: true, workingInternet: true, firestoreCode: "PERMISSION_DENIED") == .transient)
        #expect(CloudFailures.verdict(networkFailure: false, workingInternet: false, firestoreCode: "PERMISSION_DENIED") == .transient)
        #expect(CloudFailures.verdict(networkFailure: false, workingInternet: true, firestoreCode: nil, tooManyRequests: true) == .transient)
        #expect(CloudFailures.verdict(networkFailure: false, workingInternet: true, firestoreCode: "UNAVAILABLE") == .transient)
        #expect(CloudFailures.verdict(networkFailure: false, workingInternet: true, firestoreCode: "PERMISSION_DENIED") == .refused)
        #expect(CloudFailures.verdict(networkFailure: false, workingInternet: true, firestoreCode: nil) == .refused)
    }

    // MARK: Reading sync

    @Test func elsewhereOffersNewerPlaceOnly() {
        let other = DevicePlace(deviceId: "tab", deviceName: "Tablet",
                                lastPage: PlacePoint(page: 50, verseKey: nil, at: 2000),
                                bookmark: PlacePoint(page: 50, verseKey: "3:10", at: 1900))
        let offer = ReadingSync.elsewhere(thisDeviceId: "me", localLatestAt: 1000, currentPage: 10,
                                          localBookmarkKey: nil, devices: [other], dismissedKey: nil)
        #expect(offer?.bookmark?.verseKey == "3:10")
        #expect(offer?.lastPage == nil) // same page as the bookmark: keep the bookmark only
        #expect(offer?.key == "tab@1900")
        // Read here since: nothing to offer.
        #expect(ReadingSync.elsewhere(thisDeviceId: "me", localLatestAt: 3000, currentPage: 10, localBookmarkKey: nil,
                                      devices: [other], dismissedKey: nil) == nil)
        // Dismissed stays dismissed.
        #expect(ReadingSync.elsewhere(thisDeviceId: "me", localLatestAt: 1000, currentPage: 10, localBookmarkKey: nil,
                                      devices: [other], dismissedKey: "tab@1900") == nil)
        // Own device ignored.
        #expect(ReadingSync.elsewhere(thisDeviceId: "tab", localLatestAt: 0, currentPage: 10, localBookmarkKey: nil,
                                      devices: [other], dismissedKey: nil) == nil)
    }

    @Test func staleMarksKeepEachDevicesNewest() {
        let now: Int64 = 30 * Self.day
        let marks = [
            MarkRecord(id: "a", verseKey: "1:1", page: 1, at: now - 20 * Self.day, deviceId: "x", deviceName: "x"),
            MarkRecord(id: "b", verseKey: "1:2", page: 1, at: now - 10 * Self.day, deviceId: "x", deviceName: "x"),
            MarkRecord(id: "c", verseKey: "1:3", page: 1, at: now - 1 * Self.day, deviceId: "y", deviceName: "y"),
        ]
        #expect(ReadingSync.staleMarks(marks, now: now).map(\.id) == ["a"])
    }

    @Test func clockOffsetUsesMidpoint() {
        #expect(ReadingSync.clockOffset(sentAt: 1000, receivedAt: 1200, serverAt: 5100) == 4000)
    }

    // MARK: Health

    @Test func healthThresholds() {
        let h: Int64 = 3_600_000
        let now: Int64 = 1000 * h
        var input = CloudHealth.Input(signedIn: true, outbox: [now - 23 * h], autoBackup: true, lastUploadAt: now - 71 * h)
        #expect(CloudHealth.problems(input, now: now).isEmpty)
        input.outbox = [now - 24 * h, now - h]
        input.lastUploadAt = now - 72 * h
        let p = CloudHealth.problems(input, now: now)
        #expect(p.map(\.feature) == [.sync, .backup])
        #expect(p.first?.waiting == 2)
        input.syncRefusedAt = now - h
        #expect(CloudHealth.problems(input, now: now).first?.kind == .refused)
        input.signedIn = false
        #expect(CloudHealth.problems(input, now: now).isEmpty)
    }

    @Test func relativeTimeWording() {
        let now: Int64 = 100 * Self.day
        #expect(CloudText.relativeTime(now - 30_000, now: now) == "الآن")
        #expect(CloudText.relativeTime(now - 2 * 60_000, now: now) == "قبل دقيقتين")
        #expect(CloudText.relativeTime(now - 5 * 3_600_000, now: now) == "قبل ٥ ساعات")
        #expect(CloudText.relativeTime(now - Self.day, now: now) == "قبل يوم")
    }

    @Test func outboxKeepsNewestHundred() {
        let d = UserDefaults(suiteName: "cloud_sync_test_\(UUID().uuidString)")!
        let s = CloudSyncStore(defaults: d)
        for i in 0..<105 { s.recordBookmark(verseKey: "1:\(i % 7 + 1)", page: 1, at: Int64(i)) }
        #expect(s.outbox.count == 100)
        #expect(s.outbox.first?.at == 5)
        s.recordBookmark(verseKey: nil, page: nil, at: 200)
        #expect(s.bookmarkKey == nil)
        #expect(s.outbox.count == 100)
    }
}
