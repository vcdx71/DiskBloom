import Foundation

/// An item staged in the Collector tray for safe review prior to deletion.
public struct CollectorItem: Identifiable, Hashable, Sendable {
    public let id: UInt64
    public let node: ScanNode
    public let path: String
    public let name: String
    public let size: UInt64
    public let isDirectory: Bool
    public let fileCount: Int
    public let category: FileCategory

    public init(node: ScanNode) {
        self.id = node.id
        self.node = node
        self.path = node.fullPath
        self.name = node.name
        self.size = node.allocatedSize
        self.isDirectory = node.isDirectory
        self.fileCount = node.fileCount
        self.category = node.category
    }

    public static func == (lhs: CollectorItem, rhs: CollectorItem) -> Bool {
        lhs.id == rhs.id && lhs.path == rhs.path
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(path)
    }
}

/// Outcome of attempting to add a node into the Collector staging list.
public enum CollectorStageOutcome: Equatable, Sendable {
    case added
    case addedAndSubsumedChildren(Int)
    case alreadyStaged
    case coveredByStagedAncestor(String)
    case blockedProtectedPath(String)
}

/// Safety checks preventing catastrophic deletion of macOS system roots or user home directory.
public enum DeletionGuard {
    public static func protectedReason(for rawPath: String) -> String? {
        let normalized = URL(fileURLWithPath: rawPath).standardizedFileURL.path
        let homePath = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path

        let forbiddenExact: Set<String> = [
            "/",
            "/System",
            "/Library",
            "/Applications",
            "/Users",
            "/Volumes",
            "/usr",
            "/bin",
            "/sbin",
            "/etc",
            "/private",
            "/private/etc",
            "/private/var",
            "/var",
            "/dev",
            "/opt",
            homePath
        ]

        if forbiddenExact.contains(normalized) {
            return "“\(normalized)” is a protected macOS root directory and cannot be deleted from DiskBloom."
        }

        if normalized.hasPrefix("/System/") {
            return "Items inside /System are protected by macOS System Integrity Protection."
        }

        if normalized == "/usr/bin" || normalized == "/usr/sbin" || normalized == "/usr/lib" {
            return "Core macOS system binaries cannot be deleted."
        }

        return nil
    }

    public static func isProtected(_ path: String) -> Bool {
        protectedReason(for: path) != nil
    }
}

/// Pure, testable collection manager handling parent/child deduplication and reclaim math.
public struct CollectorQueue: Sendable {
    public private(set) var items: [CollectorItem] = []

    public init(items: [CollectorItem] = []) {
        self.items = items
    }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    public var totalReclaimableBytes: UInt64 {
        items.reduce(0) { $0 &+ $1.size }
    }

    public var totalFileCount: Int {
        items.reduce(0) { $0 + max(1, $1.fileCount) }
    }

    public var stagedNodeIDs: Set<UInt64> {
        Set(items.map(\.id))
    }

    public func isDirectlyStaged(_ nodeID: UInt64) -> Bool {
        items.contains { $0.id == nodeID }
    }

    /// Returns `true` if `node` itself or any ancestor of `node` is currently staged.
    public func isStagedOrCovered(_ node: ScanNode) -> Bool {
        let ids = stagedNodeIDs
        guard !ids.isEmpty else { return false }
        var cursor: ScanNode? = node
        while let current = cursor {
            if ids.contains(current.id) {
                return true
            }
            cursor = current.parent
        }
        return false
    }

    @discardableResult
    public mutating func stage(_ node: ScanNode) -> CollectorStageOutcome {
        let path = node.fullPath
        if let reason = DeletionGuard.protectedReason(for: path) {
            return .blockedProtectedPath(reason)
        }
        if items.contains(where: { $0.id == node.id }) {
            return .alreadyStaged
        }
        // Check if an ancestor is already staged.
        for existing in items where node.isDescendant(of: existing.node) {
            return .coveredByStagedAncestor(existing.name)
        }
        // Remove any previously staged descendants subsumed by this parent folder.
        let beforeCount = items.count
        items.removeAll { $0.node.isDescendant(of: node) }
        let subsumedCount = beforeCount - items.count

        items.append(CollectorItem(node: node))
        if subsumedCount > 0 {
            return .addedAndSubsumedChildren(subsumedCount)
        }
        return .added
    }

    public mutating func remove(nodeID: UInt64) {
        items.removeAll { $0.id == nodeID }
    }

    public mutating func remove(nodeIDs: Set<UInt64>) {
        items.removeAll { nodeIDs.contains($0.id) }
    }

    public mutating func clear() {
        items.removeAll()
    }
}
