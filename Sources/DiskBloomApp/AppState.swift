import AppKit
import DiskBloomCore
import Foundation
import Observation
import SwiftUI

struct ToastMessage: Identifiable, Equatable {
    enum Style: Equatable {
        case info
        case success
        case warning
    }

    let id = UUID()
    let text: String
    let icon: String
    let style: Style
}

/// Central observable state driving DiskBloom's scanning, filtering, navigation, and Collector lifecycle.
@MainActor
@Observable
final class AppState {
    // MARK: - Dashboard State
    var volumes: [VolumeInfo] = []
    var quickTargets: [QuickTarget] = []
    var hasFullDiskAccess: Bool = true
    var activeVolume: VolumeInfo?

    // MARK: - Scan Lifecycle
    var isScanning: Bool = false
    var scanningTargetURL: URL?
    var scanProgress: ScanProgress?
    var scanErrorMessage: String?
    var scanResult: ScanResult?
    var treeVersion: Int = 0

    // MARK: - Navigation
    var currentNode: ScanNode?
    var backStack: [ScanNode] = []
    var forwardStack: [ScanNode] = []

    // MARK: - Presentation & Sorting
    var viewMode: VisualizationMode = .sunburst
    var colorMode: VisualizationColorMode = .byCategory
    var sidebarMode: SidebarDisplayMode = .hierarchy
    var sortField: FileSortField = .size
    var sortAscending: Bool = false
    var sunburstDepth: Int = 5

    // MARK: - Filtering
    var filterCriteria = FilterCriteria()
    var filteredSnapshot: FilteredSnapshot = .unfiltered
    var isEvaluatingFilter: Bool = false
    var sizeDistribution: [SizeBucketStat] = []
    var topLargestFiles: [ScanNode] = []
    var flatMatchingFiles: [ScanNode] = []
    var flatMatchTotalCount: Int = 0

    // MARK: - Hover & Selection Sync
    var hoveredNode: ScanNode?
    var selectedNodeIDs: Set<UInt64> = []
    var primarySelectedNode: ScanNode?
    var focusSearchTrigger: Int = 0

    // MARK: - Collector & Deletion
    var collector = CollectorQueue()
    var isShowingCollectorSheet: Bool = false
    var isShowingPermanentDeleteConfirm: Bool = false
    var pendingImmediateTrashNode: ScanNode?
    var isDeleting: Bool = false
    var deletionProgressText: String = ""
    var lastDeletionFailureReport: DeletionReport?

    // MARK: - Notifications
    var toast: ToastMessage?

    // MARK: - Internal Tasks
    private let scanner = DiskScanner()
    private var scanTask: Task<Void, Never>?
    private var filterTask: Task<Void, Never>?
    private var analyticsTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init() {
        refreshDashboard()
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { currentNode?.parent != nil }

    var hasActiveScan: Bool { scanResult != nil && currentNode != nil }

    // MARK: - Dashboard

    func refreshDashboard() {
        volumes = VolumeMonitor.mountedVolumes()
        quickTargets = VolumeMonitor.quickTargets()
        hasFullDiskAccess = VolumeMonitor.hasLikelyFullDiskAccess()
    }

    func refreshActiveVolume() {
        if let targetURL = scanResult?.targetURL ?? scanningTargetURL {
            activeVolume = VolumeMonitor.volume(containing: targetURL)
        } else {
            activeVolume = nil
        }
    }

    func chooseFolderAndScan() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Folder or Volume to Scan"
        panel.prompt = "Scan"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true

        if panel.runModal() == .OK, let url = panel.url {
            startScan(url: url)
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Scanning

    func startScan(url: URL) {
        cancelScan()
        scanErrorMessage = nil
        scanningTargetURL = url
        activeVolume = VolumeMonitor.volume(containing: url)
        scanProgress = nil
        isScanning = true

        // Reset view state for new scan target.
        hoveredNode = nil
        selectedNodeIDs.removeAll()
        primarySelectedNode = nil
        collector.clear()
        filterCriteria.reset()
        filteredSnapshot = .unfiltered

        scanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.scanner.scan(url: url) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.scanProgress = progress
                    }
                }
                guard !Task.isCancelled else { return }
                self.scanResult = result
                self.currentNode = result.root
                self.backStack.removeAll()
                self.forwardStack.removeAll()
                self.treeVersion &+= 1
                self.isScanning = false
                self.scanningTargetURL = nil
                self.recomputeDerivedAnalytics()
                self.refreshDashboard()
                self.refreshActiveVolume()

                if result.skippedEntries > 0 && !self.hasFullDiskAccess {
                    self.showToast(
                        "Scanned \(ByteFormatting.compactString(from: result.root.allocatedSize)) (\(result.skippedEntries) protected folders skipped)",
                        icon: "lock.shield",
                        style: .info
                    )
                }
            } catch DiskScannerError.cancelled {
                self.isScanning = false
                self.scanningTargetURL = nil
            } catch is CancellationError {
                self.isScanning = false
                self.scanningTargetURL = nil
            } catch {
                self.isScanning = false
                self.scanningTargetURL = nil
                self.scanErrorMessage = error.localizedDescription
                self.showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", style: .warning)
            }
        }
    }

    func rescanCurrentTarget() {
        guard let target = scanResult?.targetURL else { return }
        startScan(url: target)
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        scanningTargetURL = nil
        refreshActiveVolume()
    }

    func returnToDashboard() {
        cancelScan()
        scanResult = nil
        currentNode = nil
        backStack.removeAll()
        forwardStack.removeAll()
        hoveredNode = nil
        selectedNodeIDs.removeAll()
        primarySelectedNode = nil
        collector.clear()
        filterCriteria.reset()
        filteredSnapshot = .unfiltered
        activeVolume = nil
        refreshDashboard()
    }

    // MARK: - Navigation

    func navigateTo(_ node: ScanNode) {
        guard node.isDirectory else {
            selectNode(node, extending: false)
            return
        }
        guard node.id != currentNode?.id else { return }
        if let existing = currentNode {
            backStack.append(existing)
        }
        forwardStack.removeAll()
        currentNode = node
        hoveredNode = nil
        selectedNodeIDs.removeAll()
        primarySelectedNode = nil
        recomputeDerivedAnalytics()
    }

    func navigateUp() {
        guard let parent = currentNode?.parent else { return }
        navigateTo(parent)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        if let existing = currentNode {
            forwardStack.append(existing)
        }
        currentNode = previous
        hoveredNode = nil
        selectedNodeIDs.removeAll()
        primarySelectedNode = nil
        recomputeDerivedAnalytics()
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        if let existing = currentNode {
            backStack.append(existing)
        }
        currentNode = next
        hoveredNode = nil
        selectedNodeIDs.removeAll()
        primarySelectedNode = nil
        recomputeDerivedAnalytics()
    }

    // MARK: - Selection & Quick Look

    func selectNode(_ node: ScanNode, extending: Bool) {
        if extending {
            if selectedNodeIDs.contains(node.id) {
                selectedNodeIDs.remove(node.id)
                if primarySelectedNode?.id == node.id {
                    primarySelectedNode = nil
                }
            } else {
                selectedNodeIDs.insert(node.id)
                primarySelectedNode = node
            }
        } else {
            selectedNodeIDs = [node.id]
            primarySelectedNode = node
        }
        QuickLookController.shared.updateIfVisible(urls: [node.url])
    }

    func quickLookSelected(or fallback: ScanNode? = nil) {
        let target = fallback ?? primarySelectedNode ?? hoveredNode
        guard let node = target else { return }
        QuickLookController.shared.togglePreview(urls: [node.url])
    }

    func revealInFinder(_ node: ScanNode) {
        NSWorkspace.shared.activateFileViewerSelecting([node.url])
    }

    func copyPath(_ node: ScanNode) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(node.fullPath, forType: .string)
        showToast("Copied path to clipboard", icon: "doc.on.clipboard", style: .info)
    }

    // MARK: - Filtering

    func updateFilters(_ mutate: (inout FilterCriteria) -> Void, debounce: Bool = false) {
        mutate(&filterCriteria)
        applyFilters(debounce: debounce)
    }

    func toggleCategoryFilter(_ category: FileCategory) {
        updateFilters { criteria in
            if criteria.categories.contains(category) {
                criteria.categories.remove(category)
            } else {
                criteria.categories.insert(category)
            }
        }
    }

    func applySizeBucketFilter(_ bucket: SizeBucket) {
        updateFilters { criteria in
            if criteria.minSizeBytes == bucket.minBytes && criteria.maxSizeBytes == bucket.maxBytes {
                criteria.minSizeBytes = 0
                criteria.maxSizeBytes = nil
            } else {
                criteria.minSizeBytes = bucket.minBytes
                criteria.maxSizeBytes = bucket.maxBytes
            }
        }
    }

    func clearAllFilters() {
        filterCriteria.reset()
        applyFilters(debounce: false)
    }

    func applyFilters(debounce: Bool = false) {
        filterTask?.cancel()
        guard let root = scanResult?.root else {
            filteredSnapshot = .unfiltered
            return
        }

        let criteria = filterCriteria
        if !criteria.isActive {
            filteredSnapshot = .unfiltered
            isEvaluatingFilter = false
            recomputeDerivedAnalytics()
            return
        }

        isEvaluatingFilter = true
        filterTask = Task {
            if debounce {
                try? await Task.sleep(for: .milliseconds(140))
            }
            guard !Task.isCancelled else { return }
            let snapshot = await Task.detached(priority: .userInitiated) {
                FilterEngine.evaluate(root: root, criteria: criteria)
            }.value
            guard !Task.isCancelled else { return }
            self.filteredSnapshot = snapshot
            self.isEvaluatingFilter = false
            self.recomputeDerivedAnalytics()
        }
    }

    func recomputeDerivedAnalytics() {
        analyticsTask?.cancel()
        guard let scope = currentNode else {
            sizeDistribution = []
            topLargestFiles = []
            flatMatchingFiles = []
            flatMatchTotalCount = 0
            return
        }
        let snapshot = filteredSnapshot
        analyticsTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                let buckets = FilterEngine.sizeDistribution(in: scope, snapshot: snapshot)
                let flat = FilterEngine.flatMatchingFiles(in: scope, snapshot: snapshot, limit: 400)
                let top25 = Array(flat.files.prefix(25))
                return (buckets, flat.files, flat.totalMatches, top25)
            }.value
            guard !Task.isCancelled else { return }
            self.sizeDistribution = result.0
            self.flatMatchingFiles = result.1
            self.flatMatchTotalCount = result.2
            self.topLargestFiles = result.3
        }
    }

    // MARK: - Sorted Sidebar Rows

    func sortedSidebarNodes() -> [ScanNode] {
        guard let scope = currentNode else { return [] }

        let baseNodes: [ScanNode] = switch sidebarMode {
        case .hierarchy:
            filteredSnapshot.effectiveChildren(of: scope)
        case .flatFiles:
            flatMatchingFiles
        }

        let snapshot = filteredSnapshot
        let ascending = sortAscending

        return baseNodes.sorted { lhs, rhs in
            let comparison: ComparisonResult
            switch sortField {
            case .size:
                let ls = snapshot.effectiveSize(of: lhs)
                let rs = snapshot.effectiveSize(of: rhs)
                if ls != rs {
                    return ascending ? (ls < rs) : (ls > rs)
                }
                comparison = lhs.name.localizedStandardCompare(rhs.name)
            case .name:
                comparison = lhs.name.localizedStandardCompare(rhs.name)
            case .category:
                let lc = snapshot.effectiveCategory(of: lhs).displayName
                let rc = snapshot.effectiveCategory(of: rhs).displayName
                comparison = lc.localizedStandardCompare(rc)
            case .modified:
                if lhs.modificationDate != rhs.modificationDate {
                    return ascending ? (lhs.modificationDate < rhs.modificationDate) : (lhs.modificationDate > rhs.modificationDate)
                }
                comparison = lhs.name.localizedStandardCompare(rhs.name)
            case .items:
                let li = snapshot.effectiveFileCount(of: lhs)
                let ri = snapshot.effectiveFileCount(of: rhs)
                if li != ri {
                    return ascending ? (li < ri) : (li > ri)
                }
                comparison = lhs.name.localizedStandardCompare(rhs.name)
            }
            if comparison == .orderedSame {
                return lhs.id < rhs.id
            }
            return ascending ? (comparison == .orderedAscending) : (comparison == .orderedDescending)
        }
    }

    // MARK: - Collector Staging & Deletion

    func toggleStage(_ node: ScanNode) {
        if collector.isDirectlyStaged(node.id) {
            collector.remove(nodeID: node.id)
            return
        }
        stage(node)
    }

    func stage(_ node: ScanNode) {
        let outcome = collector.stage(node)
        switch outcome {
        case .added:
            showToast("Staged “\(node.name)” (\(ByteFormatting.compactString(from: node.allocatedSize)))", icon: "tray.and.arrow.down.fill", style: .info)
        case .addedAndSubsumedChildren(let count):
            showToast("Staged “\(node.name)” (replaced \(count) nested item\(count == 1 ? "" : "s"))", icon: "tray.and.arrow.down.fill", style: .info)
        case .alreadyStaged:
            break
        case .coveredByStagedAncestor(let ancestorName):
            showToast("Already included inside staged folder “\(ancestorName)”", icon: "checkmark.circle", style: .info)
        case .blockedProtectedPath(let reason):
            showToast(reason, icon: "hand.raised.fill", style: .warning)
        }
    }

    func stageSelectedNodes() {
        let candidates = sortedSidebarNodes().filter { selectedNodeIDs.contains($0.id) }
        if !candidates.isEmpty {
            var addedCount = 0
            for node in candidates {
                switch collector.stage(node) {
                case .added, .addedAndSubsumedChildren:
                    addedCount += 1
                case .blockedProtectedPath(let reason):
                    showToast(reason, icon: "hand.raised.fill", style: .warning)
                default:
                    break
                }
            }
            if addedCount > 0 {
                showToast("Staged \(ByteFormatting.countString(addedCount, singular: "item")) in Collector", icon: "tray.and.arrow.down.fill", style: .info)
            }
        } else if let primary = primarySelectedNode {
            stage(primary)
        }
    }

    func unstage(nodeID: UInt64) {
        collector.remove(nodeID: nodeID)
    }

    func clearCollector() {
        collector.clear()
    }

    func executeCollectorDeletion(mode: DeletionMode) {
        guard !collector.isEmpty, !isDeleting else { return }
        let itemsToDelete = collector.items
        runDeletion(items: itemsToDelete, mode: mode)
    }

    func executeImmediateTrash(for node: ScanNode) {
        guard !isDeleting else { return }
        if let reason = DeletionGuard.protectedReason(for: node.fullPath) {
            showToast(reason, icon: "hand.raised.fill", style: .warning)
            return
        }
        runDeletion(items: [CollectorItem(node: node)], mode: .moveToTrash)
    }

    private func runDeletion(items: [CollectorItem], mode: DeletionMode) {
        isDeleting = true
        deletionProgressText = mode == .moveToTrash ? "Moving to Trash…" : "Deleting permanently…"

        Task { [weak self] in
            guard let self else { return }
            let report = await DeletionService.execute(items: items, mode: mode) { [weak self] completed, total, name in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let verb = mode == .moveToTrash ? "Trashing" : "Deleting"
                    if completed < total {
                        self.deletionProgressText = "\(verb) \(completed + 1) of \(total): \(name)"
                    }
                }
            }

            // Prune succeeded nodes live from the in-memory tree.
            let succeededIDs = Set(report.succeeded.map(\.id))
            collector.remove(nodeIDs: succeededIDs)

            if let root = scanResult?.root, let focus = currentNode, !report.succeeded.isEmpty {
                let surviving = TreePruner.prune(
                    deletedNodes: report.succeeded.map(\.node),
                    root: root,
                    currentFocus: focus
                )
                self.currentNode = surviving
                self.backStack.removeAll { succeededIDs.contains($0.id) }
                self.forwardStack.removeAll { succeededIDs.contains($0.id) }
                self.selectedNodeIDs.subtract(succeededIDs)
                if let primary = self.primarySelectedNode, succeededIDs.contains(primary.id) {
                    self.primarySelectedNode = nil
                }
                if let hovered = self.hoveredNode, succeededIDs.contains(hovered.id) {
                    self.hoveredNode = nil
                }
                self.treeVersion &+= 1
                self.applyFilters(debounce: false)
                self.refreshDashboard()
                self.refreshActiveVolume()
            }

            self.isDeleting = false
            self.deletionProgressText = ""

            if !report.failed.isEmpty {
                self.lastDeletionFailureReport = report
            }

            if !report.succeeded.isEmpty {
                let verb = mode == .moveToTrash ? "Moved" : "Permanently deleted"
                let suffix = mode == .moveToTrash ? " to Trash" : ""
                let sizeText = ByteFormatting.compactString(from: report.reclaimedBytes)
                let countText = ByteFormatting.countString(report.succeeded.count, singular: "item")
                showToast("\(verb) \(countText)\(suffix) — reclaimed \(sizeText)", icon: "checkmark.circle.fill", style: .success)
            } else if let firstError = report.failed.first {
                showToast("Could not delete “\(firstError.item.name)”: \(firstError.message)", icon: "exclamationmark.triangle.fill", style: .warning)
            }
        }
    }

    // MARK: - Toast Helper

    func showToast(_ text: String, icon: String, style: ToastMessage.Style) {
        toastTask?.cancel()
        withAnimation(.spring(duration: 0.28)) {
            toast = ToastMessage(text: text, icon: icon, style: style)
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.toast = nil
            }
        }
    }
}
