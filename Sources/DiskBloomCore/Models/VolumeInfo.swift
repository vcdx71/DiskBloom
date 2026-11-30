import Foundation

/// Snapshot of a mounted local macOS volume for the landing dashboard.
public struct VolumeInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let totalCapacity: UInt64
    public let availableCapacity: UInt64
    public let availableImportantCapacity: UInt64
    public let fileSystemFormat: String
    public let isInternal: Bool
    public let isRemovable: Bool
    public let isReadOnly: Bool
    public let isRootVolume: Bool

    public init(
        id: String,
        url: URL,
        name: String,
        totalCapacity: UInt64,
        availableCapacity: UInt64,
        availableImportantCapacity: UInt64,
        fileSystemFormat: String,
        isInternal: Bool,
        isRemovable: Bool,
        isReadOnly: Bool,
        isRootVolume: Bool
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.totalCapacity = totalCapacity
        self.availableCapacity = availableCapacity
        self.availableImportantCapacity = availableImportantCapacity
        self.fileSystemFormat = fileSystemFormat
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isReadOnly = isReadOnly
        self.isRootVolume = isRootVolume
    }

    /// Space actively in use (total minus Finder-style available important capacity).
    public var usedCapacity: UInt64 {
        let effectiveAvailable = max(availableCapacity, availableImportantCapacity)
        return totalCapacity > effectiveAvailable ? totalCapacity - effectiveAvailable : 0
    }

    /// macOS APFS purgeable space (snapshots, local caches reclaimable by macOS).
    public var purgeableCapacity: UInt64 {
        availableImportantCapacity > availableCapacity ? availableImportantCapacity - availableCapacity : 0
    }

    /// Immediately free non-purgeable space.
    public var freeCapacity: UInt64 {
        availableCapacity
    }

    public var usedFraction: Double {
        guard totalCapacity > 0 else { return 0 }
        return min(1.0, Double(usedCapacity) / Double(totalCapacity))
    }

    public var purgeableFraction: Double {
        guard totalCapacity > 0 else { return 0 }
        return min(1.0 - usedFraction, Double(purgeableCapacity) / Double(totalCapacity))
    }
}

/// Quick-access scan target shown on the landing screen.
public struct QuickTarget: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let url: URL
    public let sfSymbol: String

    public init(id: String, title: String, subtitle: String, url: URL, sfSymbol: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.url = url
        self.sfSymbol = sfSymbol
    }
}
