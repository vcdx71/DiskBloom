import Foundation

/// Discovers mounted local volumes and high-value quick scan directories on macOS.
public enum VolumeMonitor {
    private static let volumeKeys: [URLResourceKey] = [
        .volumeNameKey,
        .volumeURLKey,
        .volumeTotalCapacityKey,
        .volumeAvailableCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeLocalizedFormatDescriptionKey,
        .volumeIsInternalKey,
        .volumeIsRemovableKey,
        .volumeIsReadOnlyKey,
        .volumeIsLocalKey,
        .volumeIsBrowsableKey
    ]

    /// Returns a fresh `VolumeInfo` snapshot for the volume hosting `url` (works for root volumes and any subfolder).
    public static func volume(containing url: URL) -> VolumeInfo? {
        let standardized = url.standardizedFileURL
        guard let values = try? standardized.resourceValues(forKeys: Set(volumeKeys)) else {
            return nil
        }
        let total = UInt64(max(0, values.volumeTotalCapacity ?? 0))
        guard total > 0 else { return nil }

        let volumeURL = (values.volume ?? standardized).standardizedFileURL
        let avail = UInt64(max(0, values.volumeAvailableCapacity ?? 0))
        let availImportant = UInt64(max(0, values.volumeAvailableCapacityForImportantUsage ?? Int64(avail)))
        let name = values.volumeName ?? volumeURL.lastPathComponent
        let format = values.volumeLocalizedFormatDescription ?? "APFS"
        let isRoot = volumeURL.path == "/"

        return VolumeInfo(
            id: volumeURL.path,
            url: volumeURL,
            name: name.isEmpty ? "Macintosh HD" : name,
            totalCapacity: total,
            availableCapacity: avail,
            availableImportantCapacity: availImportant,
            fileSystemFormat: format,
            isInternal: values.volumeIsInternal ?? isRoot,
            isRemovable: values.volumeIsRemovable ?? false,
            isReadOnly: values.volumeIsReadOnly ?? false,
            isRootVolume: isRoot
        )
    }

    public static func mountedVolumes() -> [VolumeInfo] {
        let fm = FileManager.default
        guard let urls = fm.mountedVolumeURLs(
            includingResourceValuesForKeys: volumeKeys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        var results: [VolumeInfo] = []
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(volumeKeys)) else {
                continue
            }
            // Skip synthetic or non-browsable mounts and zero-capacity pseudo filesystems.
            let total = UInt64(max(0, values.volumeTotalCapacity ?? 0))
            guard total > 0 else { continue }
            if values.volumeIsBrowsable == false && url.path != "/" {
                continue
            }
            // Skip network and non-local virtual filesystems (e.g., SMB, NFS, FUSE mounts).
            if values.volumeIsLocal == false {
                continue
            }

            let avail = UInt64(max(0, values.volumeAvailableCapacity ?? 0))
            let availImportant = UInt64(max(0, values.volumeAvailableCapacityForImportantUsage ?? Int64(avail)))
            let name = values.volumeName ?? url.lastPathComponent
            let format = values.volumeLocalizedFormatDescription ?? "APFS"
            let isRoot = url.path == "/"

            results.append(VolumeInfo(
                id: url.path,
                url: url,
                name: name.isEmpty ? "Macintosh HD" : name,
                totalCapacity: total,
                availableCapacity: avail,
                availableImportantCapacity: availImportant,
                fileSystemFormat: format,
                isInternal: values.volumeIsInternal ?? isRoot,
                isRemovable: values.volumeIsRemovable ?? false,
                isReadOnly: values.volumeIsReadOnly ?? false,
                isRootVolume: isRoot
            ))
        }

        // Put root volume first, then internal volumes, then external/removable by capacity.
        return results.sorted { lhs, rhs in
            if lhs.isRootVolume != rhs.isRootVolume {
                return lhs.isRootVolume
            }
            if lhs.isInternal != rhs.isInternal {
                return lhs.isInternal
            }
            return lhs.totalCapacity > rhs.totalCapacity
        }
    }

    public static func quickTargets() -> [QuickTarget] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser

        let candidates: [(id: String, title: String, subtitle: String, url: URL, symbol: String)] = [
            ("home", "Home Folder", home.path, home, "house.fill"),
            ("downloads", "Downloads", "~/Downloads", home.appendingPathComponent("Downloads"), "arrow.down.circle.fill"),
            ("desktop", "Desktop", "~/Desktop", home.appendingPathComponent("Desktop"), "menubar.dock.rectangle"),
            ("applications", "Applications", "/Applications", URL(fileURLWithPath: "/Applications"), "square.grid.2x2.fill"),
            ("caches", "User Caches", "~/Library/Caches", home.appendingPathComponent("Library/Caches"), "tray.2.fill"),
            ("developer", "Developer", "~/Library/Developer", home.appendingPathComponent("Library/Developer"), "hammer.fill"),
            ("repos", "Repositories", "~/repos", home.appendingPathComponent("repos"), "chevron.left.forwardslash.chevron.right")
        ]

        return candidates.compactMap { item in
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: item.url.path, isDirectory: &isDir), isDir.boolValue else {
                return nil
            }
            return QuickTarget(
                id: item.id,
                title: item.title,
                subtitle: item.subtitle,
                url: item.url,
                sfSymbol: item.symbol
            )
        }
    }

    /// Best-effort heuristic to check whether Full Disk Access is granted.
    /// Reads metadata on `~/Library/Safari` or `/Library/Application Support/com.apple.TCC`.
    public static func hasLikelyFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let protectedCandidates = [
            home.appendingPathComponent("Library/Safari"),
            home.appendingPathComponent("Library/Mail"),
            URL(fileURLWithPath: "/Library/Application Support/com.apple.TCC")
        ]
        for url in protectedCandidates {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil
            }
        }
        return true
    }
}
