import Foundation
import SwiftUI

@MainActor
final class ExplorerModel: ObservableObject {
    @Published private(set) var scanRoot: URL
    @Published private(set) var root: DiskNode?
    @Published private(set) var stack: [DiskNode] = []
    @Published private(set) var selectedNode: DiskNode?
    @Published private(set) var isScanning = false
    @Published private(set) var scannedFiles = 0
    @Published private(set) var scannedBytes: Int64 = 0
    @Published private(set) var lastScanDuration: TimeInterval = 0
    /// True while the tree on screen came from the disk cache. A fresh scan
    /// keeps running behind it and replaces the tree when it completes.
    @Published private(set) var isShowingCachedData = false
    @Published private(set) var cacheCreatedAt: Date?
    @Published private(set) var isCacheExpired = false
    @Published var errorMessage: String?

    private var scanTask: Task<Void, Never>?
    private var scanID = UUID()
    private var isLoadingCache = false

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

    func scan(url: URL? = nil, policy: ScanPolicy? = nil, useCache: Bool = true) {
        if let url {
            scanRoot = url.standardizedFileURL
            UserDefaults.standard.set(scanRoot.path, forKey: Self.lastRootKey)
        }

        scanTask?.cancel()
        let id = UUID()
        scanID = id
        let target = scanRoot
        let effectivePolicy = policy ?? ScanPolicy.current

        isScanning = true
        root = nil
        stack = []
        selectedNode = nil
        scannedFiles = 0
        scannedBytes = 0
        lastScanDuration = 0
        isShowingCachedData = false
        cacheCreatedAt = nil
        isCacheExpired = false
        errorMessage = nil

        // Decode the last completed scan off the main thread and put it on
        // screen before any partial result arrives. The live scan continues
        // in parallel and takes over when it finishes.
        isLoadingCache = useCache && ScanCache.isEnabled
        if isLoadingCache {
            Task.detached(priority: .utility) { [weak self] in
                let cached = ScanCache.load(root: target, policy: effectivePolicy)
                await MainActor.run {
                    guard let self, self.scanID == id else { return }
                    self.isLoadingCache = false
                    guard let cached, self.isScanning, self.root == nil else { return }
                    self.root = cached.node
                    self.selectedNode = cached.node
                    self.isShowingCachedData = true
                    self.cacheCreatedAt = cached.createdAt
                    self.isCacheExpired = cached.expired
                }
            }
        }

        let startedAt = Date()
        let live = UserDefaults.standard.object(forKey: "liveTreemap") as? Bool ?? true

        let progressHandler: (ScanProgress) -> Void = { progress in
            Task { @MainActor [weak self] in
                guard let self, self.scanID == id, self.isScanning else { return }
                self.scannedFiles = progress.files
                self.scannedBytes = progress.bytes
            }
        }
        let partialHandler: ((DiskNode) -> Void)? = live ? { partial in
            // Live tiles arrive on a background task; hop to MainActor and
            // only replace the root. Never touch stack/selectedNode so the
            // user can drill into a folder or preview while scanning.
            Task { @MainActor [weak self] in
                guard let self, self.scanID == id, self.isScanning else { return }
                // Keep the cached tree stable while the refresh runs; a shallow
                // partial tree would replace a full cached result with a flash.
                guard !self.isLoadingCache, !self.isShowingCachedData else { return }
                self.root = partial
                if self.selectedNode == nil {
                    self.selectedNode = partial
                }
            }
        } : nil

        scanTask = Task { [weak self] in
            let node = await DiskScanner.scan(
                root: target,
                policy: effectivePolicy,
                progress: progressHandler,
                onPartial: partialHandler
            )

            guard let self, self.scanID == id else { return }
            self.isLoadingCache = false
            self.isScanning = false
            if let node {
                self.root = node
                self.isShowingCachedData = false
                self.isCacheExpired = false
                self.cacheCreatedAt = nil
                if !self.stack.isEmpty, let deepest = self.stack.last {
                    // Re-resolve the user's drill-down path in the final tree
                    // so interaction during live updates is preserved.
                    if let hit = Self.find(path: PathUtils.canonical(deepest.url.path), in: node, trail: []) {
                        self.stack = hit.trail
                        self.selectedNode = hit.node
                    } else {
                        self.stack = []
                        self.selectedNode = node
                    }
                } else {
                    self.stack = []
                    self.selectedNode = node
                }
                self.lastScanDuration = Date().timeIntervalSince(startedAt)

                // A complete scan is the only source that refreshes the cache.
                Task.detached(priority: .utility) {
                    ScanCache.save(node: node, root: target, policy: effectivePolicy)
                }
            } else if !Task.isCancelled {
                self.errorMessage = "无法读取 \(target.path)。请检查目录权限后重试。"
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        scanID = UUID()
        isScanning = false
        isLoadingCache = false
        // If a cached tree is on screen, leave it in place so the user can
        // keep browsing instead of dropping back to an empty view.
        guard !isShowingCachedData else { return }
        root = nil
        stack = []
        selectedNode = nil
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
        guard let hit = Self.find(path: key, in: root, trail: []) else { return false }
        stack = hit.trail
        selectedNode = hit.node
        return true
    }

    private static func find(
        path: String,
        in node: DiskNode,
        trail: [DiskNode]
    ) -> (node: DiskNode, trail: [DiskNode])? {
        if PathUtils.canonical(node.url.path) == path {
            return (node, trail)
        }
        guard node.isDirectory else { return nil }
        for child in node.children {
            if let hit = find(path: path, in: child, trail: trail + [child]) {
                return hit
            }
        }
        return nil
    }
}
