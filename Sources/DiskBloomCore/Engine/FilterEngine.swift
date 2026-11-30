import Foundation

/// Aggregated metrics for a single `ScanNode` under an active `FilterCriteria`.
public struct FilteredNodeMetrics: Sendable {
    public let matchedBytes: UInt64
    public let matchedFileCount: Int
    public let categoryTotals: CategoryTotals
    public let matchingChildren: [ScanNode]

    public init(
        matchedBytes: UInt64,
        matchedFileCount: Int,
        categoryTotals: CategoryTotals,
        matchingChildren: [ScanNode]
    ) {
        self.matchedBytes = matchedBytes
        self.matchedFileCount = matchedFileCount
        self.categoryTotals = categoryTotals
        self.matchingChildren = matchingChildren
    }
}

/// Immutable filtered projection of a `ScanNode` tree.
///
/// When `criteria.isActive == false`, lookups read directly from `ScanNode` in O(1)
/// without allocating a dictionary.
public struct FilteredSnapshot: @unchecked Sendable {
    public let criteria: FilterCriteria
    private let metricsByNodeID: [UInt64: FilteredNodeMetrics]

    public static let unfiltered = FilteredSnapshot(criteria: FilterCriteria(), metricsByNodeID: [:])

    public init(criteria: FilterCriteria, metricsByNodeID: [UInt64: FilteredNodeMetrics]) {
        self.criteria = criteria
        self.metricsByNodeID = metricsByNodeID
    }

    public var isFiltered: Bool {
        criteria.isActive
    }

    public func effectiveSize(of node: ScanNode) -> UInt64 {
        guard criteria.isActive else { return node.allocatedSize }
        return metricsByNodeID[node.id]?.matchedBytes ?? 0
    }

    public func effectiveFileCount(of node: ScanNode) -> Int {
        guard criteria.isActive else { return node.fileCount }
        return metricsByNodeID[node.id]?.matchedFileCount ?? 0
    }

    public func effectiveCategoryTotals(of node: ScanNode) -> CategoryTotals {
        guard criteria.isActive else { return node.effectiveCategoryTotals() }
        return metricsByNodeID[node.id]?.categoryTotals ?? CategoryTotals()
    }

    public func effectiveChildren(of node: ScanNode) -> [ScanNode] {
        guard criteria.isActive else { return node.children }
        return metricsByNodeID[node.id]?.matchingChildren ?? []
    }

    public func effectiveCategory(of node: ScanNode) -> FileCategory {
        guard criteria.isActive else { return node.category }
        if !node.isDirectory { return node.category }
        if node.isPackage && criteria.categories.isEmpty { return node.category }
        return metricsByNodeID[node.id]?.categoryTotals.dominantCategory ?? node.category
    }

    public func includes(_ node: ScanNode) -> Bool {
        guard criteria.isActive else { return true }
        return metricsByNodeID[node.id] != nil
    }
}

/// Evaluates `FilterCriteria` over a scanned tree to produce a `FilteredSnapshot`,
/// size-bucket distributions, and flat ranked file lists.
public enum FilterEngine {
    public static func evaluate(root: ScanNode, criteria: FilterCriteria) -> FilteredSnapshot {
        guard criteria.isActive else {
            return .unfiltered
        }

        let normalizedQuery = criteria.trimmedQuery
        let isExtensionQuery = normalizedQuery.hasPrefix(".") && normalizedQuery.count > 1
        let targetExtension = isExtensionQuery ? String(normalizedQuery.dropFirst()) : ""

        var metricsMap: [UInt64: FilteredNodeMetrics] = [:]

        @discardableResult
        func visit(_ node: ScanNode, ancestorMatchedQuery: Bool) -> FilteredNodeMetrics? {
            if !criteria.includeHiddenFiles && node.isHidden && node.parent != nil {
                return nil
            }

            let nameMatchesQuery: Bool = {
                guard !normalizedQuery.isEmpty else { return true }
                if ancestorMatchedQuery { return true }
                if isExtensionQuery {
                    return node.fileExtension == targetExtension
                }
                return node.name.localizedCaseInsensitiveContains(normalizedQuery)
            }()

            if !node.isDirectory {
                guard nameMatchesQuery else { return nil }
                if !criteria.categories.isEmpty && !criteria.categories.contains(node.category) {
                    return nil
                }
                let size = node.allocatedSize
                if size < criteria.minSizeBytes {
                    return nil
                }
                if let maxSize = criteria.maxSizeBytes, size > maxSize {
                    return nil
                }

                var totals = CategoryTotals()
                totals.add(size, to: node.category)
                let metrics = FilteredNodeMetrics(
                    matchedBytes: size,
                    matchedFileCount: 1,
                    categoryTotals: totals,
                    matchingChildren: []
                )
                metricsMap[node.id] = metrics
                return metrics
            }

            // Directory node: recurse into children, propagating directory-name search hits.
            let dirMatchedQuery = !normalizedQuery.isEmpty && (ancestorMatchedQuery || (!isExtensionQuery && node.name.localizedCaseInsensitiveContains(normalizedQuery)))

            var totalBytes: UInt64 = 0
            var totalFiles = 0
            var totals = CategoryTotals()
            var matchingChildren: [ScanNode] = []

            for child in node.children {
                if let childMetrics = visit(child, ancestorMatchedQuery: dirMatchedQuery) {
                    totalBytes &+= childMetrics.matchedBytes
                    totalFiles += childMetrics.matchedFileCount
                    totals.merge(childMetrics.categoryTotals)
                    matchingChildren.append(child)
                }
            }

            // Include root even if 0 matches so UI stays anchored cleanly; prune non-root empty branches.
            guard totalFiles > 0 || node.parent == nil else {
                return nil
            }

            matchingChildren.sort { lhs, rhs in
                let lhsSize = metricsMap[lhs.id]?.matchedBytes ?? 0
                let rhsSize = metricsMap[rhs.id]?.matchedBytes ?? 0
                if lhsSize != rhsSize {
                    return lhsSize > rhsSize
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }

            let metrics = FilteredNodeMetrics(
                matchedBytes: totalBytes,
                matchedFileCount: totalFiles,
                categoryTotals: totals,
                matchingChildren: matchingChildren
            )
            metricsMap[node.id] = metrics
            return metrics
        }

        _ = visit(root, ancestorMatchedQuery: false)
        return FilteredSnapshot(criteria: criteria, metricsByNodeID: metricsMap)
    }

    /// Computes file size histogram statistics for all matching files inside `scope`.
    public static func sizeDistribution(in scope: ScanNode, snapshot: FilteredSnapshot) -> [SizeBucketStat] {
        var bytesByBucket = [UInt64](repeating: 0, count: SizeBucket.allCases.count)
        var countsByBucket = [Int](repeating: 0, count: SizeBucket.allCases.count)

        var stack: [ScanNode] = [scope]
        while let current = stack.popLast() {
            if current.isDirectory {
                let children = snapshot.effectiveChildren(of: current)
                for child in children {
                    stack.append(child)
                }
            } else if snapshot.includes(current) {
                let size = current.allocatedSize
                let bucket = SizeBucket.bucket(for: size)
                bytesByBucket[bucket.rawValue] &+= size
                countsByBucket[bucket.rawValue] += 1
            }
        }

        return SizeBucket.allCases.map { bucket in
            SizeBucketStat(
                bucket: bucket,
                totalBytes: bytesByBucket[bucket.rawValue],
                fileCount: countsByBucket[bucket.rawValue]
            )
        }
    }

    /// Returns a flat list of largest matching individual files under `scope`.
    public static func flatMatchingFiles(
        in scope: ScanNode,
        snapshot: FilteredSnapshot,
        limit: Int = 500
    ) -> (files: [ScanNode], totalMatches: Int) {
        guard limit > 0 else { return ([], 0) }
        var top: [ScanNode] = []
        top.reserveCapacity(min(limit + 1, 512))
        var totalMatches = 0

        var stack: [ScanNode] = [scope]
        while let current = stack.popLast() {
            if current.isDirectory {
                for child in snapshot.effectiveChildren(of: current) {
                    stack.append(child)
                }
            } else if snapshot.includes(current) {
                totalMatches += 1
                if top.count < limit {
                    top.append(current)
                    if top.count == limit {
                        top.sort { $0.allocatedSize > $1.allocatedSize }
                    }
                } else if let smallest = top.last, current.allocatedSize > smallest.allocatedSize {
                    let insertIdx = top.firstIndex { current.allocatedSize > $0.allocatedSize } ?? top.endIndex
                    top.insert(current, at: insertIdx)
                    top.removeLast()
                }
            }
        }

        if top.count < limit {
            top.sort { $0.allocatedSize > $1.allocatedSize }
        }
        return (top, totalMatches)
    }
}
