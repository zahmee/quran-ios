import CoreGraphics
import Testing
@testable import QuranApp

struct JuzLayoutTests {
    @Test func evenSplit() {
        #expect(JuzLayout.position(of: 1) == (1, 1, 21))
        #expect(JuzLayout.position(of: 21) == (1, 21, 21))
        #expect(JuzLayout.position(of: 22) == (2, 1, 20))
        #expect(JuzLayout.position(of: 581) == (29, 20, 20))
        #expect(JuzLayout.position(of: 582) == (30, 1, 23))
        #expect(JuzLayout.position(of: 604) == (30, 23, 23))
    }
}

struct ArabicTests {
    @Test func digits() {
        #expect(Arabic.digits(604) == "٦٠٤")
        #expect(Arabic.percent(45) == "٤٥٪")
        #expect(Arabic.parseInt("٢٥٥") == 255)
        #expect(Arabic.duration(75) == "١:١٥")
    }

    /// 十 and ⑩ have a numeric value of 10; turning that into one Character used to crash.
    @Test func parseIgnoresMultiDigitNumerals() {
        #expect(Arabic.parseInt("十") == nil)
        #expect(Arabic.parseInt("⑩5") == 5)
        #expect(Arabic.parseInt("۱۲") == 12)
        #expect(GoToPageSheet.filtered("4十5٦77") == "4567")
        #expect(GoToPageSheet.page(from: "٦٠٥") == nil)
        #expect(GoToPageSheet.page(from: "٦٠٤") == 604)
    }
}

struct HitTestTests {
    private func marker(_ key: String, rects: [AyahRect], cx: CGFloat, cy: CGFloat) -> AyahMarker {
        AyahMarker(page: 2, verseKey: key, surahNumber: 2, surahNameAr: "", surahNameEn: "", ayahNumber: 1,
                   textUthmani: "", textImlaei: "", juz: 1, hizb: 1, rub: 1, isSajdah: false, sajdahNumber: nil,
                   centerX: cx, centerY: cy, rects: rects)
    }

    @Test func gapPicksNearestBand() {
        let a = marker("2:1", rects: [AyahRect(x: 0, y: 0, w: 1000, h: 100)], cx: 900, cy: 50)
        let b = marker("2:2", rects: [AyahRect(x: 0, y: 118, w: 1000, h: 100)], cx: 50, cy: 170)
        // In the 18 px gap, just under a's band: a is nearer even though b's marker is closer in x.
        #expect(AyahHitTest.pick([a, b], 60, 104)?.verseKey == "2:1")
        #expect(AyahHitTest.pick([a, b], 500, 150)?.verseKey == "2:2")
    }
}
