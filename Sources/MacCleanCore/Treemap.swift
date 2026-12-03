import CoreGraphics
import Foundation

/// Squarified treemap layout (Bruls, Huizing, van Wijk): rectangles with areas proportional to
/// the values, kept as close to square as possible. Pure function, no UI.
public enum Treemap {
    /// Rectangles for `values`, in the same order. Zero or negative values get an empty rect.
    public static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var out = Array(repeating: CGRect.zero, count: values.count)
        let total = values.reduce(0) { $0 + max(0, $1) }
        guard total > 0, rect.width > 0, rect.height > 0 else { return out }
        let scale = Double(rect.width * rect.height) / total
        let items = values.enumerated()
            .filter { $0.element > 0 }
            .map { (index: $0.offset, area: $0.element * scale) }
            .sorted { $0.area > $1.area }

        var remaining = rect
        var row: [(index: Int, area: Double)] = []
        for item in items {
            let side = Double(min(remaining.width, remaining.height))
            if row.isEmpty || worst(row + [item], side) <= worst(row, side) {
                row.append(item)
            } else {
                remaining = place(row, in: remaining, into: &out)
                row = [item]
            }
        }
        if !row.isEmpty { _ = place(row, in: remaining, into: &out) }
        return out
    }

    /// The worst aspect ratio in a row laid along a side of length `side`.
    static func worst(_ row: [(index: Int, area: Double)], _ side: Double) -> Double {
        let s = row.reduce(0) { $0 + $1.area }
        guard s > 0, side > 0 else { return .infinity }
        let maxA = row.map(\.area).max()!, minA = row.map(\.area).min()!
        let s2 = s * s, w2 = side * side
        return max(w2 * maxA / s2, s2 / (w2 * minA))
    }

    /// Lays a row along the shorter side of `r` and returns what's left.
    static func place(_ row: [(index: Int, area: Double)], in r: CGRect, into out: inout [CGRect]) -> CGRect {
        let s = row.reduce(0) { $0 + $1.area }
        if r.width >= r.height {
            // A column on the left.
            let w = CGFloat(s / Double(r.height))
            var y = r.minY
            for (i, item) in row.enumerated() {
                let h = i == row.count - 1 ? r.maxY - y : CGFloat(item.area / Double(w))
                out[item.index] = CGRect(x: r.minX, y: y, width: w, height: h)
                y += h
            }
            return CGRect(x: r.minX + w, y: r.minY, width: max(0, r.width - w), height: r.height)
        } else {
            // A row along the top.
            let h = CGFloat(s / Double(r.width))
            var x = r.minX
            for (i, item) in row.enumerated() {
                let w = i == row.count - 1 ? r.maxX - x : CGFloat(item.area / Double(h))
                out[item.index] = CGRect(x: x, y: r.minY, width: w, height: h)
                x += w
            }
            return CGRect(x: r.minX, y: r.minY + h, width: r.width, height: max(0, r.height - h))
        }
    }
}
