import AppKit
import SwiftUI

/// Measures the floating hover card so it can be placed on a side that keeps
/// the pointer clear instead of covering the hovered tile.
private struct TooltipSizePreferenceKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

struct TreemapTile: Identifiable {
    let node: DiskNode
    let rect: CGRect
    var depth: Int = 0
    /// Height of the folder header drawn at the top inside the tile.
    var headerHeight: CGFloat = 0
    /// True when this folder tile already contains recursively drawn children.
    var hasChildren: Bool = false
    /// True when the folder was marked as ignored, independent of whether the
    /// shrunken display is currently enabled.
    var isIgnored: Bool = false
    /// Non-nil for the synthetic tile that groups files below the individual
    /// file-node threshold. The value is the total allocated size of those
    /// files in the parent folder.
    var aggregateBytes: Int64?
    /// Hue family inherited from the top-level tile so nested children stay
    /// visually grouped with their parent under the family palette.
    var hue: Double = 0
    /// Stable hue of this item itself, used by per-item palettes.
    var ownHue: Double = 0
    /// Stable per-item value used for subtle color variation.
    var seed: Double = 0

    var id: String {
        if aggregateBytes != nil {
            return "aggregate:" + node.id
        }
        return node.id
    }
}

enum TreemapLayout {
    private struct Item {
        let node: DiskNode
        let area: CGFloat
        let aggregateBytes: Int64?
    }

    private struct Weighted {
        let node: DiskNode
        let weight: CGFloat
        let aggregateBytes: Int64?
    }

    /// Keep nested drawing bounded so very large scans stay responsive.
    private static let maximumDepth = 4
    private static let nestedChildLimit = 48
    private static let maximumNestedTiles = 600

    /// Squarified treemap. Items are laid out from largest to smallest and the
    /// result fills the given rectangle. With `recursive`, each directory tile
    /// is laid out again inside its own bounds so children remain visible
    /// without drilling into the folder.
    static func tiles(for node: DiskNode?, in rect: CGRect, limit: Int = 160,
                      recursive: Bool = false, ignoredPaths: Set<String> = [],
                      applyIgnored: Bool = true, hiddenTopCount: Int = 0) -> [TreemapTile] {
        guard let node, node.isDirectory, rect.width > 1, rect.height > 1 else { return [] }

        var budget = recursive ? maximumNestedTiles : Int.max
        var result: [TreemapTile] = []
        appendTiles(of: node, in: rect, depth: 0, limit: limit,
                    recursive: recursive, ignoredPaths: ignoredPaths,
                    applyIgnored: applyIgnored, hiddenTopCount: hiddenTopCount,
                    familyHue: nil, budget: &budget, result: &result)
        return result
    }

    private static func appendTiles(
        of node: DiskNode,
        in rect: CGRect,
        depth: Int,
        limit: Int,
        recursive: Bool,
        ignoredPaths: Set<String>,
        applyIgnored: Bool,
        hiddenTopCount: Int,
        familyHue: Double?,
        budget: inout Int,
        result: inout [TreemapTile]
    ) {
        let childLimit = depth == 0 ? limit : nestedChildLimit
        // The scanner and cache decoder keep children sorted by size, so the
        // layout only needs to collect the positive-size prefix instead of
        // filtering and re-sorting the whole array on every pass.
        var visible: [DiskNode] = []
        visible.reserveCapacity(min(childLimit, node.children.count))
        var hiddenRemaining = depth == 0 ? hiddenTopCount : 0
        var lastHidden: DiskNode?
        for child in node.children where child.size > 0 {
            if hiddenRemaining > 0 {
                hiddenRemaining -= 1
                lastHidden = child
                continue
            }
            visible.append(child)
            if visible.count == childLimit { break }
        }
        // Hiding the largest five should not leave the view empty when the
        // folder has five or fewer items; keep the smallest of the hidden set.
        if visible.isEmpty, let lastHidden {
            visible.append(lastHidden)
        }

        let ignoredSet = applyIgnored ? ignoredPaths : []
        let ignoredCount = visible.reduce(0) { $0 + (ignoredSet.contains($1.id) ? 1 : 0) }
        let normalTotal = visible.reduce(CGFloat(0)) { partial, child in
            ignoredSet.contains(child.id) ? partial : partial + CGFloat(child.size)
        }
        // All ignored items share a small fixed slice of the area, so a huge
        // ignored folder cannot dominate its siblings. When every item is
        // ignored, draw them as equal small tiles instead of using real sizes.
        let ignoredWeightEach = ignoredCount > 0
            ? (normalTotal > 0 ? normalTotal * 0.08 / CGFloat(ignoredCount) : 1)
            : 0
        var weighted: [Weighted]
        if ignoredCount == 0 {
            weighted = visible.map {
                Weighted(node: $0, weight: max(1, CGFloat($0.size)), aggregateBytes: nil)
            }
        } else {
            weighted = visible.map { child -> Weighted in
                let ignored = ignoredSet.contains(child.id)
                let weight: CGFloat
                if ignored {
                    weight = normalTotal > 0
                        ? min(CGFloat(child.size), max(1, ignoredWeightEach))
                        : 1
                } else {
                    weight = max(1, CGFloat(child.size))
                }
                return Weighted(node: child, weight: weight, aggregateBytes: nil)
            }
        }
        // Files below the individual node threshold are not stored as separate
        // records, but they still occupy space. Group them into one tile so the
        // chart accounts for every byte, matching the folder's total size.
        if node.hiddenBytes > 0 {
            weighted.append(Weighted(node: node,
                                     weight: max(1, CGFloat(node.hiddenBytes)),
                                     aggregateBytes: node.hiddenBytes))
        }
        weighted.sort { lhs, rhs in
            if lhs.weight != rhs.weight {
                return lhs.weight > rhs.weight
            }
            if (lhs.aggregateBytes != nil) != (rhs.aggregateBytes != nil) {
                return lhs.aggregateBytes == nil
            }
            return lhs.node.name < rhs.node.name
        }
        let totalWeight = weighted.reduce(CGFloat(0)) { $0 + $1.weight }
        guard totalWeight > 0 else { return }

        let items = weighted.map {
            Item(node: $0.node,
                 area: $0.weight / totalWeight * rect.width * rect.height,
                 aggregateBytes: $0.aggregateBytes)
        }

        var placements: [TreemapTile] = []
        var free = rect
        var row: [Item] = []
        var itemIndex = 0

        while itemIndex < items.count {
            guard free.width > 0.5, free.height > 0.5 else { break }
            let next = items[itemIndex]
            let side = min(free.width, free.height)

            if row.isEmpty || worst(row + [next], side: side) <= worst(row, side: side) {
                row.append(next)
                itemIndex += 1
            } else {
                free = place(row: row, in: free, result: &placements)
                row = []
            }
        }

        if !row.isEmpty {
            _ = place(row: row, in: free, result: &placements)
        }

        for placement in placements {
            let tileRect = placement.rect
            guard tileRect.width > 1, tileRect.height > 1 else { continue }

            let isAggregate = placement.aggregateBytes != nil
            let proposedHeader = recursive && !isAggregate
                ? headerHeight(for: placement.node, in: tileRect) : 0
            let contentRect = CGRect(
                x: tileRect.minX + 2,
                y: tileRect.minY + proposedHeader + 2,
                width: max(0, tileRect.width - 4),
                height: max(0, tileRect.height - proposedHeader - 4)
            )
            let isIgnored = !isAggregate && ignoredPaths.contains(placement.node.id)
            let canRecurse = !isAggregate && recursive && depth < maximumDepth && budget > 0
                && placement.node.isDirectory
                && !(applyIgnored && isIgnored)
                && placement.node.hasVisibleChildren
                && proposedHeader > 0
                && contentRect.width >= 48
                && contentRect.height >= 34

            let parentIndex = result.count
            let colorSeed = TreemapColor.seed(
                for: isAggregate ? "aggregate:" + placement.node.id : placement.node.id
            )
            let tileHue = familyHue ?? colorSeed.hue
            result.append(TreemapTile(
                node: placement.node,
                rect: tileRect,
                depth: depth,
                headerHeight: proposedHeader,
                isIgnored: isIgnored,
                aggregateBytes: placement.aggregateBytes,
                hue: tileHue,
                ownHue: colorSeed.hue,
                seed: colorSeed.seed
            ))
            // Top-level tiles are already limited by `limit`. The recursion
            // budget only controls nested drawing; it must never drop a
            // sibling tile, or the treemap would be left with empty holes.
            if depth > 0 { budget -= 1 }

            guard canRecurse else { continue }

            appendTiles(
                of: placement.node,
                in: contentRect,
                depth: depth + 1,
                limit: limit,
                recursive: recursive,
                ignoredPaths: ignoredPaths,
                applyIgnored: applyIgnored,
                hiddenTopCount: hiddenTopCount,
                familyHue: tileHue,
                budget: &budget,
                result: &result
            )
            if result.count > parentIndex + 1 {
                result[parentIndex].hasChildren = true
            }
        }
    }

    /// Folder tiles show a compact header at the top so nested children never
    /// hide the folder's own name and size.
    private static func headerHeight(for node: DiskNode, in rect: CGRect) -> CGFloat {
        guard node.isDirectory, rect.width >= 54 else { return 0 }
        if rect.height >= 90 { return 18 }
        if rect.height >= 52 { return 15 }
        if rect.height >= 38 { return 12 }
        return 0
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
                    rect: CGRect(x: rect.minX, y: y, width: width, height: height),
                    aggregateBytes: item.aggregateBytes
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
                    rect: CGRect(x: x, y: rect.minY, width: width, height: height),
                    aggregateBytes: item.aggregateBytes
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

@MainActor
private final class SizeTextCache {
    private var values: [Int64: String] = [:]

    func text(for size: Int64) -> String {
        if let value = values[size] { return value }
        let value = size.fileSizeString
        values[size] = value
        return value
    }
}

@MainActor
private final class TreemapLayoutCache {
    private struct Key: Equatable {
        let revision: Int
        let nodeID: String?
        let width: CGFloat
        let height: CGFloat
        let recursive: Bool
        let applyIgnored: Bool
        let hiddenTopCount: Int
        let ignoredPaths: Set<String>
    }

    private var key: Key?
    private var tiles: [TreemapTile] = []

    func tiles(
        for node: DiskNode?,
        revision: Int,
        in rect: CGRect,
        recursive: Bool,
        ignoredPaths: Set<String>,
        applyIgnored: Bool,
        hiddenTopCount: Int
    ) -> [TreemapTile] {
        let key = Key(
            revision: revision,
            nodeID: node?.id,
            width: rect.width,
            height: rect.height,
            recursive: recursive,
            applyIgnored: applyIgnored,
            hiddenTopCount: hiddenTopCount,
            ignoredPaths: ignoredPaths
        )
        if key == self.key { return tiles }

        self.key = key
        tiles = TreemapLayout.tiles(
            for: node,
            in: rect,
            recursive: recursive,
            ignoredPaths: ignoredPaths,
            applyIgnored: applyIgnored,
            hiddenTopCount: hiddenTopCount
        )
        return tiles
    }
}

struct TreemapView: View {
    let node: DiskNode?
    let revision: Int
    let selectedID: String?
    let isLoading: Bool
    let recursive: Bool
    let applyIgnored: Bool
    let hiddenTopCount: Int
    let palette: TreemapPalette
    @ObservedObject var ignores: IgnoreStore
    @ObservedObject var notes: NoteStore
    let onSelect: (DiskNode) -> Void
    let onDrill: (DiskNode) -> Void
    let onOpenInFinder: (DiskNode) -> Void
    let onCopyPath: (DiskNode) -> Void
    let onScanHere: (DiskNode) -> Void
    let onPreview: (DiskNode) -> Void
    let onDeleted: (String) -> Void

    @State private var hoveredID: String?
    @State private var hoverPoint: CGPoint = .zero
    @State private var tooltipSize = CGSize(width: 280, height: 180)
    @State private var contextNode: DiskNode?
    @State private var lastTapID: String?
    @State private var lastTapTime: TimeInterval = 0
    @State private var trashTarget: DiskNode?
    @State private var permanentDeleteTarget: DiskNode?
    @State private var deleteError: String?
    @State private var layoutCache = TreemapLayoutCache()
    @State private var sizeCache = SizeTextCache()
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue
    @AppStorage(AppSettings.confirmTrashKey) private var confirmTrash = true

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            let tiles = layoutCache.tiles(
                for: node,
                revision: revision,
                in: rect,
                recursive: recursive,
                ignoredPaths: ignores.paths,
                applyIgnored: applyIgnored,
                hiddenTopCount: hiddenTopCount
            )
            let hoveredTile = tiles.last { $0.id == hoveredID }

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
                            let hit = tiles.last { $0.rect.contains(location) }
                            if hit?.id != hoveredID {
                                hoveredID = hit?.id
                            }
                            // Keep the context-menu target while the pointer
                            // moves out of the treemap toward an open menu
                            // (handled by `.ended`), but clear it whenever the
                            // pointer is over empty space inside the treemap
                            // so a background right-click cannot target the
                            // previous tile.
                            contextNode = hit.flatMap {
                                $0.aggregateBytes == nil ? $0.node : nil
                            }
                        case .ended:
                            if hoveredID != nil {
                                hoveredID = nil
                            }
                        }
                    }
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                handleTap(at: value.location, tiles: tiles, currentNode: node)
                            }
                    )
            }
            .contextMenu {
                if let node = contextNode {
                    contextMenu(for: node)
                }
            }
            .confirmationDialog(
                L("移到废纸篓？", "Move to Trash?"),
                isPresented: Binding(
                    get: { trashTarget != nil },
                    set: { if !$0 { trashTarget = nil } }
                ),
                titleVisibility: .visible,
                presenting: trashTarget
            ) { node in
                Button(L("移到废纸篓", "Move to Trash"), role: .destructive) {
                    moveToTrash(node)
                }
                Button(L("取消", "Cancel"), role: .cancel) {}
            } message: { node in
                Text(L("“\(displayName(for: node))”会被移到废纸篓。",
                       "“\(displayName(for: node))” will be moved to the Trash."))
            }
            .confirmationDialog(
                L("永久删除？", "Delete Permanently?"),
                isPresented: Binding(
                    get: { permanentDeleteTarget != nil },
                    set: { if !$0 { permanentDeleteTarget = nil } }
                ),
                titleVisibility: .visible,
                presenting: permanentDeleteTarget
            ) { node in
                Button(L("永久删除", "Delete Permanently"), role: .destructive) {
                    deletePermanently(node)
                }
                Button(L("取消", "Cancel"), role: .cancel) {}
            } message: { node in
                Text(L("“\(displayName(for: node))”会被立即删除且无法恢复，不会移到废纸篓。",
                       "“\(displayName(for: node))” will be deleted immediately and cannot be recovered. It will not go to the Trash."))
            }
            .alert(
                L("无法删除", "Unable to Delete"),
                isPresented: Binding(
                    get: { deleteError != nil },
                    set: { if !$0 { deleteError = nil } }
                )
            ) {
                Button(L("好", "OK")) { deleteError = nil }
            } message: {
                Text(deleteError ?? "")
            }
            .overlay(alignment: .topLeading) {
                if let hoveredTile {
                    tooltip(for: hoveredTile)
                        .background {
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: TooltipSizePreferenceKey.self,
                                    value: proxy.size
                                )
                            }
                        }
                        .offset(tooltipOffset(in: geo.size, point: hoverPoint))
                }
            }
            .onPreferenceChange(TooltipSizePreferenceKey.self) { size in
                guard size.width > 0, size.height > 0 else { return }
                tooltipSize = size
            }
            .clipped()
        }
    }

    /// Places the hover card in the nearest of the four quadrants around the
    /// pointer while keeping the pointer itself clear. Side placements win
    /// ties, so a card near the bottom stays beside the cursor instead of
    /// jumping entirely above it; among side placements it is vertically
    /// centered on the cursor.
    private func tooltipOffset(in bounds: CGSize, point: CGPoint) -> CGSize {
        let gap: CGFloat = 18
        let margin: CGFloat = 8
        let width = min(tooltipSize.width, max(0, bounds.width - margin * 2))
        let height = min(tooltipSize.height, max(0, bounds.height - margin * 2))
        let maxX = max(margin, bounds.width - width - margin)
        let maxY = max(margin, bounds.height - height - margin)

        let candidatesX = [point.x + gap, point.x - gap - width]
        let candidatesY = [
            point.y - height / 2,
            point.y + gap,
            point.y - gap - height
        ]
        var closestValid: (rect: CGRect, distance: CGFloat, isSide: Bool)?
        var closestAny: (rect: CGRect, distance: CGFloat)?

        for rawX in candidatesX {
            let x = min(max(rawX, margin), maxX)
            for rawY in candidatesY {
                let y = min(max(rawY, margin), maxY)
                let rect = CGRect(x: x, y: y, width: width, height: height)
                let dx = max(max(rect.minX - point.x, 0), point.x - rect.maxX)
                let dy = max(max(rect.minY - point.y, 0), point.y - rect.maxY)
                let distance = dx * dx + dy * dy
                if closestAny == nil || distance < closestAny!.distance {
                    closestAny = (rect, distance)
                }
                // Leave a small clearance for the card's shadow as well.
                let clear = rect.insetBy(dx: -2, dy: -2)
                guard !clear.contains(point) else { continue }
                let isSide = point.x <= clear.minX || point.x >= clear.maxX
                let isCloser = closestValid == nil
                    || distance < closestValid!.distance - 0.001
                let winsTie = abs(distance - (closestValid?.distance ?? .greatestFiniteMagnitude)) <= 0.001
                    && isSide && closestValid?.isSide == false
                if isCloser || winsTie {
                    closestValid = (rect, distance, isSide)
                }
            }
        }

        let chosen = closestValid ?? closestAny.map { (rect: $0.rect, distance: $0.distance, isSide: false) }
        return CGSize(width: chosen?.rect.minX ?? margin,
                      height: chosen?.rect.minY ?? margin)
    }

    /// A single click only selects a tile so its details can be inspected.
    /// Entering a folder (or opening a file) requires a second click within
    /// the system double-click interval.
    private func handleTap(at location: CGPoint, tiles: [TreemapTile], currentNode: DiskNode?) {
        guard let tile = tiles.last(where: { $0.rect.contains(location) }) else {
            lastTapID = nil
            if let currentNode {
                onSelect(currentNode)
            }
            return
        }
        guard tile.aggregateBytes == nil else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let isSecondTap = lastTapID == tile.id
            && now - lastTapTime <= NSEvent.doubleClickInterval

        onSelect(tile.node)

        if isSecondTap {
            lastTapID = nil
            lastTapTime = 0
            if tile.node.isDirectory {
                onDrill(tile.node)
            } else {
                NSWorkspace.shared.open(tile.node.url)
            }
        } else {
            lastTapID = tile.id
            lastTapTime = now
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
        let base = color(for: tile)
        let isHovered = tile.id == hoveredID
        let isSelected = tile.id == selectedID
        let nested = tile.hasChildren
        let hasHeader = tile.headerHeight > 0
        let isAggregate = tile.aggregateBytes != nil

        return ZStack {
            RoundedRectangle(cornerRadius: radius)
                .fill(base)

            if hasHeader {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.black.opacity(0.24))
                        .frame(height: min(tile.headerHeight, rect.height))
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 0.5)
                    Spacer(minLength: 0)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius))
            }

            if isHovered {
                RoundedRectangle(cornerRadius: radius)
                    .fill(Color.white.opacity(0.13))
            }

            RoundedRectangle(cornerRadius: radius)
                .stroke(
                    isSelected ? Color.white
                        : (isHovered ? Color.white.opacity(0.85) : Color.black.opacity(nested ? 0.34 : 0.22)),
                    lineWidth: isSelected ? 2 : (isHovered ? 1.5 : (nested ? 1.1 : 0.5))
                )

            if isAggregate {
                aggregateLabel(tile, rect: rect)
            } else if !hasHeader, !nested, rect.width > 62, rect.height > 25 {
                let fontSize: CGFloat = rect.height > 54 ? 12 : 10
                let hasSubtitle = rect.height > 44
                VStack(spacing: 2) {
                    Text(truncated(displayName(for: tile.node), width: rect.width - 12, fontSize: fontSize))
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if hasSubtitle {
                        Text(sizeCache.text(for: tile.node.size))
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
            if hasHeader {
                folderHeader(for: tile, width: rect.width)
            }
        }
        .overlay(alignment: .topLeading) {
            if !hasHeader, !isAggregate {
                markBadge(for: tile.node)
                    .padding(5)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !isAggregate, tile.isIgnored, rect.width > 42, rect.height > 24 {
                Image(systemName: "eye.slash")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white.opacity(0.92))
                    .padding(3)
                    .background(Circle().fill(Color.black.opacity(0.30)))
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: max(0, rect.width), height: max(0, rect.height))
        .position(x: rect.midX, y: rect.midY)
        .transition(.opacity)
    }

    /// The synthetic tile for files below the individual node threshold. A
    /// document icon marks it as a file group instead of a folder.
    @ViewBuilder
    private func aggregateLabel(_ tile: TreemapTile, rect: CGRect) -> some View {
        let bytes = tile.aggregateBytes ?? 0
        let showsName = rect.width > 52 && rect.height > 20
        let showsSize = rect.width > 62 && rect.height > 44

        if rect.width > 16, rect.height > 16 {
            let fontSize: CGFloat = rect.height > 54 ? 12 : 10
            VStack(spacing: 2) {
                HStack(spacing: 3) {
                    Image(systemName: "doc.fill")
                        .font(.system(size: rect.height > 54 ? 11 : 9))
                    if showsName {
                        Text(truncated(L("小文件", "Small files"),
                                       width: rect.width - 24, fontSize: fontSize))
                            .font(.system(size: fontSize, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                if showsSize {
                    Text(sizeCache.text(for: bytes))
                        .font(.system(size: 9, weight: .regular))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .foregroundColor(.white)
            .fixedSize()
            .transaction { $0.animation = nil }
        }
    }

    /// Folder name and size live in a header at the top inside the tile so
    /// recursively drawn children cannot cover them.
    private func folderHeader(for tile: TreemapTile, width: CGFloat) -> some View {
        let fontSize: CGFloat = tile.headerHeight >= 17 ? 11 : (tile.headerHeight >= 14 ? 10 : 9)
        let showsSize = width > 130
        let showsBadge = width > 70
        let reserved: CGFloat = (showsSize ? 56 : 0) + (showsBadge ? 13 : 0)
        return HStack(spacing: 4) {
            Text(truncated(displayName(for: tile.node),
                           width: max(CGFloat(24), width - reserved - 12),
                           fontSize: fontSize))
                .font(.system(size: fontSize, weight: .semibold))
                .lineLimit(1)
            if showsSize || showsBadge {
                Spacer(minLength: 3)
            }
            if showsSize {
                Text(sizeCache.text(for: tile.node.size))
                    .font(.system(size: 9, weight: .regular))
                    .foregroundColor(.white.opacity(0.78))
                    .lineLimit(1)
                    .fixedSize()
            }
            if showsBadge {
                markBadge(for: tile.node)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 5)
        .frame(width: width, height: tile.headerHeight)
        .allowsHitTesting(false)
    }

    /// A filled dot means the item itself is marked. A hollow dot means the
    /// folder contains marked items somewhere inside it.
    @ViewBuilder
    private func markBadge(for node: DiskNode) -> some View {
        if let mark = notes.mark(for: node.path) {
            Circle()
                .fill(mark.tag.color)
                .frame(width: 8, height: 8)
                .overlay {
                    Circle().stroke(Color.black.opacity(0.42), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        } else if node.isDirectory, let mark = notes.descendantMark(for: node.path) {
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

    /// Standard folders use Finder's localized names while bundles keep the
    /// display name stored by the scanner.
    private func displayName(for node: DiskNode) -> String {
        guard FinderNames.needsPathLookup(node.name) else { return node.displayName }
        return FinderNames.displayName(for: node.path, fallback: node.displayName)
    }

    /// Stable color derived from the node path so tiles keep their color
    /// while live updates reorder and resize them. Nested tiles reuse the
    /// top-level hue family and only vary in brightness, keeping recursive
    /// layouts readable.
    private func color(for tile: TreemapTile) -> Color {
        palette.color(familyHue: tile.hue, itemHue: tile.ownHue,
                      seed: tile.seed, depth: tile.depth,
                      isDirectory: tile.aggregateBytes == nil && tile.node.isDirectory)
    }

    @ViewBuilder
    private func contextMenu(for node: DiskNode) -> some View {
        let ignored = ignores.contains(node.id)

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
                ignores.toggle(node.id)
            } label: {
                Label(ignored ? L("取消忽略", "Stop Ignoring") : L("忽略此文件夹", "Ignore Folder"),
                      systemImage: ignored ? "eye" : "eye.slash")
            }

            Divider()
            Button {
                onScanHere(node)
            } label: {
                Label(L("以此目录重新扫描", "Rescan from This Folder"), systemImage: "scope")
            }
        }

        Divider()
        Button(role: .destructive) {
            if confirmTrash {
                trashTarget = node
            } else {
                moveToTrash(node)
            }
        } label: {
            Label(confirmTrash ? L("移到废纸篓…", "Move to Trash…") : L("移到废纸篓", "Move to Trash"),
                  systemImage: "trash")
        }

        Button(role: .destructive) {
            permanentDeleteTarget = node
        } label: {
            Label(L("永久删除…", "Delete Permanently…"), systemImage: "trash.slash")
        }
    }

    private func moveToTrash(_ node: DiskNode) {
        do {
            try FileManager.default.trashItem(at: node.url, resultingItemURL: nil)
            onDeleted(node.path)
        } catch {
            deleteError = error.localizedDescription
        }
    }

    private func deletePermanently(_ node: DiskNode) {
        do {
            try FileManager.default.removeItem(at: node.url)
            onDeleted(node.path)
        } catch {
            deleteError = error.localizedDescription
        }
    }

    @ViewBuilder
    private func tooltip(for tile: TreemapTile) -> some View {
        if let bytes = tile.aggregateBytes {
            aggregateTooltip(bytes: bytes, parent: tile.node)
        } else {
            tooltip(for: tile.node)
        }
    }

    /// Small files are grouped into one tile; the tooltip explains that the
    /// tile stands for real files rather than a folder.
    private func aggregateTooltip(bytes: Int64, parent: DiskNode) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Text(L("小文件", "Small files"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            Text(L("\(displayName(for: parent)) 内小于 64 KB 的文件合计",
                   "All files smaller than 64 KB in \(displayName(for: parent))"))
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary.opacity(0.95))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Label(sizeCache.text(for: bytes), systemImage: "internaldrive")
            }
            .font(.system(size: 11))
            .foregroundStyle(Color.secondary.opacity(0.95))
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

    private func tooltip(for node: DiskNode) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: node.isDirectory ? "folder.fill" : "doc.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Text(displayName(for: node))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            Text(PathUtils.abbreviated(node.path))
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary.opacity(0.95))
                .lineLimit(2)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
            if node.name != displayName(for: node) {
                Text(L("实际名称：\(node.name)", "Actual name: \(node.name)"))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack(spacing: 12) {
                Label(sizeCache.text(for: node.size), systemImage: "internaldrive")
                if node.isDirectory {
                    Label("\(node.children.count) \(L("项", "items"))", systemImage: "folder")
                } else {
                    Label(L("文件", "File"), systemImage: "doc")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(Color.secondary.opacity(0.95))

            markInfo(for: node)

            if ignores.contains(node.id) {
                Label(applyIgnored
                      ? L("已忽略 · 缩小显示", "Ignored · Shown smaller")
                      : L("已忽略 · 当前按实际大小显示", "Ignored · Shown at real size"),
                      systemImage: "eye.slash")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary.opacity(0.9))
            }

            Text(node.isDirectory
                 ? L("单击查看信息 · 双击进入并平铺 · 右键更多操作",
                     "Click to view · Double-click to open and tile · Right-click for more")
                 : L("单击查看信息 · 双击打开 · 右键更多操作",
                     "Click to view · Double-click to open · Right-click for more"))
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
        if let mark = notes.mark(for: node.path) {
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
        } else if node.isDirectory, let mark = notes.descendantMark(for: node.path) {
            Divider()
                .padding(.vertical, 2)
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.black.opacity(0.3))
                    .frame(width: 8, height: 8)
                    .overlay {
                        Circle().stroke(mark.tag.color, lineWidth: 1.5)
                    }
                let count = notes.descendantMarkCount(for: node.path)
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
