import DiskBloomCore
import SwiftUI

/// Compact, high-signal filter strip controlling search, size thresholds, hidden files,
/// and interactive multi-select file category chips.
struct FilterBarView: View {
    @Environment(AppState.self) private var appState

    let currentNode: ScanNode
    @FocusState private var isSearchFocused: Bool
    @State private var isShowingCustomSizePopover: Bool = false
    @State private var customMinMB: String = ""
    @State private var customMaxMB: String = ""

    private var activeSizeLabel: String {
        let minB = appState.filterCriteria.minSizeBytes
        let maxB = appState.filterCriteria.maxSizeBytes
        if minB == 0 && maxB == nil {
            return "Any Size"
        }
        if let maxB {
            if minB == 0 {
                return "< \(ByteFormatting.compactString(from: maxB + 1))"
            }
            return "\(ByteFormatting.compactString(from: minB)) – \(ByteFormatting.compactString(from: maxB + 1))"
        }
        for preset in SizeFilterPreset.allCases where preset.minBytes == minB {
            return preset.rawValue
        }
        return "≥ \(ByteFormatting.compactString(from: minB))"
    }

    var body: some View {
        let _ = appState.treeVersion
        let unfilteredTotals = currentNode.effectiveCategoryTotals()

        VStack(spacing: 8) {
            HStack(spacing: 10) {
                // Search Input
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("Search files, folders, or .ext (e.g. .mp4, DerivedData)", text: Binding(
                        get: { appState.filterCriteria.searchQuery },
                        set: { newValue in
                            appState.updateFilters({ $0.searchQuery = newValue }, debounce: true)
                        }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($isSearchFocused)

                    if !appState.filterCriteria.searchQuery.isEmpty {
                        Button {
                            appState.updateFilters { $0.searchQuery = "" }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isSearchFocused ? Color.accentColor.opacity(0.6) : .primary.opacity(0.08), lineWidth: 1)
                )
                .frame(minWidth: 220, maxWidth: 340)

                // Size Threshold Menu
                Menu {
                    ForEach(SizeFilterPreset.allCases) { preset in
                        Button {
                            appState.updateFilters {
                                $0.minSizeBytes = preset.minBytes
                                $0.maxSizeBytes = nil
                            }
                        } label: {
                            HStack {
                                Text(preset.rawValue)
                                if appState.filterCriteria.minSizeBytes == preset.minBytes && appState.filterCriteria.maxSizeBytes == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Custom Size Range…") {
                        syncCustomSizeFields()
                        isShowingCustomSizePopover = true
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "scalemass")
                            .font(.system(size: 11.5))
                        Text(activeSizeLabel)
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        (appState.filterCriteria.minSizeBytes > 0 || appState.filterCriteria.maxSizeBytes != nil)
                            ? Color.accentColor.opacity(0.16)
                            : Color.primary.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                (appState.filterCriteria.minSizeBytes > 0 || appState.filterCriteria.maxSizeBytes != nil)
                                    ? Color.accentColor.opacity(0.5)
                                    : Color.primary.opacity(0.08),
                                lineWidth: 1
                            )
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .popover(isPresented: $isShowingCustomSizePopover, arrowEdge: .bottom) {
                    customSizePopover
                }

                // Hidden Files Toggle
                Button {
                    appState.updateFilters { $0.includeHiddenFiles.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: appState.filterCriteria.includeHiddenFiles ? "eye" : "eye.slash")
                            .font(.system(size: 11))
                        Text("Hidden")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5.5)
                    .background(
                        !appState.filterCriteria.includeHiddenFiles
                            ? Color.orange.opacity(0.16)
                            : Color.primary.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                !appState.filterCriteria.includeHiddenFiles ? Color.orange.opacity(0.45) : Color.primary.opacity(0.08),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .help(appState.filterCriteria.includeHiddenFiles ? "Showing hidden dotfiles & folders (click to hide)" : "Hiding dotfiles & folders (click to show)")

                Spacer()

                // Active Filter Status & Reset
                if appState.isEvaluatingFilter {
                    ProgressView()
                        .controlSize(.small)
                } else if appState.filteredSnapshot.isFiltered {
                    let matchedBytes = appState.filteredSnapshot.effectiveSize(of: currentNode)
                    let matchedFiles = appState.filteredSnapshot.effectiveFileCount(of: currentNode)

                    HStack(spacing: 8) {
                        Text("\(ByteFormatting.compactString(from: matchedBytes)) • \(ByteFormatting.countString(matchedFiles, singular: "file"))")
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.orange)

                        Button {
                            appState.clearAllFilters()
                        } label: {
                            Label("Clear", systemImage: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            // File Type Category Chips Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    categoryAllChip
                    ForEach(FileCategory.allCases) { category in
                        let bytes = unfilteredTotals[category]
                        let isSelected = appState.filterCriteria.categories.contains(category)
                        if bytes > 0 || isSelected {
                            categoryChip(category: category, bytes: bytes, isSelected: isSelected)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
        .onChange(of: appState.focusSearchTrigger) { _, _ in
            isSearchFocused = true
        }
    }

    private var categoryAllChip: some View {
        let isAll = appState.filterCriteria.categories.isEmpty
        return Button {
            appState.updateFilters { $0.categories.removeAll() }
        } label: {
            Text("All Types")
                .font(.system(size: 11.5, weight: isAll ? .semibold : .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    isAll ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.045),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isAll ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func categoryChip(category: FileCategory, bytes: UInt64, isSelected: Bool) -> some View {
        let color = DiskBloomTheme.color(for: category)
        return Button {
            appState.toggleCategoryFilter(category)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text(category.shortName)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                if bytes > 0 {
                    Text(ByteFormatting.compactString(from: bytes))
                        .font(.system(size: 10.5, weight: .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                isSelected ? color.opacity(0.20) : Color.primary.opacity(0.045),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? color : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.25 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var customSizePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom File Size Range (MB)")
                .font(.headline)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Minimum (MB)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("0", text: $customMinMB)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 105)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Maximum (MB)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Any", text: $customMaxMB)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 105)
                }
            }

            HStack {
                Button("Reset") {
                    customMinMB = ""
                    customMaxMB = ""
                    appState.updateFilters {
                        $0.minSizeBytes = 0
                        $0.maxSizeBytes = nil
                    }
                    isShowingCustomSizePopover = false
                }
                Spacer()
                Button("Apply") {
                    let minVal = Double(customMinMB.trimmingCharacters(in: .whitespaces)) ?? 0
                    let maxVal = Double(customMaxMB.trimmingCharacters(in: .whitespaces))
                    let minBytes = UInt64(max(0, minVal) * 1_000_000)
                    let maxBytes: UInt64? = if let maxVal, maxVal > 0 {
                        UInt64(maxVal * 1_000_000)
                    } else {
                        nil
                    }
                    appState.updateFilters {
                        $0.minSizeBytes = minBytes
                        $0.maxSizeBytes = (maxBytes != nil && maxBytes! >= minBytes) ? maxBytes : nil
                    }
                    isShowingCustomSizePopover = false
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 256)
    }

    private func syncCustomSizeFields() {
        let minB = appState.filterCriteria.minSizeBytes
        customMinMB = minB > 0 ? String(format: "%.0f", Double(minB) / 1_000_000.0) : ""
        if let maxB = appState.filterCriteria.maxSizeBytes {
            customMaxMB = String(format: "%.0f", Double(maxB) / 1_000_000.0)
        } else {
            customMaxMB = ""
        }
    }
}
