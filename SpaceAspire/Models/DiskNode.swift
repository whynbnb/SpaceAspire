import Foundation

/// Immutable storage for one scanned subtree.
///
/// Every node lives in a flat record array and refers to its parent by index.
/// A node therefore does not store its full absolute path: the path is rebuilt
/// from the parent chain only when a user action needs it. For a large home
/// scan this avoids hundreds of thousands of duplicated path strings and keeps
/// the whole tree several times smaller than a value tree.
final class NodeStore: @unchecked Sendable {
    struct Record {
        var name: String
        var size: Int64
        var hiddenBytes: Int64
        var fileCount: Int32
        /// Index of the parent record, or -1 for the store's root.
        var parent: Int32
        /// Slice into `refs`. `childCount` is 0 when there are no children.
        var firstChild: Int32
        var childCount: Int32
        var flags: UInt8

        var isDirectory: Bool { flags & 1 != 0 }
    }

    /// Absolute path of the record whose `parent` is -1.
    let rootPath: String?
    private(set) var records: [Record] = []
    /// Child references. A non-negative value is an index in `records`; a
    /// negative value addresses `externalChildren` (`-value - 1`). Keeping the
    /// common local case in an Int32 makes the child table four times smaller
    /// than an enum that also carries a store reference.
    private(set) var refs: [Int32] = []
    private(set) var externalChildren: [DiskNode] = []
    /// Localized Finder names only for the rare packages whose display name
    /// differs from the filesystem name.
    private(set) var displayNames: [Int32: String] = [:]

    init(rootPath: String?, reserve capacity: Int = 0) {
        self.rootPath = rootPath
        if capacity > 0 {
            records.reserveCapacity(capacity)
        }
    }

    func reserve(parent: Int32) -> Int32 {
        records.append(Record(name: "", size: 0, hiddenBytes: 0,
                              fileCount: 0, parent: parent, firstChild: -1,
                              childCount: 0, flags: 0))
        return Int32(records.count - 1)
    }

    func finish(
        _ index: Int32,
        name: String,
        displayName: String,
        isDirectory: Bool,
        size: Int64,
        fileCount: Int,
        hiddenBytes: Int64
    ) {
        let position = Int(index)
        records[position].name = name
        records[position].size = size
        records[position].fileCount = Int32(clamping: fileCount)
        records[position].hiddenBytes = hiddenBytes
        records[position].flags = isDirectory ? 1 : 0
        if displayName != name {
            displayNames[index] = displayName
        }
    }

    func setChildren(_ index: Int32, _ children: [Int32]) {
        let position = Int(index)
        records[position].firstChild = children.isEmpty ? -1 : Int32(refs.count)
        records[position].childCount = Int32(children.count)
        refs.append(contentsOf: children)
    }

    /// Returns a compact child reference. Untouched subtrees from an older
    /// snapshot are kept by reference instead of being copied.
    func childRef(for node: DiskNode) -> Int32 {
        if node.store === self { return node.index }
        externalChildren.append(node)
        return -Int32(externalChildren.count)
    }

    func childCount(of index: Int32) -> Int {
        Int(records[Int(index)].childCount)
    }

    func childNode(at reference: Int32) -> DiskNode {
        if reference >= 0 {
            return DiskNode(store: self, index: reference)
        }
        return externalChildren[Int(-reference) - 1]
    }

    func forEachChild(of index: Int32, _ body: (DiskNode) -> Void) {
        let record = records[Int(index)]
        guard record.childCount > 0 else { return }
        let start = Int(record.firstChild)
        let end = start + Int(record.childCount)
        for position in start..<end {
            body(childNode(at: refs[position]))
        }
    }

    func children(of index: Int32) -> [DiskNode] {
        let count = childCount(of: index)
        guard count > 0 else { return [] }
        var result: [DiskNode] = []
        result.reserveCapacity(count)
        forEachChild(of: index) { result.append($0) }
        return result
    }

    func displayName(of index: Int32) -> String {
        displayNames[index] ?? records[Int(index)].name
    }

    /// Releases growth slack once a store is complete. Appending records during
    /// a scan leaves up to twice the needed capacity; compacting keeps the
    /// resident tree close to its live size.
    func compact() {
        if records.capacity > records.count + records.count / 4 {
            var compacted: [Record] = []
            compacted.reserveCapacity(records.count)
            compacted.append(contentsOf: records)
            records = compacted
        }
        if refs.capacity > refs.count + refs.count / 4 {
            var compacted: [Int32] = []
            compacted.reserveCapacity(refs.count)
            compacted.append(contentsOf: refs)
            refs = compacted
        }
        if externalChildren.capacity > externalChildren.count + externalChildren.count / 4 {
            var compacted: [DiskNode] = []
            compacted.reserveCapacity(externalChildren.count)
            compacted.append(contentsOf: externalChildren)
            externalChildren = compacted
        }
    }

    func path(of index: Int32) -> String {
        var current = index
        var components: [Substring] = []

        while true {
            let record = records[Int(current)]
            if record.parent < 0 {
                let base = rootPath ?? record.name
                if components.isEmpty { return base }
                var length = base.utf8.count
                for component in components {
                    length += component.utf8.count + 1
                }
                var result = ""
                result.reserveCapacity(length)
                result += base
                for component in components.reversed() {
                    if result != "/" { result += "/" }
                    result += component
                }
                return result
            }
            components.append(record.name[...])
            current = record.parent
        }
    }
}

struct DiskNode: Identifiable, Hashable, Sendable {
    let store: NodeStore
    let index: Int32

    init(store: NodeStore, index: Int32) {
        self.store = store
        self.index = index
    }

    /// A standalone node (or a synthetic root) built from an absolute path.
    /// Only used for a handful of nodes per scan; descendants of a normal scan
    /// are appended to a shared `NodeStore` by the scanner.
    init(
        path: String,
        name: String,
        isDirectory: Bool,
        size: Int64,
        fileCount: Int,
        children: [DiskNode] = [],
        hiddenBytes: Int64 = 0
    ) {
        self.init(path: path, name: name,
                  displayName: Self.finderName(for: path, fallback: name),
                  isDirectory: isDirectory, size: size, fileCount: fileCount,
                  children: children, hiddenBytes: hiddenBytes)
    }

    init(
        path: String,
        name: String,
        displayName: String,
        isDirectory: Bool,
        size: Int64,
        fileCount: Int,
        children: [DiskNode] = [],
        hiddenBytes: Int64 = 0
    ) {
        let store = NodeStore(rootPath: PathUtils.canonical(path))
        let root = store.reserve(parent: -1)
        store.finish(root, name: name, displayName: displayName, isDirectory: isDirectory,
                     size: size, fileCount: fileCount, hiddenBytes: hiddenBytes)
        if !children.isEmpty {
            store.setChildren(root, children.map { store.childRef(for: $0) })
        }
        self.init(store: store, index: root)
    }

    var name: String { store.records[Int(index)].name }
    var displayName: String { store.displayName(of: index) }
    var isDirectory: Bool { store.records[Int(index)].isDirectory }
    var size: Int64 { store.records[Int(index)].size }
    var fileCount: Int { Int(store.records[Int(index)].fileCount) }
    var hiddenBytes: Int64 { store.records[Int(index)].hiddenBytes }
    var children: [DiskNode] { store.children(of: index) }
    var childCount: Int { store.childCount(of: index) }

    var path: String { store.path(of: index) }
    var id: String { path }
    var url: URL { URL(fileURLWithPath: path, isDirectory: isDirectory) }

    func forEachChild(_ body: (DiskNode) -> Void) {
        store.forEachChild(of: index, body)
    }

    @MainActor
    var sizeString: String { size.fileSizeString }

    static func finderName(for path: String, fallback: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        let isBundle = ["app", "bundle", "prefPane", "qlgenerator"].contains(ext)
        guard isBundle else { return fallback }
        let localized = FileManager.default.displayName(atPath: path)
        return localized.isEmpty ? fallback : localized
    }

    var visibleChildCount: Int {
        var count = 0
        forEachChild { if $0.size > 0 { count += 1 } }
        return count
    }

    var hasVisibleChildren: Bool {
        var found = false
        forEachChild { child in
            if !found, child.size > 0 { found = true }
        }
        return found
    }

    static func == (lhs: DiskNode, rhs: DiskNode) -> Bool {
        lhs.store === rhs.store && lhs.index == rhs.index
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(store))
        hasher.combine(index)
    }
}
