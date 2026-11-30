import Compression
import CryptoKit
import Foundation
import Network
import Observation

// MARK: - Models (spec 02 §7)

struct CatalogPack: Identifiable, Hashable, Sendable {
    let id: String
    let kind: String
    let version: Int
    let schema: Int
    let title: String
    let work: String
    let author: String
    let url: URL
    let sha256: String
    let compressedBytes: Int64
    let installedBytes: Int64
    let minAppVersionCode: Int

    /// The iOS build plays the role of Android versionCode 68 for catalog compatibility.
    static let appVersionCode = 68
    var needsNewerApp: Bool { Self.appVersionCode < minAppVersionCode || schema > 1 }
}

struct InstalledPack: Identifiable, Hashable, Sendable {
    let id: String
    let kind: String
    let version: Int
    let title: String
    let work: String
    let author: String
    let credit: String
    let bytes: Int64
}

enum PackDownloadState: Equatable, Sendable {
    case queued(waitsForWifi: Bool, failedAttempts: Int)
    case downloading(done: Int64, total: Int64)
    case verifying
    case failed(PackError)
}

enum PackError: Error, Equatable, Sendable {
    case space, corrupt, network
}

enum PackCatalog {
    static let url = URL(string: "https://github.com/zahmee/natlu-data/releases/latest/download/catalog.json")!
    static let order = ["ibn_kathir", "tabari", "baghawi", "qurtubi", "shawkani", "ibn_ashur", "irab"]

    static func sortKey(_ id: String) -> Int { order.firstIndex(of: id) ?? order.count }

    /// Strict parse: bad root schema fails everything; bad entries are dropped silently.
    static func parse(_ data: Data) -> [CatalogPack]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["schema"] as? Int) == 1, let packs = root["packs"] as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        return packs.compactMap { p -> CatalogPack? in
            guard let id = p["id"] as? String, id.range(of: "^[a-z0-9_]{1,40}$", options: .regularExpression) != nil,
                  let kind = p["kind"] as? String, ["tafsir", "irab"].contains(kind),
                  let urlString = p["url"] as? String, urlString.hasPrefix("https://"), let url = URL(string: urlString),
                  let sha = (p["sha256"] as? String)?.lowercased(), sha.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
                  let compressed = (p["compressedBytes"] as? NSNumber)?.int64Value, compressed > 0,
                  let installed = (p["installedBytes"] as? NSNumber)?.int64Value, installed > 0,
                  let version = p["version"] as? Int, let schema = p["schema"] as? Int, let title = p["title"] as? String,
                  seen.insert(id).inserted
            else { return nil }
            return CatalogPack(id: id, kind: kind, version: version, schema: schema, title: title,
                               work: p["work"] as? String ?? "", author: p["author"] as? String ?? "",
                               url: url, sha256: sha, compressedBytes: compressed, installedBytes: installed,
                               minAppVersionCode: p["minAppVersionCode"] as? Int ?? 0)
        }
    }
}

// MARK: - Store

@MainActor
@Observable
final class PackStore {
    static let shared = PackStore()

    private(set) var catalog: [CatalogPack] = []
    private(set) var installed: [String: InstalledPack] = [:]
    private(set) var states: [String: PackDownloadState] = [:]
    private(set) var loadingCatalog = false
    private(set) var offline = false
    private(set) var isExpensiveNetwork = false

    @ObservationIgnored private var jobs: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var handles: [String: SQLiteDB] = [:]
    @ObservationIgnored private let monitor = NWPathMonitor()

    nonisolated static let dir: URL = {
        var url = URL.applicationSupportDirectory.appending(path: "packs")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()

    private init() {
        monitor.pathUpdateHandler = { path in
            let expensive = path.isExpensive
            Task { @MainActor in PackStore.shared.isExpensiveNetwork = expensive }
        }
        monitor.start(queue: .global(qos: .utility))
        refreshInstalled()
        loadCachedCatalog()
    }

    // MARK: Catalog

    private func loadCachedCatalog() {
        let cache = Self.dir.appending(path: "catalog.json")
        let bundled = Bundle.main.url(forResource: "Mushaf", withExtension: nil)!.appending(path: "packs/catalog.json")
        for url in [cache, bundled] {
            if let data = try? Data(contentsOf: url), let list = PackCatalog.parse(data) { catalog = list; return }
        }
    }

    /// Fetched only when the library opens.
    func fetchCatalog() async {
        loadingCatalog = true
        defer { loadingCatalog = false }
        var request = URLRequest(url: PackCatalog.url, timeoutInterval: 15)
        request.setValue("Natlu (iOS)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 256 * 1024,
                  let list = PackCatalog.parse(data) else { throw PackError.network }
            catalog = list
            offline = false
            let tmp = Self.dir.appending(path: "catalog.json.tmp")
            try? data.write(to: tmp)
            _ = try? FileManager.default.replaceItemAt(Self.dir.appending(path: "catalog.json"), withItemAt: tmp)
        } catch {
            offline = true
        }
    }

    /// Union of catalog and installed ids, in the fixed pack order.
    var entryIds: [String] {
        Set(catalog.map(\.id)).union(installed.keys).sorted { (PackCatalog.sortKey($0), $0) < (PackCatalog.sortKey($1), $1) }
    }

    func catalogEntry(_ id: String) -> CatalogPack? { catalog.first { $0.id == id } }

    // MARK: Installed

    func refreshInstalled() {
        var found: [String: InstalledPack] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for file in files where file.pathExtension == "db" {
            guard let pack = Self.readMeta(file), file.lastPathComponent == "\(pack.id).db" else { continue }
            found[pack.id] = pack
        }
        installed = found
    }

    nonisolated private static func readMeta(_ url: URL) -> InstalledPack? {
        guard let db = try? SQLiteDB(readOnly: url),
              let rows = try? db.query("SELECT key, value FROM pack_meta") else { return nil }
        var meta: [String: String] = [:]
        for r in rows { meta[r[0].string] = r[1].string }
        guard let id = meta["pack_id"], let kind = meta["kind"], ["tafsir", "irab"].contains(kind),
              let version = Int(meta["version"] ?? ""), (Int(meta["schema"] ?? "") ?? 99) <= 1 else { return nil }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        return InstalledPack(id: id, kind: kind, version: version, title: meta["title"] ?? id, work: meta["work"] ?? "",
                             author: meta["author"] ?? "", credit: meta["credit"] ?? "", bytes: size)
    }

    // MARK: Reading

    func passage(pack id: String, surah: Int, ayah: Int) async -> TafsirPassage? {
        guard let pack = installed[id] else { return nil }
        let db: SQLiteDB
        if let h = handles[id] { db = h } else {
            guard let h = try? SQLiteDB(readOnly: Self.dir.appending(path: "\(id).db")) else { return nil }
            handles[id] = h
            db = h
        }
        let key = surah * 1000 + ayah
        let kind = pack.kind
        return await Task.detached {
            if kind == "irab" {
                guard let r = try? db.query("SELECT text, notes FROM ayah_text WHERE ayah_key = ?", [.i(key)]).first else { return nil }
                return TafsirPassage(rows: [TafsirPassageRow(kind: .ayahTafsir, fromAyah: ayah, toAyah: ayah, text: r[0].string,
                                                             notes: TafsirPassageRow.parseNotes(r[1].string))], ayah: ayah)
            }
            let rows = (try? db.query("""
                SELECT from_ayah, to_ayah, kind, text, notes FROM passage
                WHERE group_id = (SELECT group_id FROM ayah_group WHERE ayah_key = ?) ORDER BY row_id
                """, [.i(key)])) ?? []
            guard !rows.isEmpty else { return nil }
            return TafsirPassage(rows: rows.map {
                TafsirPassageRow(kind: .from($0[2].string), fromAyah: $0[0].int, toAyah: $0[1].int, text: $0[3].string,
                                 notes: TafsirPassageRow.parseNotes($0[4].string))
            }, ayah: ayah)
        }.value
    }

    // MARK: Download → verify → install (spec 02 §7.4)

    func download(_ pack: CatalogPack, allowExpensive: Bool) {
        jobs[pack.id]?.cancel()
        states[pack.id] = .queued(waitsForWifi: !allowExpensive && isExpensiveNetwork, failedAttempts: 0)
        jobs[pack.id] = Task { await run(pack, allowExpensive: allowExpensive) }
    }

    func cancel(_ id: String) {
        jobs[id]?.cancel()
        jobs[id] = nil
        states[id] = nil
        for ext in ["gz.part", "db.tmp"] { try? FileManager.default.removeItem(at: Self.dir.appending(path: "\(id).\(ext)")) }
    }

    func delete(_ id: String) {
        cancel(id)
        handles[id] = nil
        try? FileManager.default.removeItem(at: Self.dir.appending(path: "\(id).db"))
        refreshInstalled()
    }

    private func run(_ pack: CatalogPack, allowExpensive: Bool) async {
        let part = Self.dir.appending(path: "\(pack.id).gz.part")
        let tmp = Self.dir.appending(path: "\(pack.id).db.tmp")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let existing = (try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        if let free = try? Self.dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < (pack.compressedBytes - existing) + pack.installedBytes + 5 * 1024 * 1024 {
            states[pack.id] = .failed(.space)
            return
        }

        var attempt = 0
        while true {
            do {
                try await fetch(pack, to: part, allowExpensive: allowExpensive)
                break
            } catch is CancellationError {
                return
            } catch PackError.corrupt {
                try? FileManager.default.removeItem(at: part)
                states[pack.id] = .failed(.corrupt)
                return
            } catch {
                attempt += 1
                if attempt >= 5 || Task.isCancelled { states[pack.id] = .failed(.network); return }
                states[pack.id] = .queued(waitsForWifi: !allowExpensive && isExpensiveNetwork, failedAttempts: attempt)
                try? await Task.sleep(for: .seconds(30 * (1 << (attempt - 1))))
                if Task.isCancelled { return }
            }
        }

        states[pack.id] = .verifying
        let result = await Task.detached { () -> PackError? in
            guard let digest = Self.sha256(part), digest == pack.sha256 else { return .corrupt }
            do {
                try Gunzip.decompress(part, to: tmp, limit: pack.installedBytes + pack.installedBytes / 10)
            } catch { return .corrupt }
            guard let db = try? SQLiteDB(readOnly: tmp),
                  (try? db.query("PRAGMA quick_check"))?.first?.first?.string == "ok",
                  let meta = Self.readMeta(tmp), meta.id == pack.id, meta.version == pack.version
            else { return .corrupt }
            return nil
        }.value
        if let result {
            try? FileManager.default.removeItem(at: part)
            states[pack.id] = .failed(result)
            return
        }
        handles[pack.id] = nil
        let target = Self.dir.appending(path: "\(pack.id).db")
        try? FileManager.default.removeItem(at: target)
        do { try FileManager.default.moveItem(at: tmp, to: target) } catch { states[pack.id] = .failed(.corrupt); return }
        try? FileManager.default.removeItem(at: part)
        states[pack.id] = nil
        jobs[pack.id] = nil
        refreshInstalled()
    }

    /// Resumable download into `<id>.gz.part` with Range requests and throttled progress.
    private func fetch(_ pack: CatalogPack, to part: URL, allowExpensive: Bool) async throws {
        let fm = FileManager.default
        var from = (try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        if from > pack.compressedBytes { try? fm.removeItem(at: part); from = 0 }
        if from == pack.compressedBytes { return }

        var request = URLRequest(url: pack.url, timeoutInterval: 30)
        request.setValue("Natlu (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.allowsExpensiveNetworkAccess = allowExpensive
        if from > 0 { request.setValue("bytes=\(from)-", forHTTPHeaderField: "Range") }

        let stream = ChunkStream(request: request)
        defer { stream.cancel() }
        var iterator = stream.chunks.makeAsyncIterator()
        guard case .response(let response)? = try await iterator.next(),
              let http = response as? HTTPURLResponse, http.url?.scheme == "https" else { throw PackError.network }
        switch http.statusCode {
        case 206:
            let range = http.value(forHTTPHeaderField: "Content-Range") ?? ""
            let start = range.firstMatch(of: /bytes\s+(\d+)-\d+\/(?:\d+|\*)/).flatMap { Int64($0.1) }
            if start != from { try? fm.removeItem(at: part); throw PackError.network }
        case 200:
            from = 0
            try? fm.removeItem(at: part)
        case 416:
            try? fm.removeItem(at: part)
            throw PackError.network
        default:
            throw PackError.network
        }
        if !fm.fileExists(atPath: part.path(percentEncoded: false)) { fm.createFile(atPath: part.path(percentEncoded: false), contents: nil) }
        let handle = try FileHandle(forWritingTo: part)
        defer { try? handle.close() }
        try handle.seekToEnd()

        var written = from
        var lastReport = Date.distantPast
        states[pack.id] = .downloading(done: written, total: pack.compressedBytes)
        while let event = try await iterator.next() {
            guard case .data(let chunk) = event else { continue }
            try Task.checkCancellation()
            written += Int64(chunk.count)
            if written > pack.compressedBytes { throw PackError.corrupt }
            try handle.write(contentsOf: chunk)
            if Date.now.timeIntervalSince(lastReport) > 0.5 {
                lastReport = .now
                states[pack.id] = .downloading(done: written, total: pack.compressedBytes)
            }
        }
        guard written == pack.compressedBytes else { throw PackError.network }
    }

    nonisolated private static func sha256(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while let chunk = try? h.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Gzip

/// Gzip = header + raw DEFLATE (+ CRC/size trailer). Apple's `COMPRESSION_ZLIB` decodes raw DEFLATE.
enum Gunzip {
    static func decompress(_ source: URL, to target: URL, limit: Int64) throws {
        let input = try Data(contentsOf: source, options: .mappedIfSafe)
        guard input.count > 18, input[0] == 0x1F, input[1] == 0x8B, input[2] == 8 else { throw PackError.corrupt }
        let flags = input[3]
        var offset = 10
        if flags & 0x04 != 0 { offset += 2 + Int(input[offset]) | Int(input[offset + 1]) << 8 }
        if flags & 0x08 != 0 { while offset < input.count, input[offset] != 0 { offset += 1 }; offset += 1 }
        if flags & 0x10 != 0 { while offset < input.count, input[offset] != 0 { offset += 1 }; offset += 1 }
        if flags & 0x02 != 0 { offset += 2 }
        guard offset < input.count - 8 else { throw PackError.corrupt }

        FileManager.default.createFile(atPath: target.path(percentEncoded: false), contents: nil)
        let out = try FileHandle(forWritingTo: target)
        defer { try? out.close() }

        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }
        guard compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw PackError.corrupt
        }
        defer { compression_stream_destroy(streamPtr) }

        let chunk = 1 << 20
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { dst.deallocate() }
        var total: Int64 = 0
        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let base = raw.bindMemory(to: UInt8.self).baseAddress!
            streamPtr.pointee.src_ptr = base + offset
            streamPtr.pointee.src_size = input.count - offset - 8
            while true {
                streamPtr.pointee.dst_ptr = dst
                streamPtr.pointee.dst_size = chunk
                let status = compression_stream_process(streamPtr, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunk - streamPtr.pointee.dst_size
                total += Int64(produced)
                if total > limit { throw PackError.corrupt }
                if produced > 0 { try out.write(contentsOf: Data(bytesNoCopy: dst, count: produced, deallocator: .none)) }
                switch status {
                case COMPRESSION_STATUS_OK: continue
                case COMPRESSION_STATUS_END: return
                default: throw PackError.corrupt
                }
            }
        }
    }
}

enum ByteSize {
    /// «٥٫٢ ميغابايت» — same rounding as Android's `formatByteSize`.
    static func format(_ bytes: Int64) -> String {
        let kb = 1024.0, mb = kb * 1024, gb = mb * 1024
        let b = Double(bytes)
        let text: String, unit: String
        if b >= gb {
            let tenths = Int((b / gb * 10).rounded())
            text = tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
            unit = "غيغابايت"
        } else if b >= mb {
            text = "\(Int((b / mb).rounded()))"; unit = "ميغابايت"
        } else {
            text = "\(Int(max(b / kb, bytes > 0 ? 1 : 0).rounded()))"; unit = "كيلوبايت"
        }
        return Arabic.digits(text).replacingOccurrences(of: ".", with: "٫") + " " + unit
    }
}

/// Delivers a URL response and its body as data chunks (far faster than byte-by-byte `AsyncBytes`).
/// Redirects are followed only while they stay on HTTPS (max 5).
final class ChunkStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Event { case response(URLResponse), data(Data) }

    let chunks: AsyncThrowingStream<Event, Error>
    private let continuation: AsyncThrowingStream<Event, Error>.Continuation
    private var session: URLSession?
    private var redirects = 0

    init(request: URLRequest) {
        (chunks, continuation) = AsyncThrowingStream.makeStream(of: Event.self)
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        session.dataTask(with: request).resume()
    }

    func cancel() { session?.invalidateAndCancel() }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        redirects += 1
        completionHandler(redirects <= 5 && request.url?.scheme == "https" ? request : nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        continuation.yield(.response(response))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        continuation.yield(.data(data))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { continuation.finish(throwing: error) } else { continuation.finish() }
        session.finishTasksAndInvalidate()
    }
}
