import Foundation
import Observation

/// Whole-surah downloads for offline listening (spec 03 §A5). One file per (reciter, surah).
@MainActor
@Observable
final class RecitationDownloads: NSObject {
    static let shared = RecitationDownloads()

    enum Status: String, Codable { case done, downloading, queued, failed }

    struct Item: Codable, Identifiable, Hashable {
        let reciterId: Int
        let surah: Int
        var status: Status
        var bytes: Int64
        var totalBytes: Int64
        var id: String { "\(reciterId):\(surah)" }
        var percent: Int { totalBytes > 0 ? Int(bytes * 100 / totalBytes) : -1 }
    }

    private(set) var items: [String: Item] = [:]
    @ObservationIgnored private var session: URLSession!
    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var urls: [String: URL] = [:]

    nonisolated static let audioDir: URL = RecitationData.dir.appending(path: "audio")
    private static let indexFile = RecitationData.dir.appending(path: "downloads.json")

    override private init() {
        super.init()
        // A system background session: transfers go on with the app in the background or closed.
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
        config.httpMaximumConnectionsPerHost = 2
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        if let data = try? Data(contentsOf: Self.indexFile), let list = try? JSONDecoder().decode([Item].self, from: data) {
            for item in list {
                if item.status == .done, localFile(reciter: item.reciterId, surah: item.surah) == nil { continue }
                items[item.id] = item
            }
        }
        reconnect()
    }

    static let sessionId = "com.zahmee.QuranApp.recitation"

    /// Picks up the transfers the system kept running; anything unfinished without one failed.
    private func reconnect() {
        session.getAllTasks { all in
            let found = all.compactMap { t in (t as? URLSessionDownloadTask).flatMap { d in d.taskDescription.map { ($0, d) } } }
            Task { @MainActor in
                let me = RecitationDownloads.shared
                for (id, task) in found { me.tasks[id] = task }
                for (id, item) in me.items where item.status != .done && me.tasks[id] == nil {
                    me.items[id]?.status = .failed
                }
                me.save()
            }
        }
    }

    nonisolated static func file(reciter: Int, surah: Int) -> URL {
        audioDir.appending(path: "\(reciter)/" + String(format: "%03d.mp3", surah))
    }

    nonisolated func localFile(reciter: Int, surah: Int) -> URL? {
        let url = Self.file(reciter: reciter, surah: surah)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    private func save() {
        try? JSONEncoder().encode(Array(items.values)).write(to: Self.indexFile, options: .atomic)
    }

    var pending: Bool { items.values.contains { $0.status == .downloading || $0.status == .queued } }

    var waitingForNetwork: Bool {
        pending && (!NetworkMonitor.shared.isOnline || (NetworkMonitor.shared.isMetered && MobileDataPolicy.current != .allow))
    }

    func download(_ reciter: Reciter, surahs: [Int]) {
        for s in surahs {
            let id = "\(reciter.id):\(s)"
            if let i = items[id], i.status != .failed { continue }
            items[id] = Item(reciterId: reciter.id, surah: s, status: .queued, bytes: 0, totalBytes: 0)
            urls[id] = reciter.surahURL(s)
            start(id)
            Task { _ = try? await RecitationData.timing(reciter: reciter.id, surah: s) }
        }
        save()
    }

    private func start(_ id: String) {
        guard let url = urls[id] ?? reconstructURL(id) else {
            items[id]?.status = .failed
            save()
            return
        }
        var r = URLRequest(url: url)
        r.setValue("Natlu (iOS)", forHTTPHeaderField: "User-Agent")
        r.allowsExpensiveNetworkAccess = MobileDataPolicy.current == .allow
        r.allowsConstrainedNetworkAccess = MobileDataPolicy.current == .allow
        let task = session.downloadTask(with: r)
        task.taskDescription = id
        tasks[id] = task
        task.resume()
    }

    @ObservationIgnored var reciterLookup: (Int) -> Reciter? = { _ in nil }

    private func reconstructURL(_ id: String) -> URL? {
        let p = id.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, let r = reciterLookup(p[0]) else { return nil }
        return r.surahURL(p[1])
    }

    func retry(_ item: Item) {
        items[item.id]?.status = .queued
        start(item.id)
        save()
    }

    /// Mobile-data policy changed: restart waiting tasks with the new network rules.
    func policyChanged() {
        for (id, task) in tasks {
            tasks[id] = nil
            task.cancel { [weak self] data in
                Task { @MainActor in self?.restart(id, resumeData: data) }
            }
        }
    }

    /// Restarts with the current network rules, continuing from `resumeData` when there is some.
    private func restart(_ id: String, resumeData: Data?) {
        guard let data = resumeData else { start(id); return }
        let task = session.downloadTask(withResumeData: data)
        task.taskDescription = id
        tasks[id] = task
        task.resume()
    }

    func remove(_ item: Item) {
        tasks[item.id]?.cancel()
        tasks[item.id] = nil
        try? FileManager.default.removeItem(at: Self.file(reciter: item.reciterId, surah: item.surah))
        items[item.id] = nil
        save()
    }

    func removeReciter(_ id: Int) {
        for item in items.values where item.reciterId == id { remove(item) }
    }

    func size(_ item: Item) -> Int64 {
        let url = Self.file(reciter: item.reciterId, surah: item.surah)
        return ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)) ?? item.bytes
    }

    var totalBytes: Int64 { items.values.filter { $0.status == .done }.map(size).reduce(0, +) }

    var byReciter: [(reciterId: Int, items: [Item])] {
        Dictionary(grouping: items.values, by: \.reciterId)
            .map { ($0.key, $0.value.sorted { $0.surah < $1.surah }) }
            .sorted { $0.reciterId < $1.reciterId }
    }
}

extension RecitationDownloads: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription else { return }
        MainActor.assumeIsolated {
            items[id]?.status = .downloading
            items[id]?.bytes = totalBytesWritten
            items[id]?.totalBytes = max(totalBytesExpectedToWrite, 0)
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription,
              (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { return }
        let p = id.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return }
        let target = Self.file(reciter: p[0], surah: p[1])
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.moveItem(at: location, to: target)
            MainActor.assumeIsolated {
                items[id]?.status = .done
                tasks[id] = nil
                save()
            }
        } catch {}
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated { BackgroundSessions.finish(session.configuration.identifier) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription else { return }
        let cancelled = (error as? URLError)?.code == .cancelled
        MainActor.assumeIsolated {
            // Our own cancels (remove, policy change) already dropped the task from `tasks`; a
            // cancel the system makes (Background App Refresh off, low resources) still has it.
            guard tasks[id] === task || (tasks[id] == nil && !cancelled) else { return }
            if items[id]?.status != .done {
                items[id]?.status = .failed
                tasks[id] = nil
                save()
            }
        }
    }
}
