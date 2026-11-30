import AppKit
import DiskBloomCore
import SwiftUI

/// Interactive Squarified Treemap visualization with crisp rounded tiles,
/// adaptive typography, Collector overlays, and hover synchronization.
struct TreemapView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme

    let rootNode: ScanNode

    @State private var hoveredTile: TreemapTile?

    var body: some View {
        let rootSize = appState.filteredSnapshot.effectiveSize(of: rootNode)

        GeometryReader { proxy in
            let insetBounds = CGRect(
                x: 16,
                y: 12,
                width: max(0, proxy.size.width - 32),
                height: max(0, proxy.size.height - 24)
            )
            let tiles = computeTiles(in: insetBounds)

            ZStack(alignment: .bottomLeading) {
                if rootSize == 0 || tiles.isEmpty {
                    emptyView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    treemapCanvas(tiles: tiles)

                    PointerOverlayView(
                        onHover: { point in
                            guard let point else {
                                hoveredTile = nil
                                appState.hoveredNode = nil
                                return
                            }
                            let hit = TreemapLayout.hitTest(point: point, tiles: tiles)
                            hoveredTile = hit
                            appState.hoveredNode = hit?.node
                        },
                        onClick: { point, modifiers in
                            guard let tile = TreemapLayout.hitTest(point: point, tiles: tiles),
                                  let node = tile.node else { return }
                            if modifiers.contains(.option) {
                                appState.toggleStage(node)
                            } else if node.isDirectory {
                                appState.navigateTo(node)
                            } else {
                                appState.selectNode(node, extending: modifiers.contains(.command))
                            }
                        },
                        onDoubleClick: { point in
                            guard let tile = TreemapLayout.hitTest(point: point, tiles: tiles),
                                  let node = tile.node else { return }
                            if !node.isDirectory {
                                appState.quickLookSelected(or: node)
                            }
                        },
                        onContextMenu: { point in
                            guard let tile = TreemapLayout.hitTest(point: point, tiles: tiles),
                                  let node = tile.node else { return nil }
                            return NodeContextMenuBuilder.buildMenu(for: node, appState: appState)
                        }
                    )

                    if let activeTile = hoveredTile {
                        hoverInspectorBanner(tile: activeTile, rootSize: rootSize)
                            .padding(24)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
            }
        }
        .onChange(of: rootNode.id) { _, _ in
            hoveredTile = nil
        }
    }

    private func computeTiles(in bounds: CGRect) -> [TreemapTile] {
        _ = appState.treeVersion
        return TreemapLayout.compute(
            root: rootNode,
            snapshot: appState.filteredSnapshot,
            in: bounds
        )
    }

    private func treemapCanvas(tiles: [TreemapTile]) -> some View {
        let activeHoverNodeID = hoveredTile?.node?.id ?? appState.hoveredNode?.id
        let activeHoverTileID = hoveredTile?.id
        let hasHover = activeHoverNodeID != nil || activeHoverTileID != nil
        let stagedIDs = appState.collector.stagedNodeIDs

        return Canvas(rendersAsynchronously: false) { context, _ in
            for tile in tiles {
                let insetRect = tile.rect.insetBy(dx: 2.0, dy: 2.0)
                guard insetRect.width > 1.5, insetRect.height > 1.5 else { continue }

                let isHovered = (activeHoverTileID == tile.id)
                    || (tile.node != nil && activeHoverNodeID != nil && tile.node?.id == activeHoverNodeID)
                let isDimmed = hasHover && !isHovered
                let isStaged = isTileStaged(tile, stagedIDs: stagedIDs)

                let cornerRadius = min(8.0, min(insetRect.width, insetRect.height) * 0.18)
                let rounded = Path(roundedRect: insetRect, cornerRadius: cornerRadius)

                let fill = DiskBloomTheme.tileFillColor(
                    tile: tile,
                    colorMode: appState.colorMode,
                    colorScheme: colorScheme,
                    isHovered: isHovered,
                    isDimmed: isDimmed
                )

                // Subtle vertical sheen gradient for modern tactile depth.
                let gradient = Gradient(colors: [
                    fill.opacity(1.0),
                    fill.opacity(0.84)
                ])
                context.fill(
                    rounded,
                    with: .linearGradient(
                        gradient,
                        startPoint: CGPoint(x: insetRect.minX, y: insetRect.minY),
                        endPoint: CGPoint(x: insetRect.maxX, y: insetRect.maxY)
                    )
                )

                if isStaged {
                    context.fill(rounded, with: .color(Color.red.opacity(0.32)))
                    context.stroke(rounded, with: .color(Color.red.opacity(0.95)), lineWidth: 2.2)
                } else if isHovered {
                    context.stroke(
                        rounded,
                        with: .color(Color.white.opacity(0.95)),
                        lineWidth: 2.2
                    )
                } else {
                    context.stroke(
                        rounded,
                        with: .color(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.28)),
                        lineWidth: 0.75
                    )
                }

                // Adaptive inline label when tile has comfortable visual room.
                if insetRect.width >= 68 && insetRect.height >= 36 {
                    let isFolder = tile.node?.isDirectory ?? false
                    let titlePrefix = isFolder ? "▸ " : ""
                    let titleText = Text(titlePrefix + tile.displayName)
                        .font(.system(size: insetRect.width > 140 ? 12.5 : 11, weight: .semibold))
                        .foregroundStyle(Color.white)

                    let sizeText = Text(ByteFormatting.compactString(from: tile.size))
                        .font(.system(size: insetRect.width > 140 ? 11.5 : 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.86))

                    let textRect = insetRect.insetBy(dx: 8, dy: 6)
                    context.drawLayer { layer in
                        layer.clip(to: Path(textRect))
                        let titleBox = CGRect(x: textRect.minX, y: textRect.minY, width: textRect.width, height: 17)
                        layer.draw(titleText, in: titleBox)
                        if insetRect.height >= 44 {
                            let sizeBox = CGRect(x: textRect.minX, y: textRect.minY + 17, width: textRect.width, height: 15)
                            layer.draw(sizeText, in: sizeBox)
                        }
                        if insetRect.width >= 120 && insetRect.height >= 64 {
                            let pct = Text(ByteFormatting.percentString(part: tile.size, total: appState.filteredSnapshot.effectiveSize(of: rootNode)))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.68))
                            let resolvedPct = layer.resolve(pct)
                            layer.draw(
                                resolvedPct,
                                at: CGPoint(x: textRect.minX, y: textRect.maxY),
                                anchor: .bottomLeading
                            )
                        }
                    }
                }
            }
        }
    }

    private func isTileStaged(_ tile: TreemapTile, stagedIDs: Set<UInt64>) -> Bool {
        guard !stagedIDs.isEmpty, let node = tile.node else { return false }
        var cursor: ScanNode? = node
        while let current = cursor {
            if stagedIDs.contains(current.id) { return true }
            cursor = current.parent
        }
        return false
    }

    private func hoverInspectorBanner(tile: TreemapTile, rootSize: UInt64) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(DiskBloomTheme.color(for: tile.category))
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(tile.displayName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(ByteFormatting.compactString(from: tile.size))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("•")
                        .foregroundStyle(.tertiary)
                    Text(ByteFormatting.percentString(part: tile.size, total: rootSize))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let node = tile.node, node.isDirectory {
                        Text("•")
                            .foregroundStyle(.tertiary)
                        Text(ByteFormatting.countString(appState.filteredSnapshot.effectiveFileCount(of: node), singular: "file"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.3x2")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(appState.filteredSnapshot.isFiltered ? "No Matching Items" : "Nothing to Display")
                .font(.title3.weight(.semibold))
            if appState.filteredSnapshot.isFiltered {
                Button("Clear Filters") {
                    appState.clearAllFilters()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}
