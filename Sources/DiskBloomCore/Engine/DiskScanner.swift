import Darwin
import Foundation
import os

/// Live telemetry snapshot emitted periodically while scanning.
public struct ScanProgress: Sendable {
    public let filesScanned: Int
    public let directoriesScanned: Int
    public let bytesScanned: UInt64
    public let skippedCount: Int
    public let currentPath: String
    public let elapsedSeconds: TimeInterval

    public init(
        filesScanned: Int,
        directoriesScanned: Int,
        bytesScanned: UInt64,
        skippedCount: Int,
        currentPath: String,
        elapsedSeconds: TimeInterval
    ) {
        self.filesScanned = filesScanned
        self.directoriesScanned = directoriesScanned
        self.bytesScanned = bytesScanned
        self.skippedCount = skippedCount
        self.currentPath = currentPath
        self.elapsedSeconds = elapsedSeconds
    }
}

/// Final outcome of a completed disk scan.
public struct ScanResult: Sendable {
    public let root: ScanNode
    public let targetURL: URL
    public let totalFiles: Int
    public let totalDirectories: Int
    public let skippedEntries: Int
    public let elapsedSeconds: TimeInterval
    public let completedAt: Date

    public init(
        root: ScanNode,
        targetURL: URL,
        totalFiles: Int,
        totalDirectories: Int,
        skippedEntries: Int,
        elapsedSeconds: TimeInterval,
        completedAt: Date = Date()
    ) {
        self.root = root
        self.targetURL = targetURL
        self.totalFiles = totalFiles
        self.totalDirectories = totalDirectories
        self.skippedEntries = skippedEntries
        self.elapsedSeconds = elapsedSeconds
        self.completedAt = completedAt
    }
}

public enum DiskScannerError: Error, LocalizedError, Sendable {
    case targetNotFound(String)
    case targetNotReadable(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .targetNotFound(let path):
            "Target directory does not exist: \(path)"
        case .targetNotReadable(let path):
            "Cannot read directory (permission denied): \(path)"
        case .cancelled:
            "Scan cancelled."
        }
    }
}

/// High-performance, APFS-aware parallel POSIX disk scanner.
///
/// Key properties:
/// - Uses `opendir`/`readdir`/`fstatat(..., AT_SYMLINK_NOFOLLOW)` on a dedicated concurrent queue
///   so blocking filesystem syscalls never starve Swift's cooperative thread pool.
/// - Deadlock-free work-stealing via non-blocking `DispatchSemaphore.wait(timeout: .now())`.
/// - Properly handles macOS APFS firmlinks (`/` + `/System/Volumes/Data`) while skipping
///   virtual mounts, `/Volumes/*`, FUSE/network filesystems, and avoiding double-counting.
/// - Deduplicates hard links (`st_nlink > 1`) via `(st_dev, st_ino)`.
/// - Accurately reports APFS on-disk allocated size (`st_blocks * 512`) and detects iCloud dataless files.
public final class DiskScanner: Sendable {
    private struct DeviceInode: Hashable, Sendable {
        let dev: dev_t
        let ino: ino_t
    }

    private struct MutableProgressState: Sendable {
        var filesScanned: Int = 0
        var directoriesScanned: Int = 0
        var bytesScanned: UInt64 = 0
        var skippedCount: Int = 0
        var currentPath: String = ""
        var cancelled: Bool = false
    }

    private final class ScanContext: @unchecked Sendable {
        let allowedDevices: Set<dev_t>
        let excludedExactPaths: Set<String>
        let parallelMaxDepth: Int
        let workerQueue: DispatchQueue
        let workerSemaphore: DispatchSemaphore
        let startTime: ContinuousClock.Instant

        let progressLock = OSAllocatedUnfairLock(initialState: MutableProgressState())
        let idLock = OSAllocatedUnfairLock(initialState: UInt64(1))
        let seenHardLinksLock = OSAllocatedUnfairLock(initialState: Set<DeviceInode>())
        let seenDirectoriesLock = OSAllocatedUnfairLock(initialState: Set<DeviceInode>())

        init(
            allowedDevices: Set<dev_t>,
            excludedExactPaths: Set<String>,
            maxWorkers: Int,
            parallelMaxDepth: Int
        ) {
            self.allowedDevices = allowedDevices
            self.excludedExactPaths = excludedExactPaths
            self.parallelMaxDepth = parallelMaxDepth
            self.workerQueue = DispatchQueue(
                label: "com.diskbloom.scanner.workers",
                qos: .userInitiated,
                attributes: .concurrent
            )
            self.workerSemaphore = DispatchSemaphore(value: max(2, maxWorkers))
            self.startTime = ContinuousClock.now
        }

        func nextID() -> UInt64 {
            idLock.withLock { value in
                let current = value
                value &+= 1
                return current
            }
        }

        func isCancelled() -> Bool {
            progressLock.withLock { $0.cancelled }
        }

        func cancel() {
            progressLock.withLock { $0.cancelled = true }
        }

        func markDirectoryVisited(_ key: DeviceInode) -> Bool {
            seenDirectoriesLock.withLock { set in
                set.insert(key).inserted
            }
        }

        func markHardLinkVisited(_ key: DeviceInode) -> Bool {
            seenHardLinksLock.withLock { set in
                set.insert(key).inserted
            }
        }

        func addBatchProgress(files: Int, dirs: Int, bytes: UInt64, skipped: Int, samplePath: String) {
            progressLock.withLock { state in
                state.filesScanned += files
                state.directoriesScanned += dirs
                state.bytesScanned &+= bytes
                state.skippedCount += skipped
                if !samplePath.isEmpty {
                    state.currentPath = samplePath
                }
            }
        }

        func snapshotProgress() -> ScanProgress {
            let elapsed = ContinuousClock.now - startTime
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
            return progressLock.withLock { state in
                ScanProgress(
                    filesScanned: state.filesScanned,
                    directoriesScanned: state.directoriesScanned,
                    bytesScanned: state.bytesScanned,
                    skippedCount: state.skippedCount,
                    currentPath: state.currentPath,
                    elapsedSeconds: seconds
                )
            }
        }
    }

    private static let rootExcludedPaths: Set<String> = [
        "/dev",
        "/net",
        "/home",
        "/.vol",
        "/Volumes",
        "/System/Volumes/Data",
        "/System/Volumes/VM",
        "/System/Volumes/Preboot",
        "/System/Volumes/Update",
        "/System/Volumes/xarts",
        "/System/Volumes/iSCPreboot",
        "/System/Volumes/Hardware",
        "/System/Volumes/Recovery",
        "/System/Volumes/BaseSystem",
        "/System/Volumes/FieldService",
        "/System/Volumes/FieldServiceDiagnostic",
        "/System/Volumes/FieldServiceRepair"
    ]

    // Darwin SF_DATALESS flag bit (0x40000000) indicating cloud-evicted placeholder files.
    private static let sfDatalessMask: UInt32 = 0x4000_0000

    public init() {}

    /// Scans `targetURL` asynchronously, emitting periodic progress updates on `onProgress`.
    public func scan(
        url targetURL: URL,
        maxConcurrency: Int? = nil,
        onProgress: (@Sendable (ScanProgress) -> Void)? = nil
    ) async throws -> ScanResult {
        let standardizedURL = targetURL.standardizedFileURL
        let rootPath = standardizedURL.path

        var rootStat = stat()
        guard lstat(rootPath, &rootStat) == 0 else {
            throw DiskScannerError.targetNotFound(rootPath)
        }
        guard (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            throw DiskScannerError.targetNotFound(rootPath)
        }
        if access(rootPath, R_OK) != 0 {
            throw DiskScannerError.targetNotReadable(rootPath)
        }

        var allowedDevices: Set<dev_t> = [rootStat.st_dev]
        var excludedPaths: Set<String> = []

        if rootPath == "/" {
            excludedPaths = Self.rootExcludedPaths
            // Allow crossing macOS APFS firmlinks from sealed System volume into writable Data volume.
            var dataStat = stat()
            if stat("/System/Volumes/Data", &dataStat) == 0 {
                allowedDevices.insert(dataStat.st_dev)
            }
        }

        // Also exclude any other mounted volume root paths so we never wander into nested mounts.
        if let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) {
            for volURL in mounted {
                let volPath = volURL.standardizedFileURL.path
                if volPath != "/" && volPath != rootPath && volPath != "/System/Volumes/Data" {
                    excludedPaths.insert(volPath)
                }
            }
        }

        let cpuCount = ProcessInfo.processInfo.activeProcessorCount
        let workers = maxConcurrency ?? min(12, max(4, cpuCount))
        let context = ScanContext(
            allowedDevices: allowedDevices,
            excludedExactPaths: excludedPaths,
            maxWorkers: workers,
            parallelMaxDepth: 4
        )

        // Reserve root directory inode so firmlinks can't cycle back to root.
        _ = context.markDirectoryVisited(DeviceInode(dev: rootStat.st_dev, ino: rootStat.st_ino))

        // Periodic progress publisher running on a lightweight detached task.
        let progressTask: Task<Void, Never>? = if let onProgress {
            Task.detached(priority: .utility) {
                while !Task.isCancelled && !context.isCancelled() {
                    onProgress(context.snapshotProgress())
                    try? await Task.sleep(for: .milliseconds(65))
                }
            }
        } else {
            nil
        }

        defer {
            progressTask?.cancel()
        }

        let displayRootName: String = {
            if rootPath == "/" {
                return (try? standardizedURL.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
            }
            return standardizedURL.lastPathComponent
        }()

        let rootModDate = TimeInterval(rootStat.st_mtimespec.tv_sec)

        let rootNode: ScanNode = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                context.workerQueue.async {
                    let node = Self.scanDirectory(
                        path: rootPath,
                        displayName: displayRootName,
                        rootPathOverride: rootPath,
                        modDate: rootModDate,
                        isPackage: FileCategory.isPackageExtension(Self.extractExtension(displayRootName)),
                        isHidden: false,
                        inCacheDir: FileCategory.cacheDirectoryNames.contains(displayRootName),
                        inAppBundle: FileCategory.isAppBundleExtension(Self.extractExtension(displayRootName)),
                        depth: 0,
                        context: context
                    )
                    if context.isCancelled() {
                        continuation.resume(throwing: DiskScannerError.cancelled)
                    } else {
                        continuation.resume(returning: node)
                    }
                }
            }
        } onCancel: {
            context.cancel()
        }

        let finalSnapshot = context.snapshotProgress()
        onProgress?(finalSnapshot)

        return ScanResult(
            root: rootNode,
            targetURL: standardizedURL,
            totalFiles: rootNode.fileCount,
            totalDirectories: rootNode.directoryCount,
            skippedEntries: finalSnapshot.skippedCount,
            elapsedSeconds: finalSnapshot.elapsedSeconds
        )
    }

    private static func scanDirectory(
        path: String,
        displayName: String,
        rootPathOverride: String?,
        modDate: TimeInterval,
        isPackage: Bool,
        isHidden: Bool,
        inCacheDir: Bool,
        inAppBundle: Bool,
        depth: Int,
        context: ScanContext
    ) -> ScanNode {
        let nodeID = context.nextID()
        guard !context.isCancelled() else {
            return ScanNode(
                id: nodeID,
                name: displayName,
                rootPath: rootPathOverride,
                isDirectory: true,
                isPackage: isPackage,
                isHidden: isHidden,
                modificationDate: modDate,
                categoryTotals: CategoryTotals()
            )
        }

        guard let dirPtr = opendir(path) else {
            context.addBatchProgress(files: 0, dirs: 0, bytes: 0, skipped: 1, samplePath: path)
            return ScanNode(
                id: nodeID,
                name: displayName,
                rootPath: rootPathOverride,
                isDirectory: true,
                isPackage: isPackage,
                isHidden: isHidden,
                modificationDate: modDate,
                categoryTotals: CategoryTotals()
            )
        }
        let dirFD = dirfd(dirPtr)

        struct PendingSubdir {
            let path: String
            let name: String
            let modDate: TimeInterval
            let isPackage: Bool
            let isHidden: Bool
            let inCacheDir: Bool
            let inAppBundle: Bool
        }

        var directFiles: [ScanNode] = []
        var subdirs: [PendingSubdir] = []
        var localFilesCount = 0
        var localBytes: UInt64 = 0
        var localSkipped = 0

        let basePrefix = path == "/" ? "/" : path + "/"

        while let entryPtr = readdir(dirPtr) {
            if context.isCancelled() { break }

            let nameLen = Int(entryPtr.pointee.d_namlen)
            // Fast skip "." and ".." without allocating Swift Strings.
            if nameLen == 1 || nameLen == 2 {
                let isDotOrDotDot: Bool = withUnsafePointer(to: entryPtr.pointee.d_name) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: 3) { cstr in
                        if cstr[0] == 46 { // '.'
                            if nameLen == 1 { return true }
                            if nameLen == 2 && cstr[1] == 46 { return true }
                        }
                        return false
                    }
                }
                if isDotOrDotDot { continue }
            }

            let entryName: String = withUnsafePointer(to: entryPtr.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: nameLen + 1) { cstr in
                    String(cString: cstr)
                }
            }

            let childPath = basePrefix + entryName
            if !context.excludedExactPaths.isEmpty && context.excludedExactPaths.contains(childPath) {
                continue
            }

            var st = stat()
            if fstatat(dirFD, entryName, &st, AT_SYMLINK_NOFOLLOW) != 0 {
                localSkipped += 1
                continue
            }

            let fileType = st.st_mode & S_IFMT
            let hidden = entryName.hasPrefix(".")
            let mtime = TimeInterval(st.st_mtimespec.tv_sec)

            if fileType == S_IFDIR {
                // Enforce filesystem / volume boundaries.
                if !context.allowedDevices.contains(st.st_dev) {
                    continue
                }
                // Guard against APFS firmlinks or bind-mount loops.
                if !context.markDirectoryVisited(DeviceInode(dev: st.st_dev, ino: st.st_ino)) {
                    continue
                }
                let ext = extractExtension(entryName)
                let childIsPackage = FileCategory.isPackageExtension(ext)
                let childInCache = inCacheDir || FileCategory.cacheDirectoryNames.contains(entryName)
                let childInApp = inAppBundle || FileCategory.isAppBundleExtension(ext)
                subdirs.append(PendingSubdir(
                    path: childPath,
                    name: entryName,
                    modDate: mtime,
                    isPackage: childIsPackage,
                    isHidden: hidden,
                    inCacheDir: childInCache,
                    inAppBundle: childInApp
                ))
            } else if fileType == S_IFREG || fileType == S_IFLNK {
                let isSymlink = (fileType == S_IFLNK)
                let isDataless = (!isSymlink) && ((st.st_flags & Self.sfDatalessMask) != 0)

                var allocBytes: UInt64 = 0
                let logicalBytes = UInt64(max(0, st.st_size))

                if isSymlink {
                    allocBytes = 0
                } else if isDataless {
                    // Evicted iCloud files occupy zero local disk blocks.
                    allocBytes = 0
                } else {
                    // Deduplicate hard-linked regular files so space isn't double-counted.
                    var shouldCountBytes = true
                    if st.st_nlink > 1 {
                        shouldCountBytes = context.markHardLinkVisited(DeviceInode(dev: st.st_dev, ino: st.st_ino))
                    }
                    if shouldCountBytes {
                        allocBytes = UInt64(max(0, st.st_blocks)) * 512
                    }
                }

                let ext = extractExtension(entryName)
                let category = FileCategory.classify(
                    fileExtension: ext,
                    inCacheDirectory: inCacheDir,
                    inAppBundle: inAppBundle
                )

                let fileNode = ScanNode(
                    id: context.nextID(),
                    name: entryName,
                    isDirectory: false,
                    isPackage: false,
                    isHidden: hidden,
                    isSymlink: isSymlink,
                    isDataless: isDataless,
                    modificationDate: mtime,
                    allocatedSize: allocBytes,
                    logicalSize: logicalBytes,
                    fileCount: 1,
                    directoryCount: 0,
                    category: category,
                    categoryTotals: nil,
                    children: []
                )
                directFiles.append(fileNode)
                localFilesCount += 1
                localBytes &+= allocBytes
            }
        }

        closedir(dirPtr)

        context.addBatchProgress(
            files: localFilesCount,
            dirs: 1,
            bytes: localBytes,
            skipped: localSkipped,
            samplePath: path
        )

        // Scan subdirectories with deadlock-free work-stealing parallelism.
        var subdirNodes: [ScanNode] = []
        if !subdirs.isEmpty && !context.isCancelled() {
            if depth < context.parallelMaxDepth && subdirs.count > 1 {
                let resultsLock = OSAllocatedUnfairLock(initialState: [ScanNode?](repeating: nil, count: subdirs.count))
                let group = DispatchGroup()

                // Dispatch indices 0..<(count-1) opportunistically onto available workers;
                // always execute the last child inline to guarantee forward progress.
                for idx in 0..<(subdirs.count - 1) {
                    if context.isCancelled() { break }
                    let sub = subdirs[idx]
                    if context.workerSemaphore.wait(timeout: .now()) == .success {
                        group.enter()
                        context.workerQueue.async {
                            defer {
                                context.workerSemaphore.signal()
                                group.leave()
                            }
                            let childNode = Self.scanDirectory(
                                path: sub.path,
                                displayName: sub.name,
                                rootPathOverride: nil,
                                modDate: sub.modDate,
                                isPackage: sub.isPackage,
                                isHidden: sub.isHidden,
                                inCacheDir: sub.inCacheDir,
                                inAppBundle: sub.inAppBundle,
                                depth: depth + 1,
                                context: context
                            )
                            resultsLock.withLock { $0[idx] = childNode }
                        }
                    } else {
                        let childNode = Self.scanDirectory(
                            path: sub.path,
                            displayName: sub.name,
                            rootPathOverride: nil,
                            modDate: sub.modDate,
                            isPackage: sub.isPackage,
                            isHidden: sub.isHidden,
                            inCacheDir: sub.inCacheDir,
                            inAppBundle: sub.inAppBundle,
                            depth: depth + 1,
                            context: context
                        )
                        resultsLock.withLock { $0[idx] = childNode }
                    }
                }

                // Run final subdirectory inline on current thread.
                if !context.isCancelled(), let lastSub = subdirs.last {
                    let lastIdx = subdirs.count - 1
                    let childNode = Self.scanDirectory(
                        path: lastSub.path,
                        displayName: lastSub.name,
                        rootPathOverride: nil,
                        modDate: lastSub.modDate,
                        isPackage: lastSub.isPackage,
                        isHidden: lastSub.isHidden,
                        inCacheDir: lastSub.inCacheDir,
                        inAppBundle: lastSub.inAppBundle,
                        depth: depth + 1,
                        context: context
                    )
                    resultsLock.withLock { $0[lastIdx] = childNode }
                }

                group.wait()
                subdirNodes = resultsLock.withLock { $0.compactMap { $0 } }
            } else {
                subdirNodes.reserveCapacity(subdirs.count)
                for sub in subdirs {
                    if context.isCancelled() { break }
                    subdirNodes.append(Self.scanDirectory(
                        path: sub.path,
                        displayName: sub.name,
                        rootPathOverride: nil,
                        modDate: sub.modDate,
                        isPackage: sub.isPackage,
                        isHidden: sub.isHidden,
                        inCacheDir: sub.inCacheDir,
                        inAppBundle: sub.inAppBundle,
                        depth: depth + 1,
                        context: context
                    ))
                }
            }
        }

        // Aggregate children into parent directory node.
        var allChildren: [ScanNode] = []
        allChildren.reserveCapacity(directFiles.count + subdirNodes.count)
        allChildren.append(contentsOf: directFiles)
        allChildren.append(contentsOf: subdirNodes)

        var totalAlloc: UInt64 = 0
        var totalLogical: UInt64 = 0
        var totalFiles = 0
        var totalDirs = 0
        var totals = CategoryTotals()

        for child in allChildren {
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

        allChildren.sort { lhs, rhs in
            if lhs.allocatedSize != rhs.allocatedSize {
                return lhs.allocatedSize > rhs.allocatedSize
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        let dirCategory: FileCategory = if inAppBundle {
            .apps
        } else if isPackage {
            FileCategory.classify(
                fileExtension: extractExtension(displayName),
                inCacheDirectory: inCacheDir,
                inAppBundle: inAppBundle
            )
        } else {
            totals.dominantCategory
        }

        let dirNode = ScanNode(
            id: nodeID,
            name: displayName,
            rootPath: rootPathOverride,
            isDirectory: true,
            isPackage: isPackage,
            isHidden: isHidden,
            isSymlink: false,
            isDataless: false,
            modificationDate: modDate,
            allocatedSize: totalAlloc,
            logicalSize: totalLogical,
            fileCount: totalFiles,
            directoryCount: totalDirs,
            category: dirCategory,
            categoryTotals: totals,
            children: allChildren
        )

        for child in allChildren {
            child.parent = dirNode
        }

        return dirNode
    }

    @inline(__always)
    private static func extractExtension(_ filename: String) -> String {
        guard let dot = filename.lastIndex(of: "."), dot != filename.startIndex else {
            return ""
        }
        let next = filename.index(after: dot)
        guard next < filename.endIndex else { return "" }
        return String(filename[next...])
    }
}
