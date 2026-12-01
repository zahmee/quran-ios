import CoreGraphics
import Testing
@testable import QuranApp

struct DisplayCornerTests {
    @Test func iPhone13LeavesHalfTheOldGap() {
        let c = DisplayCorner.forModel("iPhone14,5")
        #expect(c.pageGap(margin: 8) == 9)
        #expect(c.pageGap(margin: 0) == 23)
    }

    @Test func iPhone16ProMaxNeedsAboutTheOldGap() {
        let c = DisplayCorner.forModel("iPhone17,2")
        #expect(c.pageGap(margin: 8) == 17)
        #expect(c.pageGap(margin: 0) == 35)
    }

    @Test func widerMarginNeedsLessRoom() {
        let c = DisplayCorner.forModel("iPhone17,1")
        let gaps = [0, 8, 14, 22].map { c.pageGap(margin: CGFloat($0)) }
        #expect(gaps == gaps.sorted(by: >))
        // A margin between two measured ones takes the smaller margin's (larger) gap.
        #expect(c.pageGap(margin: 10) == c.pageGap(margin: 8))
    }

    @Test func unknownIPhoneAssumesTheLargestCorner() {
        let c = DisplayCorner.forModel("iPhone99,1")
        for model in ["iPhone14,5", "iPhone17,2", "iPhone18,4", "iPhone10,6"] {
            let known = DisplayCorner.forModel(model)
            for m in DisplayCorner.margins { #expect(c.pageGap(margin: m) >= known.pageGap(margin: m)) }
        }
    }

    @Test func iPadsKeepTheOldGap() {
        #expect(DisplayCorner.forModel("iPad16,4").pageGap(margin: 8) == 18)
    }

    @Test func curveFallsFromTheSideToTheBottom() {
        let c = DisplayCorner.forModel("iPhone14,5")
        #expect(c.rise(at: 0) == c.extent)
        #expect(c.rise(at: c.extent) == 0)
        #expect(c.rise(at: 10) > c.rise(at: 20))
        // The inset for a lift is where the curve has come down to it.
        let x = c.inset(lift: 6)
        #expect(abs(c.rise(at: x) - 6) < 0.1)
        #expect(c.inset(lift: c.extent) == 0)
    }
}
