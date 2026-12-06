import Foundation

struct DiskNode: Identifiable, Hashable, Sendable, Codable {
    let id: String
    let url: URL
    /// Real filesystem name (last path component).
    let name: String
    /// Name as shown in Finder (localized bundle name for apps).
    let displayName: String
    let isDirectory: Bool
    let size: Int64
    let fileCount: Int
    let children: [DiskNode]
    /// Bytes inside this directory that are not represented by any child node,
    /// for example files below the scan threshold.
    let hiddenBytes: Int64

    init(
        url: URL,
        name: String,
        isDirectory: Bool,
        size: Int64,
        fileCount: Int,
        children: [DiskNode] = [],
        hiddenBytes: Int64 = 0
    ) {
        self.id = url.path
        self.url = url
        self.name = name
        self.displayName = Self.finderName(for: url, fallback: name)
        self.isDirectory = isDirectory
        self.size = size
        self.fileCount = fileCount
        self.children = children
        self.hiddenBytes = hiddenBytes
    }

    /// Cache decoder path: the localized display name is already known, so
    /// avoid asking FileManager for every restored node.
    init(
        url: URL,
        name: String,
        displayName: String,
        isDirectory: Bool,
        size: Int64,
        fileCount: Int,
        children: [DiskNode] = [],
        hiddenBytes: Int64 = 0
    ) {
        self.id = url.path
        self.url = url
        self.name = name
        self.displayName = displayName
        self.isDirectory = isDirectory
        self.size = size
        self.fileCount = fileCount
        self.children = children
        self.hiddenBytes = hiddenBytes
    }

    @MainActor
    var sizeString: String { size.fileSizeString }

    /// Finder-localized name for user-facing packages. Frameworks and plugins
    /// are intentionally excluded: they are numerous inside app bundles and
    /// are not usually shown with a localized display name, so querying each
    /// one during a full-disk scan is wasted filesystem work.
    private static func finderName(for url: URL, fallback: String) -> String {
        let path = url.path
        let ext = (url.pathExtension as NSString).lowercased
        let isBundle = ["app", "bundle", "prefPane", "qlgenerator"].contains(ext)
        guard isBundle else { return fallback }
        let localized = FileManager.default.displayName(atPath: path)
        return localized.isEmpty ? fallback : localized
    }

    var visibleChildren: [DiskNode] {
        children.filter { $0.size > 0 }
    }

    var visibleChildCount: Int {
        children.reduce(0) { $1.size > 0 ? $0 + 1 : $0 }
    }

    var hasVisibleChildren: Bool {
        children.contains { $0.size > 0 }
    }
}
