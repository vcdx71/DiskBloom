import AppKit
import DiskBloomCore
import SwiftUI

/// Interactive Retina Sunburst visualization inspired by DaisyDisk, modernized with
/// semantic category shading, hover path illumination, and Collector staging overlays.
struct SunburstView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme

    let rootNode: ScanNode

    @State private var hoveredArc: SunburstArc?
    @State private var isHoveringCenter: Bool = false

    private var maxDepth: Int { appState.sunburstDepth }

    private var arcs: [SunburstArc] {
        // Touch treeVersion so deletions immediately trigger recomputation.
        _ = appState.treeVersion
        return SunburstLayout.compute(
            root: rootNode,
            snapshot: appState.filteredSnapshot,
            maxDepth: maxDepth
        )
    }

    /// Ancestor IDs of the currently hovered node (either from the Sunburst or synced from the sidebar).
    private var highlightedAncestorIDs: Set<UInt64> {
        guard let target = hoveredArc?.node ?? appState.hoveredNode else { return [] }
        var ids: Set<UInt64> = [target.id]
        var cursor = target.parent
        while let current = cursor {
            ids.insert(current.id)
            if current.id == rootNode.id { break }
            cursor = current.parent
        }
        return ids
    }

    var body: some View {
        let computedArcs = arcs
        let rootSize = appState.filteredSnapshot.effectiveSize(of: rootNode)

        GeometryReader { proxy in
            let size = proxy.size
            let minDim = min(size.width, size.height)
            let padding: CGFloat = 24
            let outerRadius = max(80, (minDim * 0.5) - padding)
            let innerHubRadius = max(56, outerRadius * 0.30)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)

            ZStack {
                if rootSize == 0 || computedArcs.isEmpty {
                    emptyStateView
                } else {
                    sunburstCanvas(
                        arcs: computedArcs,
                        center: center,
                        innerHubRadius: innerHubRadius,
                        outerRadius: outerRadius
                    )

                    centerHubOverlay(
                        innerHubRadius: innerHubRadius,
                        rootSize: rootSize
                    )
                    .position(center)
                    .allowsHitTesting(false)

                    PointerOverlayView(
                        onHover: { point in
                            handleHover(
                                point: point,
                                center: center,
                                innerHubRadius: innerHubRadius,
                                outerRadius: outerRadius,
                                arcs: computedArcs
                            )
                        },
                        onClick: { point, modifiers in
                            handleClick(
                                point: point,
                                modifiers: modifiers,
                                center: center,
                                innerHubRadius: innerHubRadius,
                                outerRadius: outerRadius,
                                arcs: computedArcs
                            )
                        },
                        onDoubleClick: { point in
                            handleDoubleClick(
                                point: point,
                                center: center,
                                innerHubRadius: innerHubRadius,
                                outerRadius: outerRadius,
                                arcs: computedArcs
                            )
                        },
                        onContextMenu: { point in
                            handleContextMenu(
                                point: point,
                                center: center,
                                innerHubRadius: innerHubRadius,
                                outerRadius: outerRadius,
                                arcs: computedArcs
                            )
                        }
                    )
                }

                // Subtle bottom-left ring depth control & bottom-right legend hint.
                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        depthControlPill
                        Spacer()
                        if appState.hoveredNode == nil && hoveredArc == nil {
                            interactionHintPill
                        }
                    }
                    .padding(14)
                }
                .allowsHitTesting(true)
            }
        }
        .onChange(of: rootNode.id) { _, _ in
            hoveredArc = nil
            isHoveringCenter = false
        }
    }

    private func sunburstCanvas(
        arcs: [SunburstArc],
        center: CGPoint,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat
    ) -> some View {
        let activeHoverID = hoveredArc?.node?.id ?? appState.hoveredNode?.id
        let activeHoverArcID = hoveredArc?.id
        let ancestorIDs = highlightedAncestorIDs
        let hasActiveHover = activeHoverID != nil || activeHoverArcID != nil
        let stagedIDs = appState.collector.stagedNodeIDs
        let separatorColor = colorScheme == .dark
            ? Color(red: 0.10, green: 0.11, blue: 0.14)
            : Color(white: 0.97)

        return Canvas(rendersAsynchronously: false) { context, _ in
            // Subtle ambient radial halo behind the sunburst.
            let haloRect = CGRect(
                x: center.x - outerRadius * 1.06,
                y: center.y - outerRadius * 1.06,
                width: outerRadius * 2.12,
                height: outerRadius * 2.12
            )
            let haloGradient = Gradient(colors: [
                (colorScheme == .dark ? Color.white : Color.black).opacity(colorScheme == .dark ? 0.05 : 0.03),
                Color.clear
            ])
            context.fill(
                Path(ellipseIn: haloRect),
                with: .radialGradient(
                    haloGradient,
                    center: center,
                    startRadius: innerHubRadius * 0.9,
                    endRadius: outerRadius * 1.06
                )
            )

            // Draw non-hovered arcs first, then draw hovered arc on top so its elevation & highlight shine cleanly.
            var deferredHoveredArc: SunburstArc?

            for arc in arcs {
                let isExactHover = (activeHoverArcID == arc.id)
                    || (arc.node != nil && activeHoverID != nil && arc.node?.id == activeHoverID)
                if isExactHover {
                    deferredHoveredArc = arc
                    continue
                }

                let isOnActiveBranch = arc.node.map { ancestorIDs.contains($0.id) } ?? false
                let isDimmed = hasActiveHover && !isOnActiveBranch
                let isStaged = isArcStaged(arc, stagedIDs: stagedIDs)

                drawArc(
                    arc,
                    in: &context,
                    center: center,
                    innerHubRadius: innerHubRadius,
                    outerRadius: outerRadius,
                    isHovered: false,
                    isDimmed: isDimmed,
                    isStaged: isStaged,
                    separatorColor: separatorColor
                )
            }

            if let hovered = deferredHoveredArc {
                let isStaged = isArcStaged(hovered, stagedIDs: stagedIDs)
                drawArc(
                    hovered,
                    in: &context,
                    center: center,
                    innerHubRadius: innerHubRadius,
                    outerRadius: outerRadius,
                    isHovered: true,
                    isDimmed: false,
                    isStaged: isStaged,
                    separatorColor: separatorColor
                )
            }

            // Center hub subtle border ring.
            let hubRect = CGRect(
                x: center.x - innerHubRadius + 2,
                y: center.y - innerHubRadius + 2,
                width: (innerHubRadius - 2) * 2,
                height: (innerHubRadius - 2) * 2
            )
            let hubFill = colorScheme == .dark
                ? Color(white: isHoveringCenter && appState.canGoUp ? 0.19 : 0.14, opacity: 0.96)
                : Color(white: isHoveringCenter && appState.canGoUp ? 0.94 : 0.99, opacity: 0.96)
            context.fill(Path(ellipseIn: hubRect), with: .color(hubFill))
            context.stroke(
                Path(ellipseIn: hubRect),
                with: .color((colorScheme == .dark ? Color.white : Color.black).opacity(isHoveringCenter && appState.canGoUp ? 0.25 : 0.10)),
                lineWidth: isHoveringCenter && appState.canGoUp ? 1.75 : 1.0
            )
        }
    }

    private func drawArc(
        _ arc: SunburstArc,
        in context: inout GraphicsContext,
        center: CGPoint,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat,
        isHovered: Bool,
        isDimmed: Bool,
        isStaged: Bool,
        separatorColor: Color
    ) {
        let radii = SunburstLayout.ringRadii(
            depth: arc.depth,
            maxDepth: maxDepth,
            innerHubRadius: innerHubRadius,
            outerRadius: outerRadius
        )
        let ringGap: CGFloat = 1.5
        let rInner = radii.inner + ringGap * 0.5
        let rOuter = radii.outer - ringGap * 0.5 + (isHovered ? 5.0 : 0.0)
        guard rOuter > rInner else { return }

        let wedgePath = makeWedgePath(
            center: center,
            innerRadius: rInner,
            outerRadius: rOuter,
            startAngle: arc.startAngle,
            endAngle: arc.endAngle
        )

        let fillColor = DiskBloomTheme.arcFillColor(
            arc: arc,
            colorMode: appState.colorMode,
            colorScheme: colorScheme,
            isHovered: isHovered,
            isDimmed: isDimmed
        )

        context.fill(wedgePath, with: .color(fillColor))

        if isStaged {
            // Subtle danger tint + bold crimson outer rim indicating queued for cleanup.
            context.fill(wedgePath, with: .color(Color.red.opacity(0.28)))
            let rimPath = Path { p in
                p.addArc(
                    center: center,
                    radius: rOuter - 1.5,
                    startAngle: .radians(arc.startAngle),
                    endAngle: .radians(arc.endAngle),
                    clockwise: false
                )
            }
            context.stroke(rimPath, with: .color(Color.red.opacity(0.92)), lineWidth: 2.5)
        }

        let isFullCircle = arc.sweepAngle >= (Double.pi * 2.0 - 0.001)

        if isHovered {
            if isFullCircle {
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - rOuter, y: center.y - rOuter, width: rOuter * 2, height: rOuter * 2)),
                    with: .color(Color.white.opacity(colorScheme == .dark ? 0.85 : 0.95)),
                    lineWidth: 2.0
                )
            } else {
                context.stroke(
                    wedgePath,
                    with: .color(Color.white.opacity(colorScheme == .dark ? 0.85 : 0.95)),
                    lineWidth: 2.0
                )
            }
        } else if isFullCircle {
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - rOuter, y: center.y - rOuter, width: rOuter * 2, height: rOuter * 2)),
                with: .color(separatorColor),
                lineWidth: 1.1
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - rInner, y: center.y - rInner, width: rInner * 2, height: rInner * 2)),
                with: .color(separatorColor),
                lineWidth: 1.1
            )
        } else {
            context.stroke(
                wedgePath,
                with: .color(separatorColor),
                lineWidth: arc.sweepAngle < 0.03 ? 0.6 : 1.1
            )
        }
    }

    private func makeWedgePath(
        center: CGPoint,
        innerRadius: CGFloat,
        outerRadius: CGFloat,
        startAngle: Double,
        endAngle: Double
    ) -> Path {
        var path = Path()
        path.addArc(
            center: center,
            radius: outerRadius,
            startAngle: .radians(startAngle),
            endAngle: .radians(endAngle),
            clockwise: false
        )
        path.addArc(
            center: center,
            radius: innerRadius,
            startAngle: .radians(endAngle),
            endAngle: .radians(startAngle),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }

    private func isArcStaged(_ arc: SunburstArc, stagedIDs: Set<UInt64>) -> Bool {
        guard !stagedIDs.isEmpty, let node = arc.node else { return false }
        var cursor: ScanNode? = node
        while let current = cursor {
            if stagedIDs.contains(current.id) { return true }
            cursor = current.parent
        }
        return false
    }

    private func centerHubOverlay(innerHubRadius: CGFloat, rootSize: UInt64) -> some View {
        let diameter = max(90, innerHubRadius * 1.82)
        let activeNode = hoveredArc?.node ?? appState.hoveredNode
        let isOtherHover = hoveredArc?.isOtherGroup == true

        return VStack(spacing: 4) {
            if isOtherHover, let otherArc = hoveredArc {
                Image(systemName: "ellipsis.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                Text(otherArc.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(ByteFormatting.compactString(from: otherArc.size))
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(ByteFormatting.percentString(part: otherArc.size, total: rootSize))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let node = activeNode {
                let effectiveSize = appState.filteredSnapshot.effectiveSize(of: node)
                let category = appState.filteredSnapshot.effectiveCategory(of: node)

                HStack(spacing: 5) {
                    Circle()
                        .fill(DiskBloomTheme.color(for: category))
                        .frame(width: 8, height: 8)
                    Text(category.shortName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                Text(node.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)

                Text(ByteFormatting.compactString(from: effectiveSize))
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()

                HStack(spacing: 5) {
                    Text(ByteFormatting.percentString(part: effectiveSize, total: rootSize))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    if node.isDirectory {
                        Text("•")
                            .foregroundStyle(.quaternary)
                        Text(ByteFormatting.countString(appState.filteredSnapshot.effectiveFileCount(of: node), singular: "file"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if appState.collector.isStagedOrCovered(node) {
                    Label("Staged", systemImage: "trash.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.red)
                        .padding(.top, 1)
                }
            } else {
                if appState.canGoUp {
                    Image(systemName: isHoveringCenter ? "arrow.up.circle.fill" : "chevron.up")
                        .font(.system(size: isHoveringCenter ? 15 : 11, weight: .semibold))
                        .foregroundStyle(isHoveringCenter ? Color.accentColor : Color.secondary)
                }

                Text(rootNode.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)

                Text(ByteFormatting.compactString(from: rootSize))
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .monospacedDigit()

                if appState.filteredSnapshot.isFiltered {
                    Text("of \(ByteFormatting.compactString(from: rootNode.allocatedSize))")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.orange)
                } else {
                    Text(ByteFormatting.countString(rootNode.fileCount, singular: "file"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(width: diameter, height: diameter)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: appState.filteredSnapshot.isFiltered ? "line.3.horizontal.decrease.circle" : "folder")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(appState.filteredSnapshot.isFiltered ? "No Matching Files Here" : "Empty Folder")
                .font(.title3.weight(.semibold))
            Text(
                appState.filteredSnapshot.isFiltered
                    ? "Try clearing or relaxing your active file type, size, or search filters."
                    : "This directory has zero allocated bytes on disk."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 300)

            if appState.filteredSnapshot.isFiltered {
                Button("Clear Filters") {
                    appState.clearAllFilters()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
    }

    private var depthControlPill: some View {
        HStack(spacing: 6) {
            Text("Rings")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Button {
                appState.sunburstDepth = max(2, appState.sunburstDepth - 1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .disabled(appState.sunburstDepth <= 2)

            Text("\(appState.sunburstDepth)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .frame(minWidth: 14)

            Button {
                appState.sunburstDepth = min(6, appState.sunburstDepth + 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .disabled(appState.sunburstDepth >= 6)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 1))
    }

    private var interactionHintPill: some View {
        Text("Click folder to zoom • Right-click to stage or inspect")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 1))
    }

    // MARK: - Pointer Handlers

    private func handleHover(
        point: CGPoint?,
        center: CGPoint,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat,
        arcs: [SunburstArc]
    ) {
        guard let point else {
            hoveredArc = nil
            isHoveringCenter = false
            appState.hoveredNode = nil
            return
        }
        let hit = SunburstLayout.hitTest(
            point: point,
            center: center,
            innerHubRadius: innerHubRadius,
            outerRadius: outerRadius,
            maxDepth: maxDepth,
            arcs: arcs
        )
        switch hit {
        case .centerHub:
            hoveredArc = nil
            isHoveringCenter = true
            appState.hoveredNode = nil
        case .arc(let arc):
            isHoveringCenter = false
            hoveredArc = arc
            appState.hoveredNode = arc.node
        case nil:
            hoveredArc = nil
            isHoveringCenter = false
            appState.hoveredNode = nil
        }
    }

    private func handleClick(
        point: CGPoint,
        modifiers: NSEvent.ModifierFlags,
        center: CGPoint,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat,
        arcs: [SunburstArc]
    ) {
        let hit = SunburstLayout.hitTest(
            point: point,
            center: center,
            innerHubRadius: innerHubRadius,
            outerRadius: outerRadius,
            maxDepth: maxDepth,
            arcs: arcs
        )
        switch hit {
        case .centerHub:
            appState.navigateUp()
        case .arc(let arc):
            guard let node = arc.node else {
                // Clicked "smaller items" bucket: navigate into its parent if deeper than root.
                if arc.parentNode.id != rootNode.id {
                    appState.navigateTo(arc.parentNode)
                }
                return
            }
            if modifiers.contains(.option) {
                appState.toggleStage(node)
            } else if node.isDirectory {
                appState.navigateTo(node)
            } else {
                appState.selectNode(node, extending: modifiers.contains(.command))
            }
        case nil:
            break
        }
    }

    private func handleDoubleClick(
        point: CGPoint,
        center: CGPoint,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat,
        arcs: [SunburstArc]
    ) {
        let hit = SunburstLayout.hitTest(
            point: point,
            center: center,
            innerHubRadius: innerHubRadius,
            outerRadius: outerRadius,
            maxDepth: maxDepth,
            arcs: arcs
        )
        if case .arc(let arc) = hit, let node = arc.node, !node.isDirectory {
            appState.quickLookSelected(or: node)
        }
    }

    private func handleContextMenu(
        point: CGPoint,
        center: CGPoint,
        innerHubRadius: CGFloat,
        outerRadius: CGFloat,
        arcs: [SunburstArc]
    ) -> NSMenu? {
        let hit = SunburstLayout.hitTest(
            point: point,
            center: center,
            innerHubRadius: innerHubRadius,
            outerRadius: outerRadius,
            maxDepth: maxDepth,
            arcs: arcs
        )
        if case .arc(let arc) = hit, let node = arc.node {
            return NodeContextMenuBuilder.buildMenu(for: node, appState: appState)
        }
        return nil
    }
}
