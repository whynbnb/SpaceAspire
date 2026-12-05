import AppKit
import SwiftUI

struct BreadcrumbBar: View {
    let nodes: [DiskNode]
    let emptyTitle: String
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
                                Text(node.displayName)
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
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minHeight: 30)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor).opacity(0.35))
                .frame(height: 1)
        }
    }
}

struct StatusBarView: View {
    @ObservedObject var explorer: ExplorerModel

    var body: some View {
        HStack(spacing: 10) {
            if explorer.isScanning {
                ProgressView()
                    .controlSize(.small)
                Text("扫描中 · \(explorer.scannedFiles.formatted()) 个文件 · \(explorer.scannedBytes.scanProgressSizeString)")
                    .monospacedDigit()
                    .fixedSize()
                if explorer.isShowingCachedData {
                    Text(explorer.isCacheExpired ? "· 缓存已过期" : "· 来自缓存")
                        .foregroundStyle(explorer.isCacheExpired ? Color.orange : Color.secondary)
                        .fixedSize()
                }
                Button("取消") {
                    explorer.cancelScan()
                }
                .buttonStyle(.link)
                .frame(width: 32)
            } else if explorer.isShowingCachedData {
                Text(explorer.isCacheExpired ? "缓存已过期 · 未刷新" : "缓存数据 · 未刷新")
                    .foregroundStyle(explorer.isCacheExpired ? Color.orange : Color.secondary)
                    .fixedSize()
                if let node = explorer.current {
                    Text("· \(node.visibleChildren.count) 项可显示 · 共 \(node.sizeString)")
                        .monospacedDigit()
                }
            } else if let node = explorer.current {
                Text("\(node.visibleChildren.count) 项可显示 · 共 \(node.sizeString)")
                    .monospacedDigit()
                if node.hiddenBytes > 0 {
                    Text("· 另有小文件 \(node.hiddenBytes.fileSizeString)")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("就绪")
            }

            Spacer(minLength: 12)

            if explorer.lastScanDuration > 0 && !explorer.isScanning {
                Text("耗时 \(String(format: "%.1f", explorer.lastScanDuration))s")
                    .foregroundStyle(.tertiary)
            }

            Text(PathUtils.abbreviated(explorer.current?.url.path ?? explorer.scanRoot.path))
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
    let inverted: Bool
    let onCommit: () -> Void

    @State private var startWidth: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                // The divider lives in the detail column, which starts above
                // the native toolbar. Skip the toolbar strip so the line never
                // cuts the header in two.
                Rectangle()
                    .fill(Color(nsColor: .separatorColor).opacity(0.25))
                    .frame(width: 1)
                    .padding(.top, max(proxy.safeAreaInsets.top, 48))
                    .frame(maxHeight: .infinity, alignment: .bottom)

                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if startWidth == nil {
                                    startWidth = width
                                }
                                let translation = inverted ? -value.translation.width : value.translation.width
                                let proposed = (startWidth ?? width) + translation
                                width = min(max(proposed, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in
                                startWidth = nil
                                onCommit()
                            }
                    )
            }
            .frame(width: 1)
        }
        .frame(width: 1)
    }
}

struct WidthSaver: View {
    let key: String

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear {
                    save(proxy.size.width)
                }
                .onChange(of: proxy.size.width) { _, width in
                    save(width)
                }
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

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        let coordinator = context.coordinator

        DispatchQueue.main.async {
            guard let window = view.window else { return }
            coordinator.attach(window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Coordinator {
        private weak var window: NSWindow?
        private var observers: [NSObjectProtocol] = []
        private var saveWorkItem: DispatchWorkItem?
        private let frameKey = "SpaceVacWindowFrame"

        func attach(_ window: NSWindow) {
            guard self.window == nil else { return }
            self.window = window

            restoreFrame(for: window)
            observe(window)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak window] in
                guard let self, let window else { return }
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
                self?.scheduleSave()
            })
            observers.append(center.addObserver(
                forName: NSWindow.didMoveNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleSave()
            })
            observers.append(center.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                self?.saveNow()
            })
            observers.append(center.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.saveNow()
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
            saveWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.saveNow()
            }
            saveWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }

        private func saveNow() {
            guard let window else { return }
            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: frameKey)
        }
    }
}
