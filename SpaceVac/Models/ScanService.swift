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

        // Initial tree: every top-level slot with its own allocated size so
        // the first screen is honest and no tile is a fake placeholder.
        var slots: [(Int, DiskNode?)] = []
        slots.reserveCapacity(validEntries.count)
        for (index, entry) in validEntries.enumerated() {
            guard let node = shallowNode(for: entry) else { continue }
            slots.append((index, node))
        }
        if let onPartial, !Task.isCancelled {
            onPartial(buildRoot(url: rootURL, name: rootName, from: slots, order: StableOrder(threshold: 0)))
        }

        var completed: [Int: DiskNode] = [:]
        let completedLock = NSLock()
        // Hysteresis keeps the visual order stable during live updates: two
        // tiles only swap when one is clearly larger than the other. Without
        // it, near-equal sizes swap on every 0.1 s tick and the treemap jitters.
        let liveOrder = StableOrder(threshold: 0.15)

        // Partial emission is driven by file progress, not by subtree
        // completion. A 130 GB folder may take many seconds to finish, but
        // its running size must reach the UI continuously.
        let runningSlots = slots
        var lastEmit = Date()
        let emitPartial: (_ force: Bool) -> Void = { force in
            let now = Date()
            guard force || now.timeIntervalSince(lastEmit) >= 0.2 else { return }
            lastEmit = now
            guard let onPartial, !Task.isCancelled else { return }
            let running = shared.runningSizes()
            completedLock.lock()
            let done = completed
            completedLock.unlock()
            let merged = runningSlots.map { index, shallow -> (Int, DiskNode?) in
                if let finished = done[index] { return (index, finished) }
                guard let shallow else { return (index, nil) }
                if let size = running[index], size > shallow.size {
                    let grown = DiskNode(
                        url: shallow.url,
                        name: shallow.name,
                        isDirectory: shallow.isDirectory,
                        size: size,
                        fileCount: shallow.fileCount,
                        children: [],
                        hiddenBytes: shallow.hiddenBytes
                    )
                    return (index, grown)
                }
                return (index, shallow)
            }
            onPartial(buildRoot(url: rootURL, name: rootName, from: merged, order: liveOrder))
        }
        shared.onProgress = { emitPartial(false) }

        let results = await withTaskCancellationHandler {
            await withTaskGroup(of: (Int, DiskNode?).self) { group in
                for (index, entry) in validEntries.enumerated() {
                    group.addTask {
                        let node = scanNode(
                            url: entry,
                            policy: policy,
                            shared: shared,
                            slot: index
                        )
                        return (index, node)
                    }
                }

                for await (index, node) in group {
                    if let node {
                        completedLock.lock()
                        completed[index] = node
                        completedLock.unlock()
                    }
                    // Final refresh for this completed slot.
                    emitPartial(true)
                }
                return runningSlots.map { index, shallow in
                    (index: index, node: (completed[index] ?? shallow) as DiskNode?)
                }
            }
        } onCancel: {
            shared.cancel()
        }

        if Task.isCancelled { return nil }
        return buildRoot(url: rootURL, name: rootName, from: results, order: StableOrder(threshold: 0))
    }

    /// A node built only from the entry's own attributes — no subtree walk.
    private static func shallowNode(for url: URL) -> DiskNode? {
        guard let values = try? url.resourceValues(forKeys: entryKeys),
              values.isSymbolicLink != true else { return nil }
        let isDir = values.isDirectory == true
        let detail = try? url.resourceValues(forKeys: sizeKeys)
        let size = Int64(detail?.totalFileAllocatedSize ?? 0)
        return DiskNode(
            url: url,
            name: displayName(for: url),
            isDirectory: isDir,
            size: size,
            fileCount: isDir ? 0 : 1,
            children: []
        )
    }

    /// Builds a root node from the top-level slots collected so far.
    private static func buildRoot(
        url: URL,
        name: String,
        from slots: [(Int, DiskNode?)],
        order: StableOrder
    ) -> DiskNode {
        let sorted = slots.sorted { $0.0 < $1.0 }
        var candidates: [DiskNode] = []
        var totalSize: Int64 = 0
        var totalFiles = 0

        for (_, node) in sorted {
            guard let node else { continue }
            totalSize += node.size
            totalFiles += node.fileCount
            if node.isDirectory || node.size >= fileNodeThreshold {
                candidates.append(node)
            }
        }

        let children = order.ordered(candidates)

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

    /// Keeps a stable visual order across partial updates. Two items only
    /// swap when the smaller one is more than `threshold` behind the larger
    /// one. This avoids rapid back-and-forth swaps when sizes are close.
    private final class StableOrder {
        private let bucket: Double
        private var order: [String] = []

        init(threshold: Double) {
            // Bucket width as a growth ratio: 1.15 means sizes within ~15%
            // land in the same bucket and never swap places.
            self.bucket = threshold > 0 ? log(1.0 + threshold) : 0
        }

        /// Returns nodes in a stable descending order. Sizes are quantized
        /// into logarithmic buckets; items in the same bucket keep their
        /// previous relative order so near-equal tiles stop swapping.
        func ordered(_ nodes: [DiskNode]) -> [DiskNode] {
            let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
            let previousIndex = Dictionary(
                uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) }
            )

            let ranked: [(node: DiskNode, rank: Int, prev: Int)] = nodes.map { node in
                let size = Double(max(1, node.size))
                let rank = bucket > 0 ? Int(floor(log(size) / bucket)) : Int(size)
                return (node, rank, previousIndex[node.id] ?? Int.max)
            }

            let sorted = ranked.sorted { a, b in
                if a.rank != b.rank { return a.rank > b.rank }
                if a.prev != b.prev { return a.prev < b.prev }
                return a.node.name.localizedStandardCompare(b.node.name) == .orderedAscending
            }

            order = sorted.map(\.node.id)
            return sorted.map(\.node)
        }
    }

    /// Shared, lock-protected counters, progress reporting, and per-slot
    /// running byte totals for live tree updates.
    private final class SharedState: @unchecked Sendable {
        private let lock = NSLock()
        private let progress: (ScanProgress) -> Void
        private var files = 0
        private var bytes: Int64 = 0
        private var lastEmittedFiles = 0
        private var lastEmit = Date()
        private var cancelledFlag = false
        private var running: [Int: Int64] = [:]
        var onProgress: (() -> Void)?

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

        func add(files: Int, bytes: Int64, slot: Int) {
            lock.lock()
            self.files += files
            self.bytes += bytes
            self.running[slot, default: 0] += bytes
            let now = Date()
            let shouldEmit = self.files - lastEmittedFiles >= 200
                || now.timeIntervalSince(lastEmit) >= 0.12
            if shouldEmit {
                lastEmittedFiles = self.files
                lastEmit = now
                let snapshot = ScanProgress(files: self.files, bytes: self.bytes)
                lock.unlock()
                progress(snapshot)
                onProgress?()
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
            let sizeValues = try? url.resourceValues(forKeys: sizeKeys)
            let size = Int64(sizeValues?.totalFileAllocatedSize ?? 0)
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

    private static func displayName(for url: URL) -> String {
        if url.path == "/" { return "Macintosh HD" }
        let last = url.lastPathComponent
        return last.isEmpty ? url.path : last
    }
}
