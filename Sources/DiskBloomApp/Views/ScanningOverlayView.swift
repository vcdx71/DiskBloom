import DiskBloomCore
import SwiftUI

/// Animated live progress screen shown while scanning a drive or directory.
struct ScanningOverlayView: View {
    @Environment(AppState.self) private var appState
    @State private var rotation: Double = 0

    var body: some View {
        let progress = appState.scanProgress

        VStack(spacing: 24) {
            Spacer()

            // Blooming animated rings
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 10)
                    .frame(width: 148, height: 148)

                Circle()
                    .trim(from: 0.05, to: 0.72)
                    .stroke(
                        AngularGradient(
                            colors: [
                                Color(red: 0.95, green: 0.31, blue: 0.43),
                                Color(red: 0.67, green: 0.38, blue: 0.96),
                                Color(red: 0.13, green: 0.64, blue: 0.95),
                                Color(red: 0.12, green: 0.74, blue: 0.54)
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .frame(width: 148, height: 148)
                    .rotationEffect(.degrees(rotation))

                Circle()
                    .trim(from: 0.12, to: 0.52)
                    .stroke(
                        Color.accentColor.opacity(0.45),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round)
                    )
                    .frame(width: 112, height: 112)
                    .rotationEffect(.degrees(-rotation * 1.4))

                VStack(spacing: 3) {
                    Text(ByteFormatting.compactString(from: progress?.bytesScanned ?? 0))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("scanned")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onAppear {
                withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) {
                    rotation = 360
                }
            }

            VStack(spacing: 6) {
                Text("Scanning \(appState.scanningTargetURL?.lastPathComponent ?? "Storage")…")
                    .font(.title2.weight(.semibold))

                if let targetPath = appState.scanningTargetURL?.path {
                    Text(targetPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 24) {
                statPill(
                    title: "Files",
                    value: (progress?.filesScanned ?? 0).formatted(.number)
                )
                statPill(
                    title: "Folders",
                    value: (progress?.directoriesScanned ?? 0).formatted(.number)
                )
                statPill(
                    title: "Elapsed",
                    value: String(format: "%.1fs", progress?.elapsedSeconds ?? 0)
                )
            }

            Text(progress?.currentPath ?? "Starting traversal…")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 560)
                .padding(.horizontal, 24)

            Button("Cancel Scan") {
                appState.cancelScan()
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 84)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
