import Photos
import CoreImage
import UIKit

/// Builds the share picture from the printed page asset, never retyped text (spec 03 §B4).
enum ShareRenderer {
    enum Scope: Hashable {
        case page(Int)
        case ayahs([AyahMarker])
    }

    static let cutMargin: CGFloat = 26
    static let sidePad: CGFloat = 24

    private static let pagesURL = Bundle.main.url(forResource: "Mushaf", withExtension: nil)!.appending(path: "pages")

    private static func pageImage(_ page: Int) -> CGImage? {
        UIImage(contentsOfFile: pagesURL.appending(path: "\(page).webp").path(percentEncoded: false))?.cgImage
    }

    /// The text bitmap: whole page, or the lines of the chosen ayahs with other ayahs' ink whitened.
    static func excerpt(_ scope: Scope, pageMarkers: (Int) -> [AyahMarker]) -> CGImage? {
        switch scope {
        case .page(let p):
            return pageImage(p)
        case .ayahs(let ayahs):
            let pages = Array(Set(ayahs.map(\.page))).sorted()
            let keep = Set(ayahs.map(\.verseKey))
            var pieces: [CGImage] = []
            for p in pages {
                guard let img = pageImage(p) else { continue }
                let all = pageMarkers(p)
                let chosen = all.filter { keep.contains($0.verseKey) }.flatMap(\.rects)
                guard let minY = chosen.map(\.y).min(), let maxY = chosen.map({ $0.y + $0.h }).max() else { continue }
                let top = max(0, minY - cutMargin), bottom = min(CGFloat(img.height), maxY + cutMargin)
                var left: CGFloat = 0, right = CGFloat(img.width)
                if pages.count == 1, Set(chosen.map(\.y)).count == 1, let minX = chosen.map(\.x).min(), let maxX = chosen.map({ $0.x + $0.w }).max() {
                    left = max(0, minX - sidePad)
                    right = min(CGFloat(img.width), maxX + sidePad)
                }
                guard let piece = cleanCut(img, all: all, keep: keep, top: Int(top), bottom: Int(bottom),
                                           left: Int(left), right: Int(right)) else { continue }
                pieces.append(piece)
            }
            guard !pieces.isEmpty else { return nil }
            if pieces.count == 1 { return pieces[0] }
            let w = pieces.map(\.width).max()!, h = pieces.map(\.height).reduce(0, +)
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                var y = 0
                for p in pieces {
                    UIImage(cgImage: p).draw(at: CGPoint(x: (w - p.width) / 2, y: y))
                    y += p.height
                }
            }.cgImage
        }
    }

    /// One page's cut of `ayahs` (recoloured), with the recited ayah lit — a video frame's text.
    static func litPiece(page: Int, ayahs: [AyahMarker], all: [AyahMarker], lit: String?, palette: ReadingPalette) -> CGImage? {
        guard let img = pageImage(page) else { return nil }
        let keep = Set(ayahs.map(\.verseKey))
        let chosen = ayahs.flatMap(\.rects)
        guard let minY = chosen.map(\.y).min(), let maxY = chosen.map({ $0.y + $0.h }).max() else { return nil }
        let top = Int(max(0, minY - cutMargin)), bottom = Int(min(CGFloat(img.height), maxY + cutMargin))
        guard let cut = cleanCut(img, all: all, keep: keep, top: top, bottom: bottom, left: 0, right: img.width) else { return nil }
        let colored = recolor(cut, palette: palette)
        guard let lit, let m = ayahs.first(where: { $0.verseKey == lit }) else { return colored }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let accent = palette.dark ? UIColor(Color(hex: 0x79C5A0)).withAlphaComponent(0.28) : UIColor(Color(hex: 0x276F54)).withAlphaComponent(0.18)
        return UIGraphicsImageRenderer(size: CGSize(width: colored.width, height: colored.height), format: fmt).image { _ in
            UIImage(cgImage: colored).draw(at: .zero)
            accent.setFill()
            for r in m.rects {
                UIBezierPath(roundedRect: CGRect(x: r.x, y: r.y - CGFloat(top), width: r.w, height: r.h), cornerRadius: 12).fill()
            }
        }.cgImage
    }

    static let lookAround = 118
    static let inkBelow: UInt8 = 246

    /// Cuts `[top, bottom) × [left, right)` and whitens ink owned by ayahs not in `keep` (spec 03 §B4).
    private static func cleanCut(_ img: CGImage, all: [AyahMarker], keep: Set<String>,
                                 top: Int, bottom: Int, left: Int, right: Int) -> CGImage? {
        let W = img.width, H = img.height
        let readTop = max(0, top - lookAround), readBottom = min(H, bottom + lookAround)
        let rh = readBottom - readTop
        var rgba = [UInt8](repeating: 255, count: W * rh * 4)
        guard let ctx = CGContext(data: &rgba, width: W, height: rh, bitsPerComponent: 8, bytesPerRow: W * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: -(H - readBottom), width: W, height: H))
        var ink = [Bool](repeating: false, count: W * rh)
        for i in 0..<(W * rh) {
            let o = i * 4
            ink[i] = min(rgba[o], rgba[o + 1], rgba[o + 2]) < inkBelow
        }
        var rects: [InkRect] = []
        var keepOwners = Set<Int>()
        for (i, m) in all.enumerated() {
            if keep.contains(m.verseKey) { keepOwners.insert(i) }
            for r in m.rects { rects.append(InkRect(owner: i, x: Int(r.x), y: Int(r.y), w: Int(r.w), h: Int(r.h))) }
        }
        let mask = InkOwnership.keepMask(ink: ink, width: W, height: rh, top: readTop, rects: rects, keep: keepOwners)
        for i in 0..<(W * rh) where ink[i] && !mask[i] {
            let o = i * 4
            rgba[o] = 255; rgba[o + 1] = 255; rgba[o + 2] = 255
        }
        guard let full = ctx.makeImage() else { return nil }
        return full.cropping(to: CGRect(x: left, y: top - readTop, width: right - left, height: bottom - top))
    }

    /// Theme recolour: light → multiply by paper; dark → luminance remap (same as the reader).
    static func recolor(_ img: CGImage, palette: ReadingPalette) -> CGImage {
        let ctx = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        var input = CIImage(cgImage: img, options: [.colorSpace: NSNull()])
        if let m = palette.darkMatrix {
            let f = CIFilter(name: "CIColorMatrix")!
            f.setValue(input, forKey: kCIInputImageKey)
            f.setValue(CIVector(x: m[0][0], y: m[0][1], z: m[0][2], w: 0), forKey: "inputRVector")
            f.setValue(CIVector(x: m[1][0], y: m[1][1], z: m[1][2], w: 0), forKey: "inputGVector")
            f.setValue(CIVector(x: m[2][0], y: m[2][1], z: m[2][2], w: 0), forKey: "inputBVector")
            f.setValue(CIVector(x: m[0][3], y: m[1][3], z: m[2][3], w: 0), forKey: "inputBiasVector")
            input = f.outputImage!.clampedToExtent().cropped(to: input.extent)
        } else if palette.paperHex != 0xFFFFFF {
            let c = ReadingPalette.components(palette.paperHex)
            let f = CIFilter(name: "CIColorMatrix")!
            f.setValue(input, forKey: kCIInputImageKey)
            f.setValue(CIVector(x: c[0], y: 0, z: 0, w: 0), forKey: "inputRVector")
            f.setValue(CIVector(x: 0, y: c[1], z: 0, w: 0), forKey: "inputGVector")
            f.setValue(CIVector(x: 0, y: 0, z: c[2], w: 0), forKey: "inputBVector")
            input = f.outputImage!
        }
        return ctx.createCGImage(input, from: input.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) ?? img
    }

    struct Labels {
        let title: String?
        let reference: String
        let detail: String
    }

    /// Framed card (spec 03 §B4): units of pageWidth/924 so the text stays 1:1 with page pixels.
    static func card(text: CGImage, palette: ReadingPalette, framed: Bool, labels: Labels, header: CGImage? = nil) -> UIImage {
        let pageWidth: CGFloat = 1106
        let paper = UIColor(Color(hex: palette.paperHex))
        let ink = UIColor(Color(hex: palette.inkHex))
        let accent = palette.dark ? UIColor(Color(hex: 0x79C5A0)) : UIColor(Color(hex: 0x276F54))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let tw = CGFloat(text.width), th = CGFloat(text.height)

        let header = header.map { recolor($0, palette: palette) }
        let hw = CGFloat(header?.width ?? 0), hh = CGFloat(header?.height ?? 0)
        guard framed else {
            let pad = (pageWidth * 0.045).rounded()
            let size = CGSize(width: max(tw, hw) + 2 * pad, height: (header != nil ? hh + 18 : 0) + th + 2 * pad)
            return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
                paper.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                var y = pad
                if let header {
                    UIImage(cgImage: header).draw(at: CGPoint(x: (size.width - hw) / 2, y: y))
                    y += hh + 18
                }
                UIImage(cgImage: text).draw(at: CGPoint(x: (size.width - tw) / 2, y: y))
            }
        }

        let u = pageWidth / 924
        let width = 1080 * u
        let inset = 26 * u, padX = 52 * u
        let padTop = (labels.title != nil ? 44 : 34) * u
        let titleBlock = header != nil ? hh + 18 : labels.title != nil ? 70 * u + 26 * u : 0
        let footBlock = 26 * u + 22 * u + 50 * u
        let padBottom = 34 * u
        let height = 2 * inset + padTop + titleBlock + th + footBlock + padBottom
        let size = CGSize(width: width, height: height)
        let muted = blend(paper, ink, 0.62)

        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let cg = ctx.cgContext
            paper.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            let outer = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            accent.withAlphaComponent(0.55).setStroke()
            let o = UIBezierPath(roundedRect: outer, cornerRadius: 6 * u)
            o.lineWidth = 2 * u
            o.stroke()
            ink.withAlphaComponent(0.18).setStroke()
            let i = UIBezierPath(roundedRect: outer.insetBy(dx: 7 * u, dy: 7 * u), cornerRadius: 3 * u)
            i.lineWidth = 1 * u
            i.stroke()

            var y = inset + padTop
            if let header {
                UIImage(cgImage: header).draw(at: CGPoint(x: (width - hw) / 2, y: y))
                y += titleBlock
            } else if let title = labels.title {
                let font = UIFont(name: "NotoNaskhArabic-Bold", size: 44 * u) ?? .boldSystemFont(ofSize: 44 * u)
                let attr = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: accent])
                let ts = attr.size()
                attr.draw(at: CGPoint(x: (width - ts.width) / 2, y: y + 50 * u - font.ascender))
                accent.withAlphaComponent(0.4).setStroke()
                let ruleY = y + 50 * u - 14 * u
                for dir in [-1.0, 1.0] {
                    let start = width / 2 + dir * (ts.width / 2 + 22 * u)
                    let p = UIBezierPath()
                    p.move(to: CGPoint(x: start, y: ruleY))
                    p.addLine(to: CGPoint(x: start + dir * 120 * u, y: ruleY))
                    p.lineWidth = 2 * u
                    p.stroke()
                }
                y += titleBlock
            }
            UIImage(cgImage: text).draw(at: CGPoint(x: (width - tw) / 2, y: y))
            y += th + 26 * u
            ink.withAlphaComponent(0.18).setStroke()
            let div = UIBezierPath()
            div.move(to: CGPoint(x: inset + padX, y: y))
            div.addLine(to: CGPoint(x: width - inset - padX, y: y))
            div.lineWidth = 1.5 * u
            div.stroke()
            y += 22 * u
            let baseline = y + 36 * u

            let refFont = UIFont(name: "IBMPlexSansArabic-SmBld", size: 30 * u) ?? .systemFont(ofSize: 30 * u, weight: .semibold)
            let detFont = UIFont(name: "IBMPlexSansArabic-Medm", size: 25 * u) ?? .systemFont(ofSize: 25 * u)
            let ref = NSAttributedString(string: labels.reference, attributes: [.font: refFont, .foregroundColor: ink])
            let det = NSAttributedString(string: labels.detail, attributes: [.font: detFont, .foregroundColor: muted])
            let right = width - inset - padX
            let rs = ref.size()
            ref.draw(at: CGPoint(x: right - rs.width, y: baseline - refFont.ascender))
            det.draw(at: CGPoint(x: right - rs.width - 14 * u - det.size().width, y: baseline - detFont.ascender))

            let left = inset + padX
            let iconSize = 46 * u
            let iconRect = CGRect(x: left, y: y + 25 * u - iconSize / 2, width: iconSize, height: iconSize)
            accent.setFill()
            UIBezierPath(ovalIn: iconRect).fill()
            if let book = UIImage(systemName: "book.closed.fill")?.withTintColor(paper, renderingMode: .alwaysOriginal) {
                book.draw(in: iconRect.insetBy(dx: iconSize * 0.24, dy: iconSize * 0.24))
            }
            let nameFont = UIFont(name: "IBMPlexSansArabic-SmBld", size: 28 * u) ?? .systemFont(ofSize: 28 * u)
            NSAttributedString(string: "نتلو", attributes: [.font: nameFont, .foregroundColor: muted])
                .draw(at: CGPoint(x: left + iconSize + 12 * u, y: baseline - nameFont.ascender))
        }
    }

    private static func blend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        a.getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
        b.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(red: ar + (br - ar) * t, green: ag + (bg - ag) * t, blue: ab + (bb - ab) * t, alpha: 1)
    }
}

import SwiftUI

/// Adds an image or a video to the Photos library (add-only permission).
enum PhotoSaver {
    /// True when the item was saved.
    static func save(image: UIImage? = nil, video: URL? = nil) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                if let image { PHAssetCreationRequest.creationRequestForAsset(from: image) }
                if let video { PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: video) }
            }
            return true
        } catch {
            return false
        }
    }
}
