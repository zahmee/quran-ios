import SwiftUI
import Testing
import UIKit
@testable import QuranApp

/// Words must read in every theme: 4.5 to 1 against each background the app's chrome puts them on.
struct ContrastTests {
    /// A shade under the limit, for the rounding between the numbers and the `Color` made of them.
    private let limit = Contrast.text - 0.02

    private func rgb(_ c: Color) -> [Double] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b].map(Double.init)
    }

    @Test func ratioMatchesTheStandard() {
        #expect(abs(Contrast.ratio([0, 0, 0], [1, 1, 1]) - 21) < 0.001)
        #expect(Contrast.ratio([1, 1, 1], [1, 1, 1]) == 1)
        // #767676 on white is the textbook 4.54 to 1.
        let grey = Double(0x76) / 255
        #expect(abs(Contrast.ratio([grey, grey, grey], [1, 1, 1]) - 4.54) < 0.01)
    }

    @Test func secondaryTextReadsInEveryTheme() {
        for palette in ReadingPalette.all {
            let c = AppColors.for(palette)
            let text = rgb(c.onSurfaceVariant)
            for background in [c.background, c.surface, c.surfaceVariant, c.surfaceContainer, c.surfaceContainerHigh] {
                #expect(Contrast.ratio(text, rgb(background)) >= limit, "\(palette.id)")
            }
        }
    }

    @Test func stepButtonWordsReadInEveryTheme() {
        for palette in ReadingPalette.all {
            let c = AppColors.for(palette)
            #expect(c.ground.backgrounds.count == 5)
            for hex in [Brand.statusGreenHex, Brand.statusGoldHex] {
                let words = rgb(c.legible(hex))
                for background in c.ground.backgrounds {
                    #expect(Contrast.ratio(words, background) >= limit, "\(palette.id)")
                }
            }
        }
    }

    @Test func aColourMovesOnlyAsFarAsItMust() {
        // Gold already reads on the night theme, so it stays the gold it is.
        let gold = ReadingPalette.components(Brand.statusGoldHex)
        let kept = rgb(AppColors.for(.dark).legible(Brand.statusGoldHex))
        for i in 0..<3 { #expect(abs(kept[i] - gold[i]) < 0.005) }
        // A pale grey on white is darkened to the limit and no further.
        let white = [1.0, 1.0, 1.0]
        let moved = Contrast.legible([0.8, 0.8, 0.8], toward: [0, 0, 0], on: [white])
        let ratio = Contrast.ratio(moved, white)
        #expect(ratio >= Contrast.text && ratio < Contrast.text + 0.05)
    }
}
