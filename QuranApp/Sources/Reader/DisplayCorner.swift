import CoreGraphics

/// The rounded lower corners of a Face ID iPhone screen, and how far above the bottom edge the
/// mushaf page must stop so no letter of its last line falls into them.
///
/// iOS does not report the corner shape, so it comes from the model. Every figure here is measured
/// from Apple's own screen masks (the `framebufferMask` of each simulator device type): the corner
/// is a continuous curve, not a circle, and `extent` is how far it reaches up the side and along
/// the bottom. The page gaps were found by laying each mask over all 604 page scans at each side
/// margin, with the page unstretched (the smallest lift the reader ever gives the last line), and
/// rounding up with half a point to spare.
struct DisplayCorner: Equatable, Sendable {
    /// How far the curve reaches up the side and along the bottom, in points.
    let extent: CGFloat
    /// Room under the page for side margins of 0, 8, 14 and 22 pt (the "edge margin" setting).
    let pageGaps: [CGFloat]

    static let margins: [CGFloat] = [0, 8, 14, 22]

    /// `model` is the hardware identifier (`DeviceInfo.modelIdentifier`).
    static func forModel(_ model: String) -> DisplayCorner {
        if let known = table[model] { return known }
        // A newer iPhone gets the largest corner known, so nothing slips into it. Other devices
        // (iPads) keep the 18 pt the reader has always left; their corners are far smaller.
        return model.hasPrefix("iPhone") ? largest : DisplayCorner(extent: 48, pageGaps: [18, 18, 18, 18])
    }

    /// Room to leave under the page at side margin `margin`: the gap of the nearest measured margin
    /// at or below it, so an in-between margin is never given less than it needs.
    func pageGap(margin: CGFloat) -> CGFloat {
        let i = Self.margins.lastIndex { $0 <= margin } ?? 0
        return pageGaps[i]
    }

    /// How high the curve stands at `x` points in from the side.
    func rise(at x: CGFloat) -> CGFloat {
        let t = max(x, 0) / extent * CGFloat(Self.shape.count - 1)
        guard t < CGFloat(Self.shape.count - 1) else { return 0 }
        let i = Int(t), f = t - CGFloat(i)
        return extent * (Self.shape[i] * (1 - f) + Self.shape[i + 1] * f)
    }

    /// How far in from the side something `lift` points above the bottom edge must start to be clear
    /// of the curve.
    func inset(lift: CGFloat) -> CGFloat {
        guard lift < extent else { return 0 }
        var lo: CGFloat = 0, hi = extent
        for _ in 0..<20 {
            let mid = (lo + hi) / 2
            if rise(at: mid) > lift { lo = mid } else { hi = mid }
        }
        return hi
    }

    /// The curve's height at 0, 1/40, …, 1 of `extent` from the side, as a share of `extent`: the
    /// highest of all measured models at each step (the shapes differ by a few hundredths).
    private static let shape: [CGFloat] = [
        1.000, 0.756, 0.651, 0.578, 0.519, 0.469, 0.431, 0.393, 0.357, 0.326, 0.301, 0.276, 0.251, 0.226,
        0.207, 0.188, 0.169, 0.156, 0.138, 0.124, 0.111, 0.098, 0.090, 0.078, 0.066, 0.060, 0.054, 0.044,
        0.037, 0.032, 0.030, 0.024, 0.018, 0.018, 0.012, 0.012, 0.009, 0.006, 0.006, 0.006, 0.000,
    ]

    private static let largest = DisplayCorner(extent: 75, pageGaps: [39, 19, 13, 7])

    private static let table: [String: DisplayCorner] = {
        var table: [String: DisplayCorner] = [:]
        func add(_ models: [String], extent: CGFloat, gaps: [CGFloat]) {
            for m in models { table[m] = DisplayCorner(extent: extent, pageGaps: gaps) }
        }
        // X, XS, 11 Pro (375 pt wide)
        add(["iPhone10,3", "iPhone10,6", "iPhone11,2", "iPhone12,3"], extent: 42, gaps: [16, 5, 1, 1])
        // XS Max, 11 Pro Max
        add(["iPhone11,4", "iPhone11,6", "iPhone12,5"], extent: 42.5, gaps: [14, 4, 1, 1])
        // XR, 11
        add(["iPhone11,8", "iPhone12,1"], extent: 45.5, gaps: [16, 5, 1, 1])
        // 12 mini, 13 mini
        add(["iPhone13,1", "iPhone14,4"], extent: 50.5, gaps: [21, 7, 3, 1])
        // 12, 12 Pro, 13, 13 Pro, 14, 16e, 17e
        add(["iPhone13,2", "iPhone13,3", "iPhone14,2", "iPhone14,5", "iPhone14,7", "iPhone17,5", "iPhone18,5"],
            extent: 54.5, gaps: [23, 9, 4, 1])
        // 12 Pro Max, 13 Pro Max, 14 Plus
        add(["iPhone13,4", "iPhone14,3", "iPhone14,8"], extent: 61.5, gaps: [27, 11, 6, 2])
        // 14 Pro Max, 15 Plus, 15 Pro Max, 16 Plus (430 pt wide)
        add(["iPhone15,3", "iPhone15,5", "iPhone16,2", "iPhone17,4"], extent: 63, gaps: [28, 13, 7, 3])
        // 14 Pro, 15, 15 Pro, 16 (393 pt wide)
        add(["iPhone15,2", "iPhone15,4", "iPhone16,1", "iPhone17,3"], extent: 63, gaps: [31, 14, 8, 3])
        // 16 Pro Max, 17 Pro Max, 18 Pro Max (440 pt wide)
        add(["iPhone17,2", "iPhone18,2", "iPhone19,3"], extent: 72, gaps: [35, 17, 11, 5])
        // 16 Pro, 17, 17 Pro, 18 Pro (402 pt wide)
        add(["iPhone17,1", "iPhone18,1", "iPhone18,3", "iPhone19,2"], extent: 72, gaps: [37, 18, 12, 6])
        // Air
        add(["iPhone18,4"], extent: 75, gaps: [39, 19, 13, 7])
        return table
    }()
}
