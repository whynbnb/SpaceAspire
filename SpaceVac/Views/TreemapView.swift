import AppKit
import SwiftUI

struct TreemapTile: Identifiable {
    let node: DiskNode
    let rect: CGRect

    var id: String { node.id }
}

enum TreemapLayout {
    private struct Item {
        let node: DiskNode
        let area: CGFloat
    }

    /// Squarified treemap. Items are laid out from largest to smallest and the
    /// result fills the given rectangle.
    static func tiles(for node: DiskNode?, in rect: CGRect, limit: Int = 160) -> [TreemapTile] {
        guard let node, node.isDirectory, rect.width > 1, rect.height > 1 else { return [] }

        let sorted = node.children
            .filter { $0.size > 0 }
            .sorted { $0.size > $1.size }

        guard !sorted.isEmpty else { return [] }

        let visible = Array(sorted.prefix(limit))
        let total = visible.reduce(CGFloat(0)) { $0 + CGFloat($1.size) }
        guard total > 0 else { return [] }

        var items = visible.map {
            Item(node: $0, area: CGFloat($0.size) / total * rect.width * rect.height)
        }

        var result: [TreemapTile] = []
        var free = rect
        var row: [Item] = []

        while !items.isEmpty {
            guard free.width > 0.5, free.height > 0.5 else { break }
            let next = items[0]
            let side = min(free.width, free.height)

            if row.isEmpty || worst(row + [next], side: side) <= worst(row, side: side) {
                row.append(next)
                items.removeFirst()
            } else {
                free = place(row: row, in: free, result: &result)
                row = []
            }
        }

        if !row.isEmpty {
            _ = place(row: row, in: free, result: &result)
        }
        return result
    }

    private static func worst(_ row: [Item], side: CGFloat) -> CGFloat {
        guard side > 0,
              let maximum = row.map({ $0.area }).max(),
              let minimum = row.map({ $0.area }).min(),
              maximum > 0, minimum > 0 else {
            return .greatestFiniteMagnitude
        }
        let sum = row.reduce(CGFloat(0)) { $0 + $1.area }
        guard sum > 0 else { return .greatestFiniteMagnitude }
        let sideSquared = side * side
        return max(
            sideSquared * maximum / (sum * sum),
            (sum * sum) / (sideSquared * minimum)
        )
    }

    private static func place(
        row: [Item],
        in rect: CGRect,
        result: inout [TreemapTile]
    ) -> CGRect {
        let area = row.reduce(CGFloat(0)) { $0 + $1.area }
        guard area > 0, rect.width > 0, rect.height > 0 else { return rect }

        if rect.width >= rect.height {
            let width = min(rect.width, area / rect.height)
            guard width > 0 else { return rect }
            var y = rect.minY
            for item in row {
                let available = max(0, rect.maxY - y)
                let height = min(available, item.area / width)
                result.append(TreemapTile(
                    node: item.node,
                    rect: CGRect(x: rect.minX, y: y, width: width, height: height)
                ))
                y += height
            }
            return CGRect(
                x: rect.minX + width,
                y: rect.minY,
                width: max(0, rect.width - width),
                height: rect.height
            )
        } else {
            let height = min(rect.height, area / rect.width)
            guard height > 0 else { return rect }
            var x = rect.minX
            for item in row {
                let available = max(0, rect.maxX - x)
                let width = min(available, item.area / height)
                result.append(TreemapTile(
                    node: item.node,
                    rect: CGRect(x: x, y: rect.minY, width: width, height: height)
                ))
                x += width
            }
            return CGRect(
                x: rect.minX,
                y: rect.minY + height,
                width: rect.width,
                height: max(0, rect.height - height)
            )
        }
    }
}

struct TreemapView: View {
    let node: DiskNode?
    let selectedID: String?
    let isLoading: Bool
    @ObservedObject var notes: NoteStore
    let onSelect: (DiskNode) -> Void
    let onDrill: (DiskNode) -> Void
    let onOpenInFinder: (DiskNode) -> Void
    let onCopyPath: (DiskNode) -> Void
    let onScanHere: (DiskNode) -> Void
    let onPreview: (DiskNode) -> Void

    @State private var hoveredID: String?
    @State private var hoverPoint: CGPoint = .zero
    @State private var contextNode: DiskNode?
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            let tiles = TreemapLayout.tiles(for: node, in: rect)
            let hoveredTile = tiles.first { $0.id == hoveredID }

            ZStack {
                Color(nsColor: .underPageBackgroundColor)

                ForEach(tiles) { tile in
                    tileView(tile)
                }

                if tiles.isEmpty {
                    emptyState
                }

                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            hoverPoint = location
                            let hit = tiles.first { $0.rect.contains(location) }
                            hoveredID = hit?.id
                            if hit != nil { contextNode = hit?.node }
                        case .ended:
                            hoveredID = nil
                        }
                    }
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                if let tile = tiles.first(where: { $0.rect.contains(value.location) }) {
                                    onSelect(tile.node)
                                    if tile.node.isDirectory {
                                        onDrill(tile.node)
                                    }
                                } else if let node {
                                    onSelect(node)
                                }
                            }
                    )
            }
            .contextMenu {
                if let node = contextNode {
                    contextMenu(for: node)
                }
            }
            .overlay(alignment: .topLeading) {
                if let hoveredTile {
                    tooltip(for: hoveredTile.node)
                        .offset(
                            x: min(max(hoverPoint.x + 14, 8), max(8, geo.size.width - 300)),
                            y: min(max(hoverPoint.y + 14, 8), max(8, geo.size.height - 200))
                        )
                }
            }
            .clipped()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: isLoading ? "hourglass" : "square.split.2x2")
                .font(.system(size: 28, weight: .light))
            Text(isLoading ? L("正在扫描…", "Scanning…") : L("没有可显示的内容", "Nothing to display"))
                .font(.headline)
            if !isLoading, let node {
                Text("\(node.size.fileSizeString) · \(node.fileCount) \(L("个文件", "files"))")
                    .font(.caption)
                    .monospacedDigit()
                if node.hiddenBytes > 0 {
                    Text(L("其中 \(node.hiddenBytes.fileSizeString) 是小于 64 KB 的文件，未单独展开",
                           "\(node.hiddenBytes.fileSizeString) is in files smaller than 64 KB and not expanded separately"))
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
            }
            if isLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .foregroundStyle(.secondary)
        .padding(24)
    }

    private func tileView(_ tile: TreemapTile) -> some View {
        let rect = tile.rect.insetBy(dx: 0.75, dy: 0.75)
        let radius = min(4, min(rect.width, rect.height) * 0.16)
        let base = color(for: tile.node)
        let isHovered = tile.id == hoveredID
        let isSelected = tile.id == selectedID

        return ZStack {
            RoundedRectangle(cornerRadius: radius)
                .fill(base)

            if isHovered {
                RoundedRectangle(cornerRadius: radius)
                    .fill(Color.white.opacity(0.13))
            }

            RoundedRectangle(cornerRadius: radius)
                .stroke(
                    isSelected ? Color.white
                        : (isHovered ? Color.white.opacity(0.85) : Color.black.opacity(0.22)),
                    lineWidth: isSelected ? 2 : (isHovered ? 1.5 : 0.5)
                )

            if rect.width > 62, rect.height > 25 {
                let fontSize: CGFloat = rect.height > 54 ? 12 : 10
                let hasSubtitle = rect.height > 44
                VStack(spacing: 2) {
                    Text(truncated(tile.node.displayName, width: rect.width - 12, fontSize: fontSize))
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if hasSubtitle {
                        Text(tile.node.sizeString)
                            .font(.system(size: 9, weight: .regular))
                            .foregroundColor(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                // Keep text at its ideal size; scaling/animating a text layer
                // rasterizes it and makes glyphs look blurry mid-animation.
                .fixedSize()
                .transaction { $0.animation = nil }
            }
        }
        .overlay(alignment: .topLeading) {
            markBadge(for: tile.node)
                .padding(5)
        }
        .frame(width: max(0, rect.width), height: max(0, rect.height))
        .position(x: rect.midX, y: rect.midY)
        .transition(.opacity)
    }

    /// A filled dot means the item itself is marked. A hollow dot means the
    /// folder contains marked items somewhere inside it.
    @ViewBuilder
    private func markBadge(for node: DiskNode) -> some View {
        if let mark = notes.mark(for: node.url.path) {
            Circle()
                .fill(mark.tag.color)
                .frame(width: 8, height: 8)
                .overlay {
                    Circle().stroke(Color.black.opacity(0.42), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        } else if node.isDirectory, let mark = notes.descendantMark(for: node.url.path) {
            Circle()
                .fill(Color.black.opacity(0.26))
                .frame(width: 8, height: 8)
                .overlay {
                    Circle().stroke(mark.tag.color, lineWidth: 1.8)
                }
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        }
    }

    private func truncated(_ text: String, width: CGFloat, fontSize: CGFloat) -> String {
        let maxCharacters = max(3, Int(width / (fontSize * 0.62)))
        guard text.count > maxCharacters else { return text }
        return String(text.prefix(maxCharacters - 1)) + "…"
    }

    /// Stable color derived from the node path so tiles keep their color
    /// while live updates reorder and resize them. Uses the same golden-ratio
    /// palette as the original index-based scheme.
    private func color(for node: DiskNode) -> Color {
        let goldenRatio = 0.6180339887498949
        var hash: UInt64 = 14695981039346656037
        for byte in node.id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        let slot = Double(hash % 256)
        let hue = (0.53 + slot * goldenRatio).truncatingRemainder(dividingBy: 1)
        let saturation = node.isDirectory ? 0.52 : 0.34
        let brightness = node.isDirectory ? 0.74 : 0.60
        return Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    @ViewBuilder
    private func contextMenu(for node: DiskNode) -> some View {
        Button {
            onSelect(node)
            if node.isDirectory {
                onDrill(node)
            } else {
                NSWorkspace.shared.open(node.url)
            }
        } label: {
            Label(node.isDirectory ? L("打开并平铺", "Open and Tile") : L("打开", "Open"),
                  systemImage: node.isDirectory ? "square.grid.2x2" : "arrow.right.circle")
        }

        Divider()

        Button {
            onPreview(node)
        } label: {
            Label(L("快速预览", "Quick Look"), systemImage: "eye")
        }

        Button {
            onOpenInFinder(node)
        } label: {
            Label(L("在 Finder 中显示", "Show in Finder"), systemImage: "finder")
        }

        Button {
            onCopyPath(node)
        } label: {
            Label(L("复制路径", "Copy Path"), systemImage: "doc.on.doc")
        }

        if node.isDirectory {
            Divider()
            Button {
                onScanHere(node)
            } label: {
                Label(L("以此目录重新扫描", "Rescan from This Folder"), systemImage: "scope")
            }
        }
    }

    private func tooltip(for node: DiskNode) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: node.isDirectory ? "folder.fill" : "doc.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Text(node.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            Text(PathUtils.abbreviated(node.url.path))
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary.opacity(0.95))
                .lineLimit(2)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
            if node.name != node.displayName {
                Text(L("实际名称：\(node.name)", "Actual name: \(node.name)"))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack(spacing: 12) {
                Label(node.sizeString, systemImage: "internaldrive")
                if node.isDirectory {
                    Label("\(node.children.count) \(L("项", "items"))", systemImage: "folder")
                } else {
                    Label(L("文件", "File"), systemImage: "doc")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(Color.secondary.opacity(0.95))

            markInfo(for: node)

            Text(node.isDirectory
                 ? L("点击进入并平铺 · 右键更多操作", "Click to open and tile · Right-click for more")
                 : L("点击查看 · 右键更多操作", "Click to view · Right-click for more"))
                .font(.system(size: 10))
                .foregroundStyle(Color.secondary.opacity(0.8))
        }
        .padding(12)
        .frame(width: 280, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.98))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func markInfo(for node: DiskNode) -> some View {
        if let mark = notes.mark(for: node.url.path) {
            Divider()
                .padding(.vertical, 2)
            HStack(spacing: 6) {
                Circle()
                    .fill(mark.tag.color)
                    .frame(width: 8, height: 8)
                Text(L("已标记 · \(mark.displayName)", "Marked · \(mark.displayName)"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
            }
            if !mark.note.isEmpty {
                Text(mark.note)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary.opacity(0.95))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if node.isDirectory, let mark = notes.descendantMark(for: node.url.path) {
            Divider()
                .padding(.vertical, 2)
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.black.opacity(0.3))
                    .frame(width: 8, height: 8)
                    .overlay {
                        Circle().stroke(mark.tag.color, lineWidth: 1.5)
                    }
                let count = notes.descendantMarkCount(for: node.url.path)
                Text(count > 1
                     ? L("内含 \(count) 项标记 · \(mark.displayName)", "\(count) marks inside · \(mark.displayName)")
                     : L("内含标记 · \(mark.displayName)", "Contains a mark · \(mark.displayName)"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.secondary.opacity(0.95))
                    .lineLimit(1)
            }
        }
    }
}
