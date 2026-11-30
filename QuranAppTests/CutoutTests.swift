import CoreGraphics
import Testing
@testable import QuranApp

struct CutoutTests {
    @Test func iPhone13NotchIsMuchWiderThanTheIsland() {
        let notch = CameraCutout.forScreen(safeTop: 47, model: "iPhone14,5")
        #expect(notch.width == 172)
        #expect(notch.bottom == 34)
        // 390 pt screen: 109 pt on each side, 105 pt once the 4 pt gap is kept.
        #expect(notch.ear(screenWidth: 390, gap: 4) == 105)
    }

    @Test func olderNotchesAreWider() {
        #expect(CameraCutout.forScreen(safeTop: 47, model: "iPhone13,2").width == 220)
        #expect(CameraCutout.forScreen(safeTop: 44, model: "iPhone11,2").width == 219)
        #expect(CameraCutout.forScreen(safeTop: 48, model: "iPhone12,1").width == 241)
        #expect(CameraCutout.forScreen(safeTop: 50, model: "iPhone14,4").bottom == 36)
    }

    @Test func unknownNotchAssumesTheWidest() {
        let c = CameraCutout.forScreen(safeTop: 47, model: "arm64")
        #expect(c.width == 241)
        #expect(c.bottom == 36)
    }

    @Test func dynamicIslandIsTheSameEverywhere() {
        let pro = CameraCutout.forScreen(safeTop: 59, model: "iPhone15,2")
        let proMax = CameraCutout.forScreen(safeTop: 62, model: "iPhone18,2")
        #expect(pro.width == 126 && proMax.width == 126)
        #expect(pro.bottom == 49)
        #expect(proMax.bottom == 52)
        #expect(proMax.ear(screenWidth: 440, gap: 4) == 153)
    }

    @Test func noCutoutKeepsTheWholeInset() {
        let landscape = CameraCutout.forScreen(safeTop: 0, model: "iPhone14,5")
        #expect(landscape.width == 0 && landscape.bottom == 0)
        let iPad = CameraCutout.forScreen(safeTop: 24, model: "iPad16,1")
        #expect(iPad.width == 0 && iPad.bottom == 24)
    }
}
