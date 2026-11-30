import CoreImage
import UIKit

/// Loads the 604 WebP page scans and recolours them for dark palettes (spec 01 §3.1, §14.2).
/// Light palettes use the plain scan; the view multiplies it by the paper colour.
final class PageImages: @unchecked Sendable {
    static let shared = PageImages()

    private let cache = NSCache<NSString, UIImage>()
    // Colour management off: the matrix must run on non-linear sRGB values.
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    private let baseURL = Bundle.main.url(forResource: "Mushaf", withExtension: nil)!.appending(path: "pages")

    private init() {
        cache.countLimit = 12
    }

    func cached(page: Int, palette: ReadingPalette) -> UIImage? {
        cache.object(forKey: key(page, palette))
    }

    func image(page: Int, palette: ReadingPalette) async -> UIImage? {
        if let hit = cached(page: page, palette: palette) { return hit }
        let url = baseURL.appending(path: "\(page).webp")
        let matrix = palette.darkMatrix
        let k = key(page, palette)
        return await Task.detached(priority: .userInitiated) { [self] in
            guard let source = UIImage(contentsOfFile: url.path(percentEncoded: false)) else { return nil }
            var image = source.preparingForDisplay() ?? source
            if let matrix, let recolored = recolor(source, matrix: matrix) { image = recolored }
            cache.setObject(image, forKey: k)
            return image
        }.value
    }

    func prefetch(pages: [Int], palette: ReadingPalette) {
        for p in pages where (1...QuranData.pageCount).contains(p) && cached(page: p, palette: palette) == nil {
            Task.detached(priority: .utility) { _ = await self.image(page: p, palette: palette) }
        }
    }

    private func key(_ page: Int, _ palette: ReadingPalette) -> NSString {
        "\(page)-\(palette.dark ? palette.id : "light")" as NSString
    }

    private func recolor(_ image: UIImage, matrix m: [[Double]]) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let input = CIImage(cgImage: cg, options: [.colorSpace: NSNull()])
        let filter = CIFilter(name: "CIColorMatrix")!
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: m[0][0], y: m[0][1], z: m[0][2], w: 0), forKey: "inputRVector")
        filter.setValue(CIVector(x: m[1][0], y: m[1][1], z: m[1][2], w: 0), forKey: "inputGVector")
        filter.setValue(CIVector(x: m[2][0], y: m[2][1], z: m[2][2], w: 0), forKey: "inputBVector")
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        filter.setValue(CIVector(x: m[0][3], y: m[1][3], z: m[2][3], w: 0), forKey: "inputBiasVector")
        guard let clamp = CIFilter(name: "CIColorClamp") else { return nil }
        clamp.setValue(filter.outputImage, forKey: kCIInputImageKey)
        guard let output = clamp.outputImage,
              let result = context.createCGImage(output, from: input.extent, format: .RGBA8,
                                                 colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        else { return nil }
        return UIImage(cgImage: result)
    }
}
