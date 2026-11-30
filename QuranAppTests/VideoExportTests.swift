import AVFoundation
import Testing
import UIKit
@testable import QuranApp

struct VideoExportTests {
    /// 3 s of silence as AAC in .m4a.
    private func silentAudio() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "silence-\(UUID().uuidString).m4a")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
                                                               AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000])
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100 * 3)!
        buffer.frameLength = 44_100 * 3
        try file.write(from: buffer)
        return url
    }

    private func solid(_ color: UIColor) -> CGImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 200, height: 300), format: fmt).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
        }.cgImage!
    }

    @Test func writesVideoWithPassthroughAudio() async throws {
        let audio = try silentAudio()
        let paper = UIColor.white
        let frames = [(VideoExport.frame(card: UIImage(cgImage: solid(.red)), paper: paper)!, 1500),
                      (VideoExport.frame(card: UIImage(cgImage: solid(.blue)), paper: paper)!, 1500)]
        let out = FileManager.default.temporaryDirectory.appending(path: "test-\(UUID().uuidString).mp4")
        try await VideoExport.write(frames: frames, audio: audio, to: out)
        let asset = AVURLAsset(url: out)
        let video = try await asset.loadTracks(withMediaType: .video)
        let sound = try await asset.loadTracks(withMediaType: .audio)
        #expect(video.count == 1)
        #expect(sound.count == 1)
        #expect(try await video[0].load(.naturalSize) == CGSize(width: 1080, height: 1920))
        let seconds = try await asset.load(.duration).seconds
        #expect(abs(seconds - 3) < 0.6)
    }
}
