import CoreGraphics
import SwiftUI
import Testing
@testable import QuranApp

/// Full-screen controls must never lie over the page: beside the camera in portrait, in a column on
/// the camera's side of a landscape iPhone, and in a strip of their own where there is neither.
struct CornerControlsTests {
    private func layout(safeTop: CGFloat = 0, sideInset: CGFloat = 0, cameraLeading: Bool? = true, margin: CGFloat = 8,
                        screenHeight: CGFloat, bottomGap: CGFloat = 0, button: CGFloat = 40, showsPage: Bool = true,
                        model: String) -> CornerControls {
        let sides = PageSides.layout(leadingInset: sideInset, trailingInset: sideInset, cameraLeading: cameraLeading,
                                     margin: margin, model: model)
        return CornerControls.layout(safeTop: safeTop, sideInset: sideInset, sides: sides, screenHeight: screenHeight,
                                     bottomGap: bottomGap, button: button, showsPage: showsPage, model: model)
    }

    @Test func portraitIPhoneKeepsThemBesideTheCamera() {
        let island = layout(safeTop: 59, screenHeight: 874, model: "iPhone18,1")
        #expect(island == .besideCamera(pageTop: 49))
        #expect(island.pageTop == 49)
        #expect(layout(safeTop: 47, screenHeight: 844, model: "iPhone14,5") == .besideCamera(pageTop: 34))
    }

    @Test func landscapeIslandPhoneStandsThemBesideTheCamera() {
        // iPhone 18 Pro: 402 pt tall, island 126 pt: 134 pt above it once the top padding is kept,
        // three 40 pt controls; restore goes just below the island. The room is the island's 52 pt
        // and the 8 pt margin.
        let c = layout(sideInset: 62, screenHeight: 402, bottomGap: 18, model: "iPhone19,2")
        #expect(c == .column(.init(leading: true, width: 60, above: 3, belowTop: 268, restore: true)))
        #expect(c.pageTop == 0)
        #expect(c.inColumn)
        // Four 32 pt controls all fit above it.
        #expect(layout(sideInset: 62, screenHeight: 402, bottomGap: 18, button: 32, model: "iPhone19,2")
            == .column(.init(leading: true, width: 60, above: 4, belowTop: 268, restore: true)))
    }

    @Test func columnFollowsTheCamera() {
        let c = layout(sideInset: 62, cameraLeading: false, screenHeight: 402, bottomGap: 18, model: "iPhone19,2")
        #expect(c == .column(.init(leading: false, width: 60, above: 3, belowTop: 268, restore: true)))
        // While the camera's side is not known both sides keep the safe area, and the column takes the trailing one.
        #expect(layout(sideInset: 62, cameraLeading: nil, screenHeight: 402, bottomGap: 18, model: "iPhone19,2")
            == .column(.init(leading: false, width: 70, above: 3, belowTop: 268, restore: true)))
    }

    @Test func landscapeNotchPhoneSplitsThemAroundTheNotch() {
        // iPhone 13: 390 pt tall, notch 172 pt: 105 pt above it, two 40 pt controls; the page number
        // and restore go below it, down to the 9 pt gap under the page.
        #expect(layout(sideInset: 47, screenHeight: 390, bottomGap: 9, model: "iPhone14,5")
            == .column(.init(leading: true, width: 42, above: 2, belowTop: 285, restore: true)))
        #expect(layout(sideInset: 47, screenHeight: 390, bottomGap: 9, button: 32, model: "iPhone14,5")
            == .column(.init(leading: true, width: 42, above: 3, belowTop: 285, restore: true)))
    }

    @Test func widestNotchOnASmallPhoneFallsBackToAStrip() {
        // 12 mini: 375 pt tall, notch 228 pt: one 40 pt control above it and one below, not three.
        #expect(layout(sideInset: 50, screenHeight: 375, bottomGap: 7, model: "iPhone13,1") == .strip(height: 44))
        // Small buttons fit: two of 32 pt above, the page number below, and no room for restore.
        #expect(layout(sideInset: 50, screenHeight: 375, bottomGap: 7, button: 32, model: "iPhone13,1")
            == .column(.init(leading: true, width: 41, above: 2, belowTop: 305.5, restore: false)))
    }

    @Test func roomNarrowerThanAButtonFallsBackToAStrip() {
        // iPhone 13 with no edge margin: 34 pt beside the notch.
        #expect(layout(sideInset: 47, margin: 0, screenHeight: 390, button: 40, model: "iPhone14,5") == .strip(height: 44))
    }

    @Test func noCameraAndNoGutterGetsAStripOfItsOwn() {
        // iPad with the status bar hidden, and a Home-button iPhone in either orientation.
        let iPad = layout(screenHeight: 1376, model: "iPad16,1")
        #expect(iPad == .strip(height: 44))
        #expect(!iPad.inColumn)
        #expect(layout(screenHeight: 375, button: 32, model: "iPhone14,6") == .strip(height: 36))
        // With a top inset the row sits against the top edge, and the strip is never shorter than the inset.
        #expect(layout(safeTop: 24, screenHeight: 1376, model: "iPad16,1") == .strip(height: 40))
        #expect(layout(safeTop: 32, screenHeight: 1376, button: 24, model: "iPad16,1") == .strip(height: 32))
    }
}

/// A turned iPhone's page runs from just past the camera to the far side of the screen.
struct PageSidesTests {
    @Test func turnedPageTakesBackTheSideWithoutTheCamera() {
        // iPhone 18 Pro: iOS insets both sides 62 pt; the island ends 52 pt in.
        #expect(PageSides.layout(leadingInset: 62, trailingInset: 62, cameraLeading: true, margin: 8, model: "iPhone19,2")
            == PageSides(leading: 60, trailing: 8, cameraLeading: true))
        #expect(PageSides.layout(leadingInset: 62, trailingInset: 62, cameraLeading: false, margin: 8, model: "iPhone19,2")
            == PageSides(leading: 8, trailing: 60, cameraLeading: false))
        // Island phones inset 59 pt: the island ends 49 pt in.
        #expect(PageSides.layout(leadingInset: 59, trailingInset: 59, cameraLeading: true, margin: 0, model: "iPhone15,4")
            == PageSides(leading: 49, trailing: 0, cameraLeading: true))
    }

    @Test func eachNotchIsMeasuredForItsModel() {
        // iPhone 13: 34 pt deep. 12 mini: 33 pt.
        #expect(PageSides.layout(leadingInset: 47, trailingInset: 47, cameraLeading: false, margin: 8, model: "iPhone14,5")
            == PageSides(leading: 8, trailing: 42, cameraLeading: false))
        #expect(PageSides.layout(leadingInset: 50, trailingInset: 50, cameraLeading: true, margin: 14, model: "iPhone13,1")
            == PageSides(leading: 47, trailing: 14, cameraLeading: true))
    }

    @Test func safeAreaIsKeptWhereThereIsNoCameraBesideThePage() {
        // Portrait, iPad, and a turned phone whose camera side is not known yet.
        #expect(PageSides.layout(leadingInset: 0, trailingInset: 0, cameraLeading: nil, margin: 8, model: "iPhone19,2")
            == PageSides(leading: 8, trailing: 8, cameraLeading: nil))
        #expect(PageSides.layout(leadingInset: 0, trailingInset: 0, cameraLeading: true, margin: 22, model: "iPad16,1")
            == PageSides(leading: 22, trailing: 22, cameraLeading: nil))
        #expect(PageSides.layout(leadingInset: 62, trailingInset: 62, cameraLeading: nil, margin: 8, model: "iPhone19,2")
            == PageSides(leading: 70, trailing: 70, cameraLeading: nil))
    }

    @Test func cameraSideFollowsTheTurn() {
        // Turned left, the camera is on the right: the leading side in Arabic.
        #expect(PageSides.cameraLeading(.landscapeLeft, direction: .rightToLeft) == true)
        #expect(PageSides.cameraLeading(.landscapeRight, direction: .rightToLeft) == false)
        #expect(PageSides.cameraLeading(.landscapeLeft, direction: .leftToRight) == false)
        #expect(PageSides.cameraLeading(.portrait, direction: .rightToLeft) == nil)
        #expect(PageSides.cameraLeading(.unknown, direction: .rightToLeft) == nil)
    }
}
