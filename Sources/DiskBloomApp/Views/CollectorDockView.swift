import DiskBloomCore
import SwiftUI

/// Modern DaisyDisk-inspired staging dock sitting cleanly along the bottom edge of the explorer.
struct CollectorDockView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            Divider()

            if appState.isDeleting {
                deletingProgressBar
            } else if appState.collector.isEmpty {
                emptyCollectorBar
            } else {
                populatedCollectorBar
            }
        }
        .background(.bar)
    }

    private var emptyCollectorBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "tray")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            Text("Collector is empty")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)

            Text("•")
                .foregroundStyle(.quaternary)

            Text("Click + on any file, Option-click a chart segment, or press ⌘⌫ to stage items for cleanup.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var deletingProgressBar: some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            Text(appState.deletionProgressText)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var populatedCollectorBar: some View {
        HStack(spacing: 12) {
            // Reclaim summary badge
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.red.opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: "trash.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.red)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(ByteFormatting.compactString(from: appState.collector.totalReclaimableBytes))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("\(ByteFormatting.countString(appState.collector.count, singular: "staged item"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()
                .frame(height: 28)

            // Horizontal staged item chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(appState.collector.items) { item in
                        stagedChip(item)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            // Action Controls
            HStack(spacing: 8) {
                Button("Review") {
                    appState.isShowingCollectorSheet = true
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button("Clear") {
                    appState.clearCollector()
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)

                Menu {
                    Button {
                        appState.executeCollectorDeletion(mode: .moveToTrash)
                    } label: {
                        Label("Move to Trash (Reversible)", systemImage: "trash")
                    }
                    Divider()
                    Button(role: .destructive) {
                        appState.isShowingPermanentDeleteConfirm = true
                    } label: {
                        Label("Delete Permanently…", systemImage: "flame.fill")
                    }
                } label: {
                    Label("Move to Trash", systemImage: "trash.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                } primaryAction: {
                    appState.executeCollectorDeletion(mode: .moveToTrash)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.regular)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func stagedChip(_ item: CollectorItem) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(DiskBloomTheme.color(for: item.category))
                .frame(width: 7, height: 7)

            Text(item.name)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160)

            Text(ByteFormatting.compactString(from: item.size))
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Button {
                appState.unstage(nodeID: item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 15, height: 15)
                    .background(.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Remove from Collector")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.primary.opacity(0.06), in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 1))
        .help(item.path)
    }
}
