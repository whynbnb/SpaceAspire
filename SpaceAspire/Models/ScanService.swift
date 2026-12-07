import Foundation

struct ScanProgress: Sendable {
    let files: Int
    let bytes: Int64
}

struct ScanResult: Sendable {
    let node: DiskNode
    let retryPaths: Set<String>
    let hardLinkPaths: Set<String>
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
        .isSymbolicLinkKey,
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
        changes: ScanChanges? = nil,
        trackHardLinks: Bool = false,
        progress: @escaping @Sendable (ScanProgress) -> Void,
        onPartial: (@Sendable (DiskNode) async -> Void)? = nil
    ) async -> ScanResult? {
        if let cachedRoot, changes?.isEmpty == true, !Task.isCancelled {
            return ScanResult(node: cachedRoot, retryPaths: [], hardLinkPaths: [])
        }
        let rootURL = root.resolvingSymlinksInPath().standardizedFileURL
        let rootPath = PathUtils.canonical(rootURL.path)
        let rootName = displayName(for: rootURL)
        let shared = SharedState(trackHardLinks: trackHardLinks, progress: progress)
        let rootFilter = policy.children(of: rootPath)
        let rootExcluded = policy.contains(URL(fileURLWithPath: rootPath, isDirectory: true))

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: shared.entryKeyArray,
            options: []
        ) else { return nil }

        var slots: [DiskNode] = []
        slots.reserveCapacity(entries.count)
        var rootHasHardLinks = false
        for entry in entries {
            if Task.isCancelled { return nil }
            let name = component(of: entry)
            if rootExcluded { continue }
            guard let values = try? entry.resourceValues(forKeys: shared.entryKeys) else {
                shared.retryDirectory("")
                continue
            }
            if !rootFilter.keeps(name, isDirectory: values.isDirectory == true) { continue }
            if values.isSymbolicLink == true { continue }
            let isDirectory = values.isDirectory == true
            if !isDirectory, shared.shouldRecheck(values) { rootHasHardLinks = true }
            let size = isDirectory ? 0 : Int64(values.totalFileAllocatedSize ?? 0)
            slots.append(DiskNode(path: joining(rootPath, name), name: name,
                                  isDirectory: isDirectory, size: size,
                                  fileCount: isDirectory ? 0 : 1))
        }
        if rootHasHardLinks { shared.recordHardLinks(in: "") }
        let directFiles = slots.filter { !$0.isDirectory }
        shared.add(files: directFiles.count, bytes: directFiles.reduce(0) { $0 + $1.size }, slot: -1)
        let cachedDirectories = cachedRoot?.children.reduce(into: [String: DiskNode]()) { directories, node in
            if node.isDirectory { directories[node.name] = node }
        } ?? [:]
        let baselines = slots.map { $0.isDirectory ? cachedDirectories[$0.name] ?? $0 : $0 }

        if let onPartial, cachedRoot == nil, !Task.isCancelled,
           let initial = partialRoot(path: rootPath, name: rootName, from: slots,
                                     hasPendingDirectories: slots.contains(where: \.isDirectory)) {
            await onPartial(initial)
        }

        let results = await withTaskCancellationHandler {
            await withTaskGroup(of: ScanEvent.self) { group in
                let rescanAll = changes?.needsFullWalk("") == true
                @Sendable func scanEntry(_ url: URL, at index: Int, absolutePath: String) async -> ScanEvent {
                    await withCheckedContinuation { continuation in
                        // Synchronous filesystem calls and recursive walks must
                        // not occupy the executor that publishes refresh batches.
                        DispatchQueue.global(qos: .utility).async {
                            let cached = baselines[index]
                            let builder = NodeStore(rootPath: absolutePath)
                            let record = builder.reserve(parent: -1)
                            let node = scanDirectory(url: url, name: cached.name, path: cached.name,
                                                     absolutePath: absolutePath,
                                                     policy: policy, cached: cached, changes: rescanAll ? nil : changes,
                                                     shared: shared, slot: index,
                                                     builder: builder, record: record)
                            builder.compact()
                            continuation.resume(returning: .entry(index, node))
                        }
                    }
                }

                var completed: [Int: DiskNode] = [:]
                let workOrder = slots.indices.filter { index in
                    let entry = slots[index]
                    if entry.isDirectory {
                        if !rescanAll, let changes, !changes.affects(entry.name),
                           let cached = cachedDirectories[entry.name] {
                            completed[index] = cached
                            return false
                        }
                        return true
                    }
                    completed[index] = entry
                    return false
                }
                let workerCount = min(workOrder.count, max(2, min(8, ProcessInfo.processInfo.activeProcessorCount - 1)))
                var pending = workOrder.makeIterator()
                for index in workOrder.prefix(workerCount) {
                    let url = slots[index].url
                    let absolutePath = slots[index].path
                    group.addTask { await scanEntry(url, at: index, absolutePath: absolutePath) }
                    _ = pending.next()
                }

                // One consumer publishes snapshots in order, at most once
                // per batch, even when several directories finish together.
                var remaining = workOrder.count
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
                            let absolutePath = slots[next].path
                            group.addTask { await scanEntry(url, at: next, absolutePath: absolutePath) }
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
                                    path: baseline.path,
                                    name: baseline.name,
                                    displayName: baseline.displayName,
                                    isDirectory: true,
                                    size: size,
                                    fileCount: baseline.fileCount,
                                    children: baseline.children,
                                    hiddenBytes: baseline.hiddenBytes
                                )
                            }
                            if let partial = partialRoot(path: rootPath, name: rootName, from: nodes,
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
        return ScanResult(node: buildRoot(path: rootPath, name: rootName, from: results), retryPaths: shared.retryPaths,
                          hardLinkPaths: shared.hardLinkPaths)
    }

    private static func refreshTick() async -> ScanEvent {
        try? await Task.sleep(for: .milliseconds(500))
        return .refresh
    }

    private static func partialRoot(
        path: String, name: String, from nodes: [DiskNode], hasPendingDirectories: Bool
    ) -> DiskNode? {
        let root = buildRoot(path: path, name: name, from: nodes)
        // A lone small file should not fill the whole map while directories
        // have yet to report any bytes. A completed scan may genuinely have one tile.
        if hasPendingDirectories, root.visibleChildCount == 1,
           let only = root.children.first(where: { $0.size > 0 }),
           !only.isDirectory, only.size < 1024 * 1024 {
            return nil
        }
        return root
    }

    /// Builds a root node from the top-level entries collected so far.
    private static func buildRoot(
        path: String,
        name: String,
        from nodes: [DiskNode]
    ) -> DiskNode {
        var children: [DiskNode] = []
        var totalSize: Int64 = 0
        var totalFiles = 0

        for node in nodes {
            totalSize += node.size
            totalFiles += node.fileCount
            if node.isDirectory ? node.size > 0 : node.size >= fileNodeThreshold {
                children.append(node)
            }
        }

        children.sort { lhs, rhs in
            if lhs.size == rhs.size {
                return lhs.name < rhs.name
            }
            return lhs.size > rhs.size
        }

        let childBytes = children.reduce(Int64(0)) { $0 + $1.size }
        return DiskNode(
            path: path,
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
        let entryKeys: Set<URLResourceKey>
        let entryKeyArray: [URLResourceKey]
        private let trackHardLinks: Bool
        private let lock = NSLock()
        private let progress: @Sendable (ScanProgress) -> Void
        private var files = 0
        private var bytes: Int64 = 0
        private var lastEmit = Date()
        private var cancelledFlag = false
        private var running: [Int: Int64] = [:]
        private var failedDirectories: Set<String> = []
        private var linkedDirectories: Set<String> = []

        init(trackHardLinks: Bool, progress: @escaping @Sendable (ScanProgress) -> Void) {
            self.trackHardLinks = trackHardLinks
            self.entryKeys = trackHardLinks ? DiskScanner.entryKeys.union([.linkCountKey]) : DiskScanner.entryKeys
            self.entryKeyArray = Array(self.entryKeys)
            self.progress = progress
        }

        func shouldRecheck(_ values: URLResourceValues) -> Bool {
            trackHardLinks && values.linkCount != 1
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

        func retryDirectory(_ path: String) {
            lock.lock()
            failedDirectories.insert(path)
            lock.unlock()
        }

        var retryPaths: Set<String> {
            lock.lock()
            defer { lock.unlock() }
            return failedDirectories
        }

        func recordHardLinks(in path: String) {
            lock.lock()
            linkedDirectories.insert(path)
            lock.unlock()
        }

        var hardLinkPaths: Set<String> {
            lock.lock()
            defer { lock.unlock() }
            return linkedDirectories
        }
    }

    private static func scanDirectory(
        url: URL,
        name: String,
        path: String,
        absolutePath: String,
        policy: ScanPolicy,
        cached: DiskNode?,
        changes: ScanChanges?,
        shared: SharedState,
        slot: Int,
        builder: NodeStore,
        record: Int32
    ) -> DiskNode? {
        if shared.isCancelled { return nil }
        // Foundation returns autoreleased URLs and resource values for every
        // entry. Without a pool at each directory boundary those objects pile
        // up for the whole lifetime of one top-level worker and can add
        // hundreds of megabytes while a large folder is being scanned.
        return autoreleasepool {
            scanDirectoryBody(url: url, name: name, path: path, absolutePath: absolutePath,
                              policy: policy, cached: cached, changes: changes, shared: shared, slot: slot,
                              builder: builder, record: record)
        }
    }

    private static func scanDirectoryBody(
        url: URL,
        name: String,
        path: String,
        absolutePath: String,
        policy: ScanPolicy,
        cached: DiskNode?,
        changes: ScanChanges?,
        shared: SharedState,
        slot: Int,
        builder: NodeStore,
        record: Int32
    ) -> DiskNode? {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: shared.entryKeyArray, options: []
        ) else {
            shared.retryDirectory(path)
            let displayName = DiskNode.finderName(for: absolutePath, fallback: name)
            builder.finish(record, name: name, displayName: displayName, isDirectory: true,
                           size: 0, fileCount: 0, hiddenBytes: 0)
            return DiskNode(store: builder, index: record)
        }
        let changes = changes?.needsFullWalk(path) == true ? nil : changes
        let cachedDirectories = changes == nil ? [:] : cached?.children.reduce(into: [String: DiskNode]()) {
            if $1.isDirectory { $0[$1.name] = $1 }
        } ?? [:]

        let filter = policy.children(of: absolutePath)
        var children: [DiskNode] = []
        var childBytes: Int64 = 0
        var totalSize: Int64 = 0
        var totalFiles = 0
        var pendingFiles = 0
        var pendingBytes: Int64 = 0
        var hasHardLinks = false

        for (index, entry) in entries.enumerated() {
            if index.isMultiple(of: 128), shared.isCancelled { return nil }
            let childName = component(of: entry)
            guard let values = try? entry.resourceValues(forKeys: shared.entryKeys) else {
                shared.retryDirectory(path)
                continue
            }
            if !filter.keeps(childName, isDirectory: values.isDirectory == true) { continue }
            if values.isSymbolicLink == true { continue }

            if values.isDirectory == true {
                let childPath = path + "/" + childName
                let childAbsolutePath = joining(absolutePath, childName)
                let before = cachedDirectories[childName]
                let child: DiskNode?
                if let changes, !changes.affects(childPath), let before {
                    child = before
                } else {
                    let childRecord = builder.reserve(parent: record)
                    child = scanDirectory(url: entry, name: childName, path: childPath,
                                          absolutePath: childAbsolutePath,
                                          policy: policy,
                                          cached: before, changes: changes, shared: shared, slot: slot,
                                          builder: builder, record: childRecord)
                }
                guard let child else { continue }
                totalFiles += child.fileCount
                totalSize += child.size
                childBytes += child.size
                // A directory with no allocated bytes never contributes a
                // tile. Keeping its record would only reserve memory.
                if child.size > 0 { children.append(child) }
            } else {
                if !hasHardLinks { hasHardLinks = shared.shouldRecheck(values) }
                let size = Int64(values.totalFileAllocatedSize ?? 0)
                totalSize += size
                totalFiles += 1
                pendingFiles += 1
                pendingBytes += size
                if size >= fileNodeThreshold {
                    let fileRecord = builder.reserve(parent: record)
                    let displayName = DiskNode.finderName(for: joining(absolutePath, childName), fallback: childName)
                    builder.finish(fileRecord, name: childName, displayName: displayName, isDirectory: false,
                                   size: size, fileCount: 1, hiddenBytes: 0)
                    children.append(DiskNode(store: builder, index: fileRecord))
                    childBytes += size
                }
                if pendingFiles == 128 {
                    shared.add(files: pendingFiles, bytes: pendingBytes, slot: slot)
                    pendingFiles = 0
                    pendingBytes = 0
                }
            }
        }
        if pendingFiles > 0 { shared.add(files: pendingFiles, bytes: pendingBytes, slot: slot) }
        if hasHardLinks { shared.recordHardLinks(in: path) }
        children.sort { lhs, rhs in
            if lhs.size == rhs.size { return lhs.name < rhs.name }
            return lhs.size > rhs.size
        }
        builder.setChildren(record, children.map { builder.childRef(for: $0) })
        let displayName = DiskNode.finderName(for: absolutePath, fallback: name)
        builder.finish(record, name: name, displayName: displayName, isDirectory: true,
                       size: totalSize, fileCount: totalFiles, hiddenBytes: max(0, totalSize - childBytes))
        return DiskNode(store: builder, index: record)
    }

    private static func joining(_ parent: String, _ name: String) -> String {
        parent == "/" ? "/" + name : parent + "/" + name
    }

    /// Returns a native Swift string for the last path component. Asking URL
    /// for `lastPathComponent` keeps an `NSPathStore2` bridge object alive in
    /// every stored node; slicing the path avoids those hundreds of thousands
    /// of small Foundation objects.
    private static func component(of url: URL) -> String {
        var path = url.path
        // Some file-system entries (for example `/.nofollow/`) come back with
        // a trailing slash. Slicing after the last slash would then produce an
        // empty name, so trim it before taking the component.
        while path.count > 1, path.hasSuffix("/") {
            path.removeLast()
        }
        guard let separator = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: separator)...])
    }

    private static func displayName(for url: URL) -> String {
        if url.path == "/" { return "Macintosh HD" }
        let last = component(of: url)
        return last.isEmpty ? url.path : last
    }
}
