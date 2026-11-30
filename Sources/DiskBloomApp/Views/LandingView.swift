import DiskBloomCore
import SwiftUI

/// Modern landing dashboard displaying mounted drives, capacity rings, quick scan folders,
/// and drag-and-drop scanning.
struct LandingView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            // Subtle luminous botanical radial glow backdrop.
            radialBackdrop
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    headerHero

                    if !appState.hasFullDiskAccess {
                        fullDiskAccessBanner
                    }

                    // Mounted Drives Section
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Drives & Volumes")
                                .font(.headline)
                            Spacer()
                            Button {
                                appState.refreshDashboard()
                            } label: {
                                Label("Refresh", systemImage: "arrow.clockwise")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }

                        if appState.volumes.isEmpty {
                            Text("No local volumes detected.")
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(spacing: 12) {
                                ForEach(appState.volumes) { volume in
                                    VolumeCardView(volume: volume) {
                                        appState.startScan(url: volume.url)
                                    }
                                }
                            }
                        }
                    }

                    // Quick Scan Locations Section
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Quick Scan Locations")
                            .font(.headline)

                        let columns = [GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 12)]
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(appState.quickTargets) { target in
                                QuickTargetCard(target: target) {
                                    appState.startScan(url: target.url)
                                }
                            }

                            // Choose Any Folder Card
                            Button {
                                appState.chooseFolderAndScan()
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(DiskBloomTheme.accentGradient.opacity(0.18))
                                            .frame(width: 38, height: 38)
                                        Image(systemName: "folder.badge.plus")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(DiskBloomTheme.accentGradient)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Choose Folder…")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.primary)
                                        Text("Pick any path or drop here")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                                        .foregroundStyle(.primary.opacity(0.18))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 28)
                .frame(maxWidth: 960)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var radialBackdrop: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [
                    Color(red: 0.67, green: 0.38, blue: 0.96).opacity(colorScheme == .dark ? 0.14 : 0.08),
                    Color(red: 0.13, green: 0.64, blue: 0.95).opacity(colorScheme == .dark ? 0.08 : 0.05),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 30,
                endRadius: 620
            )
            RadialGradient(
                colors: [
                    Color(red: 0.95, green: 0.31, blue: 0.43).opacity(colorScheme == .dark ? 0.11 : 0.06),
                    Color.clear
                ],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 480
            )
        }
    }

    private var headerHero: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(DiskBloomTheme.accentGradient)
                    .frame(width: 52, height: 52)
                    .shadow(color: Color(red: 0.67, green: 0.38, blue: 0.96).opacity(0.35), radius: 12, y: 4)
                Image(systemName: "circle.dotted.circle")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("DiskBloom")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Visualize storage usage, filter by file type and size, and safely reclaim disk space.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                appState.chooseFolderAndScan()
            } label: {
                Label("Choose Folder…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    private var fullDiskAccessBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 18))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Full Disk Access Not Enabled")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("macOS hides protected folders (Mail, Safari, Time Machine metadata) until DiskBloom is granted Full Disk Access in System Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Open Settings") {
                appState.openFullDiskAccessSettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
        )
    }
}

private struct VolumeCardView: View {
    let volume: VolumeInfo
    let onScan: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        HStack(spacing: 18) {
            // Circular Volume Capacity Gauge
            ZStack {
                Circle()
                    .stroke(.primary.opacity(0.09), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: volume.usedFraction + volume.purgeableFraction)
                    .stroke(Color.orange.opacity(0.45), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle()
                    .trim(from: 0, to: volume.usedFraction)
                    .stroke(
                        volume.usedFraction > 0.88
                            ? AnyShapeStyle(Color.red)
                            : AnyShapeStyle(DiskBloomTheme.accentGradient),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                Image(nsImage: IconCache.shared.icon(forVolumeURL: volume.url))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)
            }
            .frame(width: 58, height: 58)

            // Volume Details & Segmented Bar
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(volume.name)
                        .font(.system(size: 15, weight: .semibold))

                    Text(volume.fileSystemFormat)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.07), in: Capsule())

                    if volume.isRemovable {
                        Text("External")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                    }

                    Spacer()

                    Text("\(ByteFormatting.compactString(from: volume.availableImportantCapacity)) available")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(volume.usedFraction > 0.88 ? .red : .primary)
                }

                // Segmented Usage Bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.primary.opacity(0.08))
                        HStack(spacing: 1) {
                            Capsule()
                                .fill(DiskBloomTheme.accentGradient)
                                .frame(width: max(4, geo.size.width * volume.usedFraction))
                            if volume.purgeableFraction > 0.005 {
                                Capsule()
                                    .fill(Color.orange.opacity(0.55))
                                    .frame(width: max(3, geo.size.width * volume.purgeableFraction))
                            }
                        }
                    }
                }
                .frame(height: 8)

                HStack(spacing: 12) {
                    Label("\(ByteFormatting.compactString(from: volume.usedCapacity)) used", systemImage: "circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .labelStyle(ColoredDotLabelStyle(color: Color(red: 0.67, green: 0.38, blue: 0.96)))

                    if volume.purgeableCapacity > 10_000_000 {
                        Label("\(ByteFormatting.compactString(from: volume.purgeableCapacity)) purgeable", systemImage: "circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .labelStyle(ColoredDotLabelStyle(color: .orange.opacity(0.75)))
                    }

                    Spacer()

                    Text("\(ByteFormatting.compactString(from: volume.totalCapacity)) total")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }

            Button("Scan") {
                onScan()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isHovered ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.09), lineWidth: 1)
        )
        .shadow(color: .black.opacity(isHovered ? 0.10 : 0.04), radius: isHovered ? 12 : 6, y: 3)
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { onScan() }
    }
}

private struct ColoredDotLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            configuration.title
        }
    }
}

private struct QuickTargetCard: View {
    let target: QuickTarget
    let onScan: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: onScan) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 38, height: 38)
                    Image(systemName: target.sfSymbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(target.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(target.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .opacity(isHovered ? 1.0 : 0.5)
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isHovered ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
