import AppKit
import SwiftUI

struct PaneDivider: View {
    @Binding var width: CGFloat
    let range: ClosedRange<CGFloat>
    let inverted: Bool
    let onCommit: () -> Void

    @State private var startWidth: CGFloat?

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .overlay {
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

            configureChrome(window)
            restoreFrame(for: window)
            observe(window)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak window] in
                guard let self, let window else { return }
                self.configureChrome(window)
                self.restoreFrame(for: window)
            }
        }

        private func configureChrome(_ window: NSWindow) {
            window.titlebarAppearsTransparent = false
            window.backgroundColor = .windowBackgroundColor
            window.toolbar?.showsBaselineSeparator = true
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

struct SidebarView: View {
    @ObservedObject var explorer: ExplorerModel
    @ObservedObject var notes: NoteStore
    let detailPath: String?
    let onScan: (URL) -> Void
    let onSelectPath: (String) -> Void
    let onAddDirectory: () -> Void

    var body: some View {
        List {
            Section("扫描") {
                ForEach(QuickLocation.scanRoots) { location in
                    Button {
                        onScan(location.url)
                    } label: {
                        HStack(spacing: 6) {
                            Label(location.title, systemImage: location.systemImage)
                            Spacer(minLength: 4)
                            if isCurrentRoot(location) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(location.url.path)
                }

                Button {
                    onAddDirectory()
                } label: {
                    Label("选择文件夹…", systemImage: "folder.badge.plus")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Section("应用数据") {
                ForEach(QuickLocation.appData) { location in
                    Button {
                        onSelectPath(location.url.path)
                    } label: {
                        HStack(spacing: 6) {
                            Label(location.title, systemImage: location.systemImage)
                            Spacer(minLength: 4)
                            if !directoryExists(location.url.path) {
                                Image(systemName: "questionmark.circle")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(location.url.path)
                }
            }

            Section {
                if notes.marks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("还没有标记")
                            .font(.callout)
                        Text("在右侧为当前目录添加颜色和备注。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(notes.sortedMarks) { mark in
                        markRow(mark)
                    }
                }
            } header: {
                HStack {
                    Text("标记目录")
                    Spacer()
                    Button(action: onAddDirectory) {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("选择目录并添加标记")
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func isCurrentRoot(_ location: QuickLocation) -> Bool {
        PathUtils.canonical(explorer.scanRoot.path) == PathUtils.canonical(location.url.path)
    }

    private func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func markRow(_ mark: FolderMark) -> some View {
        let isSelected = detailPath.map(PathUtils.canonical) == mark.path
        let exists = directoryExists(mark.path)

        return HStack(spacing: 8) {
            Circle()
                .fill(mark.tag.color)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(mark.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    if mark.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(.secondary)
                    }
                    if !exists {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.orange)
                            .help("目录当前不存在")
                    }
                }
                Text(mark.note.isEmpty ? PathUtils.abbreviated(mark.path) : mark.note)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectPath(mark.path)
        }
        .contextMenu {
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: mark.path)])
            }
            Button("复制路径") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(mark.path, forType: .string)
            }
            Divider()
            Button("移除标记", role: .destructive) {
                notes.remove(mark)
            }
        }
        .help(PathUtils.abbreviated(mark.path))
    }
}
