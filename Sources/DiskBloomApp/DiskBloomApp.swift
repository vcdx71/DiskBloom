import AppKit
import DiskBloomCore
import SwiftUI

final class DiskBloomAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct DiskBloomApp: App {
    @NSApplicationDelegateAdaptor(DiskBloomAppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("DiskBloom") {
            ContentView()
                .environment(appState)
                .frame(minWidth: 1020, minHeight: 660)
                .onAppear {
                    // Optional CLI launch argument support: `DiskBloom /path/to/scan`
                    let args = CommandLine.arguments
                    if args.count > 1 {
                        let candidate = args[1]
                        if !candidate.hasPrefix("-") {
                            let url = URL(fileURLWithPath: (candidate as NSString).expandingTildeInPath)
                            var isDir: ObjCBool = false
                            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                                appState.startScan(url: url)
                            }
                        }
                    }
                }
        }
        .defaultSize(width: 1340, height: 840)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose Folder to Scan…") {
                    appState.chooseFolderAndScan()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Rescan Current Folder") {
                    appState.rescanCurrentTarget()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!appState.hasActiveScan || appState.isScanning)

                Divider()

                Button("Return to Drives & Locations") {
                    appState.returnToDashboard()
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(!appState.hasActiveScan)
            }

            CommandMenu("Navigate") {
                Button("Back") {
                    appState.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!appState.canGoBack)

                Button("Forward") {
                    appState.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!appState.canGoForward)

                Button("Enclosing Folder") {
                    appState.navigateUp()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(!appState.canGoUp)

                Divider()

                Button("Sunburst View") {
                    appState.viewMode = .sunburst
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Treemap View") {
                    appState.viewMode = .treemap
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Analytics Breakdown") {
                    appState.viewMode = .breakdown
                }
                .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button("Filter & Search…") {
                    appState.focusSearchTrigger &+= 1
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!appState.hasActiveScan)

                Button("Clear All Filters") {
                    appState.clearAllFilters()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(!appState.filterCriteria.isActive)
            }

            CommandMenu("Items") {
                Button("Quick Look Selected") {
                    appState.quickLookSelected()
                }
                .keyboardShortcut("y", modifiers: .command)
                .disabled(appState.primarySelectedNode == nil && appState.hoveredNode == nil)

                Button("Stage Selected in Collector") {
                    appState.stageSelectedNodes()
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(appState.selectedNodeIDs.isEmpty && appState.primarySelectedNode == nil)

                Button("Reveal Selected in Finder") {
                    if let node = appState.primarySelectedNode ?? appState.hoveredNode {
                        appState.revealInFinder(node)
                    }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(appState.primarySelectedNode == nil && appState.hoveredNode == nil)

                Divider()

                Button("Review Collector…") {
                    appState.isShowingCollectorSheet = true
                }
                .disabled(appState.collector.isEmpty)
            }
        }
    }
}
