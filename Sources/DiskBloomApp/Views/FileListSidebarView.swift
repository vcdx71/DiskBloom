import AppKit
import DiskBloomCore
import SwiftUI

/// Synchronized right-hand file & folder inspector with hierarchy/flat modes,
/// multi-sort controls, proportional category usage bars, and one-click staging.
struct FileListSidebarView: View {
    @Environment(AppState.self) private var appState

    let currentNode: ScanNode

    var body: some View {
        let _ = appState.treeVersion
        let nodes = appState.sortedSidebarNodes()
        let scopeTotal = max(1, appState.filteredSnapshot.effectiveSize(of: currentNode))

        VStack(spacing: 0) {
            sidebarHeader(count: nodes.count)
            Divider()

            if nodes.isEmpty {
                emptySidebarView
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(nodes) { node in
                            FileRowView(
                                node: node,
                                scopeRoot: currentNode,
                                scopeTotalBytes: scopeTotal,
                                showSubpath: appState.sidebarMode == .flatFiles
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }

                if appState.sidebarMode == .flatFiles && appState.flatMatchTotalCount > nodes.count {
                    Divider()
                    Text("Showing top \(nodes.count) largest of \(appState.flatMatchTotalCount.formatted(.number)) matching files")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 5)
                }
            }
        }
        .background(.background)
    }

    private func sidebarHeader(count: Int) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Picker("List Mode", selection: Binding(
                    get: { appState.sidebarMode },
                    set: { appState.sidebarMode = $0 }
                )) {
                    ForEach(SidebarDisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                Spacer(minLength: 4)

                // Sort Picker Menu
                Menu {
                    ForEach(FileSortField.allCases) { field in
                        Button {
                            if appState.sortField == field {
                                appState.sortAscending.toggle()
                            } else {
                                appState.sortField = field
                                appState.sortAscending = (field == .name || field == .category)
                            }
                        } label: {
                            HStack {
                                Text(field.rawValue)
                                if appState.sortField == field {
                                    Image(systemName: appState.sortAscending ? "chevron.up" : "chevron.down")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 10.5))
                        Text(appState.sortField.rawValue)
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack {
                Text(
                    appState.sidebarMode == .hierarchy
                        ? ByteFormatting.countString(count, singular: "item")
                        : ByteFormatting.countString(appState.flatMatchTotalCount, singular: "file")
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                if !appState.selectedNodeIDs.isEmpty {
                    Button {
                        appState.stageSelectedNodes()
                    } label: {
                        Label("Stage Selected (\(appState.selectedNodeIDs.count))", systemImage: "tray.and.arrow.down")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                } else if appState.filteredSnapshot.isFiltered && appState.sidebarMode == .flatFiles && !appState.flatMatchingFiles.isEmpty {
                    Button {
                        for file in appState.flatMatchingFiles where !DeletionGuard.isProtected(file.fullPath) {
                            appState.collector.stage(file)
                        }
                        appState.showToast(
                            "Staged \(ByteFormatting.countString(appState.flatMatchingFiles.count, singular: "matching file")) in Collector",
                            icon: "tray.and.arrow.down.fill",
                            style: .info
                        )
                    } label: {
                        Label("Stage All (\(appState.flatMatchingFiles.count))", systemImage: "tray.and.arrow.down")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var emptySidebarView: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: appState.filteredSnapshot.isFiltered ? "magnifyingglass" : "folder")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text(appState.filteredSnapshot.isFiltered ? "No matching items" : "Folder is empty")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FileRowView: View {
    @Environment(AppState.self) private var appState

    let node: ScanNode
    let scopeRoot: ScanNode
    let scopeTotalBytes: UInt64
    let showSubpath: Bool

    @State private var isRowHovered: Bool = false

    private var effectiveSize: UInt64 {
        appState.filteredSnapshot.effectiveSize(of: node)
    }

    private var category: FileCategory {
        appState.filteredSnapshot.effectiveCategory(of: node)
    }

    private var isHighlighted: Bool {
        isRowHovered || appState.hoveredNode?.id == node.id
    }

    private var isSelected: Bool {
        appState.selectedNodeIDs.contains(node.id)
    }

    private var isDirectlyStaged: Bool {
        appState.collector.isDirectlyStaged(node.id)
    }

    private var isCoveredByCollector: Bool {
        appState.collector.isStagedOrCovered(node)
    }

    private var isProtected: Bool {
        DeletionGuard.isProtected(node.fullPath)
    }

    var body: some View {
        let fraction = min(1.0, Double(effectiveSize) / Double(max(1, scopeTotalBytes)))
        let categoryColor = DiskBloomTheme.color(for: category)

        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(nsImage: IconCache.shared.icon(for: node))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 20, height: 20)
                    .opacity(node.isHidden ? 0.65 : 1.0)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(node.name)
                            .font(.system(size: 12.5, weight: node.isDirectory ? .medium : .regular))
                            .foregroundStyle(isCoveredByCollector ? .secondary : (node.isHidden ? .secondary : .primary))
                            .strikethrough(isCoveredByCollector, color: .red.opacity(0.75))
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if node.isDataless {
                            Image(systemName: "icloud")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .help("Stored in iCloud (0 bytes on local disk)")
                        }
                        if isCoveredByCollector {
                            Text("Staged")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.red.opacity(0.14), in: Capsule())
                        }
                    }

                    HStack(spacing: 5) {
                        Circle()
                            .fill(categoryColor)
                            .frame(width: 6, height: 6)

                        if showSubpath {
                            Text(relativeSubpath)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.head)
                        } else if node.isDirectory {
                            Text(ByteFormatting.countString(appState.filteredSnapshot.effectiveFileCount(of: node), singular: "file"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(category.shortName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 4)

                if isRowHovered {
                    HStack(spacing: 4) {
                        Button {
                            appState.quickLookSelected(or: node)
                        } label: {
                            Image(systemName: "eye")
                                .font(.system(size: 11))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Quick Look (Space)")

                        Button {
                            appState.revealInFinder(node)
                        } label: {
                            Image(systemName: "arrow.up.forward.square")
                                .font(.system(size: 11))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Reveal in Finder")

                        if !isProtected {
                            Button {
                                appState.toggleStage(node)
                            } label: {
                                Image(systemName: isDirectlyStaged ? "minus.circle.fill" : (isCoveredByCollector ? "checkmark.circle.fill" : "plus.circle.fill"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(isCoveredByCollector ? Color.red : Color.accentColor)
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                            .help(isDirectlyStaged ? "Remove from Collector" : "Stage for Cleanup")
                        }
                    }
                }

                VStack(alignment: .trailing, spacing: 1) {
                    Text(ByteFormatting.compactString(from: effectiveSize))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(ByteFormatting.percentString(part: effectiveSize, total: scopeTotalBytes))
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .frame(minWidth: 56, alignment: .trailing)

                if node.isDirectory {
                    Button {
                        appState.navigateTo(node)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 18, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Open “\(node.name)”")
                }
            }

            // Proportional Usage Bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.primary.opacity(0.055))
                    Capsule()
                        .fill(isCoveredByCollector ? Color.red.opacity(0.65) : categoryColor.opacity(0.85))
                        .frame(width: max(effectiveSize > 0 ? 3 : 0, geo.size.width * fraction))
                }
            }
            .frame(height: 3.5)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor.opacity(0.55) : (isHighlighted ? Color.primary.opacity(0.10) : Color.clear),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isRowHovered = hovering
            if hovering {
                appState.hoveredNode = node
            } else if appState.hoveredNode?.id == node.id {
                appState.hoveredNode = nil
            }
        }
        .onTapGesture(count: 2) {
            if node.isDirectory {
                appState.navigateTo(node)
            } else {
                appState.quickLookSelected(or: node)
            }
        }
        .onTapGesture(count: 1) {
            let extending = NSEvent.modifierFlags.contains(.command)
            appState.selectNode(node, extending: extending)
        }
        .contextMenu {
            if node.isDirectory {
                Button("Open Folder") {
                    appState.navigateTo(node)
                }
            } else if showSubpath, let parent = node.parent, parent.id != scopeRoot.id {
                Button("Open Enclosing Folder") {
                    appState.navigateTo(parent)
                }
            }

            if isDirectlyStaged {
                Button("Remove from Collector") {
                    appState.unstage(nodeID: node.id)
                }
            } else if !isProtected {
                Button("Add to Collector") {
                    appState.stage(node)
                }
                .disabled(isCoveredByCollector)
            }

            if !isProtected {
                Button("Move to Trash Immediately…", role: .destructive) {
                    appState.pendingImmediateTrashNode = node
                }
            }

            Divider()

            Button("Quick Look") {
                appState.quickLookSelected(or: node)
            }
            Button("Reveal in Finder") {
                appState.revealInFinder(node)
            }
            Button("Copy Path") {
                appState.copyPath(node)
            }
        }
    }

    private var rowBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(0.14)
        }
        if isHighlighted {
            return Color.primary.opacity(0.065)
        }
        return Color.clear
    }

    private var relativeSubpath: String {
        let scopePath = scopeRoot.fullPath
        guard let parentPath = node.parent?.fullPath else { return "" }
        if parentPath == scopePath { return scopeRoot.name }
        if parentPath.hasPrefix(scopePath + "/") {
            return String(parentPath.dropFirst(scopePath.count + 1))
        }
        if scopePath == "/" && parentPath.hasPrefix("/") {
            return String(parentPath.dropFirst())
        }
        return parentPath
    }
}
