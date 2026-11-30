import CoreGraphics
import Testing
@testable import QuranApp

struct VideoPlanTests {
    private func ayah(_ n: Int, _ page: Int) -> AyahMarker {
        AyahMarker(page: page, verseKey: "2:\(n)", surahNumber: 2, surahNameAr: "البقرة", surahNameEn: "", ayahNumber: n,
                   textUthmani: "", textImlaei: "", juz: 3, hizb: 5, rub: 1, isSajdah: false, sajdahNumber: 0,
                   centerX: 0, centerY: 0, rects: [])
    }

    private let timing = SurahTiming(surah: 2, ayahs: [
        AyahTiming(ayah: 255, startMs: 100_000, endMs: 154_000),
        AyahTiming(ayah: 256, startMs: 154_000, endMs: 180_000),
        AyahTiming(ayah: 257, startMs: 180_000, endMs: 210_000),
    ])
    private var run: [AyahMarker] { [ayah(255, 42), ayah(256, 42), ayah(257, 43)] }
    private let range = ClipRange(startMs: 100_000, endMs: 210_000)

    @Test func onePicturePerAyah() {
        #expect(VideoPlan.segments(run, timing: timing, range: range, highlight: true) == [
            VideoSegment(page: 42, highlight: "2:255", durationMs: 54_000),
            VideoSegment(page: 42, highlight: "2:256", durationMs: 26_000),
            VideoSegment(page: 43, highlight: "2:257", durationMs: 30_000),
        ])
    }

    @Test func onePicturePerPageWithoutHighlight() {
        #expect(VideoPlan.segments(run, timing: timing, range: range, highlight: false) == [
            VideoSegment(page: 42, highlight: nil, durationMs: 80_000),
            VideoSegment(page: 43, highlight: nil, durationMs: 30_000),
        ])
    }

    @Test func picturesLastAsLongAsTheClip() {
        let segs = VideoPlan.segments(run, timing: timing, range: ClipRange(startMs: 0, endMs: 210_000), highlight: true)
        #expect(segs.map(\.durationMs).reduce(0, +) == 210_000)
        #expect(segs.first?.durationMs == 154_000)
    }

    @Test func flashesFoldIntoPrevious() {
        let tight = SurahTiming(surah: 2, ayahs: [
            AyahTiming(ayah: 255, startMs: 0, endMs: 5_000), AyahTiming(ayah: 256, startMs: 5_000, endMs: 5_300),
            AyahTiming(ayah: 257, startMs: 5_300, endMs: 9_000),
        ])
        let segs = VideoPlan.segments(run, timing: tight, range: ClipRange(startMs: 0, endMs: 9_000), highlight: true)
        #expect(segs.allSatisfy { $0.durationMs >= VideoPlan.minSegmentMs })
        #expect(segs.map(\.durationMs).reduce(0, +) == 9_000)
        #expect(segs.map(\.highlight) == ["2:255", "2:257"])
    }
}
