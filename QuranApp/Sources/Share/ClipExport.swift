import AVFoundation
import UIKit

/// Start/end of the recitation clip inside the surah file (spec 03 §B5).
struct ClipRange: Hashable, Sendable {
    let startMs: Int
    let endMs: Int
    var durationMs: Int { endMs - startMs }

    static let minOpeningMs = 1500
    static let maxDurationMs = 20 * 60 * 1000

    static func range(_ t: SurahTiming, from: Int, to: Int, withOpening: Bool) -> ClipRange? {
        guard let s = from == 1 && withOpening ? 0 : t.row(from)?.startMs, let e = t.endOf(to), e > s else { return nil }
        return ClipRange(startMs: s, endMs: e)
    }

    static func hasOpening(_ t: SurahTiming) -> Bool { (t.row(1)?.startMs ?? 0) >= minOpeningMs }
}

struct VideoSegment: Hashable, Sendable {
    let page: Int
    let highlight: String?
    var durationMs: Int
}

/// Pictures of a recitation video and how long each stays (port of Android `VideoPlan`).
enum VideoPlan {
    static let minSegmentMs = 600

    static func segments(_ ayahs: [AyahMarker], timing: SurahTiming, range: ClipRange, highlight: Bool) -> [VideoSegment] {
        guard !ayahs.isEmpty, range.durationMs > 0 else { return [] }
        var starts = ayahs.enumerated().map { i, a in
            i == 0 ? range.startMs : min(max(timing.row(a.ayahNumber)?.startMs ?? range.startMs, range.startMs), range.endMs)
        }
        for i in 1..<starts.count { starts[i] = max(starts[i - 1], starts[i]) }
        let raw = ayahs.indices.map { i in
            VideoSegment(page: ayahs[i].page, highlight: highlight ? ayahs[i].verseKey : nil,
                         durationMs: (i == ayahs.count - 1 ? range.endMs : starts[i + 1]) - starts[i])
        }
        return foldShort(mergeSame(raw))
    }

    private static func mergeSame(_ segs: [VideoSegment]) -> [VideoSegment] {
        var out: [VideoSegment] = []
        for s in segs {
            if let last = out.last, last.page == s.page, last.highlight == s.highlight {
                out[out.count - 1].durationMs += s.durationMs
            } else { out.append(s) }
        }
        return out
    }

    private static func foldShort(_ segs: [VideoSegment]) -> [VideoSegment] {
        guard segs.count >= 2 else { return segs }
        var out: [VideoSegment] = []
        var carry = 0
        for s in segs {
            let length = s.durationMs + carry
            carry = 0
            if length < minSegmentMs {
                if out.isEmpty { carry = length } else { out[out.count - 1].durationMs += length }
            } else {
                var c = s
                c.durationMs = length
                out.append(c)
            }
        }
        if out.isEmpty {
            var first = segs[0]
            first.durationMs = segs.map(\.durationMs).reduce(0, +)
            return [first]
        }
        if carry > 0 { out[out.count - 1].durationMs += carry }
        return mergeSame(out)
    }
}

enum ClipExportError: LocalizedError {
    case noTiming, tooLong, mobileData, network, failed

    func message(video: Bool) -> String {
        let what = video ? "الفيديو" : "المقطع"
        switch self {
        case .noTiming: return "لا يتوفر توقيت هذه الآيات عند هذا القارئ."
        case .tooLong: return "المقطع أطول من عشرين دقيقة. اختر آيات أقل."
        case .mobileData: return "أنت على بيانات الجوال، والتلاوة لا تُجلب عليها إلا إن سمحت بذلك في إعدادات التلاوة. السور المحمّلة تعمل بلا إنترنت."
        case .network: return "تعذّر جلب التلاوة. تحقّق من الاتصال، أو حمّل السورة لتعمل بلا إنترنت."
        case .failed: return "تعذّر تجهيز \(what)."
        }
    }
}

/// Audio clip export: cut, fade in 120 ms / out 300 ms, AAC in .m4a (spec 03 §B5).
enum AudioClipExport {
    static var dir: URL {
        let d = FileManager.default.temporaryDirectory.appending(path: "shared")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        // Old share files (> 1 h) are removed whenever a new one is made.
        let old = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in old where ((try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now) < .now.addingTimeInterval(-3600) {
            try? FileManager.default.removeItem(at: f)
        }
        return d
    }

    static func fileName(_ ayahs: [AyahMarker], reciter: String) -> String {
        let span = ShareText.spanLabel(ayahs).replacingOccurrences(of: " • الآيات", with: "").replacingOccurrences(of: " • الآية", with: "")
        let raw = "\(span) - \(reciter)"
        return String(raw.map { "\\/:*?\"<>|".contains($0) ? " " : $0 }).trimmingCharacters(in: .whitespaces)
    }

    /// Source: downloaded surah file if present, else a local copy fetched once into the temp folder.
    @MainActor static func source(reciter: Reciter, surah: Int, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        if let local = RecitationDownloads.shared.localFile(reciter: reciter.id, surah: surah) { return local }
        let tmp = FileManager.default.temporaryDirectory.appending(path: "recitation-\(reciter.id)-\(surah).mp3")
        if FileManager.default.fileExists(atPath: tmp.path(percentEncoded: false)) { return tmp }
        if NetworkMonitor.shared.blocksStreaming { throw ClipExportError.mobileData }
        var request = URLRequest(url: reciter.surahURL(surah))
        request.allowsExpensiveNetworkAccess = MobileDataPolicy.current == .allow
        do {
            let (url, resp) = try await URLSession.shared.download(for: request, delegate: ProgressDelegate(progress))
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw ClipExportError.network }
            try? FileManager.default.removeItem(at: tmp)
            try FileManager.default.moveItem(at: url, to: tmp)
            return tmp
        } catch let e as ClipExportError { throw e } catch { throw ClipExportError.network }
    }

    static func export(source: URL, range: ClipRange, name: String) async throws -> URL {
        guard range.durationMs <= ClipRange.maxDurationMs else { throw ClipExportError.tooLong }
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw ClipExportError.failed }
        let comp = AVMutableComposition()
        guard let out = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ClipExportError.failed }
        let start = CMTime(value: CMTimeValue(range.startMs), timescale: 1000)
        let duration = CMTime(value: CMTimeValue(range.durationMs), timescale: 1000)
        try out.insertTimeRange(CMTimeRange(start: start, duration: duration), of: track, at: .zero)

        let params = AVMutableAudioMixInputParameters(track: out)
        params.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 120, timescale: 1000)))
        let fadeOut = CMTime(value: 300, timescale: 1000)
        params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: duration - fadeOut, duration: fadeOut))
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]

        let target = dir.appending(path: name + ".m4a")
        try? FileManager.default.removeItem(at: target)
        guard let session = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetAppleM4A) else { throw ClipExportError.failed }
        session.audioMix = mix
        do { try await session.export(to: target, as: .m4a) } catch { throw ClipExportError.failed }
        return target
    }
}

final class ProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let progress: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?

    init(_ progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [progress] p, _ in progress(p.fractionCompleted) }
    }
}

/// 1080×1920 H.264 video of the page stills, with the m4a passed through (spec 03 §B6).
enum VideoExport {
    static let size = CGSize(width: 1080, height: 1920)

    static func frame(card: UIImage, paper: UIColor) -> CGImage? {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            paper.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let margin: CGFloat = 48
            let s = min((size.width - 2 * margin) / card.size.width, (size.height - 2 * margin) / card.size.height)
            let w = card.size.width * s, h = card.size.height * s
            card.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }.cgImage
    }

    static func write(frames: [(CGImage, Int)], audio: URL, to target: URL) async throws {
        try? FileManager.default.removeItem(at: target)
        let writer = try AVAssetWriter(outputURL: target, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = false
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000, AVVideoMaxKeyFrameIntervalKey: 20,
                                              AVVideoMaxKeyFrameIntervalDurationKey: 10],
        ])
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(video)

        let audioAsset = AVURLAsset(url: audio)
        guard let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first else { throw ClipExportError.failed }
        let reader = try AVAssetReader(asset: audioAsset)
        let readerOut = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
        reader.add(readerOut)
        let formatHint = try await audioTrack.load(.formatDescriptions).first
        let audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: formatHint)
        audioIn.expectsMediaDataInRealTime = false
        writer.add(audioIn)

        guard writer.startWriting(), reader.startReading() else { throw ClipExportError.failed }
        writer.startSession(atSourceTime: .zero)

        // Video (stills at 2 fps) and audio must be fed interleaved, each when its input is ready.
        let feeder = Feeder(frames: frames, video: video, adaptor: adaptor, audio: audioIn, audioOut: readerOut)
        await feeder.run()
        await writer.finishWriting()
        guard writer.status == .completed, !feeder.failed else { throw ClipExportError.failed }
    }

    private final class Feeder: @unchecked Sendable {
        let frames: [(CGImage, Int)]
        let video: AVAssetWriterInput
        let adaptor: AVAssetWriterInputPixelBufferAdaptor
        let audio: AVAssetWriterInput
        let audioOut: AVAssetReaderTrackOutput
        let total: Int
        var t = 0
        var frameIndex = 0
        var segmentEnd: Int
        var failed = false

        init(frames: [(CGImage, Int)], video: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor,
             audio: AVAssetWriterInput, audioOut: AVAssetReaderTrackOutput) {
            self.frames = frames
            self.video = video
            self.adaptor = adaptor
            self.audio = audio
            self.audioOut = audioOut
            total = frames.map(\.1).reduce(0, +)
            segmentEnd = frames.first?.1 ?? 0
        }

        func run() async {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let group = DispatchGroup()
                group.enter()
                group.enter()
                video.requestMediaDataWhenReady(on: DispatchQueue(label: "natlu.video")) { [self] in
                    while video.isReadyForMoreMediaData {
                        if t > total || frames.isEmpty {
                            video.markAsFinished()
                            group.leave()
                            return
                        }
                        while frameIndex < frames.count - 1, t >= segmentEnd {
                            frameIndex += 1
                            segmentEnd += frames[frameIndex].1
                        }
                        guard let pool = adaptor.pixelBufferPool,
                              let buffer = VideoExport.pixelBuffer(frames[frameIndex].0, pool: pool),
                              adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(t), timescale: 1000)) else {
                            failed = true
                            video.markAsFinished()
                            group.leave()
                            return
                        }
                        t += 500
                    }
                }
                audio.requestMediaDataWhenReady(on: DispatchQueue(label: "natlu.audio")) { [self] in
                    while audio.isReadyForMoreMediaData {
                        guard let sample = audioOut.copyNextSampleBuffer() else {
                            audio.markAsFinished()
                            group.leave()
                            return
                        }
                        audio.append(sample)
                    }
                }
                group.notify(queue: .global()) { cont.resume() }
            }
        }
    }

    fileprivate static func pixelBuffer(_ image: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
        return buffer
    }
}
