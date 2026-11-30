import DiskBloomCore
import SwiftUI

/// Interactive ancestor breadcrumb trail paired with navigation history controls.
struct BreadcrumbBarView: View {
    @Environment(AppState.self) private var appState

    let currentNode: ScanNode
    @State private var isShowingVolumePopover: Bool = false

    var body: some View {
        let trail = currentNode.pathFromRoot()

        HStack(spacing: 6) {
            HStack(spacing: 2) {
                Button {
                    appState.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!appState.canGoBack)
                .help("Back (⌘[)")

                Button {
                    appState.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!appState.canGoForward)
                .help("Forward (⌘])")

                Button {
                    appState.navigateUp()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!appState.canGoUp)
                .help("Parent Folder (⌘↑)")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            ScrollViewReader { scrollProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(trail.enumerated()), id: \.element.id) { index, node in
                            let isLast = index == trail.count - 1

                            Button {
                                appState.navigateTo(node)
                            } label: {
                                HStack(spacing: 4) {
                                    if index == 0 {
                                        Image(systemName: node.fullPath == "/" ? "internaldrive.fill" : "folder.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(isLast ? Color.accentColor : Color.secondary)
                                    }
                                    Text(node.name)
                                        .font(.system(size: 12, weight: isLast ? .semibold : .regular))
                                        .foregroundStyle(isLast ? .primary : .secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(
                                    isLast ? Color.primary.opacity(0.08) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                            .id(node.id)

                            if !isLast {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .onChange(of: currentNode.id) { _, newID in
                    withAnimation(.easeOut(duration: 0.2)) {
                        scrollProxy.scrollTo(newID, anchor: .trailing)
                    }
                }
            }

            Spacer(minLength: 8)

            // Live Hosting Disk Free Space Pill
            if let volume = appState.activeVolume {
                volumeSpacePill(volume)
            }

            // Quick Reveal Current Folder in Finder
            Button {
                appState.revealInFinder(currentNode)
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .help("Reveal “\(currentNode.name)” in Finder")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.background)
    }

    private func volumeSpacePill(_ volume: VolumeInfo) -> some View {
        let freeTextColor: Color = if volume.usedFraction > 0.90 {
            .red
        } else if volume.usedFraction > 0.80 {
            .orange
        } else {
            .primary
        }

        return Button {
            appState.refreshActiveVolume()
            isShowingVolumePopover.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: volume.isRemovable ? "externaldrive.fill" : "internaldrive.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                // Mini segmented capacity bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.primary.opacity(0.10))
                        HStack(spacing: 1) {
                            Capsule()
                                .fill(
                                    volume.usedFraction > 0.90
                                        ? AnyShapeStyle(Color.red)
                                        : AnyShapeStyle(DiskBloomTheme.accentGradient)
                                )
                                .frame(width: max(3, geo.size.width * volume.usedFraction))
                            if volume.purgeableFraction > 0.01 {
                                Capsule()
                                    .fill(Color.orange.opacity(0.65))
                                    .frame(width: max(2, geo.size.width * volume.purgeableFraction))
                            }
                        }
                    }
                }
                .frame(width: 40, height: 6)

                HStack(spacing: 3) {
                    Text("\(ByteFormatting.compactString(from: volume.availableImportantCapacity)) free")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(freeTextColor)

                    Text("of \(ByteFormatting.compactString(from: volume.totalCapacity))")
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.primary.opacity(0.055), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        volume.usedFraction > 0.90 ? Color.red.opacity(0.35) : Color.primary.opacity(0.09),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .help("\(volume.name) — Click for full volume capacity details")
        .popover(isPresented: $isShowingVolumePopover, arrowEdge: .bottom) {
            volumeDetailPopover(volume)
        }
    }

    private func volumeDetailPopover(_ volume: VolumeInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: IconCache.shared.icon(forVolumeURL: volume.url))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(volume.name)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(volume.fileSystemFormat)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }
                    Text(volume.url.path)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Button {
                    appState.refreshActiveVolume()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)
                .help("Refresh Disk Space")
            }

            // Segmented Capacity Bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.primary.opacity(0.09))
                    HStack(spacing: 1) {
                        Capsule()
                            .fill(
                                volume.usedFraction > 0.90
                                    ? AnyShapeStyle(Color.red)
                                    : AnyShapeStyle(DiskBloomTheme.accentGradient)
                            )
                            .frame(width: max(4, geo.size.width * volume.usedFraction))
                        if volume.purgeableFraction > 0.005 {
                            Capsule()
                                .fill(Color.orange.opacity(0.60))
                                .frame(width: max(3, geo.size.width * volume.purgeableFraction))
                        }
                    }
                }
            }
            .frame(height: 9)

            VStack(spacing: 6) {
                capacityRow(
                    label: "Available (Finder)",
                    value: ByteFormatting.compactString(from: volume.availableImportantCapacity),
                    dotColor: .green,
                    bold: true
                )
                if volume.purgeableCapacity > 10_000_000 {
                    capacityRow(
                        label: "Immediately Free",
                        value: ByteFormatting.compactString(from: volume.freeCapacity),
                        dotColor: .green.opacity(0.55)
                    )
                    capacityRow(
                        label: "Purgeable",
                        value: ByteFormatting.compactString(from: volume.purgeableCapacity),
                        dotColor: .orange.opacity(0.75)
                    )
                }
                capacityRow(
                    label: "Used",
                    value: ByteFormatting.compactString(from: volume.usedCapacity),
                    dotColor: Color(red: 0.67, green: 0.38, blue: 0.96)
                )
                Divider()
                capacityRow(
                    label: "Total Capacity",
                    value: ByteFormatting.compactString(from: volume.totalCapacity),
                    dotColor: nil
                )
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private func capacityRow(label: String, value: String, dotColor: Color?, bold: Bool = false) -> some View {
        HStack {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
            }
            Text(label)
                .font(.system(size: 12, weight: bold ? .semibold : .regular))
                .foregroundStyle(bold ? .primary : .secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: bold ? .bold : .medium, design: .rounded))
                .monospacedDigit()
        }
    }
}
