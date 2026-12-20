import CoreGraphics
import Testing
@testable import TreemapLayout

@Test func tilesFillTheBoundsProportionally() {
    let bounds = CGRect(x: 10, y: 20, width: 600, height: 400)
    let values: [Double] = [6, 6, 4, 3, 2, 2, 1]
    let tiles = TreemapLayout.tiles(for: values, in: bounds)
    #expect(tiles.count == values.count)
    for (tile, value) in zip(tiles, values) {
        #expect(abs(tile.width * tile.height - value * 10_000) < 0.01)
        #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(tile))
        #expect(max(tile.width / tile.height, tile.height / tile.width) < 4)
    }
    for (index, tile) in tiles.enumerated() {
        for other in tiles.dropFirst(index + 1) {
            let overlap = tile.intersection(other)
            #expect(overlap.isNull || overlap.width * overlap.height < 0.01)
        }
    }
}

@Test func degenerateInputGivesEmptyTiles() {
    #expect(TreemapLayout.tiles(for: [], in: .zero).isEmpty)
    #expect(TreemapLayout.tiles(for: [0, 0], in: CGRect(x: 0, y: 0, width: 9, height: 9)) == [.zero, .zero])
    #expect(TreemapLayout.tiles(for: [1, 0], in: CGRect(x: 0, y: 0, width: 9, height: 9)).count == 2)
}
