import SwiftUI
import UIKit

/// One mushaf page: the scan, its theme recolour, and the highlight layers (spec 01 §4).
struct MushafPageView: View {
    let page: Int
    let markers: [AyahMarker]
    let fillScreen: Bool
    let selectedKey: String?
    let bookmarkColors: [String: Int]
    var flash = FlashRequest()
    var noteKeys: Set<String> = []
    var noteOpacity: Double = 0.45
    var recitingKey: String?
    var stars: [HizbMarker] = []
    var starToken = 0
    /// False with vertical paging: a vertical scroll inside the vertical pager would swallow the
    /// drags that should turn the page, so the page is fitted instead (mode 2).
    var scrollsInside = true
    /// Room kept above the page when it scrolls within itself (mode 3), which it scrolls up into.
    var topRoom: CGFloat = 0
    let onLongPress: (AyahMarker, CGRect) -> Void

    @Environment(\.palette) private var palette
    @State private var image: UIImage?

    private let imgW = QuranData.imageWidth
    private let imgH = QuranData.imageHeight

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let fitScale = min(W / imgW, H / imgH)
            let widthConstrained = W / imgW <= H / imgH
            let cw = imgW * fitScale, ch = imgH * fitScale

            Group {
                if fillScreen && !widthConstrained && scrollsInside {
                    // Mode 3: fill the width and scroll vertically (landscape / iPad).
                    let scale = W / imgW
                    ScrollView(.vertical) {
                        content(scale: scale)
                            .frame(width: W, height: imgH * scale)
                            .gesture(LongPressLocator { point in
                                hit(ix: point.x / scale, iy: point.y / scale) { rect in
                                    // The point is in content coordinates; the card wants on-screen ones.
                                    rect.applying(CGAffineTransform(scaleX: scale, y: scale)).offsetBy(dx: 0, dy: -placement.scrollY)
                                }
                            })
                    }
                    .contentMargins(.top, topRoom, for: .scrollContent)
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in placement.scrollY = y }
                    .scrollIndicators(.hidden)
                    .modifier(MoreBelowHint())
                } else {
                    // Mode 1 (whole page, centred) and mode 2 (stretched vertically, no crop).
                    let stretch = fillScreen ? max(1, H / ch) : 1
                    let offX = (W - cw) / 2
                    let offY = fillScreen ? 0 : (H - ch) / 2
                    content(scale: fitScale)
                        .frame(width: cw, height: ch)
                        .scaleEffect(x: 1, y: stretch, anchor: .top)
                        .frame(width: W, height: H, alignment: fillScreen ? .top : .center)
                        .contentShape(Rectangle())
                        .gesture(LongPressLocator { point in
                            hit(ix: (point.x - offX) / fitScale, iy: (point.y - offY) / (fitScale * stretch)) { rect in
                                CGRect(x: rect.minX * fitScale + offX, y: rect.minY * fitScale * stretch + offY,
                                       width: rect.width * fitScale, height: rect.height * fitScale * stretch)
                            }
                        })
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .coordinateSpace(.named("page"))
            .background(GeometryReader { inner in Color.clear.preference(key: PageFrameKey.self, value: inner.frame(in: .global)) })
            .onPreferenceChange(PageFrameKey.self) { placement.frame = $0 }
        }
        .task(id: "\(page)-\(palette.id)") {
            image = PageImages.shared.cached(page: page, palette: palette)
            if image == nil { image = await PageImages.shared.image(page: page, palette: palette) }
        }
    }

    /// Where the page sits and how far it is scrolled, read only when a long press lands. A plain
    /// reference, so the many writes during a swipe do not redraw the page.
    private final class Placement {
        var frame: CGRect = .zero
        var scrollY: CGFloat = 0
    }
    @State private var placement = Placement()

    @ViewBuilder
    private func content(scale s: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .colorMultiply(palette.dark ? .white : palette.paper)
            } else {
                palette.paper
            }
            if !noteKeys.isEmpty { noteMarks(scale: s) }
            Canvas { ctx, _ in
                func fill(_ m: AyahMarker, _ color: Color, _ alpha: Double, radius: CGFloat = 8) {
                    for r in m.rects {
                        let rect = CGRect(x: r.x * s, y: r.y * s, width: r.w * s, height: r.h * s)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: radius * s), with: .color(color.opacity(alpha)))
                    }
                }
                for m in markers {
                    if let slot = bookmarkColors[m.verseKey] { fill(m, Brand.bookmarkSlots[slot], 0.22) }
                    if m.verseKey == selectedKey { fill(m, Brand.ayahSelection, 0.20) }
                    if m.verseKey == recitingKey { fill(m, Brand.statusBlue, 0.16) }
                }
            }
            .allowsHitTesting(false)
            FlashLayer(markers: markers.filter { flash.keys.contains($0.verseKey) }, scale: s, token: flash.token)
            if !stars.isEmpty { HizbLabels(stars: stars, scale: s, token: starToken) }
        }
    }

    /// Small dot beside the end-of-ayah marker of noted ayahs, blended into the page (spec 02 §8).
    private func noteMarks(scale s: CGFloat) -> some View {
        Canvas { ctx, _ in
            for m in markers where noteKeys.contains(m.verseKey) {
                let line = (m.rects.first { $0.contains(m.centerX, m.centerY) } ?? m.rects.last)?.h ?? 100
                let reach = line * 0.42, r = line * 0.12 * s
                let c = CGPoint(x: (m.centerX + reach) * s, y: (m.centerY - reach) * s)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(Brand.note.opacity(noteOpacity)))
            }
        }
        .blendMode(palette.dark ? .screen : .multiply)
        .allowsHitTesting(false)
    }

    /// `pickAyah`: a band containing the point (nearest marker centre wins), else the nearest band.
    private func hit(ix: CGFloat, iy: CGFloat, toLocal: (CGRect) -> CGRect) {
        guard let m = AyahHitTest.pick(markers, ix, iy) else { return }
        let local = toLocal(m.bounds)
        onLongPress(m, local.offsetBy(dx: placement.frame.minX, dy: placement.frame.minY))
    }

}

private struct PageFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// Shows the bottom fade over a scrolling page for as long as some of the page is still below,
/// and takes it away at the page's end, where it would only darken the last line (spec 01 §4.5).
/// The state lives here, so the page itself is not drawn again when the fade comes and goes.
private struct MoreBelowHint: ViewModifier {
    @State private var moreBelow = true

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { scroll in
                // How much further the page can scroll up. The offset runs from minus the top inset
                // to the page's height and its bottom inset less the scroll view's whole height,
                // which is the container and both insets: the bottom inset cancels out, the top one
                // does not. Left out, the room kept above a page in full screen (9 pt on an
                // iPhone 13) kept the fade at the page's end.
                let below = scroll.contentSize.height - scroll.containerSize.height - scroll.contentInsets.top
                    - scroll.contentOffset.y
                return below > 0.5
            } action: { _, below in
                withAnimation(.easeInOut(duration: 0.3)) { moreBelow = below }
            }
            .overlay(alignment: .bottom) { MoreBelowFade().opacity(moreBelow ? 1 : 0) }
    }
}

/// Bottom fade hinting that the page continues below (filled-width mode only).
private struct MoreBelowFade: View {
    @Environment(\.palette) private var palette

    var body: some View {
        let peak = palette.dark ? 0.45 : 0.60
        LinearGradient(stops: [
            .init(color: palette.ink.opacity(0), location: 0),
            .init(color: palette.ink.opacity(0.30 * peak), location: 0.5),
            .init(color: palette.ink.opacity(peak), location: 1),
        ], startPoint: .top, endPoint: .bottom)
            .frame(height: 64)
            .allowsHitTesting(false)
    }
}

/// Long press that reports where it happened, in the view's own coordinates.
struct LongPressLocator: UIGestureRecognizerRepresentable {
    let action: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.5
        return g
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.state == .began {
            UISelectionFeedbackGenerator().selectionChanged()
            action(context.converter.localLocation)
        }
    }
}

/// `pickAyah` (spec 01 §4.4): a band containing the point (nearest marker centre wins), else the
/// nearest band — never the nearest marker, which picks wrong ayahs in the gaps between lines.
enum AyahHitTest {
    nonisolated static func pick(_ markers: [AyahMarker], _ ix: CGFloat, _ iy: CGFloat) -> AyahMarker? {
        func centre(_ m: AyahMarker) -> CGFloat {
            (m.centerX - ix) * (m.centerX - ix) + (m.centerY - iy) * (m.centerY - iy)
        }
        let inside = markers.filter { $0.rects.contains { $0.contains(ix, iy) } }
        if !inside.isEmpty { return inside.min { centre($0) < centre($1) } }
        return markers.min { a, b in
            let da = a.rects.map { $0.distanceSquared(ix, iy) }.min() ?? .infinity
            let db = b.rects.map { $0.distanceSquared(ix, iy) }.min() ?? .infinity
            return da == db ? centre(a) < centre(b) : da < db
        }
    }
}

/// Animated flash: 0→1 (260 ms) →0.3 (320 ms) twice, →1, hold 5 s, fade out (900 ms).
private struct FlashLayer: View {
    let markers: [AyahMarker]
    let scale: CGFloat
    let token: Int
    @State private var level: Double = 0

    var body: some View {
        Canvas { ctx, _ in
            for m in markers {
                for r in m.rects {
                    let rect = CGRect(x: r.x * scale, y: r.y * scale, width: r.w * scale, height: r.h * scale)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(Brand.searchFlash.opacity(0.32 * level)))
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: token) {
            guard !markers.isEmpty else { level = 0; return }
            let steps: [(Double, Int)] = [(1, 260), (0.3, 320), (1, 260), (0.3, 320), (1, 260)]
            level = 0
            for (target, ms) in steps {
                withAnimation(.easeInOut(duration: Double(ms) / 1000)) { level = target }
                try? await Task.sleep(for: .milliseconds(ms))
            }
            try? await Task.sleep(for: .seconds(5))
            withAnimation(.easeOut(duration: 0.9)) { level = 0 }
        }
    }
}

/// Temporary «الحزب N / الجزء N» labels under the printed hizb stars (spec 01 §9.1).
private struct HizbLabels: View {
    let stars: [HizbMarker]
    let scale: CGFloat
    let token: Int
    @Environment(\.palette) private var palette
    @State private var visible = false

    var body: some View {
        GeometryReader { geo in
            ForEach(stars, id: \.verseKey) { star in
                let d = Division(juz: star.juz, hizb: star.hizb, quarter: star.quarter)
                VStack(spacing: 1) {
                    Text(d.hizbLabel).font(AppFont.ui(12, .medium))
                    Text("الجزء \(Arabic.digits(star.juz))").font(AppFont.ui(11)).opacity(0.8)
                }
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(palette.paper.mix(with: palette.ink, by: 0.08).opacity(0.97), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.ink.opacity(0.18), lineWidth: 0.5))
                .fixedSize()
                .position(x: min(max((star.bounds.x + star.bounds.w / 2) * scale, 60), geo.size.width - 60),
                          y: below(star, geo.size.height))
            }
        }
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(false)
        .task(id: token) {
            guard token > 0 else { return }
            withAnimation(.easeIn(duration: 0.16)) { visible = true }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.easeOut(duration: 0.18)) { visible = false }
        }
    }

    private func below(_ star: HizbMarker, _ height: CGFloat) -> CGFloat {
        let under = (star.bounds.y + star.bounds.h) * scale + 4 + 20
        return under + 20 > height ? star.bounds.y * scale - 4 - 20 : under
    }
}
