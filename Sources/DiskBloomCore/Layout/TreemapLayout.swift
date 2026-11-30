import CoreGraphics
import Foundation

/// A single rectangular tile in the Squarified Treemap visualization.
public struct TreemapTile: Identifiable, @unchecked Sendable {
    public let id: String
    public let node: ScanNode?
    public let rect: CGRect
    public let size: UInt64
    public let fractionOfRoot: Double
    public let category: FileCategory
    public let colorIndex: Int
    public let isOtherGroup: Bool
    public let otherItemCount: Int

    public var displayName: String {
        if let node { return node.name }
        return "\(otherItemCount) smaller items"
    }
}

/// Squarified Treemap layout engine (Bruls, Huizing, van Wijk 2000).
///
/// Produces aspect-ratio-optimized rectangular tiles within `bounds`, folding trailing
/// tiny entries into a compact "smaller items" summary tile to preserve visual clarity.
public enum TreemapLayout {
    private struct Item {
        let id: String
        let node: ScanNode?
        let size: UInt64
        let category: FileCategory
        let colorIndex: Int
        let isOtherGroup: Bool
        let otherItemCount: Int
    }

    public static func compute(
        root: ScanNode,
        snapshot: FilteredSnapshot,
        in bounds: CGRect,
        maxDirectTiles: Int = 64,
        minFraction: Double = 0.0025
    ) -> [TreemapTile] {
        guard bounds.width > 2, bounds.height > 2 else { return [] }
        let rootSize = snapshot.effectiveSize(of: root)
        guard rootSize > 0 else { return [] }

        let children = snapshot.effectiveChildren(of: root)
        guard !children.isEmpty else { return [] }

        var items: [Item] = []
        items.reserveCapacity(min(children.count, maxDirectTiles + 1))

        var otherSize: UInt64 = 0
        var otherCount = 0

        for child in children {
            let childSize = snapshot.effectiveSize(of: child)
            guard childSize > 0 else { continue }
            let frac = Double(childSize) / Double(rootSize)

            if items.count >= maxDirectTiles || frac < minFraction {
                otherSize &+= childSize
                otherCount += 1
            } else {
                items.append(Item(
                    id: "tile-\(child.id)",
                    node: child,
                    size: childSize,
                    category: snapshot.effectiveCategory(of: child),
                    colorIndex: items.count,
                    isOtherGroup: false,
                    otherItemCount: 0
                ))
            }
        }

        if otherCount > 0 && otherSize > 0 {
            items.append(Item(
                id: "tile-other-\(root.id)",
                node: nil,
                size: otherSize,
                category: .other,
                colorIndex: items.count,
                isOtherGroup: true,
                otherItemCount: otherCount
            ))
        }

        // Sort descending by size for optimal squarification.
        items.sort { $0.size > $1.size }
        let totalValue = items.reduce(0.0) { $0 + Double($1.size) }
        guard totalValue > 0 else { return [] }

        let totalArea = Double(bounds.width * bounds.height)
        let scaledAreas = items.map { (Double($0.size) / totalValue) * totalArea }

        var tiles: [TreemapTile] = []
        tiles.reserveCapacity(items.count)

        var remainingRect = bounds
        var index = 0

        while index < items.count && remainingRect.width > 0.5 && remainingRect.height > 0.5 {
            let shortSide = Double(min(remainingRect.width, remainingRect.height))
            guard shortSide > 0 else { break }

            var rowIndices: [Int] = [index]
            var rowAreaSum = scaledAreas[index]
            index += 1

            while index < items.count {
                let candidateArea = scaledAreas[index]
                let currentWorst = worstAspectRatio(
                    rowAreas: rowIndices.map { scaledAreas[$0] },
                    areaSum: rowAreaSum,
                    sideLength: shortSide
                )
                let nextWorst = worstAspectRatio(
                    rowAreas: rowIndices.map { scaledAreas[$0] } + [candidateArea],
                    areaSum: rowAreaSum + candidateArea,
                    sideLength: shortSide
                )
                if nextWorst <= currentWorst {
                    rowIndices.append(index)
                    rowAreaSum += candidateArea
                    index += 1
                } else {
                    break
                }
            }

            // Lay out this row along the shorter side of `remainingRect`.
            let horizontalStrip = remainingRect.width >= remainingRect.height
            if horizontalStrip {
                let stripWidth = min(remainingRect.width, CGFloat(rowAreaSum / Double(remainingRect.height)))
                var cursorY = remainingRect.minY
                for (i, itemIdx) in rowIndices.enumerated() {
                    let item = items[itemIdx]
                    let tileHeight: CGFloat = if i == rowIndices.count - 1 {
                        max(0, remainingRect.maxY - cursorY)
                    } else {
                        stripWidth > 0 ? CGFloat(scaledAreas[itemIdx]) / stripWidth : 0
                    }
                    let tileRect = CGRect(
                        x: remainingRect.minX,
                        y: cursorY,
                        width: stripWidth,
                        height: tileHeight
                    )
                    tiles.append(TreemapTile(
                        id: item.id,
                        node: item.node,
                        rect: tileRect,
                        size: item.size,
                        fractionOfRoot: Double(item.size) / Double(rootSize),
                        category: item.category,
                        colorIndex: item.colorIndex,
                        isOtherGroup: item.isOtherGroup,
                        otherItemCount: item.otherItemCount
                    ))
                    cursorY += tileHeight
                }
                remainingRect = CGRect(
                    x: remainingRect.minX + stripWidth,
                    y: remainingRect.minY,
                    width: max(0, remainingRect.width - stripWidth),
                    height: remainingRect.height
                )
            } else {
                let stripHeight = min(remainingRect.height, CGFloat(rowAreaSum / Double(remainingRect.width)))
                var cursorX = remainingRect.minX
                for (i, itemIdx) in rowIndices.enumerated() {
                    let item = items[itemIdx]
                    let tileWidth: CGFloat = if i == rowIndices.count - 1 {
                        max(0, remainingRect.maxX - cursorX)
                    } else {
                        stripHeight > 0 ? CGFloat(scaledAreas[itemIdx]) / stripHeight : 0
                    }
                    let tileRect = CGRect(
                        x: cursorX,
                        y: remainingRect.minY,
                        width: tileWidth,
                        height: stripHeight
                    )
                    tiles.append(TreemapTile(
                        id: item.id,
                        node: item.node,
                        rect: tileRect,
                        size: item.size,
                        fractionOfRoot: Double(item.size) / Double(rootSize),
                        category: item.category,
                        colorIndex: item.colorIndex,
                        isOtherGroup: item.isOtherGroup,
                        otherItemCount: item.otherItemCount
                    ))
                    cursorX += tileWidth
                }
                remainingRect = CGRect(
                    x: remainingRect.minX,
                    y: remainingRect.minY + stripHeight,
                    width: remainingRect.width,
                    height: max(0, remainingRect.height - stripHeight)
                )
            }
        }

        return tiles
    }

    public static func hitTest(point: CGPoint, tiles: [TreemapTile]) -> TreemapTile? {
        tiles.first { $0.rect.contains(point) }
    }

    private static func worstAspectRatio(rowAreas: [Double], areaSum: Double, sideLength: Double) -> Double {
        guard !rowAreas.isEmpty, areaSum > 0, sideLength > 0 else { return .infinity }
        let sideSq = sideLength * sideLength
        let sumSq = areaSum * areaSum
        var worst = 0.0
        for area in rowAreas where area > 0 {
            let ratio = max((sideSq * area) / sumSq, sumSq / (sideSq * area))
            if ratio > worst {
                worst = ratio
            }
        }
        return worst
    }
}
