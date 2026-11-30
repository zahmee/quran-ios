import CoreGraphics

/// The camera cutout at the top of a portrait iPhone screen: the notch or the Dynamic Island.
///
/// iOS reports only how tall the unsafe strip is (the top safe-area inset), not how wide the cutout
/// is, so the width comes from the model. Notch sizes are measured from Apple's own screen masks
/// (the `framebufferMask` of each simulator device type), rounded up. The Dynamic Island is the same
/// size on every model that has one; 126 pt is the widest figure reported for it, so anything placed
/// beside it stays clear even if the real island is a little narrower.
struct CameraCutout: Equatable, Sendable {
    /// Width, centred on the screen; 0 when there is no cutout.
    let width: CGFloat
    /// Where content can start below it: the cutout's lower edge, or the whole inset without one.
    let bottom: CGFloat

    static let islandWidth: CGFloat = 126

    /// `safeTop` is the top safe-area inset: 0 in landscape, at most ~32 on iPads and Home-button iPhones.
    static func forScreen(safeTop: CGFloat, model: String) -> CameraCutout {
        // Dynamic Island: 37 pt tall, 11–14 pt from the top (inset 59 or 62).
        if safeTop >= 55 { return CameraCutout(width: islandWidth, bottom: min(safeTop - 10, 52)) }
        // Notch: an unknown model gets the widest and tallest one, so nothing slips under it.
        if safeTop >= 40 { return notches[model] ?? CameraCutout(width: 241, bottom: 36) }
        return CameraCutout(width: 0, bottom: safeTop)
    }

    /// Room from the screen's side to the cutout, less `gap` so nothing touches it.
    func ear(screenWidth: CGFloat, gap: CGFloat) -> CGFloat {
        width > 0 ? (screenWidth - width) / 2 - gap : screenWidth
    }

    private static let notches: [String: CameraCutout] = {
        var table: [String: CameraCutout] = [:]
        func add(_ models: [String], width: CGFloat, bottom: CGFloat) {
            for m in models { table[m] = CameraCutout(width: width, bottom: bottom) }
        }
        // X, XS, XS Max, 11 Pro, 11 Pro Max
        add(["iPhone10,3", "iPhone10,6", "iPhone11,2", "iPhone11,4", "iPhone11,6", "iPhone12,3", "iPhone12,5"], width: 219, bottom: 30)
        // XR, 11
        add(["iPhone11,8", "iPhone12,1"], width: 241, bottom: 33)
        // 12 mini; 12, 12 Pro, 12 Pro Max
        add(["iPhone13,1"], width: 228, bottom: 33)
        add(["iPhone13,2", "iPhone13,3", "iPhone13,4"], width: 220, bottom: 32)
        // 13 mini; 13, 13 Pro, 13 Pro Max, 14, 14 Plus, 16e, 17e
        add(["iPhone14,4"], width: 178, bottom: 36)
        add(["iPhone14,2", "iPhone14,3", "iPhone14,5", "iPhone14,7", "iPhone14,8", "iPhone17,5", "iPhone18,5"], width: 172, bottom: 34)
        return table
    }()
}
