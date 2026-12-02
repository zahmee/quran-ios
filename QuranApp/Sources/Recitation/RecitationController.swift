import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// App-wide recitation player (spec 03 §A6). One `AVPlayer` with one surah file loaded at a time:
/// continuous play follows the timing table; a repeat plan jumps between exact ayah clips.
@MainActor
@Observable
final class RecitationController {
    static let networkError = "تعذّر تحميل التلاوة. تحقّق من الاتصال بالإنترنت."
    static let listError = "تعذّر تحميل قائمة القرّاء. تحقّق من الاتصال بالإنترنت."
    static let playbackError = "تعذّر تشغيل التلاوة."
    static let wifiOnlyError = "التلاوة عبر بيانات الجوال متوقفة. نزّل السورة عبر الشبكة اللاسلكية أو غيّر ذلك من الإعدادات."
    static let tooLongError = "المقطع طويل على هذا العدد من التكرار. قلّل الآيات أو مرات التكرار."
    static let speeds: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    // Observable state
    private(set) var active = false
    private(set) var isPlaying = false
    private(set) var buffering = false
    private(set) var current: AyahRef?
    private(set) var clip: AyahClip?
    private(set) var error: String?
    private(set) var startCount = 0
    private(set) var reciters: [Reciter] = []
    private(set) var reciterNames: [Int: String] = [:]
    private(set) var listLoading = false
    var mobileDataPrompt = false

    var speed: Double { didSet { defaults.set(speed, forKey: "recitation_speed"); applyRate() } }
    var followPage: Bool { didSet { defaults.set(followPage, forKey: "recitation_follow_page") } }
    var handlePos: Double { didSet { defaults.set(handlePos, forKey: "recitation_handle_pos") } }
    var handleOpacity: Int { didSet { defaults.set(handleOpacity, forKey: "recitation_handle_opacity") } }
    private(set) var repeatDefaults: (ayahTimes: Int, rangeTimes: Int)
    private(set) var reciterId: Int? { didSet { defaults.set(reciterId, forKey: "recitation_reciter_id") } }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var timings: [String: SurahTiming] = [:]
    @ObservationIgnored private var loadedSurah: Int?
    @ObservationIgnored private var mode: Mode = .idle
    @ObservationIgnored private var boundary: Any?
    @ObservationIgnored private var periodic: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var playingBeforeInterruption = false
    @ObservationIgnored private var promptContinuation: CheckedContinuation<MobileDataPolicy?, Never>?
    @ObservationIgnored var surahAyahCount: (Int) -> Int = { _ in 0 }
    @ObservationIgnored var neighbour: (AyahRef, Int) -> AyahRef? = { _, _ in nil }
    @ObservationIgnored var surahName: (Int) -> String = { String($0) }

    private enum Mode {
        case idle
        case continuous
        case plan(RepeatPlan, [AyahClip], Int)
    }

    init() {
        let d = UserDefaults.standard
        speed = d.object(forKey: "recitation_speed") as? Double ?? 1
        followPage = d.object(forKey: "recitation_follow_page") as? Bool ?? true
        handlePos = d.object(forKey: "recitation_handle_pos") as? Double ?? 0.62
        handleOpacity = d.object(forKey: "recitation_handle_opacity") as? Int ?? 85
        repeatDefaults = (d.object(forKey: "recitation_ayah_times") as? Int ?? 7, d.object(forKey: "recitation_range_times") as? Int ?? 1)
        reciterId = d.object(forKey: "recitation_reciter_id") as? Int
        player.automaticallyWaitsToMinimizeStalling = true
        periodic = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { self?.itemEnded(id) }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let resume = ((note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0) & AVAudioSession.InterruptionOptions.shouldResume.rawValue != 0
            MainActor.assumeIsolated {
                guard let self else { return }
                if type == .began {
                    self.playingBeforeInterruption = self.isPlaying
                    self.pause()
                } else if type == .ended, resume, self.playingBeforeInterruption {
                    self.playingBeforeInterruption = false
                    self.resume()
                }
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated { if reason == .oldDeviceUnavailable { self?.pause() } }
        }
        setupRemoteCommands()
    }

    // MARK: Reciters

    var reciter: Reciter? { reciters.first { $0.id == (reciterId ?? RecitationData.defaultReciterId) } ?? reciters.first }

    func loadReciters(force: Bool = false) async {
        guard reciters.isEmpty || force else { return }
        listLoading = true
        defer { listLoading = false }
        do {
            let all = try await RecitationData.reciters(force: force)
            reciterNames = Dictionary(all.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            reciters = RecitationData.sorted(all)
            if error == Self.listError { error = nil }
        } catch {
            if reciters.isEmpty { self.error = Self.listError }
        }
    }

    func selectReciter(_ r: Reciter) {
        guard r.id != reciter?.id || reciterId == nil else { return }
        reciterId = r.id
        loadedSurah = nil
        guard active, let current else { return }
        if case .plan(var plan, _, _) = mode {
            plan.fromAyah = min(max(current.ayah, plan.fromAyah), plan.toAyah)
            playPlan(plan)
        } else {
            playFrom(current)
        }
    }

    private func timing(_ reciter: Int, _ surah: Int) async throws -> SurahTiming {
        let key = "\(reciter):\(surah)"
        if let t = timings[key] { return t }
        let t = try await RecitationData.timing(reciter: reciter, surah: surah)
        timings[key] = t
        return t
    }

    // MARK: Start

    func playFrom(_ ref: AyahRef) {
        begin(ref) { reciter in
            let t = try await self.timing(reciter.id, ref.surah)
            try Task.checkCancellation()
            self.mode = .continuous
            try await self.load(reciter, surah: ref.surah)
            try Task.checkCancellation()
            await self.seek(ms: t.startOf(ref.ayah) ?? 0)
            try Task.checkCancellation()
            self.removeBoundary()
            self.play()
        }
    }

    func listenTo(_ ref: AyahRef) {
        var plan = RepeatPlan.single(ref)
        if case .plan(let p, _, _) = mode, p.fromAyah == p.toAyah { plan.ayahTimes = p.ayahTimes; plan.rangeTimes = p.rangeTimes }
        playPlan(plan)
    }

    func playPlan(_ plan: RepeatPlan) {
        if plan.ayahTimes > 1 || plan.rangeTimes != 1 {
            repeatDefaults = (plan.ayahTimes, plan.rangeTimes)
            defaults.set(plan.ayahTimes, forKey: "recitation_ayah_times")
            defaults.set(plan.rangeTimes, forKey: "recitation_range_times")
        }
        if plan.clipCount > RepeatPlan.maxClips {
            active = true
            error = Self.tooLongError
            return
        }
        begin(AyahRef(surah: plan.surah, ayah: plan.fromAyah)) { reciter in
            let t = try await self.timing(reciter.id, plan.surah)
            try Task.checkCancellation()
            let clips = RepeatPlanner.clips(plan, timing: t, reciterId: reciter.id)
            guard !clips.isEmpty else { throw PlayError.playback }
            self.mode = .plan(plan, clips, 0)
            try await self.load(reciter, surah: plan.surah)
            try Task.checkCancellation()
            await self.startClip(0)
        }
    }

    private enum PlayError: Error { case playback, wifi }

    private func begin(_ ref: AyahRef, _ body: @escaping (Reciter) async throws -> Void) {
        startCount += 1
        error = nil
        active = true
        buffering = true
        current = ref
        clip = nil
        startTask?.cancel()
        startTask = Task {
            await loadReciters()
            if Task.isCancelled { return }
            guard let reciter else { buffering = false; error = Self.listError; return }
            guard await mayStream(reciter, ref.surah), !Task.isCancelled else { return }
            do {
                try activateSession()
                try await body(reciter)
            } catch is CancellationError {
            } catch where Task.isCancelled || (error as? URLError)?.code == .cancelled {
                // A newer start replaced this one; its own outcome stands.
            } catch PlayError.wifi {
                fail(Self.wifiOnlyError)
            } catch PlayError.playback {
                fail(Self.playbackError)
            } catch {
                fail(Self.networkError)
            }
        }
    }

    private func fail(_ message: String) {
        error = message
        buffering = false
        isPlaying = false
        player.pause()
        updateNowPlaying()
    }

    /// Mobile-data check before playing (spec 03 §A4).
    private func mayStream(_ reciter: Reciter, _ surah: Int) async -> Bool {
        let net = NetworkMonitor.shared
        if !net.isMetered || RecitationDownloads.shared.localFile(reciter: reciter.id, surah: surah) != nil { return true }
        switch MobileDataPolicy.current {
        case .allow: return true
        case .wifi: fail(Self.wifiOnlyError); return false
        case .ask:
            promptContinuation?.resume(returning: nil)
            let choice = await withCheckedContinuation { cont in
                promptContinuation = cont
                mobileDataPrompt = true
            }
            switch choice {
            case .allow?: return true
            case .wifi?: fail(Self.wifiOnlyError); return false // stays visible (spec 03 §A4)
            default: close(); return false
            }
        }
    }

    /// Answer to the mobile-data prompt: `allow`, `wifi`, or nil for "not now".
    func answerPrompt(_ choice: MobileDataPolicy?) {
        mobileDataPrompt = false
        if let choice { MobileDataPolicy.current = choice }
        promptContinuation?.resume(returning: choice)
        promptContinuation = nil
        RecitationDownloads.shared.policyChanged()
    }

    private func activateSession() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playback, mode: .spokenAudio)
        try s.setActive(true)
    }

    private func load(_ reciter: Reciter, surah: Int) async throws {
        // A failed item never plays again, so a retry after a stream error needs a new one.
        if loadedSurah == surah, let loaded = player.currentItem, loaded.status != .failed, loaded.error == nil { return }
        let url = RecitationDownloads.shared.localFile(reciter: reciter.id, surah: surah) ?? reciter.surahURL(surah)
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            let failed = item.status == .failed
            let underlying = item.error as? URLError
            Task { @MainActor in
                guard failed, let self else { return }
                if NetworkMonitor.shared.blocksStreaming { self.fail(Self.wifiOnlyError) }
                else { self.fail(underlying != nil ? Self.networkError : Self.playbackError) }
            }
        }
        player.replaceCurrentItem(with: item)
        loadedSurah = surah
        if let t = try? await timing(reciter.id, surah) { prefetchTiming(after: t) }
    }

    private func prefetchTiming(after t: SurahTiming) {
        guard let reciter, t.surah < 114 else { return }
        let next = t.surah + 1
        Task { _ = try? await timing(reciter.id, next) }
    }

    private func seek(ms: Int) async {
        await player.seek(to: CMTime(value: CMTimeValue(ms), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: Clips

    private func startClip(_ i: Int) async {
        guard case .plan(let plan, let clips, _) = mode, clips.indices.contains(i) else { return }
        mode = .plan(plan, clips, i)
        let c = clips[i]
        clip = c
        current = c.ref
        if loadedSurah != c.surah, let reciter { try? await load(reciter, surah: c.surah) }
        await seek(ms: c.startMs)
        removeBoundary()
        boundary = player.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTime(value: CMTimeValue(c.endMs), timescale: 1000))], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.clipEnded() }
        }
        play()
    }

    private func clipEnded() {
        guard case .plan(let plan, let clips, let i) = mode else { return }
        if i + 1 < clips.count {
            Task { await startClip(i + 1) }
        } else if plan.isEndless {
            Task { await startClip(0) }
        } else {
            player.pause()
            removeBoundary()
            isPlaying = false
            mode = .plan(plan, clips, clips.count)
            updateNowPlaying()
        }
    }

    private func removeBoundary() {
        if let boundary { player.removeTimeObserver(boundary) }
        boundary = nil
    }

    // MARK: Continuous end of surah

    private func itemEnded(_ item: ObjectIdentifier?) {
        guard let playing = player.currentItem, item == ObjectIdentifier(playing) else { return }
        if case .plan = mode { clipEnded(); return }
        guard case .continuous = mode, let surah = loadedSurah, surah < 114, let reciter else {
            isPlaying = false
            return
        }
        let next = surah + 1
        current = AyahRef(surah: next, ayah: 1)
        Task {
            guard await mayStream(reciter, next) else { return }
            do {
                _ = try await timing(reciter.id, next)
                try await load(reciter, surah: next)
                await seek(ms: 0)
                play()
            } catch { fail(Self.networkError) }
        }
    }

    // MARK: Controls

    private func play() {
        player.playImmediately(atRate: Float(speed))
        isPlaying = true
        updateNowPlaying()
    }

    private func resume() {
        guard active, player.currentItem != nil else { return }
        play()
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func togglePlay() {
        if error != nil || player.currentItem == nil {
            if case .plan(let plan, _, _) = mode { playPlan(plan) } else if let current { playFrom(current) }
            return
        }
        if isPlaying { pause(); return }
        if case .plan(_, let clips, let i) = mode, i >= clips.count {
            Task { await startClip(0) }
            return
        }
        play()
    }

    func next() { step(1) }
    func previous() { step(-1) }

    private func step(_ dir: Int) {
        if case .plan(let plan, let clips, let i) = mode {
            if plan.fromAyah == plan.toAyah, let cur = current, let target = neighbour(cur, dir) {
                var p = RepeatPlan.single(target)
                p.ayahTimes = plan.ayahTimes
                p.rangeTimes = plan.rangeTimes
                playPlan(p)
            } else if let j = dir > 0 ? RepeatPlanner.nextAyahStart(clips, min(i, clips.count - 1))
                        : RepeatPlanner.previousAyahStart(clips, min(i, clips.count - 1)) {
                Task { await startClip(j) }
            }
            return
        }
        guard let cur = current, let target = neighbour(cur, dir), let reciter else { return }
        if target.surah == loadedSurah, let t = timings["\(reciter.id):\(target.surah)"], let start = t.startOf(target.ayah) {
            current = target
            Task { await seek(ms: start) }
        } else {
            playFrom(target)
        }
    }

    func close() {
        startTask?.cancel()
        player.pause()
        removeBoundary()
        player.replaceCurrentItem(with: nil)
        loadedSurah = nil
        mode = .idle
        active = false
        isPlaying = false
        buffering = false
        current = nil
        clip = nil
        error = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func applyRate() {
        player.defaultRate = Float(speed)
        if isPlaying { player.rate = Float(speed) }
        updateNowPlaying()
    }

    var currentPlan: RepeatPlan? {
        if case .plan(let p, _, _) = mode { return p }
        return nil
    }

    // MARK: Tick

    private func tick() {
        guard active else { return }
        let status = player.timeControlStatus
        buffering = error == nil && (status == .waitingToPlayAtSpecifiedRate || (startTask != nil && player.currentItem == nil && isPlaying))
        if status == .playing { buffering = false }
        if case .continuous = mode, let surah = loadedSurah, let reciter {
            let ms = Int(player.currentTime().seconds * 1000)
            if let t = timings["\(reciter.id):\(surah)"] {
                let ayah = t.ayahAt(ms) ?? 1
                if current != AyahRef(surah: surah, ayah: ayah) {
                    current = AyahRef(surah: surah, ayah: ayah)
                    updateNowPlaying()
                    if ayah >= surahAyahCount(surah) - 2 { prefetchTiming(after: t) }
                }
            }
        }
    }

    // MARK: Now Playing & remote commands (spec 03 §A9)

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.togglePlay() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.previous() }; return .success }
        c.skipForwardCommand.isEnabled = false
        c.skipBackwardCommand.isEnabled = false
    }

    private func updateNowPlaying() {
        guard active, let current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: clip == nil ? "سورة \(surahName(current.surah))"
                : "سورة \(surahName(current.surah)) • الآية \(Arabic.digits(current.ayah))",
            MPMediaItemPropertyArtist: reciter?.name ?? "",
            MPMediaItemPropertyAlbumTitle: "نتلو",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime().seconds,
        ]
        if clip == nil { info[MPMediaItemPropertyAlbumTrackNumber] = current.surah }
        if let d = player.currentItem?.duration, d.isNumeric { info[MPMediaItemPropertyPlaybackDuration] = d.seconds }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Labels

    static func formatSpeed(_ v: Double) -> String {
        let h = Int((v * 100).rounded())
        let whole = h / 100, frac = h % 100
        let text = frac == 0 ? "\(whole)" : frac % 10 == 0 ? "\(whole).\(frac / 10)" : "\(whole).\(frac)"
        return Arabic.digits(text).replacingOccurrences(of: ".", with: "٫") + "×"
    }

    var repeatLabel: String? {
        guard let c = clip else { return nil }
        if c.ayahTimes > 1 { return "\(Arabic.digits(c.ayahPass)) من \(Arabic.digits(c.ayahTimes))" }
        if c.rangeTimes > 1 { return "\(Arabic.digits(c.rangePass)) من \(Arabic.digits(c.rangeTimes))" }
        if c.rangeTimes == 0 { return "∞" }
        return nil
    }
}
