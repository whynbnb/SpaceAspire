import Foundation

struct ScanProgress: Sendable {
    let files: Int
    let bytes: Int64
}

/// Recursive disk scanner. Directory sizes always include every byte on disk,
/// while individual file nodes below `fileNodeThreshold` are pruned to keep
/// the tree (and the treemap) responsive on huge folders.
enum DiskScanner {
    static let fileNodeThreshold: Int64 = 64 * 1024

    private static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .totalFileAllocatedSizeKey
    ]

    nonisolated static func scan(
        root: URL,
        policy: ScanPolicy,
        progress: @escaping (ScanProgress) -> Void
    ) async -> DiskNode? {
        var counter = Counter()
        return scanNode(
            url: root,
            policy: policy,
            isRoot: true,
            counter: &counter,
            progress: progress
        )
    }

    private struct Counter {
        var files = 0
        var bytes: Int64 = 0
        var lastEmittedFiles = 0
    }

    private static func scanNode(
        url: URL,
        policy: ScanPolicy,
        isRoot: Bool,
        counter: inout Counter,
        progress: @escaping (ScanProgress) -> Void
    ) -> DiskNode? {
        if Task.isCancelled { return nil }
        // Check before touching the path with FileManager/URLResourceValues so
        // protected directories never trigger repeated TCC prompts.
        if !isRoot && policy.contains(url) { return nil }

        guard let values = try? url.resourceValues(forKeys: resourceKeys) else { return nil }
        if values.isSymbolicLink == true { return nil }

        let name = displayName(for: url)

        if values.isDirectory == true {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: Array(resourceKeys),
                options: []
            )) ?? []

            var children: [DiskNode] = []
            children.reserveCapacity(entries.count)
            var totalSize: Int64 = 0
            var totalFiles = 0

            for entry in entries {
                if Task.isCancelled { return nil }
                guard let child = scanNode(
                    url: entry,
                    policy: policy,
                    isRoot: false,
                    counter: &counter,
                    progress: progress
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
            let size = Int64(values.totalFileAllocatedSize ?? 0)
            counter.files += 1
            counter.bytes += size
            if counter.files - counter.lastEmittedFiles >= 200 {
                counter.lastEmittedFiles = counter.files
                progress(ScanProgress(files: counter.files, bytes: counter.bytes))
            }
            // Small files still contribute to their parent's total but do not
            // become individual nodes.
            if size < fileNodeThreshold {
                return DiskNode(
                    url: url,
                    name: name,
                    isDirectory: false,
                    size: size,
                    fileCount: 1,
                    children: [],
                    hiddenBytes: size
                )
            }
            return DiskNode(
                url: url,
                name: name,
                isDirectory: false,
                size: size,
                fileCount: 1,
                children: [],
                hiddenBytes: 0
            )
        }
    }

    private static func displayName(for url: URL) -> String {
        if url.path == "/" { return "Macintosh HD" }
        let last = url.lastPathComponent
        return last.isEmpty ? url.path : last
    }
}
