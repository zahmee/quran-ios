import Foundation

/// One ayah's rectangle on the page, in page-image pixels; `owner` says which ayah.
struct InkRect: Sendable {
    let owner: Int
    let x: Int
    let y: Int
    let w: Int
    let h: Int
}

/// Which ink in a strip of the page belongs to which ayah (port of Android `InkOwnership`).
/// Every connected blob goes whole to the ayah whose rectangles hold most of its pixels, or — for a
/// mark in the gap between lines — to the vertically nearest rectangle spanning it (≤ `maxGap`).
enum InkOwnership {
    static let maxGap = 28

    static func keepMask(ink: [Bool], width: Int, height: Int, top: Int, rects: [InkRect], keep: Set<Int>,
                         maxGap: Int = maxGap) -> [Bool] {
        let (labels, count) = label(ink, width, height)
        guard count > 0 else { return Array(repeating: false, count: ink.count) }
        var owners: [Int] = []
        for r in rects where !owners.contains(r.owner) { owners.append(r.owner) }
        let ownerIndex = Dictionary(uniqueKeysWithValues: owners.enumerated().map { ($1, $0) })
        var hits = [Int](repeating: 0, count: count * max(owners.count, 1))
        var sumX = [Int](repeating: 0, count: count), sumY = sumX, size = sumX

        for y in 0..<height {
            let row = rects.filter { y + top >= $0.y && y + top < $0.y + $0.h }
            for x in 0..<width {
                let l = labels[y * width + x]
                if l == 0 { continue }
                let c = l - 1
                sumX[c] += x
                sumY[c] += y
                size[c] += 1
                for r in row where x >= r.x && x < r.x + r.w {
                    hits[c * owners.count + ownerIndex[r.owner]!] += 1
                    break
                }
            }
        }

        var kept = [Bool](repeating: false, count: count)
        for c in 0..<count {
            var best = -1, bestHits = 0
            for o in owners.indices where hits[c * owners.count + o] > bestHits {
                best = o
                bestHits = hits[c * owners.count + o]
            }
            let owner = best >= 0 ? owners[best]
                : nearestOwner(cx: Float(sumX[c]) / Float(size[c]), cy: Float(sumY[c]) / Float(size[c]) + Float(top), rects: rects, maxGap: maxGap)
            kept[c] = owner.map(keep.contains) ?? false
        }
        return labels.map { $0 != 0 && kept[$0 - 1] }
    }

    private static func nearestOwner(cx: Float, cy: Float, rects: [InkRect], maxGap: Int) -> Int? {
        var best: InkRect?
        var bestGap = Float.greatestFiniteMagnitude
        for r in rects where cx >= Float(r.x) && cx < Float(r.x + r.w) {
            let gap: Float = cy < Float(r.y) ? Float(r.y) - cy : cy > Float(r.y + r.h) ? cy - Float(r.y + r.h) : 0
            if gap < bestGap { best = r; bestGap = gap }
        }
        return bestGap <= Float(maxGap) ? best?.owner : nil
    }

    /// 8-connected components, two passes with union-find. Labels 1…count, 0 = background.
    static func label(_ ink: [Bool], _ width: Int, _ height: Int) -> ([Int], Int) {
        var labels = [Int](repeating: 0, count: ink.count)
        var parent = [0]
        func find(_ a: Int) -> Int {
            var r = a
            while parent[r] != r { r = parent[r] }
            var n = a
            while parent[n] != r { let up = parent[n]; parent[n] = r; n = up }
            return r
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { if ra < rb { parent[rb] = ra } else { parent[ra] = rb } }
        }
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                guard ink[i] else { continue }
                var l = 0
                if x > 0, labels[i - 1] != 0 { l = labels[i - 1] }
                if y > 0 {
                    let up = i - width
                    for n in [x > 0 ? up - 1 : -1, up, x < width - 1 ? up + 1 : -1] where n >= 0 && labels[n] != 0 {
                        if l == 0 { l = labels[n] } else { union(l, labels[n]) }
                    }
                }
                if l == 0 {
                    l = parent.count
                    parent.append(l)
                }
                labels[i] = l
            }
        }
        var compact = [Int](repeating: 0, count: parent.count)
        var count = 0
        for l in 1..<parent.count {
            let r = find(l)
            if compact[r] == 0 { count += 1; compact[r] = count }
            compact[l] = compact[r]
        }
        for i in labels.indices where labels[i] != 0 { labels[i] = compact[labels[i]] }
        return (labels, count)
    }
}
