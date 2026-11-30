import CoreGraphics
import DiskBloomCore
import Foundation
import Testing

@Suite("DiskBloomCore Test Suite")
struct DiskBloomCoreTests {
    // MARK: - FileCategory & CategoryTotals

    @Test("Classifies common extensions and inherited bundle/cache contexts")
    func categoryClassification() {
        #expect(FileCategory.classify(fileExtension: "MP4") == .video)
        #expect(FileCategory.classify(fileExtension: "heic") == .images)
        #expect(FileCategory.classify(fileExtension: "flac") == .audio)
        #expect(FileCategory.classify(fileExtension: "pdf") == .documents)
        #expect(FileCategory.classify(fileExtension: "tar") == .archives)
        #expect(FileCategory.classify(fileExtension: "swift") == .code)
        #expect(FileCategory.classify(fileExtension: "dmg") == .apps)
        #expect(FileCategory.classify(fileExtension: "log") == .caches)
        #expect(FileCategory.classify(fileExtension: "unknownext") == .other)

        // App bundle context overrides inner resources
        #expect(FileCategory.classify(fileExtension: "png", inCacheDirectory: false, inAppBundle: true) == .apps)
        // Cache directory context categorizes files as caches
        #expect(FileCategory.classify(fileExtension: "png", inCacheDirectory: true, inAppBundle: false) == .caches)
    }

    @Test("CategoryTotals tracks dominant category and merges/subtracts cleanly")
    func categoryTotalsMath() {
        var totals = CategoryTotals()
        totals.add(5_000, to: .video)
        totals.add(2_000, to: .code)
        #expect(totals.totalBytes == 7_000)
        #expect(totals.dominantCategory == .video)

        totals.subtract(4_000, from: .video)
        #expect(totals.dominantCategory == .code)
        #expect(totals.totalBytes == 3_000)
    }

    // MARK: - Parallel DiskScanner

    @Test("DiskScanner accurately scans nested tree, deduplicates hard links, and ignores symlinks")
    func scannerIntegration() async throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("DiskBloomTest-\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let mediaDir = tempRoot.appendingPathComponent("Media")
        let cacheDir = tempRoot.appendingPathComponent("Caches")
        let appDir = tempRoot.appendingPathComponent("Demo.app/Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: appDir, withIntermediateDirectories: true)

        // Write files large enough to guarantee distinct APFS block allocations.
        let movieURL = mediaDir.appendingPathComponent("clip.mp4")
        let photoURL = mediaDir.appendingPathComponent("pic.jpg")
        let cacheURL = cacheDir.appendingPathComponent("blob.png")
        let binURL = appDir.appendingPathComponent("DemoBin")
        let hiddenURL = tempRoot.appendingPathComponent(".secret.txt")

        try Data(repeating: 0xAA, count: 64 * 1024).write(to: movieURL)
        try Data(repeating: 0xBB, count: 16 * 1024).write(to: photoURL)
        try Data(repeating: 0xCC, count: 32 * 1024).write(to: cacheURL)
        try Data(repeating: 0xDD, count: 48 * 1024).write(to: binURL)
        try Data(repeating: 0xEE, count: 8 * 1024).write(to: hiddenURL)

        // Create a hard link to movieURL — bytes must NOT be double-counted!
        let hardLinkURL = mediaDir.appendingPathComponent("clip_hardlink.mp4")
        try fm.linkItem(at: movieURL, to: hardLinkURL)

        // Create a symlink back to tempRoot — must NOT cause infinite recursion!
        let loopSymlinkURL = mediaDir.appendingPathComponent("loop_back")
        try fm.createSymbolicLink(at: loopSymlinkURL, withDestinationURL: tempRoot)

        let scanner = DiskScanner()
        let result = try await scanner.scan(url: tempRoot)

        // Total logical bytes: 64 + 16 + 32 + 48 + 8 + 64 (hardlink logical exists)
        // Allocated bytes should count the 64KB movie only ONCE (~168 KB total allocated).
        #expect(result.root.allocatedSize >= 160 * 1024)
        #expect(result.root.allocatedSize < 220 * 1024)
        #expect(result.root.bytes(for: .video) >= 64 * 1024)
        #expect(result.root.bytes(for: .video) < 100 * 1024) // hard link deduplicated!
        #expect(result.root.bytes(for: .caches) >= 32 * 1024)
        #expect(result.root.bytes(for: .apps) >= 48 * 1024)

        // Verify fullPath reconstruction matches actual paths on disk.
        let foundHidden = result.root.children.first { $0.name == ".secret.txt" }
        #expect(foundHidden != nil)
        #expect(foundHidden?.isHidden == true)
        #expect(foundHidden?.fullPath == hiddenURL.standardizedFileURL.path)

        let demoApp = result.root.children.first { $0.name == "Demo.app" }
        #expect(demoApp?.isPackage == true)
        #expect(demoApp?.category == .apps)
    }

    // MARK: - FilterEngine

    @Test("FilterEngine filters by category, size range, hidden files, and directory/extension search")
    func filterEngineBehavior() {
        let root = makeSyntheticTree()

        // 1. Category filter: only Video
        let videoSnap = FilterEngine.evaluate(root: root, criteria: FilterCriteria(categories: [.video]))
        #expect(videoSnap.effectiveSize(of: root) == 500_000_000)
        #expect(videoSnap.effectiveFileCount(of: root) == 1)

        // 2. Min size filter: >= 100 MB (matches 500MB video + 200MB archive)
        let bigSnap = FilterEngine.evaluate(root: root, criteria: FilterCriteria(minSizeBytes: 100_000_000))
        #expect(bigSnap.effectiveSize(of: root) == 700_000_000)
        #expect(bigSnap.effectiveFileCount(of: root) == 2)

        // 3. Extension query: `.swift`
        let swiftSnap = FilterEngine.evaluate(root: root, criteria: FilterCriteria(searchQuery: ".swift"))
        #expect(swiftSnap.effectiveSize(of: root) == 5_000_000)
        #expect(swiftSnap.effectiveFileCount(of: root) == 1)

        // 4. Directory-name query: `Media` matches both files inside Media folder
        let dirSnap = FilterEngine.evaluate(root: root, criteria: FilterCriteria(searchQuery: "Media"))
        #expect(dirSnap.effectiveSize(of: root) == 520_000_000)
        #expect(dirSnap.effectiveFileCount(of: root) == 2)

        // 5. Exclude hidden files
        let noHiddenSnap = FilterEngine.evaluate(root: root, criteria: FilterCriteria(includeHiddenFiles: false))
        #expect(noHiddenSnap.effectiveSize(of: root) == 725_000_000)
        #expect(noHiddenSnap.effectiveFileCount(of: root) == 4)

        // 6. Flat matching files ranked largest-first
        let flat = FilterEngine.flatMatchingFiles(in: root, snapshot: bigSnap)
        #expect(flat.totalMatches == 2)
        #expect(flat.files.map(\.name) == ["movie.mp4", "backup.zip"])
    }

    // MARK: - CollectorQueue, DeletionGuard & TreePruner

    @Test("CollectorQueue deduplicates parent/child items and blocks protected macOS paths")
    func collectorAndSafetyGuards() {
        let root = makeSyntheticTree()
        let mediaDir = root.children.first { $0.name == "Media" }!
        let movieFile = mediaDir.children.first { $0.name == "movie.mp4" }!

        var queue = CollectorQueue()
        #expect(queue.stage(movieFile) == .added)
        #expect(queue.totalReclaimableBytes == 500_000_000)

        // Staging parent folder should subsume the child file so bytes aren't double-counted.
        #expect(queue.stage(mediaDir) == .addedAndSubsumedChildren(1))
        #expect(queue.count == 1)
        #expect(queue.totalReclaimableBytes == 520_000_000)

        // Trying to stage child again reports it is already covered by ancestor.
        #expect(queue.stage(movieFile) == .coveredByStagedAncestor("Media"))

        // Protected paths must be rejected.
        #expect(DeletionGuard.isProtected("/"))
        #expect(DeletionGuard.isProtected("/System"))
        #expect(DeletionGuard.isProtected("/System/Library"))
        #expect(DeletionGuard.isProtected("/Applications"))
        #expect(DeletionGuard.isProtected(FileManager.default.homeDirectoryForCurrentUser.path))
        #expect(!DeletionGuard.isProtected("/tmp/diskbloom-safe-test-file"))
    }

    @Test("TreePruner updates ancestor totals and falls back focus when focused directory is deleted")
    func treePruning() {
        let root = makeSyntheticTree()
        let mediaDir = root.children.first { $0.name == "Media" }!
        let movieFile = mediaDir.children.first { $0.name == "movie.mp4" }!

        let surviving1 = TreePruner.prune(deletedNodes: [movieFile], root: root, currentFocus: mediaDir)
        #expect(surviving1.id == mediaDir.id)
        #expect(mediaDir.allocatedSize == 20_000_000)
        #expect(root.allocatedSize == 235_000_000)

        // Deleting currently focused folder falls back to its parent (root).
        let surviving2 = TreePruner.prune(deletedNodes: [mediaDir], root: root, currentFocus: mediaDir)
        #expect(surviving2.id == root.id)
        #expect(root.allocatedSize == 215_000_000)
        #expect(root.children.contains(where: { $0.id == mediaDir.id }) == false)
    }

    @Test("DeletionService permanently deletes a temp file cleanly")
    func deletionServicePermanentDelete() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("DiskBloomDeleteTest-\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let targetFile = tempDir.appendingPathComponent("dispose.tmp")
        try Data(repeating: 0x55, count: 16 * 1024).write(to: targetFile)

        let scanner = DiskScanner()
        let result = try await scanner.scan(url: tempDir)
        let node = try #require(result.root.children.first)

        let report = await DeletionService.execute(items: [CollectorItem(node: node)], mode: .permanentDelete)
        #expect(report.succeeded.count == 1)
        #expect(report.failed.isEmpty)
        #expect(!fm.fileExists(atPath: targetFile.path))
    }

    // MARK: - Sunburst & Treemap Geometry

    @Test("SunburstLayout computes valid angular arcs and exact polar hit-testing")
    func sunburstGeometry() {
        let root = makeSyntheticTree()
        let arcs = SunburstLayout.compute(root: root, snapshot: .unfiltered, maxDepth: 4)
        #expect(!arcs.isEmpty)

        // Depth-1 arcs should start at -π/2 and cover full 2π sweep.
        let depth1 = arcs.filter { $0.depth == 1 }
        let totalSweep = depth1.reduce(0.0) { $0 + $1.sweepAngle }
        #expect(abs(totalSweep - (Double.pi * 2.0)) < 0.01)

        // Center hub hit-test
        let center = CGPoint(x: 200, y: 200)
        let hubHit = SunburstLayout.hitTest(
            point: CGPoint(x: 205, y: 205),
            center: center,
            innerHubRadius: 50,
            outerRadius: 180,
            maxDepth: 4,
            arcs: arcs
        )
        if case .centerHub = hubHit {
            // expected
        } else {
            Issue.record("Expected centerHub hit")
        }

        // First depth-1 arc midpoint hit-test
        let firstArc = depth1[0]
        let radii = SunburstLayout.ringRadii(depth: 1, maxDepth: 4, innerHubRadius: 50, outerRadius: 180)
        let midR = (radii.inner + radii.outer) * 0.5
        let samplePoint = CGPoint(
            x: center.x + CGFloat(cos(firstArc.midAngle)) * midR,
            y: center.y + CGFloat(sin(firstArc.midAngle)) * midR
        )
        let arcHit = SunburstLayout.hitTest(
            point: samplePoint,
            center: center,
            innerHubRadius: 50,
            outerRadius: 180,
            maxDepth: 4,
            arcs: arcs
        )
        if case .arc(let hitArc) = arcHit {
            #expect(hitArc.id == firstArc.id)
        } else {
            Issue.record("Expected arc hit matching first depth-1 arc")
        }
    }

    @Test("TreemapLayout fills bounds proportionally with positive finite tiles")
    func treemapGeometry() {
        let root = makeSyntheticTree()
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        let tiles = TreemapLayout.compute(root: root, snapshot: .unfiltered, in: bounds)
        #expect(tiles.count == root.children.count)

        let totalArea = tiles.reduce(0.0) { $0 + Double($1.rect.width * $1.rect.height) }
        #expect(abs(totalArea - (800.0 * 600.0)) < 5.0)

        for tile in tiles {
            #expect(tile.rect.width > 0 && tile.rect.height > 0)
            #expect(bounds.insetBy(dx: -0.5, dy: -0.5).contains(tile.rect))
        }
    }

    @Test("SunburstLayout and TreemapLayout fold many tiny siblings into an Other summary slice")
    func tinySiblingFolding() {
        let big = ScanNode(id: 100, name: "giant.mkv", isDirectory: false, allocatedSize: 990_000_000, logicalSize: 990_000_000, fileCount: 1, category: .video)
        var children: [ScanNode] = [big]
        for i in 1...40 {
            children.append(ScanNode(
                id: UInt64(100 + i),
                name: "tiny-\(i).txt",
                isDirectory: false,
                allocatedSize: 250_000,
                logicalSize: 250_000,
                fileCount: 1,
                category: .documents
            ))
        }
        let root = ScanNode(id: 1, name: "FoldRoot", rootPath: "/tmp/FoldRoot", isDirectory: true, children: children)
        for child in children { child.parent = root }
        root.recomputeMetricsFromChildren()

        let arcs = SunburstLayout.compute(root: root, snapshot: .unfiltered, maxDepth: 3)
        #expect(arcs.contains(where: { $0.isOtherGroup && $0.otherItemCount == 40 }))

        let tiles = TreemapLayout.compute(root: root, snapshot: .unfiltered, in: CGRect(x: 0, y: 0, width: 600, height: 400))
        #expect(tiles.contains(where: { $0.isOtherGroup && $0.otherItemCount == 40 }))
    }

    @Test("FilterEngine supports bounded min+max size ranges and size distribution buckets")
    func sizeRangeAndBuckets() {
        let root = makeSyntheticTree()
        // Match files between 10 MB and 100 MB -> photo.jpg (20MB) + .cache.bin (10MB)
        let midRange = FilterEngine.evaluate(
            root: root,
            criteria: FilterCriteria(minSizeBytes: 10_000_000, maxSizeBytes: 100_000_000)
        )
        #expect(midRange.effectiveFileCount(of: root) == 2)
        #expect(midRange.effectiveSize(of: root) == 30_000_000)

        let distribution = FilterEngine.sizeDistribution(in: root, snapshot: .unfiltered)
        let from100To1GB = distribution.first { $0.bucket == .from100MBTo1GB }
        #expect(from100To1GB?.fileCount == 2)
        #expect(from100To1GB?.totalBytes == 700_000_000)
    }

    @Test("VolumeMonitor resolves hosting volume free and total capacity for any local path")
    func volumeResolutionForSubpath() throws {
        let rootVol = try #require(VolumeMonitor.volume(containing: URL(fileURLWithPath: "/")))
        #expect(rootVol.totalCapacity > 0)
        #expect(rootVol.availableImportantCapacity <= rootVol.totalCapacity)
        #expect(rootVol.isRootVolume)

        let tempVol = try #require(VolumeMonitor.volume(containing: FileManager.default.temporaryDirectory))
        #expect(tempVol.totalCapacity > 0)
        #expect(tempVol.availableImportantCapacity <= tempVol.totalCapacity)
    }

    // MARK: - Synthetic Fixture Helper

    private func makeSyntheticTree() -> ScanNode {
        let movie = ScanNode(id: 2, name: "movie.mp4", isDirectory: false, allocatedSize: 500_000_000, logicalSize: 500_000_000, fileCount: 1, category: .video)
        let photo = ScanNode(id: 3, name: "photo.jpg", isDirectory: false, allocatedSize: 20_000_000, logicalSize: 20_000_000, fileCount: 1, category: .images)
        let media = ScanNode(id: 4, name: "Media", isDirectory: true, children: [movie, photo])
        movie.parent = media
        photo.parent = media
        media.recomputeMetricsFromChildren()

        let archive = ScanNode(id: 5, name: "backup.zip", isDirectory: false, allocatedSize: 200_000_000, logicalSize: 200_000_000, fileCount: 1, category: .archives)
        let code = ScanNode(id: 6, name: "App.swift", isDirectory: false, allocatedSize: 5_000_000, logicalSize: 5_000_000, fileCount: 1, category: .code)
        let hidden = ScanNode(id: 7, name: ".cache.bin", isDirectory: false, isHidden: true, allocatedSize: 10_000_000, logicalSize: 10_000_000, fileCount: 1, category: .caches)

        let root = ScanNode(id: 1, name: "Workspace", rootPath: "/tmp/Workspace", isDirectory: true, children: [media, archive, code, hidden])
        for child in root.children {
            child.parent = root
        }
        root.recomputeMetricsFromChildren()
        return root
    }
}
