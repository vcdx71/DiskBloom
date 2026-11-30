import Foundation

public enum DeletionMode: String, Sendable {
    case moveToTrash
    case permanentDelete
}

public struct DeletionFailure: Identifiable, Sendable {
    public let id: UInt64
    public let item: CollectorItem
    public let message: String

    public init(item: CollectorItem, message: String) {
        self.id = item.id
        self.item = item
        self.message = message
    }
}

public struct DeletionReport: Sendable {
    public let mode: DeletionMode
    public let succeeded: [CollectorItem]
    public let failed: [DeletionFailure]
    public let reclaimedBytes: UInt64

    public init(
        mode: DeletionMode,
        succeeded: [CollectorItem],
        failed: [DeletionFailure],
        reclaimedBytes: UInt64
    ) {
        self.mode = mode
        self.succeeded = succeeded
        self.failed = failed
        self.reclaimedBytes = reclaimedBytes
    }
}

/// Executes staged deletions asynchronously off the main thread using native macOS APIs.
public enum DeletionService {
    public static func execute(
        items: [CollectorItem],
        mode: DeletionMode,
        onItemProgress: (@Sendable (_ completed: Int, _ total: Int, _ currentName: String) -> Void)? = nil
    ) async -> DeletionReport {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var succeeded: [CollectorItem] = []
            var failed: [DeletionFailure] = []
            var reclaimed: UInt64 = 0
            let total = items.count

            for (index, item) in items.enumerated() {
                onItemProgress?(index, total, item.name)

                if let blocked = DeletionGuard.protectedReason(for: item.path) {
                    failed.append(DeletionFailure(item: item, message: blocked))
                    continue
                }

                let url = URL(fileURLWithPath: item.path)
                guard fm.fileExists(atPath: item.path) || (try? fm.attributesOfItem(atPath: item.path)) != nil else {
                    // File already gone on disk — treat as cleaned so tree stays consistent.
                    succeeded.append(item)
                    reclaimed &+= item.size
                    continue
                }

                do {
                    switch mode {
                    case .moveToTrash:
                        try fm.trashItem(at: url, resultingItemURL: nil)
                    case .permanentDelete:
                        try fm.removeItem(at: url)
                    }
                    succeeded.append(item)
                    reclaimed &+= item.size
                } catch {
                    failed.append(DeletionFailure(item: item, message: error.localizedDescription))
                }
            }

            onItemProgress?(total, total, "")
            return DeletionReport(
                mode: mode,
                succeeded: succeeded,
                failed: failed,
                reclaimedBytes: reclaimed
            )
        }.value
    }
}

/// Prunes deleted nodes from the live in-memory `ScanNode` tree and recalculates ancestor metrics.
public enum TreePruner {
    /// Removes all `deletedNodes` from their parent directories and updates ancestor sizes up to root.
    ///
    /// Returns the nearest surviving ancestor of `currentFocus` (or `currentFocus` itself if untouched).
    @discardableResult
    public static func prune(
        deletedNodes: [ScanNode],
        root: ScanNode,
        currentFocus: ScanNode
    ) -> ScanNode {
        guard !deletedNodes.isEmpty else { return currentFocus }
        let deletedIDs = Set(deletedNodes.map(\.id))

        // Determine nearest surviving focus BEFORE detaching parent links.
        var survivingFocus = currentFocus
        var cursor: ScanNode? = currentFocus
        var needsFallback = false
        while let node = cursor {
            if deletedIDs.contains(node.id) {
                needsFallback = true
                survivingFocus = node.parent ?? root
            }
            cursor = node.parent
        }
        if !needsFallback {
            survivingFocus = currentFocus
        }

        // Collect all affected ancestor directories that require metric recomputation.
        var affectedAncestors: [UInt64: ScanNode] = [:]

        for node in deletedNodes {
            guard let parent = node.parent else { continue }
            parent.children.removeAll { $0.id == node.id }
            node.parent = nil

            var anc: ScanNode? = parent
            while let current = anc {
                affectedAncestors[current.id] = current
                anc = current.parent
            }
        }

        // Recompute bottom-up by sorting affected ancestors deepest-first.
        let orderedAncestors = affectedAncestors.values.sorted { lhs, rhs in
            depth(of: lhs) > depth(of: rhs)
        }
        for ancestor in orderedAncestors {
            ancestor.recomputeMetricsFromChildren()
        }

        return survivingFocus
    }

    private static func depth(of node: ScanNode) -> Int {
        var d = 0
        var cursor = node.parent
        while let current = cursor {
            d += 1
            cursor = current.parent
        }
        return d
    }
}
