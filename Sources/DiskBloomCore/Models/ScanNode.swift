import Foundation

/// Represents a scanned file or directory in the storage hierarchy.
///
/// Concurrency contract: Constructed off the main thread by `DiskScanner` before being
/// handed over to `@MainActor` ownership. Once published, mutations (such as pruning
/// deleted nodes) happen strictly on `@MainActor`.
public final class ScanNode: Identifiable, @unchecked Sendable {
    public let id: UInt64
    public let name: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isHidden: Bool
    public let isSymlink: Bool
    public let isDataless: Bool
    public let modificationDate: TimeInterval

    /// Actual space allocated on disk in bytes (`st_blocks * 512` for files; recursive sum for directories).
    public var allocatedSize: UInt64
    /// Logical file length in bytes (`st_size` for files; recursive sum for directories).
    public var logicalSize: UInt64
    /// Number of regular files represented (1 for a file; total descendant files for a directory).
    public var fileCount: Int
    /// Number of descendant directories (0 for a file).
    public var directoryCount: Int

    /// Primary file category (exact for files; dominant category by bytes for directories).
    public var category: FileCategory
    /// Inline category byte breakdown (populated for directories; `nil` for leaf files to save memory).
    public var categoryTotals: CategoryTotals?

    /// Child nodes, sorted descending by `allocatedSize`.
    public var children: [ScanNode]
    /// Weak reference to parent directory (`nil` for scan root).
    public weak var parent: ScanNode?

    /// Absolute path override stored only on the root node so leaf nodes don't duplicate full path strings.
    private let rootPathOverride: String?

    public init(
        id: UInt64,
        name: String,
        rootPath: String? = nil,
        isDirectory: Bool,
        isPackage: Bool = false,
        isHidden: Bool = false,
        isSymlink: Bool = false,
        isDataless: Bool = false,
        modificationDate: TimeInterval = 0,
        allocatedSize: UInt64 = 0,
        logicalSize: UInt64 = 0,
        fileCount: Int = 0,
        directoryCount: Int = 0,
        category: FileCategory = .other,
        categoryTotals: CategoryTotals? = nil,
        children: [ScanNode] = []
    ) {
        self.id = id
        self.name = name
        self.rootPathOverride = rootPath
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isHidden = isHidden
        self.isSymlink = isSymlink
        self.isDataless = isDataless
        self.modificationDate = modificationDate
        self.allocatedSize = allocatedSize
        self.logicalSize = logicalSize
        self.fileCount = fileCount
        self.directoryCount = directoryCount
        self.category = category
        self.categoryTotals = categoryTotals
        self.children = children
    }

    /// Reconstructs the full POSIX path by walking up `parent` pointers to the scan root.
    public var fullPath: String {
        if let rootPathOverride {
            return rootPathOverride
        }
        var components: [String] = []
        var cursor: ScanNode? = self
        var basePath = ""
        while let current = cursor {
            if let override = current.rootPathOverride {
                basePath = override
                break
            }
            components.append(current.name)
            cursor = current.parent
        }
        if components.isEmpty {
            return basePath.isEmpty ? "/" : basePath
        }
        let relative = components.reversed().joined(separator: "/")
        if basePath.isEmpty || basePath == "/" {
            return "/" + relative
        }
        if basePath.hasSuffix("/") {
            return basePath + relative
        }
        return basePath + "/" + relative
    }

    public var url: URL {
        URL(fileURLWithPath: fullPath, isDirectory: isDirectory)
    }

    /// Lowercased file extension without allocating a `URL`.
    public var fileExtension: String {
        guard !isDirectory || isPackage else { return "" }
        guard let dotIndex = name.lastIndex(of: "."), dotIndex != name.startIndex else {
            return ""
        }
        let next = name.index(after: dotIndex)
        guard next < name.endIndex else { return "" }
        return String(name[next...]).lowercased()
    }

    /// Ordered path of nodes from the scan root down to `self`.
    public func pathFromRoot() -> [ScanNode] {
        var nodes: [ScanNode] = []
        var cursor: ScanNode? = self
        while let current = cursor {
            nodes.append(current)
            cursor = current.parent
        }
        return nodes.reversed()
    }

    /// Returns `true` if `self` is a strict descendant of `ancestor`.
    public func isDescendant(of ancestor: ScanNode) -> Bool {
        var cursor = self.parent
        while let current = cursor {
            if current.id == ancestor.id {
                return true
            }
            cursor = current.parent
        }
        return false
    }

    /// Bytes attributed to `category` within this node (or subtree for directories).
    public func bytes(for targetCategory: FileCategory) -> UInt64 {
        if let totals = categoryTotals {
            return totals[targetCategory]
        }
        return category == targetCategory ? allocatedSize : 0
    }

    /// Effective category totals for either a directory or a leaf file.
    public func effectiveCategoryTotals() -> CategoryTotals {
        if let totals = categoryTotals {
            return totals
        }
        var totals = CategoryTotals()
        totals.add(allocatedSize, to: category)
        return totals
    }

    /// Returns up to `limit` largest individual files anywhere inside this subtree.
    public func largestFiles(limit: Int = 25, matching predicate: ((ScanNode) -> Bool)? = nil) -> [ScanNode] {
        guard limit > 0 else { return [] }
        var top: [ScanNode] = []
        top.reserveCapacity(limit + 1)

        var stack: [ScanNode] = [self]
        while let current = stack.popLast() {
            if current.isDirectory {
                // Prune subtrees whose total size is smaller than our current Nth largest file.
                if top.count == limit, let smallestTop = top.last, current.allocatedSize <= smallestTop.allocatedSize {
                    continue
                }
                for child in current.children {
                    stack.append(child)
                }
            } else {
                if let predicate, !predicate(current) {
                    continue
                }
                if top.count == limit, let smallestTop = top.last, current.allocatedSize <= smallestTop.allocatedSize {
                    continue
                }
                // Insertion sort into tiny bounded top-K array.
                let insertIdx = top.firstIndex { current.allocatedSize > $0.allocatedSize } ?? top.endIndex
                top.insert(current, at: insertIdx)
                if top.count > limit {
                    top.removeLast()
                }
            }
        }
        return top
    }

    /// Recomputes metrics for this directory from its direct children and sorts children descending.
    public func recomputeMetricsFromChildren() {
        guard isDirectory else { return }
        var totalAlloc: UInt64 = 0
        var totalLogical: UInt64 = 0
        var totalFiles = 0
        var totalDirs = 0
        var totals = CategoryTotals()

        for child in children {
            totalAlloc &+= child.allocatedSize
            totalLogical &+= child.logicalSize
            totalFiles += child.fileCount
            totalDirs += child.directoryCount + (child.isDirectory ? 1 : 0)
            if let childTotals = child.categoryTotals {
                totals.merge(childTotals)
            } else {
                totals.add(child.allocatedSize, to: child.category)
            }
        }

        self.allocatedSize = totalAlloc
        self.logicalSize = totalLogical
        self.fileCount = totalFiles
        self.directoryCount = totalDirs
        self.categoryTotals = totals
        self.category = isPackage ? FileCategory.classify(fileExtension: fileExtension) : totals.dominantCategory
        self.children.sort { lhs, rhs in
            if lhs.allocatedSize != rhs.allocatedSize {
                return lhs.allocatedSize > rhs.allocatedSize
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
