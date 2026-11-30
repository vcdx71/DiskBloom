import Foundation

/// Quick size-threshold presets for the filter bar.
public enum SizeFilterPreset: String, CaseIterable, Identifiable, Sendable {
    case any = "Any size"
    case oneMB = "≥ 1 MB"
    case tenMB = "≥ 10 MB"
    case hundredMB = "≥ 100 MB"
    case fiveHundredMB = "≥ 500 MB"
    case oneGB = "≥ 1 GB"
    case fiveGB = "≥ 5 GB"

    public var id: String { rawValue }

    public var minBytes: UInt64 {
        switch self {
        case .any: 0
        case .oneMB: 1_000_000
        case .tenMB: 10_000_000
        case .hundredMB: 100_000_000
        case .fiveHundredMB: 500_000_000
        case .oneGB: 1_000_000_000
        case .fiveGB: 5_000_000_000
        }
    }
}

/// Histogram buckets for file size distribution analytics.
public enum SizeBucket: Int, CaseIterable, Identifiable, Sendable {
    case over1GB = 0
    case from100MBTo1GB = 1
    case from10MBTo100MB = 2
    case from1MBTo10MB = 3
    case under1MB = 4

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .over1GB: "≥ 1 GB"
        case .from100MBTo1GB: "100 MB – 1 GB"
        case .from10MBTo100MB: "10 – 100 MB"
        case .from1MBTo10MB: "1 – 10 MB"
        case .under1MB: "< 1 MB"
        }
    }

    public var minBytes: UInt64 {
        switch self {
        case .over1GB: 1_000_000_000
        case .from100MBTo1GB: 100_000_000
        case .from10MBTo100MB: 10_000_000
        case .from1MBTo10MB: 1_000_000
        case .under1MB: 0
        }
    }

    public var maxBytes: UInt64? {
        switch self {
        case .over1GB: nil
        case .from100MBTo1GB: 1_000_000_000 - 1
        case .from10MBTo100MB: 100_000_000 - 1
        case .from1MBTo10MB: 10_000_000 - 1
        case .under1MB: 1_000_000 - 1
        }
    }

    public static func bucket(for bytes: UInt64) -> SizeBucket {
        if bytes >= 1_000_000_000 { return .over1GB }
        if bytes >= 100_000_000 { return .from100MBTo1GB }
        if bytes >= 10_000_000 { return .from10MBTo100MB }
        if bytes >= 1_000_000 { return .from1MBTo10MB }
        return .under1MB
    }
}

public struct SizeBucketStat: Identifiable, Sendable, Equatable {
    public var id: SizeBucket { bucket }
    public let bucket: SizeBucket
    public let totalBytes: UInt64
    public let fileCount: Int

    public init(bucket: SizeBucket, totalBytes: UInt64, fileCount: Int) {
        self.bucket = bucket
        self.totalBytes = totalBytes
        self.fileCount = fileCount
    }
}

/// Active filter configuration applied uniformly across Sunburst, Treemap, Breakdown, and File List.
public struct FilterCriteria: Equatable, Sendable {
    /// Selected file categories. Empty means all categories are included.
    public var categories: Set<FileCategory>
    /// Minimum individual file size in bytes (inclusive).
    public var minSizeBytes: UInt64
    /// Optional maximum individual file size in bytes (inclusive).
    public var maxSizeBytes: UInt64?
    /// Optional search query matching file/folder name or extension (e.g. `.mp4`, `DerivedData`).
    public var searchQuery: String
    /// Whether hidden dotfiles/dotfolders are included.
    public var includeHiddenFiles: Bool

    public init(
        categories: Set<FileCategory> = [],
        minSizeBytes: UInt64 = 0,
        maxSizeBytes: UInt64? = nil,
        searchQuery: String = "",
        includeHiddenFiles: Bool = true
    ) {
        self.categories = categories
        self.minSizeBytes = minSizeBytes
        self.maxSizeBytes = maxSizeBytes
        self.searchQuery = searchQuery
        self.includeHiddenFiles = includeHiddenFiles
    }

    public var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var isActive: Bool {
        !categories.isEmpty
            || minSizeBytes > 0
            || maxSizeBytes != nil
            || !trimmedQuery.isEmpty
            || !includeHiddenFiles
    }

    public var activeFilterCount: Int {
        var count = 0
        if !categories.isEmpty { count += categories.count }
        if minSizeBytes > 0 || maxSizeBytes != nil { count += 1 }
        if !trimmedQuery.isEmpty { count += 1 }
        if !includeHiddenFiles { count += 1 }
        return count
    }

    public mutating func reset() {
        categories.removeAll()
        minSizeBytes = 0
        maxSizeBytes = nil
        searchQuery = ""
        includeHiddenFiles = true
    }
}
