import Foundation
import Network
import Observation

struct AyahRef: Hashable, Sendable {
    let surah: Int
    let ayah: Int
    var verseKey: String { "\(surah):\(ayah)" }
}

struct Reciter: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let rewaya: String
    let folderURL: String
    let surahCount: Int

    var complete: Bool { surahCount >= 114 }
    var usable: Bool { complete && !RecitationData.hidden.contains(id) }

    func surahURL(_ surah: Int) -> URL { URL(string: folderURL + String(format: "%03d", surah) + ".mp3")! }
}

struct AyahTiming: Hashable, Sendable {
    let ayah: Int
    let startMs: Int
    let endMs: Int
}

/// Ayah start/end inside one surah file (spec 03 §A1).
struct SurahTiming: Sendable {
    let surah: Int
    let ayahs: [AyahTiming]

    /// Last row starting at or before `ms`; the ayah-0 opening reports nil.
    func ayahAt(_ ms: Int) -> Int? {
        var found: AyahTiming?
        for row in ayahs { if row.startMs <= ms { found = row } else { break } }
        guard let a = found?.ayah, a >= 1 else { return nil }
        return a
    }

    /// Ayah 1 starts at 0 so the isti'adha / basmala is heard in continuous play.
    func startOf(_ ayah: Int) -> Int? { ayah == 1 ? 0 : ayahs.first { $0.ayah == ayah }?.startMs }
    func endOf(_ ayah: Int) -> Int? { ayahs.first { $0.ayah == ayah }?.endMs }
    func row(_ ayah: Int) -> AyahTiming? { ayahs.first { $0.ayah == ayah } }
}

enum RecitationData {
    static let base = "https://www.mp3quran.net/api/v3"
    static let defaultReciterId = 123
    /// Variable bitrate (62, 259) or ayah starts that miss (the rest) — hidden from the list.
    static let hidden: Set<Int> = [62, 259, 67, 74, 88, 119, 120, 122, 134, 288, 300]
    static let listMaxAge: TimeInterval = 7 * 24 * 3600

    static let dir: URL = {
        let url = URL.applicationSupportDirectory.appending(path: "recitation")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        var u = url
        try? u.setResourceValues(v)
        return url
    }()

    static func parseReciters(_ data: Data) -> [Reciter] {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        var seen = Set<Int>()
        return arr.compactMap { item in
            guard let o = item as? [String: Any] else { return nil }
            let id = (o["id"] as? NSNumber)?.intValue ?? Int(o["id"] as? String ?? "") ?? 0
            let name = (o["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var folder = (o["folder_url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard id > 0, !name.isEmpty, folder.hasPrefix("https://"), seen.insert(id).inserted else { return nil }
            if !folder.hasSuffix("/") { folder += "/" }
            return Reciter(id: id, name: name, rewaya: (o["rewaya"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                           folderURL: folder, surahCount: (o["soar_count"] as? NSNumber)?.intValue ?? 0)
        }
    }

    static func parseTiming(_ data: Data, surah: Int) throws -> SurahTiming {
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        var seen = Set<Int>()
        var rows: [AyahTiming] = []
        for o in arr {
            let ayah = (o["ayah"] as? NSNumber)?.intValue ?? -1
            let start = (o["start_time"] as? NSNumber)?.intValue ?? -1
            let end = (o["end_time"] as? NSNumber)?.intValue ?? -1
            guard ayah >= 0, start >= 0, end >= start, seen.insert(ayah).inserted else { continue }
            rows.append(AyahTiming(ayah: ayah, startMs: start, endMs: end))
        }
        guard rows.contains(where: { $0.ayah >= 1 }) else { throw URLError(.cannotParseResponse) }
        return SurahTiming(surah: surah, ayahs: rows.sorted { $0.startMs < $1.startMs })
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("Natlu (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Reciter list: cached 7 days; on failure the old copy is used.
    static func reciters(force: Bool = false) async throws -> [Reciter] {
        let file = dir.appending(path: "reads.json")
        let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { Date.now.timeIntervalSince($0) }
        if !force, let age, age < listMaxAge, let data = try? Data(contentsOf: file) {
            let list = parseReciters(data)
            if !list.isEmpty { return list }
        }
        do {
            let data = try await fetch(URL(string: "\(base)/ayat_timing/reads")!)
            let list = parseReciters(data)
            guard !list.isEmpty else { throw URLError(.cannotParseResponse) }
            try? data.write(to: file, options: .atomic)
            return list
        } catch {
            if let data = try? Data(contentsOf: file) {
                let list = parseReciters(data)
                if !list.isEmpty { return list }
            }
            throw error
        }
    }

    /// Ayah timing table: fetched once, kept forever.
    static func timing(reciter: Int, surah: Int) async throws -> SurahTiming {
        let folder = dir.appending(path: "timing/\(reciter)")
        let file = folder.appending(path: String(format: "%03d.json", surah))
        if let data = try? Data(contentsOf: file), let t = try? parseTiming(data, surah: surah) { return t }
        let data = try await fetch(URL(string: "\(base)/ayat_timing?surah=\(surah)&read=\(reciter)")!)
        let t = try parseTiming(data, surah: surah)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return t
    }

    static func sorted(_ list: [Reciter]) -> [Reciter] {
        list.filter(\.usable).sorted { a, b in
            let ha = a.rewaya == "حفص عن عاصم", hb = b.rewaya == "حفص عن عاصم"
            if ha != hb { return ha }
            return a.name.compare(b.name, locale: Locale(identifier: "ar")) == .orderedAscending
        }
    }
}

// MARK: - Repeat plan (spec 03 §A7)

struct RepeatPlan: Hashable, Sendable {
    static let endless = 0
    static let maxClips = 4000

    let surah: Int
    var fromAyah: Int
    var toAyah: Int
    var ayahTimes: Int
    var rangeTimes: Int

    var isEndless: Bool { rangeTimes == Self.endless }

    static func single(_ r: AyahRef) -> RepeatPlan { RepeatPlan(surah: r.surah, fromAyah: r.ayah, toAyah: r.ayah, ayahTimes: 1, rangeTimes: 1) }

    var clipCount: Int { max(0, toAyah - fromAyah + 1) * ayahTimes * (isEndless ? 1 : rangeTimes) }
}

struct AyahClip: Hashable, Sendable {
    let reciterId: Int
    let surah: Int
    let ayah: Int
    let startMs: Int
    let endMs: Int
    let ayahPass: Int
    let ayahTimes: Int
    let rangePass: Int
    let rangeTimes: Int

    var ref: AyahRef { AyahRef(surah: surah, ayah: ayah) }
}

enum RepeatPlanner {
    static func clips(_ plan: RepeatPlan, timing: SurahTiming, reciterId: Int) -> [AyahClip] {
        guard plan.surah == timing.surah, plan.fromAyah >= 1, plan.fromAyah <= plan.toAyah,
              plan.ayahTimes >= 1, plan.rangeTimes >= 0, plan.clipCount <= RepeatPlan.maxClips else { return [] }
        var out: [AyahClip] = []
        for rangePass in 1...(plan.isEndless ? 1 : plan.rangeTimes) {
            for ayah in plan.fromAyah...plan.toAyah {
                guard let row = timing.row(ayah), row.endMs > row.startMs else { continue }
                for ayahPass in 1...plan.ayahTimes {
                    out.append(AyahClip(reciterId: reciterId, surah: plan.surah, ayah: ayah, startMs: row.startMs, endMs: row.endMs,
                                        ayahPass: ayahPass, ayahTimes: plan.ayahTimes, rangePass: rangePass, rangeTimes: plan.rangeTimes))
                }
            }
        }
        return out
    }

    static func nextAyahStart(_ clips: [AyahClip], _ i: Int) -> Int? {
        guard clips.indices.contains(i) else { return nil }
        let here = clips[i]
        return clips.indices.first { $0 > i && clips[$0].ayahPass == 1 && (clips[$0].ayah != here.ayah || clips[$0].rangePass != here.rangePass) }
    }

    static func previousAyahStart(_ clips: [AyahClip], _ i: Int) -> Int? {
        guard clips.indices.contains(i) else { return nil }
        var start = i
        while start > 0, clips[start - 1].ayah == clips[i].ayah, clips[start - 1].rangePass == clips[i].rangePass { start -= 1 }
        if start == 0 { return 0 }
        var prev = start - 1
        while prev > 0, clips[prev - 1].ayah == clips[start - 1].ayah, clips[prev - 1].rangePass == clips[start - 1].rangePass { prev -= 1 }
        return prev
    }
}

// MARK: - Network

enum MobileDataPolicy: String, CaseIterable, Sendable {
    case ask, allow, wifi

    var label: String {
        switch self {
        case .ask: "اسأل أول مرة"
        case .allow: "مسموح"
        case .wifi: "الشبكة اللاسلكية فقط"
        }
    }

    static var current: MobileDataPolicy {
        get { MobileDataPolicy(rawValue: UserDefaults.standard.string(forKey: "recitation.mobile_data") ?? "") ?? .ask }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "recitation.mobile_data") }
    }
}

/// Whether the device is on an expensive (cellular) or constrained network right now.
@MainActor
@Observable
final class NetworkMonitor {
    static let shared = NetworkMonitor()
    private(set) var isMetered = false
    private(set) var isExpensive = false
    private(set) var isOnline = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            let metered = online && (path.isExpensive || path.isConstrained)
            let expensive = path.isExpensive
            Task { @MainActor in
                NetworkMonitor.shared.isOnline = online
                NetworkMonitor.shared.isMetered = metered
                NetworkMonitor.shared.isExpensive = expensive
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    var blocksStreaming: Bool { MobileDataPolicy.current != .allow && isMetered }
}
