import CoreGraphics
import Testing
@testable import QuranApp

/// Full-screen controls must never lie over the page: beside the camera in portrait, in the side
/// gutters on a landscape iPhone, and in a strip of their own where there is neither.
struct CornerControlsTests {
    private func layout(safeTop: CGFloat = 0, sideInset: CGFloat = 0, margin: CGFloat = 8, screenHeight: CGFloat,
                        button: CGFloat = 40, showsPage: Bool = true, model: String) -> CornerControls {
        CornerControls.layout(safeTop: safeTop, sideInset: sideInset, margin: margin, screenHeight: screenHeight,
                              button: button, showsPage: showsPage, model: model)
    }

    @Test func portraitIPhoneKeepsThemBesideTheCamera() {
        let island = layout(safeTop: 59, screenHeight: 874, model: "iPhone18,1")
        #expect(island == .besideCamera(pageTop: 49))
        #expect(island.pageTop == 49)
        #expect(layout(safeTop: 47, screenHeight: 844, model: "iPhone14,5") == .besideCamera(pageTop: 34))
    }

    @Test func landscapeIslandPhoneStacksAllOfThemInTheGutters() {
        // 402 pt tall, island 126 pt: 138 pt above it, 134 pt once the top padding is kept; three
        // 40 pt controls need 120 pt.
        let c = layout(sideInset: 62, screenHeight: 402, model: "iPhone18,1")
        #expect(c == .gutters(restore: true))
        #expect(c.pageTop == 0)
        #expect(c.inGutters)
    }

    @Test func landscapeNotchPhoneDropsRestore() {
        // iPhone 13: 390 pt tall, notch 172 pt: 105 pt free, room for two controls but not three.
        #expect(layout(sideInset: 47, screenHeight: 390, model: "iPhone14,5") == .gutters(restore: false))
        // Without the page number, restore takes its place.
        #expect(layout(sideInset: 47, screenHeight: 390, showsPage: false, model: "iPhone14,5") == .gutters(restore: true))
    }

    @Test func widestNotchOnASmallPhoneFallsBackToAStrip() {
        // 12 mini: 375 pt tall, notch 228 pt: 69.5 pt free, less than two 40 pt controls.
        #expect(layout(sideInset: 50, screenHeight: 375, model: "iPhone13,1") == .strip(height: 44))
        // Small buttons fit: two of 32 pt.
        #expect(layout(sideInset: 50, screenHeight: 375, button: 32, model: "iPhone13,1") == .gutters(restore: false))
    }

    @Test func gutterNarrowerThanAButtonFallsBackToAStrip() {
        #expect(layout(sideInset: 47, margin: 0, screenHeight: 390, button: 48, model: "iPhone14,5") == .strip(height: 52))
    }

    @Test func noCameraAndNoGutterGetsAStripOfItsOwn() {
        // iPad with the status bar hidden, and a Home-button iPhone in either orientation.
        let iPad = layout(screenHeight: 1376, model: "iPad16,1")
        #expect(iPad == .strip(height: 44))
        #expect(!iPad.inGutters)
        #expect(layout(screenHeight: 375, button: 32, model: "iPhone14,6") == .strip(height: 36))
        // With a top inset the row sits against the top edge, and the strip is never shorter than the inset.
        #expect(layout(safeTop: 24, screenHeight: 1376, model: "iPad16,1") == .strip(height: 40))
        #expect(layout(safeTop: 32, screenHeight: 1376, button: 24, model: "iPad16,1") == .strip(height: 32))
    }
}
