import DiskBloomCore
import SwiftUI

/// Modern analytics breakdown: category composition, interactive size-tier histogram,
/// and a direct hit-list of the largest files inside the current directory scope.
struct BreakdownView: View {
    @Environment(AppState.self) private var appState

    let rootNode: ScanNode

    var body: some View {
        let _ = appState.treeVersion
        let totals = appState.filteredSnapshot.effectiveCategoryTotals(of: rootNode)
        let totalBytes = totals.totalBytes
        let entries = totals.sortedEntries()

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // 1. Storage Composition Stacked Bar
                compositionSection(entries: entries, totalBytes: totalBytes)

                // 2. Category Breakdown Cards
                categoryGridSection(entries: entries, totalBytes: totalBytes)

                // 3. File Size Distribution Histogram
                sizeDistributionSection(totalBytes: totalBytes)

                // 4. Top Largest Files Leaderboard
                largestFilesSection(totalBytes: totalBytes)
            }
            .padding(20)
        }
    }

    private func compositionSection(
        entries: [(category: FileCategory, bytes: UInt64)],
        totalBytes: UInt64
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Storage Composition")
                        .font(.headline)
                    Text("Click any category below to filter visualizations and files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(ByteFormatting.compactString(from: totalBytes))
                        .font(.title3.weight(.bold).monospacedDigit())
                    if let volume = appState.activeVolume {
                        Text("\(volume.name): \(ByteFormatting.compactString(from: volume.availableImportantCapacity)) free of \(ByteFormatting.compactString(from: volume.totalCapacity))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            GeometryReader { geo in
                HStack(spacing: 2) {
                    if totalBytes == 0 {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(.quaternary)
                    } else {
                        ForEach(entries, id: \.category) { entry in
                            let fraction = Double(entry.bytes) / Double(totalBytes)
                            let width = max(4, geo.size.width * fraction)
                            let isSelected = appState.filterCriteria.categories.contains(entry.category)

                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(DiskBloomTheme.color(for: entry.category))
                                .frame(width: width)
                                .overlay {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(Color.white, lineWidth: 1.5)
                                    }
                                }
                                .help("\(entry.category.displayName): \(ByteFormatting.compactString(from: entry.bytes)) (\(ByteFormatting.percentString(part: entry.bytes, total: totalBytes)))")
                                .onTapGesture {
                                    appState.toggleCategoryFilter(entry.category)
                                }
                        }
                    }
                }
            }
            .frame(height: 22)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .padding(16)
        .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func categoryGridSection(
        entries: [(category: FileCategory, bytes: UInt64)],
        totalBytes: UInt64
    ) -> some View {
        let columns = [GridItem(.adaptive(minimum: 165, maximum: 260), spacing: 10)]

        return VStack(alignment: .leading, spacing: 10) {
            Text("By File Type")
                .font(.headline)

            if entries.isEmpty {
                Text("No files match the current filter.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(entries, id: \.category) { entry in
                        let isSelected = appState.filterCriteria.categories.contains(entry.category)
                        let color = DiskBloomTheme.color(for: entry.category)

                        Button {
                            appState.toggleCategoryFilter(entry.category)
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(color.opacity(0.18))
                                        .frame(width: 34, height: 34)
                                    Image(systemName: entry.category.sfSymbol)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(color)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.category.displayName)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    HStack(spacing: 5) {
                                        Text(ByteFormatting.compactString(from: entry.bytes))
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                        Text(ByteFormatting.percentString(part: entry.bytes, total: totalBytes))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(
                                isSelected ? color.opacity(0.16) : Color.primary.opacity(0.035),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(isSelected ? color : Color.primary.opacity(0.07), lineWidth: isSelected ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func sizeDistributionSection(totalBytes: UInt64) -> some View {
        let maxBucketBytes = appState.sizeDistribution.map(\.totalBytes).max() ?? 1

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("File Size Distribution")
                    .font(.headline)
                Spacer()
                Text("Click a tier to filter")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 8) {
                ForEach(appState.sizeDistribution) { stat in
                    let isActive = appState.filterCriteria.minSizeBytes == stat.bucket.minBytes
                        && appState.filterCriteria.maxSizeBytes == stat.bucket.maxBytes
                    let ratio = maxBucketBytes > 0 ? Double(stat.totalBytes) / Double(maxBucketBytes) : 0

                    Button {
                        appState.applySizeBucketFilter(stat.bucket)
                    } label: {
                        HStack(spacing: 12) {
                            Text(stat.bucket.label)
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 112, alignment: .leading)
                                .foregroundStyle(.primary)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(.primary.opacity(0.06))
                                    Capsule()
                                        .fill(isActive ? Color.accentColor : Color.accentColor.opacity(0.68))
                                        .frame(width: max(stat.totalBytes > 0 ? 6 : 0, geo.size.width * ratio))
                                }
                            }
                            .frame(height: 10)

                            Text(ByteFormatting.compactString(from: stat.totalBytes))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .frame(width: 72, alignment: .trailing)

                            Text(ByteFormatting.countString(stat.fileCount, singular: "file"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(width: 82, alignment: .trailing)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            isActive ? Color.accentColor.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private func largestFilesSection(totalBytes: UInt64) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Largest Files in “\(rootNode.name)”")
                    .font(.headline)
                Spacer()
                if !appState.topLargestFiles.isEmpty {
                    Text("Top \(appState.topLargestFiles.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if appState.topLargestFiles.isEmpty {
                Text("No individual files found in this view.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 2) {
                    ForEach(appState.topLargestFiles) { file in
                        largestFileRow(file, totalBytes: totalBytes)
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.26), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
                )
            }
        }
    }

    private func largestFileRow(_ file: ScanNode, totalBytes: UInt64) -> some View {
        let isStaged = appState.collector.isStagedOrCovered(file)
        let relativeParent = relativeSubpath(of: file, from: rootNode)

        return HStack(spacing: 10) {
            Image(nsImage: IconCache.shared.icon(for: file))
                .resizable()
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !relativeParent.isEmpty {
                    Text(relativeParent)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 8)

            Circle()
                .fill(DiskBloomTheme.color(for: file.category))
                .frame(width: 7, height: 7)

            Text(ByteFormatting.compactString(from: file.allocatedSize))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 70, alignment: .trailing)

            HStack(spacing: 4) {
                Button {
                    appState.quickLookSelected(or: file)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("Quick Look")

                Button {
                    appState.revealInFinder(file)
                } label: {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("Reveal in Finder")

                Button {
                    appState.toggleStage(file)
                } label: {
                    Image(systemName: isStaged ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(isStaged ? Color.red : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(isStaged ? "Remove from Collector" : "Add to Collector")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            appState.hoveredNode?.id == file.id ? Color.primary.opacity(0.06) : Color.clear,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .onHover { hovering in
            if hovering {
                appState.hoveredNode = file
            } else if appState.hoveredNode?.id == file.id {
                appState.hoveredNode = nil
            }
        }
        .contextMenu {
            nodeSwiftUIContextMenu(for: file)
        }
    }

    @ViewBuilder
    private func nodeSwiftUIContextMenu(for node: ScanNode) -> some View {
        if let parent = node.parent, parent.id != rootNode.id {
            Button("Jump to Enclosing Folder") {
                appState.navigateTo(parent)
            }
        }
        if appState.collector.isDirectlyStaged(node.id) {
            Button("Remove from Collector") {
                appState.unstage(nodeID: node.id)
            }
        } else if !DeletionGuard.isProtected(node.fullPath) {
            Button("Add to Collector") {
                appState.stage(node)
            }
            Button("Move to Trash Immediately…", role: .destructive) {
                appState.pendingImmediateTrashNode = node
            }
        }
        Divider()
        Button("Quick Look") { appState.quickLookSelected(or: node) }
        Button("Reveal in Finder") { appState.revealInFinder(node) }
        Button("Copy Path") { appState.copyPath(node) }
    }

    private func relativeSubpath(of file: ScanNode, from scope: ScanNode) -> String {
        let scopePath = scope.fullPath
        guard let parentPath = file.parent?.fullPath else { return "" }
        if parentPath == scopePath { return "" }
        if parentPath.hasPrefix(scopePath + "/") {
            return String(parentPath.dropFirst(scopePath.count + 1))
        }
        if scopePath == "/" && parentPath.hasPrefix("/") {
            return String(parentPath.dropFirst())
        }
        return parentPath
    }
}
