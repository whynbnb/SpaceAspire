import Foundation

struct ScanProgress: Sendable {
    let files: Int
    let bytes: Int64
}

/// Recursive disk scanner. Directory sizes always include every byte on disk,
/// while individual file nodes below `fileNodeThreshold` are pruned to keep
/// the tree (and the treemap) responsive on huge folders.
///
/// Top-level entries are scanned concurrently via a task group. Every file
/// contributes its bytes to its top-level slot as soon as it is read, so the
/// live treemap shows large folders growing in real time instead of waiting
/// for an entire subtree to finish.
enum DiskScanner {
    static let fileNodeThreshold: Int64 = 64 * 1024

    private static let entryKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isSymbolicLinkKey
    ]

    private static let sizeKeys: Set<URLResourceKey> = [
        .totalFileAllocatedSizeKey
    ]

    private enum ScanEvent: Sendable {
        case entry(Int, DiskNode?)
        case refresh
    }

    nonisolated static func scan(
        root: URL,
        policy: ScanPolicy,
        cachedRoot: DiskNode? = nil,
        progress: @escaping @Sendable (ScanProgress) -> Void,
        onPartial: (@Sendable (DiskNode) async -> Void)? = nil
    ) async -> DiskNode? {
        let rootURL = root.standardizedFileURL
        let rootName = displayName(for: rootURL)
        let shared = SharedState(progress: progress)

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: Array(entryKeys),
            options: []
        ) else { return nil }

        var slots: [DiskNode] = []
        slots.reserveCapacity(entries.count)
        for entry in entries {
            if Task.isCancelled { return nil }
            if !policy.contains(entry), let node = shallowNode(for: entry) {
                slots.append(node)
            }
        }
        let cachedDirectories = cachedRoot?.children.reduce(into: [String: DiskNode]()) { directories, node in
            if node.isDirectory { directories[node.name] = node }
        } ?? [:]
        let baselines = slots.map { $0.isDirectory ? cachedDirectories[$0.name] ?? $0 : $0 }

        if let onPartial, cachedRoot == nil, !Task.isCancelled,
           let initial = partialRoot(url: rootURL, name: rootName, from: slots,
                                     hasPendingDirectories: slots.contains(where: \.isDirectory)) {
            await onPartial(initial)
        }

        let results = await withTaskCancellationHandler {
            await withTaskGroup(of: ScanEvent.self) { group in
                @Sendable func scanEntry(_ url: URL, at index: Int) async -> ScanEvent {
                    await withCheckedContinuation { continuation in
                        // Synchronous filesystem calls and recursive walks must
                        // not occupy the executor that publishes refresh batches.
                        DispatchQueue.global(qos: .utility).async {
                            let node = scanNode(url: url, policy: policy, shared: shared, slot: index)
                            continuation.resume(returning: .entry(index, node))
                        }
                    }
                }

                let workerCount = min(slots.count, max(2, min(8, ProcessInfo.processInfo.activeProcessorCount - 1)))
                // Start directory walks first, so sizes begin to accumulate even
                // when the root contains a long list of ordinary files.
                let workOrder = slots.indices.filter { slots[$0].isDirectory }
                    + slots.indices.filter { !slots[$0].isDirectory }
                var pending = workOrder.makeIterator()
                for index in workOrder.prefix(workerCount) {
                    let url = slots[index].url
                    group.addTask { await scanEntry(url, at: index) }
                    _ = pending.next()
                }

                // One consumer publishes snapshots in order, at most once
                // per batch, even when several directories finish together.
                var remaining = slots.count
                var completed: [Int: DiskNode] = [:]
                if onPartial != nil, remaining > 0 {
                    group.addTask { await refreshTick() }
                }
                while remaining > 0, !Task.isCancelled, let event = await group.next() {
                    switch event {
                    case let .entry(index, node):
                        completed[index] = node ?? slots[index]
                        remaining -= 1
                        if let next = pending.next(), !Task.isCancelled {
                            let url = slots[next].url
                            group.addTask { await scanEntry(url, at: next) }
                        }
                    case .refresh:
                        if let onPartial, !Task.isCancelled {
                            let running = shared.runningSizes()
                            var hasPendingDirectories = false
                            let nodes = baselines.enumerated().map { index, baseline in
                                if let finished = completed[index] { return finished }
                                guard baseline.isDirectory else { return baseline }
                                hasPendingDirectories = true

                                // Keep cached descendants browsable until their branch is done.
                                // A running total can prove growth, but not a decrease yet.
                                guard let size = running[index], size > baseline.size else { return baseline }
                                return DiskNode(
                                    url: baseline.url,
                                    name: baseline.name,
                                    displayName: baseline.displayName,
                                    isDirectory: true,
                                    size: size,
                                    fileCount: baseline.fileCount,
                                    children: baseline.children,
                                    hiddenBytes: baseline.hiddenBytes
                                )
                            }
                            if let partial = partialRoot(url: rootURL, name: rootName, from: nodes,
                                                         hasPendingDirectories: hasPendingDirectories) {
                                await onPartial(partial)
                            }
                            group.addTask { await refreshTick() }
                        }
                    }
                }
                group.cancelAll()
                return slots.enumerated().map { completed[$0.offset] ?? $0.element }
            }
        } onCancel: {
            shared.cancel()
        }

        if Task.isCancelled { return nil }
        return buildRoot(url: rootURL, name: rootName, from: results)
    }

    private static func refreshTick() async -> ScanEvent {
        try? await Task.sleep(for: .milliseconds(500))
        return .refresh
    }

    /// A node built only from the entry's own attributes — no subtree walk.
    private static func shallowNode(for url: URL) -> DiskNode? {
        guard let values = try? url.resourceValues(forKeys: entryKeys),
              values.isSymbolicLink != true else { return nil }
        let isDir = values.isDirectory == true
        let size = isDir ? 0 : allocatedSize(for: url)
        return DiskNode(
            url: url,
            name: displayName(for: url),
            isDirectory: isDir,
            size: size,
            fileCount: isDir ? 0 : 1,
            children: []
        )
    }

    private static func partialRoot(
        url: URL, name: String, from nodes: [DiskNode], hasPendingDirectories: Bool
    ) -> DiskNode? {
        let root = buildRoot(url: url, name: name, from: nodes)
        let visible = root.visibleChildren
        // A lone small file should not fill the whole map while directories
        // have yet to report any bytes. A completed scan may genuinely have one tile.
        if hasPendingDirectories, visible.count == 1, let only = visible.first,
           !only.isDirectory, only.size < 1024 * 1024 {
            return nil
        }
        return root
    }

    /// Builds a root node from the top-level entries collected so far.
    private static func buildRoot(
        url: URL,
        name: String,
        from nodes: [DiskNode]
    ) -> DiskNode {
        var children: [DiskNode] = []
        var totalSize: Int64 = 0
        var totalFiles = 0

        for node in nodes {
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

    /// Shared, lock-protected counters, progress reporting, and per-slot
    /// running byte totals for live tree updates.
    private final class SharedState: @unchecked Sendable {
        private let lock = NSLock()
        private let progress: @Sendable (ScanProgress) -> Void
        private var files = 0
        private var bytes: Int64 = 0
        private var lastEmit = Date()
        private var cancelledFlag = false
        private var running: [Int: Int64] = [:]

        init(progress: @escaping @Sendable (ScanProgress) -> Void) {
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

        func add(files: Int, bytes: Int64, slot: Int) {
            lock.lock()
            self.files += files
            self.bytes += bytes
            self.running[slot, default: 0] += bytes
            let now = Date()
            if now.timeIntervalSince(lastEmit) >= 0.12 {
                lastEmit = now
                let snapshot = ScanProgress(files: self.files, bytes: self.bytes)
                lock.unlock()
                progress(snapshot)
            } else {
                lock.unlock()
            }
        }

        func runningSizes() -> [Int: Int64] {
            lock.lock()
            defer { lock.unlock() }
            return running
        }
    }

    private static func scanNode(
        url: URL,
        policy: ScanPolicy,
        shared: SharedState,
        slot: Int
    ) -> DiskNode? {
        if shared.isCancelled { return nil }
        if policy.contains(url) { return nil }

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
                    slot: slot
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
            let size = allocatedSize(for: url)
            shared.add(files: 1, bytes: size, slot: slot)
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

    private static func allocatedSize(for url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: sizeKeys)
        return Int64(values?.totalFileAllocatedSize ?? 0)
    }

    private static func displayName(for url: URL) -> String {
        if url.path == "/" { return "Macintosh HD" }
        let last = url.lastPathComponent
        return last.isEmpty ? url.path : last
    }
}
