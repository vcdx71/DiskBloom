import AppKit
import DiskBloomCore
import SwiftUI

/// Transparent AppKit mouse-event overlay matching SwiftUI's top-left coordinate system.
///
/// Enables 120Hz hover tracking, exact click/double-click dispatch, and per-slice native
/// right-click `NSMenu` popups directly over SwiftUI `Canvas` visualizations.
struct PointerOverlayView: NSViewRepresentable {
    var onHover: (CGPoint?) -> Void
    var onClick: (CGPoint, NSEvent.ModifierFlags) -> Void
    var onDoubleClick: (CGPoint) -> Void
    var onContextMenu: (CGPoint) -> NSMenu?

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.onHover = onHover
        view.onClick = onClick
        view.onDoubleClick = onDoubleClick
        view.onContextMenu = onContextMenu
        return view
    }

    func updateNSView(_ nsView: TrackingNSView, context: Context) {
        nsView.onHover = onHover
        nsView.onClick = onClick
        nsView.onDoubleClick = onDoubleClick
        nsView.onContextMenu = onContextMenu
    }

    final class TrackingNSView: NSView {
        var onHover: ((CGPoint?) -> Void)?
        var onClick: ((CGPoint, NSEvent.ModifierFlags) -> Void)?
        var onDoubleClick: ((CGPoint) -> Void)?
        var onContextMenu: ((CGPoint) -> NSMenu?)?

        private var trackingArea: NSTrackingArea?

        override var isFlipped: Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
            }
            let options: NSTrackingArea.Options = [
                .mouseMoved,
                .mouseEnteredAndExited,
                .activeInKeyWindow,
                .inVisibleRect
            ]
            let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseMoved(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            onHover?(point)
        }

        override func mouseExited(with event: NSEvent) {
            onHover?(nil)
        }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if event.clickCount == 2 {
                onDoubleClick?(point)
            } else {
                onClick?(point, event.modifierFlags)
            }
        }

        override func rightMouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            onHover?(point)
            if let menu = onContextMenu?(point) {
                NSMenu.popUpContextMenu(menu, with: event, for: self)
            }
        }
    }
}

/// Builds a native AppKit context menu for any `ScanNode` clicked in Sunburst or Treemap.
@MainActor
enum NodeContextMenuBuilder {
    static func buildMenu(for node: ScanNode, appState: AppState) -> NSMenu {
        let menu = NSMenu(title: node.name)
        let header = NSMenuItem(
            title: "\(node.name) — \(ByteFormatting.compactString(from: node.allocatedSize))",
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        if node.isDirectory {
            menu.addItem(MenuActionItem(title: "Drill Into Folder", symbolName: "arrow.down.right.circle") {
                appState.navigateTo(node)
            })
        }

        let isStaged = appState.collector.isDirectlyStaged(node.id)
        let isCovered = appState.collector.isStagedOrCovered(node)

        if isStaged {
            menu.addItem(MenuActionItem(title: "Remove from Collector", symbolName: "minus.circle") {
                appState.unstage(nodeID: node.id)
            })
        } else if !DeletionGuard.isProtected(node.fullPath) {
            let title = isCovered ? "Already Covered by Staged Folder" : "Add to Collector"
            let item = MenuActionItem(title: title, symbolName: "tray.and.arrow.down") {
                appState.stage(node)
            }
            item.isEnabled = !isCovered
            menu.addItem(item)
        }

        if !DeletionGuard.isProtected(node.fullPath) {
            menu.addItem(MenuActionItem(title: "Move to Trash Immediately…", symbolName: "trash") {
                appState.pendingImmediateTrashNode = node
            })
        }

        menu.addItem(.separator())

        menu.addItem(MenuActionItem(title: "Quick Look", symbolName: "eye") {
            appState.quickLookSelected(or: node)
        })
        menu.addItem(MenuActionItem(title: "Reveal in Finder", symbolName: "folder") {
            appState.revealInFinder(node)
        })
        menu.addItem(MenuActionItem(title: "Copy Full Path", symbolName: "doc.on.clipboard") {
            appState.copyPath(node)
        })

        return menu
    }
}

@MainActor
private final class MenuActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, symbolName: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invokeAction), keyEquivalent: "")
        self.target = self
        self.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func invokeAction() {
        handler()
    }
}
