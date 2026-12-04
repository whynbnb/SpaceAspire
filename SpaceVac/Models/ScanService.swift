import Foundation

struct ScanProgress: Sendable {
    let files: Int
    let bytes: Int64
}

/// Recursive disk scanner. Directory sizes always include every byte on disk,
/// while individual file nodes below `fileNodeThreshold` are pruned to keep
/// the tree (and the treemap) responsive on huge folders.
///
/// Top-level entries are scanned concurrently via a task group. On folders
/// with many subdirectories this is several times faster than a serial walk,
/// while each subtree is still walked synchronously to avoid per-file task
/// overhead.
///
/// TCC-sensitive paths are filtered out **before** any resource values are
/// requested. `contentsOfDirectory` is called with `includingPropertiesForKeys:
/// nil` so merely listing a directory never touches protected children.
enum DiskScanner {
    static let fileNodeThreshold: Int64 = 64 * 1024

    /// Keys prefetched during directory listing. `totalFileAllocatedSizeKey`
    /// is intentionally omitted: requesting it on a directory may require
    /// reading its contents, which triggers TCC prompts for media libraries.
    private static let entryKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isSymbolicLinkKey
    ]

    private static let sizeKeys: Set<URLResourceKey> = [
        .totalFileAllocatedSizeKey
    ]

    nonisolated static func scan(
        root: URL,
        policy: ScanPolicy,
        progress: @escaping (ScanProgress) -> Void,
        onPartial: ((DiskNode) -> Void)? = nil
    ) async -> DiskNode? {
        let rootURL = root.standardizedFileURL
        let rootName = displayName(for: rootURL)
        let shared = SharedState(progress: progress)

        let entries = (try? FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: Array(entryKeys),
            options: []
        )) ?? []
        let validEntries = entries.filter { !policy.contains($0) }

        // Emit an immediate skeleton so the first screen appears without
        // waiting for any subtree to finish. Direct children are cheap to
        // inspect; directories get a tiny placeholder until their real size
        // arrives from the concurrent scan.
        if let onPartial, !Task.isCancelled {
            var skeleton: [(Int, DiskNode?)] = []
            skeleton.reserveCapacity(validEntries.count)
            for (index, entry) in validEntries.enumerated() {
                guard let values = try? entry.resourceValues(forKeys: entryKeys),
                      values.isSymbolicLink != true else { continue }
                let isDir = values.isDirectory == true
                let size: Int64
                if isDir {
                    size = 1
                } else {
                    let detail = try? entry.resourceValues(forKeys: sizeKeys)
                    size = Int64(detail?.totalFileAllocatedSize ?? 1)
                }
                let node = DiskNode(
                    url: entry,
                    name: displayName(for: entry),
                    isDirectory: isDir,
                    size: max(1, size),
                    fileCount: isDir ? 0 : 1,
                    children: []
                )
                skeleton.append((index, node))
            }
            onPartial(buildRoot(url: rootURL, name: rootName, from: skeleton))
        }

        let results = await withTaskCancellationHandler {
            await withTaskGroup(of: (Int, DiskNode?).self) { group in
                for (index, entry) in validEntries.enumerated() {
                    group.addTask {
                        let node = scanNode(
                            url: entry,
                            policy: policy,
                            shared: shared,
                            isRoot: false
                        )
                        return (index, node)
                    }
                }

                var collected: [(Int, DiskNode?)] = []
                collected.reserveCapacity(validEntries.count)
                var lastPartial = Date()

                for await result in group {
                    collected.append(result)

                    if let onPartial, !Task.isCancelled {
                        // Throttle partial tree updates to keep UI responsive.
                        let now = Date()
                        let isLast = collected.count == validEntries.count
                        if isLast || now.timeIntervalSince(lastPartial) >= 0.18 {
                            lastPartial = now
                            onPartial(buildRoot(
                                url: rootURL,
                                name: rootName,
                                from: collected
                            ))
                        }
                    }
                }
                return collected
            }
        } onCancel: {
            shared.cancel()
        }

        if Task.isCancelled { return nil }
        return buildRoot(url: rootURL, name: rootName, from: results)
    }

    /// Builds a root node from the top-level results collected so far. Used
    /// both for throttled live updates and for the final complete tree.
    private static func buildRoot(
        url: URL,
        name: String,
        from collected: [(Int, DiskNode?)]
    ) -> DiskNode {
        let sorted = collected.sorted { $0.0 < $1.0 }
        var children: [DiskNode] = []
        var totalSize: Int64 = 0
        var totalFiles = 0

        for (_, node) in sorted {
            guard let node else { continue }
            totalSize += node.size
            totalFiles += node.fileCount
            if node.isDirectory || node.size >= fileNodeThreshold {
                children.append(node)
            }
        }

        children.sort { lhs, rhs in
            if lhs.size == rhs.size {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return lhs.size > rhs.size
        }

        let childBytes = children.reduce(Int64(0)) { $0 + $1.size }
        return DiskNode(
            url: url,
            name: name,
            isDirectory: true,
            size: totalSize,
            fileCount: totalFiles,
            children: children,
            hiddenBytes: max(0, totalSize - childBytes)
        )
    }

    /// Shared, lock-protected counters and progress reporting for the
    /// concurrent workers.
    private final class SharedState: @unchecked Sendable {
        private let lock = NSLock()
        private let progress: (ScanProgress) -> Void
        private var files = 0
        private var bytes: Int64 = 0
        private var lastEmittedFiles = 0
        private var lastEmit = Date()
        private var cancelledFlag = false

        init(progress: @escaping (ScanProgress) -> Void) {
            self.progress = progress
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelledFlag
        }

        func cancel() {
            lock.lock()
            cancelledFlag = true
            lock.unlock()
        }

        func add(files: Int, bytes: Int64) {
            lock.lock()
            self.files += files
            self.bytes += bytes
            let now = Date()
            let shouldEmit = self.files - lastEmittedFiles >= 200
                || now.timeIntervalSince(lastEmit) >= 0.12
            if shouldEmit {
                lastEmittedFiles = self.files
                lastEmit = now
                let snapshot = ScanProgress(files: self.files, bytes: self.bytes)
                lock.unlock()
                progress(snapshot)
            } else {
                lock.unlock()
            }
        }
    }

    private static func scanNode(
        url: URL,
        policy: ScanPolicy,
        shared: SharedState,
        isRoot: Bool
    ) -> DiskNode? {
        if shared.isCancelled { return nil }
        // Filter before touching the path with any resourceValues call.
        if !isRoot && policy.contains(url) { return nil }

        guard let values = try? url.resourceValues(forKeys: entryKeys) else { return nil }
        if values.isSymbolicLink == true { return nil }

        let name = displayName(for: url)

        if values.isDirectory == true {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: Array(entryKeys),
                options: []
            )) ?? []

            var children: [DiskNode] = []
            children.reserveCapacity(entries.count)
            var totalSize: Int64 = 0
            var totalFiles = 0

            for entry in entries {
                if shared.isCancelled { return nil }
                guard let child = scanNode(
                    url: entry,
                    policy: policy,
                    shared: shared,
                    isRoot: false
                ) else { continue }
                totalSize += child.size
                totalFiles += child.fileCount

                if child.isDirectory {
                    children.append(child)
                } else if child.size >= fileNodeThreshold {
                    children.append(child)
                }
            }

            children.sort { lhs, rhs in
                if lhs.size == rhs.size {
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                return lhs.size > rhs.size
            }

            let childBytes = children.reduce(Int64(0)) { $0 + $1.size }
            return DiskNode(
                url: url,
                name: name,
                isDirectory: true,
                size: totalSize,
                fileCount: totalFiles,
                children: children,
                hiddenBytes: max(0, totalSize - childBytes)
            )
        } else {
            let sizeValues = try? url.resourceValues(forKeys: sizeKeys)
            let size = Int64(sizeValues?.totalFileAllocatedSize ?? 0)
            shared.add(files: 1, bytes: size)
            return DiskNode(
                url: url,
                name: name,
                isDirectory: false,
                size: size,
                fileCount: 1,
                children: [],
                hiddenBytes: size < fileNodeThreshold ? size : 0
            )
        }
    }

    private static func displayName(for url: URL) -> String {
        if url.path == "/" { return "Macintosh HD" }
        let last = url.lastPathComponent
        return last.isEmpty ? url.path : last
    }
}
