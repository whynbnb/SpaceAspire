import Foundation

struct DiskNode: Identifiable, Hashable, Sendable, Codable {
    /// The canonical filesystem path. Storing one string instead of both a URL
    /// and an id keeps large scan trees substantially smaller; URLs are
    /// reconstructed only for user actions such as opening or previewing.
    let path: String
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

    var id: String { path }
    var url: URL { URL(fileURLWithPath: path, isDirectory: isDirectory) }

    init(
        path: String,
        name: String,
        isDirectory: Bool,
        size: Int64,
        fileCount: Int,
        children: [DiskNode] = [],
        hiddenBytes: Int64 = 0
    ) {
        self.path = path
        self.name = name
        self.displayName = Self.finderName(for: path, fallback: name)
        self.isDirectory = isDirectory
        self.size = size
        self.fileCount = fileCount
        self.children = children
        self.hiddenBytes = hiddenBytes
    }

    /// Cache decoder path: the localized display name is already known, so
    /// avoid asking FileManager for every restored node.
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
        self.path = path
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
    private static func finderName(for path: String, fallback: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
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
