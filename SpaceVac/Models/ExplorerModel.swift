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
    @Published var errorMessage: String?

    private var scanTask: Task<Void, Never>?
    private var scanID = UUID()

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

    func scan(url: URL? = nil, policy: ScanPolicy? = nil) {
        if let url {
            scanRoot = url.standardizedFileURL
            UserDefaults.standard.set(scanRoot.path, forKey: Self.lastRootKey)
        }

        scanTask?.cancel()
        let id = UUID()
        scanID = id
        let target = scanRoot

        isScanning = true
        root = nil
        stack = []
        selectedNode = nil
        scannedFiles = 0
        scannedBytes = 0
        lastScanDuration = 0
        errorMessage = nil

        let startedAt = Date()
        scanTask = Task { [weak self] in
            let effectivePolicy = policy ?? ScanPolicy.current
            let node = await DiskScanner.scan(root: target, policy: effectivePolicy) { progress in
                Task { @MainActor [weak self] in
                    guard let self, self.scanID == id, self.isScanning else { return }
                    self.scannedFiles = progress.files
                    self.scannedBytes = progress.bytes
                }
            }

            guard let self, self.scanID == id else { return }
            self.isScanning = false
            if let node {
                self.root = node
                self.stack = []
                self.selectedNode = node
                self.lastScanDuration = Date().timeIntervalSince(startedAt)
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
