import CoreGraphics

/// Where the controls of full-screen reading go (settings, More, restore and the page number),
/// so that none of them lies over the page.
enum CornerControls: Equatable, Sendable {
    /// Portrait iPhone with a notch or an island: beside the camera. The page starts at `pageTop`.
    case besideCamera(pageTop: CGFloat)
    /// Landscape iPhone: stacked in the free space beside the page, above the camera's level.
    /// Restore is dropped when the stack would reach the camera; More offers it too.
    case gutters(restore: Bool)
    /// No camera to sit beside and no room beside the page (iPad, Home-button iPhone): a strip of
    /// their own above the page.
    case strip(height: CGFloat)

    /// Room the controls leave between the screen's top edge and themselves, where no inset does.
    static let topPadding: CGFloat = 4

    /// Height kept clear above the page.
    var pageTop: CGFloat {
        switch self {
        case .besideCamera(let pageTop): pageTop
        case .gutters: 0
        case .strip(let height): height
        }
    }

    var inGutters: Bool {
        if case .gutters = self { true } else { false }
    }

    /// - Parameters:
    ///   - safeTop: top safe-area inset (0 in landscape).
    ///   - sideInset: the smaller of the two side safe-area insets (0 in portrait and on iPad).
    ///   - margin: the reading edge margin kept on each side of the page.
    ///   - screenHeight: the whole screen's height, insets included.
    ///   - button: side of one control's frame.
    ///   - showsPage: whether the page number is among the controls.
    static func layout(safeTop: CGFloat, sideInset: CGFloat, margin: CGFloat, screenHeight: CGFloat,
                       button: CGFloat, showsPage: Bool, model: String) -> CornerControls {
        let top = CameraCutout.forScreen(safeTop: safeTop, model: model)
        if top.width > 0 { return .besideCamera(pageTop: top.bottom) }

        // Landscape: the camera is on one side, centred, and its inset leaves a gutter beside the
        // page on both. Both stacks stop above the camera, whichever side it is on.
        let side = CameraCutout.forScreen(safeTop: sideInset, model: model)
        if side.width > 0, sideInset + margin >= button {
            let free = (screenHeight - side.width) / 2 - topPadding
            let needed = button * (showsPage ? 2 : 1)
            if needed <= free { return .gutters(restore: needed + button <= free) }
        }

        // The row's own height, as `ReaderHeader` lays it out.
        let row = max(safeTop - 6, button) + (safeTop > 0 ? 0 : topPadding)
        return .strip(height: max(top.bottom, row))
    }
}
