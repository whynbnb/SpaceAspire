import Foundation

struct DiskNode: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let name: String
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
        self.isDirectory = isDirectory
        self.size = size
        self.fileCount = fileCount
        self.children = children
        self.hiddenBytes = hiddenBytes
    }

    var sizeString: String { size.fileSizeString }

    var visibleChildren: [DiskNode] {
        children.filter { $0.size > 0 }
    }
}
