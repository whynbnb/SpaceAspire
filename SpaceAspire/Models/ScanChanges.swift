import CoreServices
import Darwin
import Foundation

/// A cursor on one volume's FSEvents journal, tied to the directory that was scanned.
struct ScanCheckpoint: Sendable {
    let volume: String
    let directory: String
    let eventID: UInt64
    let fullScanAt: Date
    let retryPaths: Set<String>
    let hardLinkPaths: Set<String>
}

struct ScanChanges: Sendable {
    private var affected: Set<String> = []
    private var recursive: Set<String> = []
    var isEmpty: Bool { affected.isEmpty }

    func affects(_ path: String) -> Bool { affected.contains(path) }
    func needsFullWalk(_ path: String) -> Bool { recursive.contains(path) }

    mutating func mark(_ path: String, recursively: Bool = false) {
        if recursively { recursive.insert(path) }
        var ancestor = path[...]
        while affected.insert(String(ancestor)).inserted, !ancestor.isEmpty {
            let end = ancestor.lastIndex(of: "/") ?? ancestor.startIndex
            ancestor = ancestor[..<end]
        }
    }
}

/// Local APFS volumes have a persistent journal. Other roots use the full scanner.
struct ScanJournal: Sendable {
    private let device: dev_t
    private let path: String
    private let volume: String
    private let directory: String
    private let eventID: UInt64
    private let nestedMounts: Set<String>

    init?(root: URL, policy: ScanPolicy) {
        // The macOS root combines the system and data volumes via firmlinks.
        guard root.path != "/" else { return nil }
        var info = stat()
        var fs = statfs()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              statfs(root.path, &fs) == 0, fs.f_flags & UInt32(MNT_LOCAL) != 0,
              mountString(&fs.f_fstypename) == "apfs",
              let uuid = FSEventsCopyUUIDForDevice(info.st_dev) else { return nil }

        let mount = mountString(&fs.f_mntonname)
        guard let resolved = realpath(root.path, nil) else { return nil }
        defer { free(resolved) }
        let rootPath = String(cString: resolved)
        let mountPrefix = mount == "/" ? "/" : mount + "/"
        if rootPath == mount {
            path = ""
        } else if rootPath.hasPrefix(mountPrefix) {
            path = String(rootPath.dropFirst(mountPrefix.count))
        } else if mount == "/System/Volumes/Data" {
            // APFS firmlinks expose /Users and /Applications without the Data prefix.
            var physical = stat()
            guard lstat(mount + rootPath, &physical) == 0,
                  physical.st_dev == info.st_dev, physical.st_ino == info.st_ino else { return nil }
            path = String(rootPath.dropFirst())
        } else {
            return nil
        }

        // One journal cannot describe changes on a nested volume. Always
        // rescan those branches rather than reusing them from this journal.
        var mounts: UnsafeMutablePointer<statfs>?
        let mountCount = getmntinfo_r_np(&mounts, MNT_NOWAIT)
        guard mountCount > 0, let mounts else { return nil }
        defer { free(mounts) }
        let rootPrefix = rootPath == "/" ? "/" : rootPath + "/"
        let physicalPrefix = mountPrefix + (path.isEmpty ? "" : path + "/")
        var nestedMounts = Set<String>()
        for index in 0..<Int(mountCount) {
            var entry = mounts[index]
            let mountPoint = mountString(&entry.f_mntonname)
            let relative: String
            if mountPoint == rootPath || mountPoint == mount { continue }
            if mountPoint.hasPrefix(rootPrefix) {
                relative = String(mountPoint.dropFirst(rootPrefix.count))
            } else if mountPoint.hasPrefix(physicalPrefix) {
                relative = String(mountPoint.dropFirst(physicalPrefix.count))
            } else {
                continue
            }
            if !policy.contains(root.appendingPathComponent(relative, isDirectory: true)) {
                nestedMounts.insert(relative)
            }
        }

        self.nestedMounts = nestedMounts
        self.device = info.st_dev
        self.volume = CFUUIDCreateString(nil, uuid) as String
        let birth = info.st_birthtimespec
        self.directory = "\(info.st_ino):\(birth.tv_sec):\(birth.tv_nsec):\(path)"
        // Take the cursor from persisted volume history before walking. It
        // may replay extra events, but never advances over unflushed changes.
        self.eventID = FSEventsGetLastEventIdForDeviceBeforeTime(info.st_dev, Date().timeIntervalSince1970)
        guard eventID > 0 else { return nil }
    }

    func checkpoint(fullScanAt: Date, retryPaths: Set<String>, hardLinkPaths: Set<String>) -> ScanCheckpoint? {
        let retryPaths = retryPaths.union(nestedMounts)
        guard retryPaths.count <= 4096, hardLinkPaths.count <= 65_536 else { return nil }
        return ScanCheckpoint(volume: volume, directory: directory, eventID: eventID,
                              fullScanAt: fullScanAt, retryPaths: retryPaths, hardLinkPaths: hardLinkPaths)
    }

    private func matches(_ checkpoint: ScanCheckpoint) -> Bool {
        checkpoint.volume == volume && checkpoint.directory == directory && checkpoint.eventID <= eventID
    }

    func changes(since checkpoint: ScanCheckpoint, root: URL, policy: ScanPolicy) async -> ScanChanges? {
        guard matches(checkpoint), checkpoint.eventID > 0 else { return nil }
        let age = Date().timeIntervalSince(checkpoint.fullScanAt)
        // Periodically verify the entire tree; the system journal is advisory.
        guard age >= 0, age < 86_400 else { return nil }

        let history = History(path: path, root: root, policy: policy)
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(history).toOpaque()
        let options = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFullHistory
        guard let stream = FSEventStreamCreateRelativeToDevice(nil, { _, info, count, paths, flags, _ in
            let history = Unmanaged<History>.fromOpaque(info!).takeUnretainedValue()
            let entries = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray
            history.receive(entries, count: count, flags: flags)
        }, &context, device, [path] as CFArray, checkpoint.eventID, 0.05, UInt32(options)) else { return nil }

        let queue = DispatchQueue(label: "SpaceAspire.ScanJournal")
        FSEventStreamSetDispatchQueue(stream, queue)
        defer {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            withExtendedLifetime(history) {}
        }
        guard FSEventStreamStart(stream) else { return nil }
        defer { FSEventStreamStop(stream) }
        let ready = history.ready
        let historyDelivered = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: ready.wait(timeout: .now() + 2) == .success)
            }
        }
        guard historyDelivered else { return nil }
        // HistoryDone only ends the replay. A write just before launch can
        // still be in transit to fseventsd even after an immediate flush.
        do {
            try await Task.sleep(for: .seconds(1))
        } catch {
            return nil
        }
        FSEventStreamFlushSync(stream)
        return queue.sync {
            guard !history.invalid else { return nil }
            var changes = history.changes
            for path in checkpoint.retryPaths.union(nestedMounts) { changes.mark(path, recursively: true) }
            // A hard link can be modified through a name outside the watched root.
            for path in checkpoint.hardLinkPaths { changes.mark(path) }
            return changes
        }
    }

    private final class History {
        let ready = DispatchSemaphore(value: 0)
        var invalid = false
        var changes = ScanChanges()
        private let path: String
        private let prefix: String
        private let root: URL
        private let policy: ScanPolicy

        init(path: String, root: URL, policy: ScanPolicy) {
            self.path = path
            self.prefix = path.isEmpty ? "" : path + "/"
            self.root = root
            self.policy = policy
        }

        func receive(_ entries: NSArray, count: Int, flags: UnsafePointer<FSEventStreamEventFlags>) {
            let invalidFlags = UInt32(kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped
                | kFSEventStreamEventFlagEventIdsWrapped | kFSEventStreamEventFlagRootChanged
                | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount)
            let structuralFlags = UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved
                | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemChangeOwner
                | kFSEventStreamEventFlagItemInodeMetaMod | kFSEventStreamEventFlagItemXattrMod)
            for index in 0..<count {
                let flag = flags[index]
                if flag & invalidFlags != 0 { invalid = true }
                if flag & UInt32(kFSEventStreamEventFlagHistoryDone) != 0 {
                    ready.signal()
                    continue
                }
                guard !invalid else { continue }
                guard let eventPath = entries[index] as? String else {
                    invalid = true
                    continue
                }
                let relative: String
                if eventPath == path {
                    relative = ""
                } else if eventPath.hasPrefix(prefix) {
                    relative = String(eventPath.dropFirst(prefix.count))
                } else {
                    invalid = true
                    continue
                }

                if !relative.isEmpty, policy.contains(root.appendingPathComponent(relative, isDirectory: false)) {
                    continue
                }
                if flag & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 {
                    changes.mark(relative, recursively: true)
                } else if flag & UInt32(kFSEventStreamEventFlagItemIsDir) != 0 {
                    changes.mark(relative, recursively: flag & structuralFlags != 0)
                    changes.mark(Self.parent(of: relative))
                } else if flag & UInt32(kFSEventStreamEventFlagItemIsFile | kFSEventStreamEventFlagItemIsSymlink) != 0 {
                    changes.mark(Self.parent(of: relative))
                } else {
                    changes.mark(relative, recursively: true)
                }
            }
        }

        private static func parent(of path: String) -> String {
            path.lastIndex(of: "/").map { String(path[..<$0]) } ?? ""
        }
    }
}

private func mountString<T>(_ field: inout T) -> String {
    withUnsafeBytes(of: &field) { bytes in
        String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
