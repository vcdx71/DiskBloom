import CoreGraphics
import Foundation

/// A single radial wedge in the Sunburst visualization.
public struct SunburstArc: Identifiable, @unchecked Sendable {
    public let id: String
    /// Underlying `ScanNode`, or `nil` for a synthetic "Other smaller items" bucket.
    public let node: ScanNode?
    public let parentNode: ScanNode
    /// Ring index starting at `1` (innermost ring adjacent to center hub).
    public let depth: Int
    /// Start angle in radians (`-π/2` is 12 o'clock, increasing clockwise).
    public let startAngle: Double
    /// End angle in radians.
    public let endAngle: Double
    public let size: UInt64
    public let fractionOfRoot: Double
    public let category: FileCategory
    /// Index among depth-1 top-level segments, used for DaisyDisk-style spectrum coloring.
    public let topLevelIndex: Int
    public let siblingIndex: Int
    public let isOtherGroup: Bool
    public let otherItemCount: Int

    public var sweepAngle: Double {
        max(0, endAngle - startAngle)
    }

    public var midAngle: Double {
        (startAngle + endAngle) * 0.5
    }

    public var displayName: String {
        if let node {
            return node.name
        }
        return "\(otherItemCount) smaller items"
    }
}

public enum SunburstHit: @unchecked Sendable {
    case centerHub
    case arc(SunburstArc)
}

/// Computes radial Sunburst ring geometry and polar hit-testing.
public enum SunburstLayout {
    public static func compute(
        root: ScanNode,
        snapshot: FilteredSnapshot,
        maxDepth: Int = 5,
        minAngleRadians: Double = 0.020
    ) -> [SunburstArc] {
        let rootSize = snapshot.effectiveSize(of: root)
        guard rootSize > 0, maxDepth >= 1 else { return [] }

        var arcs: [SunburstArc] = []
        arcs.reserveCapacity(128)

        let fullStart = -Double.pi / 2.0
        let fullSpan = Double.pi * 2.0

        func buildRing(
            parent: ScanNode,
            depth: Int,
            startAngle: Double,
            availableAngle: Double,
            parentSize: UInt64,
            topBranchIndex: Int?
        ) {
            guard depth <= maxDepth, parentSize > 0, availableAngle > minAngleRadians else { return }
            let children = snapshot.effectiveChildren(of: parent)
            guard !children.isEmpty else { return }

            var cursorAngle = startAngle
            var otherBytes: UInt64 = 0
            var otherCount = 0
            var visibleIndex = 0

            for child in children {
                let childSize = snapshot.effectiveSize(of: child)
                guard childSize > 0 else { continue }

                let sweep = availableAngle * (Double(childSize) / Double(parentSize))
                if sweep < minAngleRadians {
                    otherBytes &+= childSize
                    otherCount += 1
                    continue
                }

                let branchIdx = topBranchIndex ?? visibleIndex
                let arcEnd = min(startAngle + availableAngle, cursorAngle + sweep)
                let arc = SunburstArc(
                    id: "node-\(child.id)",
                    node: child,
                    parentNode: parent,
                    depth: depth,
                    startAngle: cursorAngle,
                    endAngle: arcEnd,
                    size: childSize,
                    fractionOfRoot: Double(childSize) / Double(rootSize),
                    category: snapshot.effectiveCategory(of: child),
                    topLevelIndex: branchIdx,
                    siblingIndex: visibleIndex,
                    isOtherGroup: false,
                    otherItemCount: 0
                )
                arcs.append(arc)

                if child.isDirectory && depth < maxDepth && sweep >= minAngleRadians * 1.6 {
                    buildRing(
                        parent: child,
                        depth: depth + 1,
                        startAngle: cursorAngle,
                        availableAngle: arcEnd - cursorAngle,
                        parentSize: childSize,
                        topBranchIndex: branchIdx
                    )
                }

                cursorAngle = arcEnd
                visibleIndex += 1
            }

            // Fold remaining tiny siblings into a single subtle "smaller items" slice if visible.
            if otherCount > 0 && otherBytes > 0 {
                let remaining = max(0, (startAngle + availableAngle) - cursorAngle)
                if remaining >= 0.008 {
                    let branchIdx = topBranchIndex ?? visibleIndex
                    arcs.append(SunburstArc(
                        id: "other-\(parent.id)-\(depth)",
                        node: nil,
                        parentNode: parent,
                        depth: depth,
                        startAngle: cursorAngle,
                        endAngle: startAngle + availableAngle,
                        size: otherBytes,
                        fractionOfRoot: Double(otherBytes) / Double(rootSize),
                        category: .other,
                        topLevelIndex: branchIdx,
                        siblingIndex: visibleIndex,
                        isOtherGroup: true,
                        otherItemCount: otherCount
                    ))
                }
            }
        }

        buildRing(
            parent: root,
            depth: 1,
            startAngle: fullStart,
            availableAngle: fullSpan,
            parentSize: rootSize,
            topBranchIndex: nil
        )
        return arcs
    }

    /// Ring radii for a given depth (1-based) using a gentle progressive taper for outer rings.
    public static func ringRadii(
        depth: Int,
        maxDepth: Int,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat
    ) -> (inner: CGFloat, outer: CGFloat) {
        let clampedMax = max(1, maxDepth)
        let totalBand = max(1, outerRadius - innerHubRadius)
        // Slight emphasis on inner rings (weights taper gently outward so depth 1 & 2 breathe).
        let weights: [CGFloat] = (0..<clampedMax).map { idx in
            max(0.55, 1.0 - CGFloat(idx) * 0.11)
        }
        let weightSum = weights.reduce(0, +)
        var cumulative: CGFloat = 0
        for i in 0..<(depth - 1) where i < weights.count {
            cumulative += weights[i]
        }
        let inner = innerHubRadius + totalBand * (cumulative / weightSum)
        let ringWidth = totalBand * (weights[min(depth - 1, weights.count - 1)] / weightSum)
        return (inner, inner + ringWidth)
    }

    /// Exact polar coordinate hit-testing against computed `SunburstArc` geometry.
    public static func hitTest(
        point: CGPoint,
        center: CGPoint,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat,
        maxDepth: Int,
        arcs: [SunburstArc]
    ) -> SunburstHit? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let radius = hypot(dx, dy)

        if radius <= innerHubRadius {
            return .centerHub
        }
        guard radius <= outerRadius else {
            return nil
        }

        // Normalize angle into [-π/2, 3π/2) matching `compute()`'s 12-o'clock clockwise coordinate frame.
        var angle = atan2(Double(dy), Double(dx))
        if angle < -Double.pi / 2.0 {
            angle += Double.pi * 2.0
        }

        // Determine depth ring from radius.
        var hitDepth: Int?
        for d in 1...max(1, maxDepth) {
            let bounds = ringRadii(depth: d, maxDepth: maxDepth, innerHubRadius: innerHubRadius, outerRadius: outerRadius)
            if radius >= bounds.inner && radius <= bounds.outer {
                hitDepth = d
                break
            }
        }
        guard let targetDepth = hitDepth else { return nil }

        for arc in arcs where arc.depth == targetDepth {
            if angle >= arc.startAngle && angle <= arc.endAngle {
                return .arc(arc)
            }
        }
        return nil
    }
}
