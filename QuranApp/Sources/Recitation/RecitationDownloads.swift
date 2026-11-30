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
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 2
        config.waitsForConnectivity = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        if let data = try? Data(contentsOf: Self.indexFile), let list = try? JSONDecoder().decode([Item].self, from: data) {
            for var item in list {
                // Anything unfinished from an earlier run is shown as failed (retry restarts it).
                if item.status != .done { item.status = .failed }
                if item.status == .done, localFile(reciter: item.reciterId, surah: item.surah) == nil { continue }
                items[item.id] = item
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
        guard let url = urls[id] ?? reconstructURL(id) else { return }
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
            task.cancel()
            start(id)
        }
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

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription else { return }
        let cancelled = (error as? URLError)?.code == .cancelled
        MainActor.assumeIsolated {
            guard tasks[id] === task else { return }
            if items[id]?.status != .done, !cancelled {
                items[id]?.status = .failed
                tasks[id] = nil
                save()
            }
        }
    }
}
