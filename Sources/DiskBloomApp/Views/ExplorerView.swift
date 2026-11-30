import DiskBloomCore
import SwiftUI

/// Main storage explorer workspace combining Breadcrumbs, Filters, Visual Canvas
/// (Sunburst / Treemap / Breakdown), File Inspector Sidebar, and Collector Dock.
struct ExplorerView: View {
    @Environment(AppState.self) private var appState

    let currentNode: ScanNode

    var body: some View {
        VStack(spacing: 0) {
            BreadcrumbBarView(currentNode: currentNode)
            Divider()
            FilterBarView(currentNode: currentNode)
            Divider()

            HSplitView {
                // Main Visualization Stage
                Group {
                    switch appState.viewMode {
                    case .sunburst:
                        SunburstView(rootNode: currentNode)
                    case .treemap:
                        TreemapView(rootNode: currentNode)
                    case .breakdown:
                        BreakdownView(rootNode: currentNode)
                    }
                }
                .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))

                // Synchronized File & Folder List Sidebar
                FileListSidebarView(currentNode: currentNode)
                    .frame(minWidth: 320, idealWidth: 380, maxWidth: 520, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            CollectorDockView()
        }
    }
}
