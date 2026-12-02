import SwiftUI
import UIKit

/// How far in from each side of the screen the page starts.
///
/// On a turned iPhone iOS leaves the same safe-area inset on both sides, as though there were a
/// camera at each end. The page takes back the side without one, all but the edge margin, and on
/// the camera's side it stops just past the cutout as `CameraCutout` measures it for the model,
/// not at the inset. Elsewhere, and while the camera's side is not known, it keeps to the safe area.
struct PageSides: Equatable, Sendable {
    var leading: CGFloat
    var trailing: CGFloat
    /// Whether the camera is on the leading side; nil when no camera is beside the page, or while
    /// its side is not known.
    var cameraLeading: Bool?

    static func layout(leadingInset: CGFloat, trailingInset: CGFloat, cameraLeading: Bool?,
                       margin: CGFloat, model: String) -> PageSides {
        let cutout = CameraCutout.forScreen(safeTop: min(leadingInset, trailingInset), model: model)
        guard let cameraLeading, cutout.width > 0 else {
            return PageSides(leading: leadingInset + margin, trailing: trailingInset + margin, cameraLeading: nil)
        }
        let camera = cutout.bottom + margin
        return PageSides(leading: cameraLeading ? camera : margin, trailing: cameraLeading ? margin : camera,
                         cameraLeading: cameraLeading)
    }

    /// Whether the camera is on the leading side of a screen turned to `orientation`; nil unless
    /// the screen is turned.
    static func cameraLeading(_ orientation: UIInterfaceOrientation, direction: LayoutDirection) -> Bool? {
        let onRight: Bool
        switch orientation {
        // Turned to the left, the Home button's end of the phone is on the left, the camera's on the right.
        case .landscapeLeft: onRight = true
        case .landscapeRight: onRight = false
        default: return nil
        }
        return onRight == (direction == .rightToLeft)
    }
}

/// Keeps `orientation` to the way the screen is turned. A half turn from one landscape to the other
/// changes neither the size nor the safe area, so nothing else tells SwiftUI the camera has moved.
struct InterfaceOrientationReader: UIViewRepresentable {
    @Binding var orientation: UIInterfaceOrientation

    /// The way the screen is turned now, before any view is on it.
    static var current: UIInterfaceOrientation {
        UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first?
            .effectiveGeometry.interfaceOrientation ?? .unknown
    }

    /// The way the screen is turned now, or `known` if the scene cannot tell. The scene knows of a
    /// turn already while the view is laid out for the new size; passing the `orientation` this
    /// reader keeps makes the view's body depend on it, so that a half turn draws the view again.
    static func current(or known: UIInterfaceOrientation) -> UIInterfaceOrientation {
        let now = current
        return now == .unknown ? known : now
    }

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.report = { orientation = $0 }
    }

    final class Probe: UIView {
        var report: ((UIInterfaceOrientation) -> Void)?
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            observation = window?.windowScene?.observe(\.effectiveGeometry, options: [.initial, .new]) { [weak self] scene, _ in
                // The scene reports its geometry on the main thread.
                MainActor.assumeIsolated {
                    let turned = scene.effectiveGeometry.interfaceOrientation
                    // Not inside the layout pass that may have set this off.
                    DispatchQueue.main.async { self?.report?(turned) }
                }
            }
        }
    }
}
