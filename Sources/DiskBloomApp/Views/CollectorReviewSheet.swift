import DiskBloomCore
import SwiftUI

/// Detailed review sheet displaying every staged item's full path and size before cleanup.
struct CollectorReviewSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.red.opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: "trash.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.red)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Review Cleanup Collector")
                        .font(.title3.weight(.semibold))
                    Text("\(ByteFormatting.countString(appState.collector.count, singular: "item")) staged • \(ByteFormatting.compactString(from: appState.collector.totalReclaimableBytes)) to reclaim")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(18)

            Divider()

            if appState.collector.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Collector is empty")
                        .font(.headline)
                    Spacer()
                }
            } else {
                List {
                    ForEach(appState.collector.items) { item in
                        HStack(spacing: 10) {
                            Image(nsImage: IconCache.shared.icon(for: item.node))
                                .resizable()
                                .frame(width: 24, height: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                Text(item.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 1) {
                                Text(ByteFormatting.compactString(from: item.size))
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                if item.isDirectory {
                                    Text(ByteFormatting.countString(item.fileCount, singular: "file"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Button {
                                appState.revealInFinder(item.node)
                            } label: {
                                Image(systemName: "arrow.up.forward.square")
                            }
                            .buttonStyle(.borderless)
                            .help("Reveal in Finder")

                            Button {
                                appState.unstage(nodeID: item.id)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("Remove from Collector")
                        }
                        .padding(.vertical, 3)
                    }
                }
                .listStyle(.inset)
            }

            Divider()

            HStack(spacing: 10) {
                Button("Clear All") {
                    appState.clearCollector()
                    dismiss()
                }
                .disabled(appState.collector.isEmpty)

                Spacer()

                Button("Delete Permanently…", role: .destructive) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.isShowingPermanentDeleteConfirm = true
                    }
                }
                .disabled(appState.collector.isEmpty)

                Button {
                    dismiss()
                    appState.executeCollectorDeletion(mode: .moveToTrash)
                } label: {
                    Label("Move to Trash (\(ByteFormatting.compactString(from: appState.collector.totalReclaimableBytes)))", systemImage: "trash.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(appState.collector.isEmpty)
            }
            .padding(16)
        }
        .frame(minWidth: 620, minHeight: 420)
    }
}

/// High-clarity confirmation modal for irreversible permanent deletion (bypassing Trash).
struct PermanentDeleteConfirmationSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Permanently Delete \(ByteFormatting.countString(appState.collector.count, singular: "Item"))?")
                        .font(.title3.weight(.bold))
                    Text("This will immediately erase \(ByteFormatting.compactString(from: appState.collector.totalReclaimableBytes)) and bypass macOS Trash. This action cannot be undone.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(appState.collector.items.prefix(20)) { item in
                        HStack {
                            Text(item.path)
                                .font(.system(.caption, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(ByteFormatting.compactString(from: item.size))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    if appState.collector.count > 20 {
                        Text("…and \(appState.collector.count - 20) more item(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: 160)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            HStack {
                Button("Move to Trash Instead") {
                    dismiss()
                    appState.executeCollectorDeletion(mode: .moveToTrash)
                }
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Delete Permanently", role: .destructive) {
                    dismiss()
                    appState.executeCollectorDeletion(mode: .permanentDelete)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
