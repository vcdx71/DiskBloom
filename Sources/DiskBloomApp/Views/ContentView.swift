import AppKit
import DiskBloomCore
import SwiftUI
import UniformTypeIdentifiers

/// Root window container managing Dashboard / Scanning / Explorer transitions,
/// native macOS toolbar controls, drag-and-drop folder scanning, sheets, and toast HUD.
struct ContentView: View {
    @Environment(AppState.self) private var appState
    @State private var isDropTargeted: Bool = false
    @State private var keyMonitor: Any?

    var body: some View {
        ZStack(alignment: .top) {
            mainStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if isDropTargeted {
                dropOverlay
            }

            if let toast = appState.toast {
                toastPill(toast)
                    .padding(.top, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(50)
            }
        }
        .toolbar {
            toolbarContent
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .sheet(isPresented: Binding(
            get: { appState.isShowingCollectorSheet },
            set: { appState.isShowingCollectorSheet = $0 }
        )) {
            CollectorReviewSheet()
                .environment(appState)
        }
        .sheet(isPresented: Binding(
            get: { appState.isShowingPermanentDeleteConfirm },
            set: { appState.isShowingPermanentDeleteConfirm = $0 }
        )) {
            PermanentDeleteConfirmationSheet()
                .environment(appState)
        }
        .confirmationDialog(
            "Move “\(appState.pendingImmediateTrashNode?.name ?? "")” to Trash?",
            isPresented: Binding(
                get: { appState.pendingImmediateTrashNode != nil },
                set: { if !$0 { appState.pendingImmediateTrashNode = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let node = appState.pendingImmediateTrashNode {
                Button("Move to Trash (\(ByteFormatting.compactString(from: node.allocatedSize)))", role: .destructive) {
                    appState.pendingImmediateTrashNode = nil
                    appState.executeImmediateTrash(for: node)
                }
                Button("Stage in Collector Instead") {
                    appState.pendingImmediateTrashNode = nil
                    appState.stage(node)
                }
            }
            Button("Cancel", role: .cancel) {
                appState.pendingImmediateTrashNode = nil
            }
        } message: {
            if let node = appState.pendingImmediateTrashNode {
                Text("Path: \(node.fullPath)")
            }
        }
        .alert(
            "Some Items Could Not Be Deleted",
            isPresented: Binding(
                get: { appState.lastDeletionFailureReport != nil },
                set: { if !$0 { appState.lastDeletionFailureReport = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                appState.lastDeletionFailureReport = nil
            }
        } message: {
            if let report = appState.lastDeletionFailureReport {
                let details = report.failed.prefix(5).map { "• \($0.item.name): \($0.message)" }.joined(separator: "\n")
                Text(details)
            }
        }
        .onAppear {
            guard keyMonitor == nil else { return }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [appState] event in
                // Trigger Quick Look on bare Spacebar only when no text input has focus.
                guard event.keyCode == 49,
                      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                      !(NSApp.keyWindow?.firstResponder is NSText),
                      appState.hasActiveScan,
                      !appState.isScanning,
                      (appState.primarySelectedNode != nil || appState.hoveredNode != nil) else {
                    return event
                }
                Task { @MainActor in
                    appState.quickLookSelected()
                }
                return nil
            }
        }
        .onDisappear {
            if let monitor = keyMonitor {
                NSEvent.removeMonitor(monitor)
                keyMonitor = nil
            }
        }
    }

    @ViewBuilder
    private var mainStage: some View {
        if appState.isScanning {
            ScanningOverlayView()
        } else if let currentNode = appState.currentNode {
            ExplorerView(currentNode: currentNode)
        } else {
            LandingView()
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if appState.hasActiveScan && !appState.isScanning {
            ToolbarItem(placement: .navigation) {
                Button {
                    appState.returnToDashboard()
                } label: {
                    Label("Volumes", systemImage: "internaldrive")
                }
                .help("Back to Drives & Quick Targets")
            }

            ToolbarItem(placement: .principal) {
                Picker("Visualization", selection: Binding(
                    get: { appState.viewMode },
                    set: { appState.viewMode = $0 }
                )) {
                    ForEach(VisualizationMode.allCases) { mode in
                        Label(mode.rawValue, systemImage: mode.sfSymbol)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if appState.viewMode != .breakdown {
                    Picker("Color Mode", selection: Binding(
                        get: { appState.colorMode },
                        set: { appState.colorMode = $0 }
                    )) {
                        ForEach(VisualizationColorMode.allCases) { mode in
                            Label(mode.rawValue, systemImage: mode.sfSymbol)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .help("Switch between File Type colors and Spectrum colors")
                }

                Button {
                    appState.rescanCurrentTarget()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .help("Rescan target (⌘R)")

                Button {
                    appState.chooseFolderAndScan()
                } label: {
                    Label("Open Folder", systemImage: "folder")
                }
                .help("Choose another folder to scan (⌘O)")
            }
        }
    }

    private var dropOverlay: some View {
        ZStack {
            Color.accentColor.opacity(0.14)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(Color.accentColor)
                Text("Drop Folder to Scan")
                    .font(.title2.weight(.bold))
                Text("DiskBloom will immediately visualize its storage breakdown.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            )
        }
        .zIndex(40)
    }

    private func toastPill(_ toast: ToastMessage) -> some View {
        let accent: Color = switch toast.style {
        case .info: .accentColor
        case .success: .green
        case .warning: .orange
        }

        return HStack(spacing: 8) {
            Image(systemName: toast.icon)
                .foregroundStyle(accent)
            Text(toast.text)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(accent.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else {
                return
            }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
                return
            }
            let scanURL = isDir.boolValue ? url : url.deletingLastPathComponent()
            Task { @MainActor in
                appState.startScan(url: scanURL)
            }
        }
        return true
    }
}
