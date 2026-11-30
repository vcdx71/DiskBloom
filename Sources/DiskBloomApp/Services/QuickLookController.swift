import AppKit
import Quartz

/// Bridges native macOS Quick Look (`QLPreviewPanel`) into SwiftUI.
@MainActor
final class QuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookController()

    private var previewURLs: [URL] = []

    func preview(urls: [URL]) {
        guard !urls.isEmpty else { return }
        self.previewURLs = urls

        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self

        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
            panel.reloadData()
        }
    }

    func togglePreview(urls: [URL]) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            preview(urls: urls)
        }
    }

    func updateIfVisible(urls: [URL]) {
        guard let panel = QLPreviewPanel.shared(), panel.isVisible, !urls.isEmpty else { return }
        self.previewURLs = urls
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            previewURLs.count
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let url: URL = MainActor.assumeIsolated {
            guard index >= 0 && index < previewURLs.count else {
                return URL(fileURLWithPath: "/")
            }
            return previewURLs[index]
        }
        return url as NSURL
    }
}
