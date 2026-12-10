import Foundation
import SwiftUI

/// How a scan should use the persisted snapshot.
///
/// Both modes load a snapshot when one exists so its checkpoint can seed an
/// incremental refresh. They differ only in what the user sees while the
/// refresh runs:
///
/// - `showSnapshot` puts the snapshot on screen immediately. Used when
///   launching or navigating to a location.
/// - `baselineOnly` keeps the current tree on screen and uses the in-memory
///   raw tree (or a loaded snapshot when no baseline exists) for an
///   incremental refresh. Used for refreshes that must not resurrect content
///   that is known to be stale, such as after a deletion.
enum ScanCacheUsage: Sendable {
    case showSnapshot
    case baselineOnly
}

@MainActor
final class ExplorerModel: ObservableObject {
    @Published private(set) var scanRoot: URL
    @Published private(set) var root: DiskNode?
    @Published private(set) var stack: [DiskNode] = []
    @Published private(set) var selectedNode: DiskNode?
    @Published private(set) var isScanning = false
    @Published private(set) var isIncrementalScan = false
    @Published private(set) var treeRevision = 0
    @Published private(set) var lastScanDuration: TimeInterval = 0
    let progress = ScanProgressStore()
    /// True until the displayed snapshot has been fully refreshed.
    @Published private(set) var isShowingCachedData = false
    @Published private(set) var cacheCreatedAt: Date?
    @Published private(set) var isCacheExpired = false
    /// Set when the user switches to a sidebar location that is missing on
    /// disk. The main pane shows this instead of the previous tree.
    @Published private(set) var unavailablePath: String?
    @Published var errorMessage: String?

    private var scanTask: Task<Void, Never>?
    private var cacheLoadTask: Task<ScanCache.CachedScan?, Never>?
    private var journalTask: Task<(ScanJournal?, ScanChanges?), Never>?
    private var scanID = UUID()
    private var presentationEvaluator: ScanRuleEvaluator?
    /// A refresh keeps the existing tree and drill path on screen while the
    /// new scan runs, then swaps in the refreshed nodes at the same level.
    private var keepsNavigationDuringScan = false

    /// Raw tree plus checkpoint for the next incremental refresh. Keeping the
    /// already-displayed tree in memory avoids decoding a second copy of a
    /// large snapshot for `⌘R`, settings refreshes and deletions.
    private struct Baseline {
        let root: DiskNode
        let path: String
        let policyIdentity: String
        let checkpoint: ScanCheckpoint?
    }

    private var baseline: Baseline?

    private static let lastRootKey = "lastScanRootPath"

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        if let saved = UserDefaults.standard.string(forKey: Self.lastRootKey),
           FileManager.default.fileExists(atPath: saved) {
            self.scanRoot = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            self.scanRoot = home
        }
    }

    var current: DiskNode? {
        stack.last ?? root
    }

    var breadcrumb: [DiskNode] {
        guard let root else { return [] }
        return [root] + stack
    }

    func scan(url: URL? = nil, policy: ScanPolicy? = nil,
              cache: ScanCacheUsage = .showSnapshot, keepNavigation: Bool = false,
              invalidatedPaths: [String] = []) {
        if let url {
            scanRoot = url.resolvingSymlinksInPath().standardizedFileURL
            UserDefaults.standard.set(scanRoot.path, forKey: Self.lastRootKey)
        } else {
            scanRoot = scanRoot.resolvingSymlinksInPath().standardizedFileURL
        }

        scanTask?.cancel()
        cacheLoadTask?.cancel()
        journalTask?.cancel()
        cacheLoadTask = nil
        journalTask = nil
        let id = UUID()
        scanID = id
        let target = scanRoot
        let effectivePolicy = policy ?? ScanPolicy.current
        presentationEvaluator = effectivePolicy.ruleEvaluator
        keepsNavigationDuringScan = keepNavigation
        unavailablePath = nil

        isScanning = true
        isIncrementalScan = false
        if !keepNavigation {
            root = nil
            stack = []
            selectedNode = nil
            baseline = nil
        }
        progress.reset()
        lastScanDuration = 0
        isShowingCachedData = false
        cacheCreatedAt = nil
        isCacheExpired = false
        errorMessage = nil

        let policyIdentity = effectivePolicy.cacheIdentity
        let showSnapshot = cache == .showSnapshot
        let existingBaseline = baseline.flatMap {
            $0.path == target.path && $0.policyIdentity == policyIdentity ? $0 : nil
        }
        // Navigation shows a snapshot; refreshes reuse the in-memory tree and
        // only decode the snapshot when no usable baseline exists.
        let loadCache = ScanCache.isEnabled && (showSnapshot || existingBaseline == nil)
        let defaults = UserDefaults.standard
        let live = Self.effectiveLiveTreemap(defaults: defaults)

        let progressHandler: @Sendable (ScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                guard let self, self.scanID == id, self.isScanning else { return }
                self.progress.apply(progress)
            }
        }
        let partialHandler: @Sendable (DiskNode) async -> Void = { @MainActor [weak self] partial in
            guard let self, self.scanID == id else { return }
            // Keep the current level on screen during a refresh; the finished
            // tree is swapped in below with the same drill path.
            guard !keepNavigation else { return }
            // Flatten live snapshots too. Matching branches that have already
            // finished appear as top-level tiles while the rest of the disk is
            // still scanning, instead of waiting for the final snapshot.
            self.showTree(partial, animate: self.root != nil)
        }

        scanTask = Task(priority: .utility) { [weak self] in
            // Put the previous snapshot on screen before applying any live batches.
            var cached: ScanCache.CachedScan?
            if loadCache {
                let task = Task.detached(priority: .utility) {
                    ScanCache.load(root: target, policy: effectivePolicy)
                }
                self?.cacheLoadTask = task
                cached = await task.value
                guard let self else { return }
                if self.scanID == id { self.cacheLoadTask = nil }
                guard self.scanID == id, !Task.isCancelled else { return }
                if let cached, showSnapshot {
                    self.showTree(cached.node, animate: false)
                    self.isShowingCachedData = true
                    self.cacheCreatedAt = cached.createdAt
                    self.isCacheExpired = cached.expired
                }
            }

            var activeBaseline = existingBaseline
            if let cached {
                activeBaseline = Baseline(root: cached.node, path: target.path,
                                          policyIdentity: policyIdentity,
                                          checkpoint: cached.checkpoint)
                self?.baseline = activeBaseline
            }

            let startedAt = Date()
            // A checkpoint is useful even when the displayed snapshot is older
            // than the preferred lifetime: the journal itself enforces a daily
            // full verification, so use it whenever it is still valid.
            let previous = activeBaseline?.checkpoint
            let journalTask = Task.detached(priority: .utility) { () -> (ScanJournal?, ScanChanges?) in
                guard !Task.isCancelled else { return (nil, nil) }
                guard let journal = ScanJournal(root: target, policy: effectivePolicy) else {
                    return (nil, nil)
                }
                guard let previous else { return (journal, nil) }
                let changes = await journal.changes(since: previous, root: target, policy: effectivePolicy)
                guard !Task.isCancelled else { return (nil, nil) }
                return (journal, changes?.needsFullWalk("") == true ? nil : changes)
            }
            self?.journalTask = journalTask
            let journal = await journalTask.value
            guard let self else { return }
            if self.scanID == id { self.journalTask = nil }
            guard self.scanID == id, !Task.isCancelled else { return }
            let (cursor, journalChanges) = journal
            var changes = journalChanges
            // A deletion performed by this app is a known change. Keep it in
            // the incremental path even when no journal cursor is available,
            // instead of falling back to a full walk of the whole root.
            for path in invalidatedPaths {
                if changes == nil { changes = ScanChanges() }
                changes?.mark(path, recursively: false)
            }
            self.isIncrementalScan = activeBaseline != nil && changes != nil
            let result = await DiskScanner.scan(
                root: target,
                policy: effectivePolicy,
                cachedRoot: activeBaseline?.root,
                changes: changes,
                trackHardLinks: cursor != nil,
                progress: progressHandler,
                onPartial: live ? partialHandler : nil
            )

            guard self.scanID == id, !Task.isCancelled else { return }
            self.isScanning = false
            self.keepsNavigationDuringScan = false
            if let result {
                self.showTree(result.node, animate: live && self.root != nil)
                self.isShowingCachedData = false
                self.isCacheExpired = false
                self.cacheCreatedAt = nil
                self.lastScanDuration = Date().timeIntervalSince(startedAt)

                let fullScanAt = changes == nil ? startedAt : previous?.fullScanAt ?? startedAt
                let checkpoint = cursor?.checkpoint(fullScanAt: fullScanAt,
                                                    retryPaths: result.retryPaths,
                                                    hardLinkPaths: result.hardLinkPaths)
                self.baseline = Baseline(root: result.node, path: target.path,
                                         policyIdentity: policyIdentity,
                                         checkpoint: checkpoint)
                if changes?.isEmpty != true {
                    ScanCache.save(node: result.node, root: target, policy: effectivePolicy,
                                   checkpoint: checkpoint)
                }
            } else if FileManager.default.fileExists(atPath: target.path) {
                self.errorMessage = L("无法读取 \(target.path)。请检查目录权限后重试。",
                                      "Unable to read \(target.path). Check folder permissions and try again.")
            } else {
                // The scanned folder itself disappeared. Show the missing
                // state so its parent breadcrumb can still be used.
                self.showUnavailable(path: target.path)
            }
            self.isIncrementalScan = false
        }
    }

    private func showTree(_ rawNode: DiskNode, animate: Bool, flattenRuleMatches: Bool = true) {
        let node = flattenRuleMatches
            ? (presentationEvaluator?.flattenedRoot(rawNode) ?? rawNode)
            : rawNode
        // Keep the same drill-down path as its contents refresh. If a folder
        // was removed, fall back to its nearest surviving ancestor.
        var refreshedStack: [DiskNode] = []
        var current = node
        for folder in stack {
            guard let fresh = current.children.first(where: {
                $0.isDirectory && $0.path == folder.path
            }) else { break }
            refreshedStack.append(fresh)
            current = fresh
        }

        let selection = selectedNode.flatMap { selected in
            current.children.first { $0.path == selected.path }
        } ?? current
        let animation = animate && AppSettings.animationsEnabled
            ? Animation.spring(response: 0.42, dampingFraction: 0.82, blendDuration: 0.15)
            : nil
        withAnimation(animation) {
            root = node
            if !stack.isEmpty { stack = refreshedStack }
            selectedNode = selection
            treeRevision &+= 1
        }
    }

    /// Drops the in-memory incremental baseline so the next refresh cannot
    /// reuse a tree the user just invalidated from Settings → Cache.
    func resetIncrementalBaseline() {
        baseline = nil
    }

    func cancelScan() {
        scanTask?.cancel()
        cacheLoadTask?.cancel()
        journalTask?.cancel()
        scanTask = nil
        cacheLoadTask = nil
        journalTask = nil
        scanID = UUID()
        isScanning = false
        isIncrementalScan = false
        // A cancelled refresh keeps the previous tree at the current level.
        if keepsNavigationDuringScan {
            keepsNavigationDuringScan = false
            return
        }
        // Keep the partially refreshed snapshot available for browsing.
        guard !isShowingCachedData else { return }
        root = nil
        stack = []
        selectedNode = nil
        baseline = nil
    }

    /// Switches to a location that is not on disk. The previous tree is
    /// cleared so the main pane cannot keep showing unrelated content.
    func showUnavailable(path: String) {
        scanTask?.cancel()
        cacheLoadTask?.cancel()
        journalTask?.cancel()
        scanTask = nil
        cacheLoadTask = nil
        journalTask = nil
        scanID = UUID()
        isScanning = false
        isIncrementalScan = false
        keepsNavigationDuringScan = false
        isShowingCachedData = false
        cacheCreatedAt = nil
        isCacheExpired = false
        lastScanDuration = 0
        progress.reset()
        root = nil
        stack = []
        selectedNode = nil
        presentationEvaluator = nil
        baseline = nil
        errorMessage = nil
        unavailablePath = PathUtils.canonical(path)
    }

    func select(_ node: DiskNode?) {
        selectedNode = node
    }

    func open(_ node: DiskNode) {
        guard node.isDirectory else {
            selectedNode = node
            return
        }
        stack.append(node)
        selectedNode = node
    }

    func goUp() {
        guard !stack.isEmpty else { return }
        stack.removeLast()
        selectedNode = current
    }

    func jump(to index: Int) {
        guard index >= 0, index < breadcrumb.count else { return }
        if index == 0 {
            stack = []
        } else {
            stack = Array(breadcrumb[1...index])
        }
        selectedNode = current
    }

    /// Moves the treemap to `path` when that folder is already part of the
    /// scanned tree. Returns false when it is outside the current scan or has
    /// been pruned from the tree.
    @discardableResult
    func navigateIfAvailable(path: String) -> Bool {
        guard let root else { return false }
        let key = PathUtils.canonical(path)

        // Drilling from the treemap almost always targets a descendant of the
        // current folder. Walk down from here instead of searching the entire
        // tree so a double-click stays fast even for very large scans.
        if let start = current,
           let trail = Self.trail(from: start, to: key) {
            unavailablePath = nil
            stack.append(contentsOf: trail.dropFirst())
            selectedNode = trail.last
            return true
        }

        var trail: [DiskNode] = []
        guard let hit = Self.find(path: key, in: root, trail: &trail) else { return false }
        unavailablePath = nil
        stack = trail
        selectedNode = hit
        return true
    }

    /// Returns the path of nodes from `start` down to `path` when the target is
    /// at or below the starting node. Uses child lookup per path component, so
    /// its cost depends on depth and sibling counts rather than total nodes.
    private static func trail(from start: DiskNode, to path: String) -> [DiskNode]? {
        let startPath = PathUtils.canonical(start.path)
        let target = PathUtils.canonical(path)
        if target == startPath { return [start] }
        guard target.hasPrefix(startPath + "/") else { return nil }
        var cursor = start
        var trail: [DiskNode] = [start]
        for component in target.dropFirst(startPath.count + 1).split(separator: "/") {
            guard let next = cursor.children.first(where: { $0.name == component }) else {
                return nil
            }
            trail.append(next)
            cursor = next
        }
        return cursor.path == target ? trail : nil
    }

    private static func find(
        path: String,
        in node: DiskNode,
        trail: inout [DiskNode]
    ) -> DiskNode? {
        if node.path == path {
            return node
        }
        guard node.isDirectory else { return nil }
        for child in node.children {
            trail.append(child)
            if let hit = find(path: path, in: child, trail: &trail) {
                return hit
            }
            trail.removeLast()
        }
        return nil
    }

    /// A selected custom group can override progressive tile updates.
    /// Otherwise the app-wide Settings → Display value applies.
    private static func effectiveLiveTreemap(defaults: UserDefaults) -> Bool {
        let global = defaults.object(forKey: "liveTreemap") == nil
            || defaults.bool(forKey: "liveTreemap")
        guard let id = ScanRuleStore.selectedGroupID,
              let group = ScanRuleStore.groups.first(where: { $0.id == id }),
              let override = group.display.liveTreemap else { return global }
        return override
    }
}
