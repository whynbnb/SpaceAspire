import AppKit
import SwiftUI

struct BreadcrumbBar: View {
    let nodes: [DiskNode]
    let emptyTitle: String
    @Binding var ignoredDisplay: Bool
    @Binding var hiddenTopCount: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if nodes.isEmpty {
                Text(emptyTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(Array(nodes.enumerated()), id: \.offset) { index, node in
                            if index > 0 {
                                Image(systemName: "chevron.compact.right")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                            }
                            Button {
                                onSelect(index)
                            } label: {
                                Text(FinderNames.displayName(for: node.path, fallback: node.displayName))
                                    .font(.system(size: 12, weight: index == nodes.count - 1 ? .semibold : .regular))
                                    .foregroundStyle(index == nodes.count - 1 ? Color.primary : Color.secondary)
                                    .lineLimit(1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer(minLength: 8)

                if let current = nodes.last {
                    Text(current.sizeString)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Divider()
                .frame(height: 14)
                .opacity(0.7)

            Toggle(isOn: $ignoredDisplay) {
                Text(L("忽略", "Ignored"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .toggleStyle(.checkbox)
            .controlSize(.mini)
            .fixedSize()
            .help(L("开启后，标记为忽略的文件夹会缩小显示；关闭后恢复按实际大小显示。",
                    "When enabled, ignored folders are shown much smaller. Turn it off to display them at their real size."))

            Divider()
                .frame(height: 14)
                .opacity(0.7)

            HStack(spacing: 4) {
                Text(L("隐藏前", "Hide top"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Text("\(hiddenTopCount)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .frame(minWidth: 16, alignment: .trailing)
                    .foregroundStyle(hiddenTopCount == 0 ? Color.secondary : Color.primary)

                Button {
                    hiddenTopCount = max(0, hiddenTopCount - 5)
                } label: {
                    Text("−5")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .frame(minWidth: 22)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(hiddenTopCount == 0)
                .help(L("减少隐藏 5 项", "Show 5 more"))

                Button {
                    hiddenTopCount += 5
                } label: {
                    Text("+5")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .frame(minWidth: 22)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L("继续隐藏 5 项", "Hide 5 more"))

                Button {
                    hiddenTopCount = 0
                } label: {
                    Text(L("重置", "Reset"))
                        .font(.system(size: 10, weight: .medium))
                        .frame(minWidth: 30)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(hiddenTopCount == 0)
                .help(L("恢复显示全部项目", "Show all items"))
            }
            .fixedSize()
            .help(L("隐藏当前层最大的 N 项；每次加/减 5 项，重置恢复全部。每个目录会在本次启动内记住自己的数量，返回时恢复；重启后归零。",
                    "Hide the N largest items at the current level. Use −5/+5 to adjust, or Reset to show everything. Each folder remembers its own count for this launch, returning restores it, and the next launch starts at zero."))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minHeight: 30)
        .background {
            Color(nsColor: .windowBackgroundColor)
        }
    }
}

/// Shown in the main pane when a sidebar location no longer exists. It
/// replaces the treemap entirely so the previous location cannot linger, but
/// still offers a breadcrumb so an existing parent can be opened.
struct MissingDirectoryView: View {
    let path: String
    let onSelect: (String) -> Void
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    var body: some View {
        VStack(spacing: 0) {
            MissingPathBar(path: path, onSelect: onSelect)

            Divider()

            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(.orange)
                Text(L("目录不存在", "Folder Not Found"))
                    .font(.headline)
                Text(PathUtils.abbreviated(path))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
                Text(L("该目录可能已被删除或尚未创建。",
                       "This folder may have been deleted or not created yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
        }
    }
}

private struct MissingPathBar: View {
    let path: String
    let onSelect: (String) -> Void

    private struct Component {
        let title: String
        let path: String
    }

    private var components: [Component] {
        let canonical = PathUtils.canonical(path)
        guard canonical != "/" else {
            return [Component(title: "/", path: "/")]
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let underHome = canonical == home || canonical.hasPrefix(home + "/")

        var names: [String] = []
        var url = URL(fileURLWithPath: canonical)
        let stopPath = underHome ? home : "/"
        while url.path != stopPath, url.path != "/" {
            names.append(url.lastPathComponent)
            url.deleteLastPathComponent()
        }

        var result: [Component]
        var current: String
        if underHome {
            result = [Component(title: "~", path: home)]
            current = home
        } else {
            result = [Component(title: "/", path: "/")]
            current = ""
        }

        for name in names.reversed() {
            current += "/" + name
            let title = FinderNames.localizedName(for: current)
                ?? PathUtils.displayName(for: current)
            result.append(Component(title: title, path: current))
        }
        return result
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(Array(components.enumerated()), id: \.offset) { index, component in
                    if index > 0 {
                        Image(systemName: "chevron.compact.right")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                    Button {
                        onSelect(component.path)
                    } label: {
                        Text(component.title)
                            .font(.system(size: 12,
                                          weight: index == components.count - 1 ? .semibold : .regular))
                            .foregroundStyle(index == components.count - 1
                                             ? Color.orange : Color.secondary)
                            .lineLimit(1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(component.path)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minHeight: 30, maxHeight: 30)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct StatusBarView: View {
    @ObservedObject var explorer: ExplorerModel
    @ObservedObject var progress: ScanProgressStore

    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    var body: some View {
        HStack(spacing: 10) {
            if explorer.isScanning {
                ProgressView()
                    .controlSize(.small)
                Text("\(explorer.isIncrementalScan ? L("增量扫描中", "Incremental scan") : L("扫描中", "Scanning")) · \(progress.files.formatted()) \(L("个文件", "files")) · \(progress.bytes.scanProgressSizeString)")
                    .monospacedDigit()
                    .fixedSize()
                if explorer.isShowingCachedData {
                    Text(explorer.isCacheExpired
                         ? L("· 正在刷新过期缓存", "· Refreshing expired cache")
                         : L("· 正在刷新缓存", "· Refreshing cache"))
                        .foregroundStyle(explorer.isCacheExpired ? Color.orange : Color.secondary)
                        .fixedSize()
                }
                Button(L("取消", "Cancel")) {
                    explorer.cancelScan()
                }
                .buttonStyle(.link)
                .fixedSize()
            } else if explorer.isShowingCachedData {
                Text(explorer.isCacheExpired
                     ? L("缓存已过期 · 未刷新", "Cache expired · Not refreshed")
                     : L("缓存数据 · 未刷新", "Cached data · Not refreshed"))
                    .foregroundStyle(explorer.isCacheExpired ? Color.orange : Color.secondary)
                    .fixedSize()
                if let node = explorer.current {
                    Text("· \(node.visibleChildCount) \(L("项可显示", "items shown")) · \(L("共", "total")) \(node.sizeString)")
                        .monospacedDigit()
                }
            } else if let node = explorer.current {
                Text("\(node.visibleChildCount) \(L("项可显示", "items shown")) · \(L("共", "total")) \(node.sizeString)")
                    .monospacedDigit()
            } else {
                Text(L("就绪", "Ready"))
            }

            Spacer(minLength: 12)

            if explorer.lastScanDuration > 0 && !explorer.isScanning {
                Text(L("耗时 \(String(format: "%.1f", explorer.lastScanDuration))s",
                       "Took \(String(format: "%.1f", explorer.lastScanDuration))s"))
                    .foregroundStyle(.tertiary)
            }

            Text(PathUtils.abbreviated(explorer.current?.path ?? explorer.scanRoot.path))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

struct PaneDivider: View {
    @Binding var width: CGFloat
    let range: ClosedRange<CGFloat>
    let onCommit: () -> Void

    @State private var startWidth: CGFloat?
    @State private var isHovering = false

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside, !isHovering {
                            isHovering = true
                            NSCursor.resizeLeftRight.push()
                        } else if !inside, isHovering {
                            isHovering = false
                            NSCursor.pop()
                        }
                    }
                    .onDisappear {
                        if isHovering {
                            isHovering = false
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                if startWidth == nil {
                                    startWidth = width
                                }
                                let proposed = (startWidth ?? width) - value.translation.width
                                width = min(max(proposed, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in
                                startWidth = nil
                                onCommit()
                            }
                    )
            }
    }
}

struct WidthSaver: View {
    let key: String
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .allowsHitTesting(false)
                .onAppear {
                    save(proxy.size.width)
                }
                .onChange(of: proxy.size.width) { _, width in
                    scheduleSave(width)
                }
                .onDisappear {
                    saveTask?.cancel()
                    save(proxy.size.width)
                }
        }
    }

    private func scheduleSave(_ width: CGFloat) {
        guard width > 100 else { return }
        saveTask?.cancel()
        let key = key
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(Double(width), forKey: key)
        }
    }

    private func save(_ width: CGFloat) {
        guard width > 100 else { return }
        UserDefaults.standard.set(Double(width), forKey: key)
    }
}

struct WindowFrameAccessor: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        MainActor.assumeIsolated {
            coordinator.detach()
        }
    }

    func makeNSView(context: Context) -> NSView {
        let view = FrameObservingView(frame: .zero)
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    @MainActor
    final class Coordinator {
        private weak var window: NSWindow?
        private var observers: [NSObjectProtocol] = []
        private var saveTask: Task<Void, Never>?
        private let frameKey = "SpaceAspireWindowFrame"

        func detach() {
            saveTask?.cancel()
            saveTask = nil
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers.removeAll()
            window = nil
        }

        func attach(_ window: NSWindow) {
            guard self.window == nil else { return }
            self.window = window

            // The workspace supplies a full-width separator at its top edge.
            // Avoid stacking the system's scroll-dependent line on top of it.
            window.titlebarSeparatorStyle = .none

            restoreFrame(for: window)
            observe(window)

            // Let the first layout pass finish before restoring the saved frame.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, let window = self.window else { return }
                self.restoreFrame(for: window)
            }
        }

        private func observe(_ window: NSWindow) {
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSWindow.didResizeNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleSave() }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didMoveNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleSave() }
            })
            observers.append(center.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.saveNow()
                    self?.detach()
                }
            })
            observers.append(center.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.saveNow() }
            })
        }

        private func restoreFrame(for window: NSWindow) {
            guard let saved = UserDefaults.standard.string(forKey: frameKey), !saved.isEmpty else { return }
            var rect = NSRectFromString(saved)
            guard rect.width >= 900, rect.height >= 560 else { return }

            if let screen = window.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                rect.size.width = min(rect.width, visible.width)
                rect.size.height = min(rect.height, visible.height)
                rect.origin.x = min(max(rect.minX, visible.minX), visible.maxX - rect.width)
                rect.origin.y = min(max(rect.minY, visible.minY + 40), visible.maxY - rect.height)
            }

            guard window.frame != rect else { return }
            window.setFrame(rect, display: false)
        }

        private func scheduleSave() {
            saveTask?.cancel()
            saveTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                self?.saveNow()
            }
        }

        private func saveNow() {
            guard let window else { return }
            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: frameKey)
        }
    }
}

private final class FrameObservingView: NSView {
    var onWindowChange: (@MainActor (NSWindow) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            onWindowChange?(window)
        }
    }
}
