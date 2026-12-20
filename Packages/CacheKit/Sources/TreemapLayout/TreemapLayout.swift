import CoreGraphics

/// Divides a rectangle into tiles with areas proportional to values ("squarified" treemap).
public enum TreemapLayout {
    /// Returns one tile per value, in the same order. Values must be positive and sorted descending
    /// for tiles to come out close to square; other values get an empty tile.
    public static func tiles(for values: [Double], in bounds: CGRect) -> [CGRect] {
        let total = values.reduce(0) { $0 + max($1, 0) }
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return values.map { _ in .zero } }
        let areas = values.map { max($0, 0) / total * bounds.width * bounds.height }
        var tiles: [CGRect] = []
        var free = bounds
        var start = 0
        while start < areas.count {
            let side = min(free.width, free.height)
            var end = start + 1
            var sum = areas[start]
            while end < areas.count, areas[end] > 0,
                  worstRatio(areas[start...end], sum: sum + areas[end], side: side) <= worstRatio(areas[start..<end], sum: sum, side: side) {
                sum += areas[end]
                end += 1
            }
            let depth = side > 0 ? sum / side : 0
            var offset: CGFloat = 0
            for area in areas[start..<end] {
                let length = depth > 0 ? area / depth : 0
                tiles.append(free.width >= free.height
                    ? CGRect(x: free.minX, y: free.minY + offset, width: depth, height: length)
                    : CGRect(x: free.minX + offset, y: free.minY, width: length, height: depth))
                offset += length
            }
            free = free.width >= free.height
                ? CGRect(x: free.minX + depth, y: free.minY, width: max(free.width - depth, 0), height: free.height)
                : CGRect(x: free.minX, y: free.minY + depth, width: free.width, height: max(free.height - depth, 0))
            start = end
        }
        return tiles
    }

    private static func worstRatio(_ row: ArraySlice<Double>, sum: Double, side: Double) -> Double {
        guard let largest = row.max(), let smallest = row.min(), smallest > 0, sum > 0 else { return .infinity }
        let square = side * side, sumSquare = sum * sum
        return max(square * largest / sumSquare, sumSquare / (square * smallest))
    }
}
