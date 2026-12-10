import CryptoKit
import Foundation

/// Persistent treemap snapshot cache. A completed scan is written once, then
/// loaded on the next launch or location switch while a fresh scan runs in the
/// background. Refreshes can also use only the stored checkpoint as an
/// incremental baseline without putting the older tree back on screen.
///
/// The snapshot uses a compact binary layout instead of JSON: child nodes store
/// only their file name and are re-attached to the cached root path on decode.
/// A full /Applications tree that needed ~39 MB as JSON fits in a few MB, and
/// decoding is a linear byte walk with no string-key parsing.
enum ScanCache {
    static let enabledKey = "cacheEnabled"
    static let lifetimeKey = "cacheLifetime"

    private static let magic: [UInt8] = [0x53, 0x56, 0x43, 0x54] // SVCT
    private static let formatVersion: UInt8 = 5
    private static let oldestReadableVersion: UInt8 = 2

    struct CachedScan: Sendable {
        let node: DiskNode
        let createdAt: Date
        let expired: Bool
        let checkpoint: ScanCheckpoint?
    }

    static var isEnabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: enabledKey) == nil || defaults.bool(forKey: enabledKey)
    }

    /// 0 means the cache never expires. When the setting has never been
    /// written, use the documented one-day default instead of treating the
    /// missing key as "never expire".
    static var lifetime: TimeInterval {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: lifetimeKey) != nil else { return 86_400 }
        let value = defaults.double(forKey: lifetimeKey)
        return value > 0 ? value : 0
    }

    private static let maximumCacheBytes: Int64 = 512 * 1024 * 1024
    private static let maximumCacheFiles = 24
    private static let writer = CacheWriter()

    static func load(root: URL, policy: ScanPolicy) -> CachedScan? {
        guard isEnabled else { return nil }
        let path = PathUtils.canonical(root.standardizedFileURL.path)
        guard let data = try? Data(contentsOf: fileURL(path: path, policy: policy)) else { return nil }

        var reader = ByteReader(bytes: data)
        guard reader.u8() == magic[0],
              reader.u8() == magic[1],
              reader.u8() == magic[2],
              reader.u8() == magic[3],
              let version = reader.u8(), (oldestReadableVersion...formatVersion).contains(version),
              let timeBits = reader.u64(),
              let storedRoot = reader.string(),
              let storedPolicy = reader.string(),
              storedRoot == path,
              storedPolicy == policyKey(for: policy) else { return nil }

        var checkpoint: ScanCheckpoint?
        if version >= 3 {
            guard let eventID = reader.u64() else { return nil }
            if eventID > 0 {
                guard let volume = reader.string(), let directory = reader.string(),
                      let fullScanTime = reader.u64(), let count = reader.varint(), count <= 4096 else { return nil }
                var retryPaths = Set<String>()
                for _ in 0..<count {
                    guard let retryPath = reader.string() else { return nil }
                    retryPaths.insert(retryPath)
                }
                if version >= 4 {
                    guard let count = reader.varint(), count <= 65_536 else { return nil }
                    var hardLinkPaths = Set<String>()
                    for _ in 0..<count {
                        guard let hardLinkPath = reader.string() else { return nil }
                        hardLinkPaths.insert(hardLinkPath)
                    }
                    // Keep older trees available for display, but establish a
                    // fresh baseline before trusting a cursor from an older scanner.
                    if version == formatVersion {
                        checkpoint = ScanCheckpoint(volume: volume, directory: directory, eventID: eventID,
                                                    fullScanAt: Date(timeIntervalSinceReferenceDate: Double(bitPattern: fullScanTime)),
                                                    retryPaths: retryPaths, hardLinkPaths: hardLinkPaths)
                    }
                }
            }
        }
        guard let node = decodeTree(&reader, rootPath: path) else { return nil }

        let createdAt = Date(timeIntervalSinceReferenceDate: Double(bitPattern: timeBits))
        let expired = lifetime > 0 && Date().timeIntervalSince(createdAt) > lifetime
        return CachedScan(node: node, createdAt: createdAt, expired: expired, checkpoint: checkpoint)
    }

    static func save(node: DiskNode, root: URL, policy: ScanPolicy, checkpoint: ScanCheckpoint? = nil) {
        guard isEnabled else { return }
        writer.enqueue(CacheJob(node: node, root: root, policy: policy, checkpoint: checkpoint))
    }

    /// Waits for an in-flight snapshot write so quitting right after a scan
    /// cannot lose the cache that was just produced.
    static func flushPendingWrites() {
        writer.flush()
    }

    fileprivate static func write(_ job: CacheJob) {
        let path = PathUtils.canonical(job.root.standardizedFileURL.path)

        var writer = ByteWriter()
        writer.bytes.reserveCapacity(2_000_000)
        writer.bytes.append(contentsOf: magic)
        writer.u8(formatVersion)
        writer.u64(Date().timeIntervalSinceReferenceDate.bitPattern)
        writer.string(path)
        writer.string(policyKey(for: job.policy))
        writer.u64(job.checkpoint?.eventID ?? 0)
        if let checkpoint = job.checkpoint {
            writer.string(checkpoint.volume)
            writer.string(checkpoint.directory)
            writer.u64(checkpoint.fullScanAt.timeIntervalSinceReferenceDate.bitPattern)
            writer.varint(UInt64(checkpoint.retryPaths.count))
            for retryPath in checkpoint.retryPaths.sorted() { writer.string(retryPath) }
            writer.varint(UInt64(checkpoint.hardLinkPaths.count))
            for hardLinkPath in checkpoint.hardLinkPaths.sorted() { writer.string(hardLinkPath) }
        }
        encode(job.node, into: &writer)

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try writer.bytes.write(to: fileURL(path: path, policy: job.policy), options: .atomic)
        } catch {
            // A cache is best-effort; a failed write never affects scanning.
        }
    }

    /// Keeps the cache directory bounded. The newest snapshot is always kept
    /// so an expired cache can still be shown before the background refresh.
    static func prune() {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsSubdirectoryDescendants]
        ) else { return }

        var entries: [(url: URL, size: Int64, date: Date)] = []
        entries.reserveCapacity(files.count)
        for file in files {
            guard let values = try? file.resourceValues(forKeys: keys) else { continue }
            entries.append((file, Int64(values.fileSize ?? 0),
                            values.contentModificationDate ?? .distantPast))
        }
        entries.sort { $0.date > $1.date }

        var keptCount = 0
        var keptBytes: Int64 = 0
        for entry in entries {
            let fitsCount = keptCount < maximumCacheFiles
            let fitsSize = keptBytes + entry.size <= maximumCacheBytes
            if keptCount == 0 || (fitsCount && fitsSize) {
                keptCount += 1
                keptBytes += entry.size
            } else {
                try? fm.removeItem(at: entry.url)
            }
        }
    }

    @discardableResult
    static func clear() -> Int64 {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsSubdirectoryDescendants]
        ) else { return 0 }

        var freed: Int64 = 0
        for file in files {
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                freed += Int64(size)
            }
            try? fm.removeItem(at: file)
        }
        return freed
    }

    static var sizeInBytes: Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsSubdirectoryDescendants]
        ) else { return 0 }

        var total: Int64 = 0
        for file in files {
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    // MARK: - Node encoding

    /// flags: bit0 = isDirectory, bit1 = has localized display name.
    /// Every following integer is a varint. Children only carry their own
    /// name; the full path is rebuilt from the cached root during decode.
    private static func encode(_ node: DiskNode, into writer: inout ByteWriter) {
        var flags: UInt8 = node.isDirectory ? 1 : 0
        let hasDisplayName = node.displayName != node.name
        if hasDisplayName { flags |= 2 }
        writer.u8(flags)
        writer.string(node.name)
        if hasDisplayName { writer.string(node.displayName) }
        writer.varint(UInt64(bitPattern: node.size))
        writer.varint(UInt64(node.fileCount))
        writer.varint(UInt64(bitPattern: node.hiddenBytes))
        writer.varint(UInt64(node.childCount))
        node.forEachChild { child in
            encode(child, into: &writer)
        }
    }

    private static func decodeTree(_ reader: inout ByteReader, rootPath: String) -> DiskNode? {
        let store = NodeStore(rootPath: rootPath)
        guard let root = decodeNode(&reader, parent: -1, store: store) else { return nil }
        store.compact()
        return root
    }

    private static func decodeNode(
        _ reader: inout ByteReader,
        parent: Int32,
        store: NodeStore
    ) -> DiskNode? {
        guard let flags = reader.u8(),
              let name = reader.string() else { return nil }

        let displayName: String?
        if flags & 2 != 0 {
            guard let stored = reader.string() else { return nil }
            displayName = stored
        } else {
            displayName = nil
        }

        guard let sizeBits = reader.varint(),
              let fileCount = reader.varint(),
              let hiddenBits = reader.varint(),
              let childCount = reader.varint() else { return nil }

        let isDirectory = flags & 1 != 0
        let index = store.reserve(parent: parent)
        var children: [Int32] = []
        children.reserveCapacity(Int(min(childCount, 16_384)))
        for _ in 0..<childCount {
            guard let child = decodeNode(&reader, parent: index, store: store) else { return nil }
            children.append(child.index)
        }
        store.setChildren(index, children)
        store.finish(index, name: name, displayName: displayName ?? name,
                     isDirectory: isDirectory, size: Int64(bitPattern: sizeBits),
                     fileCount: Int(fileCount), hiddenBytes: Int64(bitPattern: hiddenBits))
        return DiskNode(store: store, index: index)
    }

    // MARK: - Storage

    private static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches")
        return base.appendingPathComponent("me.whynbnb.SpaceAspire/treemap", isDirectory: true)
    }

    private static func fileURL(path: String, policy: ScanPolicy) -> URL {
        directory.appendingPathComponent(cacheKey(path: path, policy: policy) + ".svc")
    }

    private static func cacheKey(path: String, policy: ScanPolicy) -> String {
        let rules = policy.excludedPaths.sorted().joined(separator: "\n") + policy.ruleEvaluator.cacheIdentity
        return String(fingerprint(path).prefix(24)) + "-" + String(fingerprint(rules).prefix(16))
    }

    private static func policyKey(for policy: ScanPolicy) -> String {
        fingerprint(policy.excludedPaths.sorted().joined(separator: "\n") + policy.ruleEvaluator.cacheIdentity)
    }

    private static func fingerprint(_ value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Byte helpers

fileprivate struct CacheJob: Sendable {
    let node: DiskNode
    let root: URL
    let policy: ScanPolicy
    let checkpoint: ScanCheckpoint?
}

/// Serializes cache encodes and coalesces bursts of scans so only the newest
/// snapshot is kept in memory while a write is in progress.
private final class CacheWriter: @unchecked Sendable {
    private let condition = NSCondition()
    private var pending: CacheJob?
    private var isRunning = false

    func enqueue(_ job: CacheJob) {
        condition.lock()
        pending = job
        let shouldStart = !isRunning
        if shouldStart { isRunning = true }
        condition.unlock()

        if shouldStart {
            Task.detached(priority: .utility) { [weak self] in
                self?.run()
            }
        }
    }

    /// Blocks until the current job and any job queued behind it are written.
    /// Only used during application termination, so the short wait cannot
    /// stall the UI during normal use.
    func flush(timeout: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        while isRunning || pending != nil {
            if !condition.wait(until: deadline) { break }
        }
        condition.unlock()
    }

    private func run() {
        while true {
            condition.lock()
            guard let job = pending else {
                isRunning = false
                condition.broadcast()
                condition.unlock()
                return
            }
            pending = nil
            condition.unlock()

            ScanCache.write(job)
            ScanCache.prune()
        }
    }
}

private struct ByteWriter {
    var bytes = Data()

    mutating func u8(_ value: UInt8) {
        bytes.append(value)
    }

    mutating func u64(_ value: UInt64) {
        var v = value
        for _ in 0..<8 {
            bytes.append(UInt8(v & 0xFF))
            v >>= 8
        }
    }

    mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            bytes.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        bytes.append(UInt8(v))
    }

    mutating func string(_ value: String) {
        let utf8 = value.utf8
        varint(UInt64(utf8.count))
        bytes.append(contentsOf: utf8)
    }
}

private struct ByteReader {
    let bytes: Data
    var offset = 0

    mutating func u8() -> UInt8? {
        guard offset < bytes.count else { return nil }
        defer { offset += 1 }
        return bytes[bytes.startIndex + offset]
    }

    mutating func u64() -> UInt64? {
        var result: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 8) {
            guard let byte = u8() else { return nil }
            result |= UInt64(byte) << UInt64(shift)
        }
        return result
    }

    mutating func varint() -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while shift < 70 {
            guard let byte = u8() else { return nil }
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
        }
        return nil
    }

    mutating func string() -> String? {
        guard let count = varint(), count <= UInt64(bytes.count - offset) else { return nil }
        let start = bytes.startIndex + offset
        let end = start + Int(count)
        offset += Int(count)
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }
}
