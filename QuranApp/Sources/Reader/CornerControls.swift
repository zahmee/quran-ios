import CoreGraphics

/// Where the controls of full-screen reading go (settings, More, restore and the page number),
/// so that none of them lies over the page.
enum CornerControls: Equatable, Sendable {
    /// Portrait iPhone with a notch or an island: beside the camera. The page starts at `pageTop`.
    case besideCamera(pageTop: CGFloat)
    /// Landscape iPhone: the page runs from the camera to the far side of the screen, so the
    /// controls stand in one column in the room between the page and the camera's side.
    case column(Column)
    /// No camera to sit beside and no room beside the page (iPad, Home-button iPhone): a strip of
    /// their own above the page.
    case strip(height: CGFloat)

    /// The column beside a landscape page: settings, More, the page number and restore, in that
    /// order, as many as fit above the camera and the rest just below it.
    struct Column: Equatable, Sendable {
        /// Whether the column is on the leading side.
        var leading: Bool
        /// Room between the screen's side and the page; the controls keep to its page side.
        var width: CGFloat
        /// How many controls go above the camera.
        var above: Int
        /// Where the controls below the camera start, from the screen's top edge.
        var belowTop: CGFloat
        /// Whether restore has room. More offers it too.
        var restore: Bool
    }

    /// Room the controls leave between the screen's top edge and themselves, where no inset does,
    /// and between the camera and themselves.
    static let topPadding: CGFloat = 4

    /// Height kept clear above the page.
    var pageTop: CGFloat {
        switch self {
        case .besideCamera(let pageTop): pageTop
        case .column: 0
        case .strip(let height): height
        }
    }

    var inColumn: Bool {
        if case .column = self { true } else { false }
    }

    /// - Parameters:
    ///   - safeTop: top safe-area inset (0 in landscape).
    ///   - sideInset: the smaller of the two side safe-area insets (0 in portrait and on iPad).
    ///   - sides: where the page starts on each side, and the camera's side when it is known.
    ///   - screenHeight: the whole screen's height, insets included.
    ///   - bottomGap: room kept under the page, which the column does not reach into.
    ///   - button: side of one control's frame.
    ///   - showsPage: whether the page number is among the controls.
    static func layout(safeTop: CGFloat, sideInset: CGFloat, sides: PageSides, screenHeight: CGFloat,
                       bottomGap: CGFloat, button: CGFloat, showsPage: Bool, model: String) -> CornerControls {
        let top = CameraCutout.forScreen(safeTop: safeTop, model: model)
        if top.width > 0 { return .besideCamera(pageTop: top.bottom) }

        // Landscape: the camera is on one side, centred. The column goes on its side, where the
        // page leaves room; while that side is not known both sides leave the same room.
        let side = CameraCutout.forScreen(safeTop: sideInset, model: model)
        let leading = sides.cameraLeading ?? false
        let width = leading ? sides.leading : sides.trailing
        if side.width > 0, width >= button {
            let above = (screenHeight - side.width) / 2 - topPadding
            let belowTop = (screenHeight + side.width) / 2 + topPadding
            let fitAbove = Int((above + 0.01) / button)
            let fitBelow = Int((max(screenHeight - bottomGap - belowTop, 0) + 0.01) / button)
            let needed = showsPage ? 3 : 2
            if fitAbove > 0, fitAbove + fitBelow >= needed {
                let restore = fitAbove + fitBelow > needed
                return .column(Column(leading: leading, width: width, above: min(fitAbove, needed + (restore ? 1 : 0)),
                                      belowTop: belowTop, restore: restore))
            }
        }

        // The row's own height, as `ReaderHeader` lays it out.
        let row = max(safeTop - 6, button) + (safeTop > 0 ? 0 : topPadding)
        return .strip(height: max(top.bottom, row))
    }
}
