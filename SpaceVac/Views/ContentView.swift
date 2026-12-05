import AppKit
import Combine
import SwiftUI

struct ContentView: View {
    @StateObject private var explorer = ExplorerModel()
    @StateObject private var notes = NoteStore()
    @State private var detailPath: String?
    @State private var quickLook = QuickLookPreviewer()
    @State private var appPreviewURL: URL?
    @State private var showMarks = false
    @State private var showMoreMenu = false

    @AppStorage("inspectorVisible") private var inspectorVisible = true
    @AppStorage("useSystemPreview") private var useSystemPreview = false

    @State private var sidebarWidth: CGFloat
    @State private var inspectorWidth: CGFloat
    @State private var inspectorCustomized: Bool
    @State private var startResizeWidth: CGFloat?

    init() {
        let savedSidebar = UserDefaults.standard.double(forKey: "sidebarWidth")
        _sidebarWidth = State(initialValue: savedSidebar >= 220 ? CGFloat(savedSidebar) : 264)

        let savedInspector = UserDefaults.standard.double(forKey: "inspectorWidth")
        _inspectorWidth = State(initialValue: savedInspector >= 240 ? CGFloat(savedInspector) : 0)
        _inspectorCustomized = State(
            initialValue: UserDefaults.standard.bool(forKey: "inspectorCustomized") || savedInspector >= 240
        )
    }

    private var effectivePath: String? {
        detailPath ?? explorer.current?.url.path
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(
                explorer: explorer,
                onScan: { url in
                    detailPath = nil
                    explorer.scan(url: url, useCache: false)
                },
                onSelectPath: { path in
                    select(path: path)
                },
                onAddDirectory: {
                    chooseDirectory(forScan: false)
                }
            )
            .navigationSplitViewColumnWidth(min: 220, ideal: sidebarWidth, max: 400)
            .background(WidthSaver(key: "sidebarWidth"))
        } detail: {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        BreadcrumbBar(
                            nodes: explorer.breadcrumb,
                            emptyTitle: explorer.isScanning
                                ? "正在扫描 \(PathUtils.abbreviated(explorer.scanRoot.path))…"
                                : "没有可显示的内容"
                        ) { index in
                            explorer.jump(to: index)
                            detailPath = explorer.current?.url.path
                        }
                        .frame(maxWidth: .infinity)

                        Divider()

                        TreemapView(
                            node: explorer.current,
                            selectedID: explorer.selectedNode?.id,
                            isLoading: explorer.isScanning,
                            notes: notes,
                            onSelect: { node in
                                detailPath = node.url.path
                                explorer.select(node)
                            },
                            onDrill: { node in
                                explorer.open(node)
                            },
                            onOpenInFinder: { node in
                                NSWorkspace.shared.activateFileViewerSelecting([node.url])
                            },
                            onCopyPath: { node in
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(node.url.path, forType: .string)
                            },
                            onScanHere: { node in
                                detailPath = nil
                                explorer.scan(url: node.url, useCache: false)
                            },
                            onPreview: { node in
                                if !useSystemPreview, node.url.pathExtension.lowercased() == "app" {
                                    appPreviewURL = node.url
                                } else {
                                    quickLook.preview(node.url)
                                }
                            }
                        )

                        Divider()
                        StatusBarView(explorer: explorer)
                    }
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)

                    if inspectorVisible {
                        MarkDetailView(
                            path: effectivePath,
                            notes: notes,
                            onScanHere: { url in
                                detailPath = nil
                                explorer.scan(url: url, useCache: false)
                            }
                        )
                        .id(effectivePath ?? "empty")
                        .frame(width: inspectorWidth)
                        .background(Color(nsColor: .windowBackgroundColor))
                        .overlay(alignment: .topLeading) {
                            GeometryReader { proxy in
                                ZStack {
                                    Rectangle()
                                        .fill(Color(nsColor: .separatorColor).opacity(0.25))
                                        .frame(width: 1)
                                        .padding(.top, max(proxy.safeAreaInsets.top, 60))
                                        .frame(maxHeight: .infinity, alignment: .bottom)

                                    Rectangle()
                                        .fill(Color.clear)
                                        .frame(width: 11)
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
                                                    if startResizeWidth == nil {
                                                        startResizeWidth = inspectorWidth
                                                    }
                                                    let start = startResizeWidth ?? inspectorWidth
                                                    inspectorWidth = min(
                                                        max(start - value.translation.width, 260),
                                                        max(300, min(620, geo.size.width - 420))
                                                    )
                                                }
                                                .onEnded { _ in
                                                    startResizeWidth = nil
                                                    inspectorCustomized = true
                                                    UserDefaults.standard.set(true, forKey: "inspectorCustomized")
                                                    UserDefaults.standard.set(Double(inspectorWidth), forKey: "inspectorWidth")
                                                }
                                        )
                                }
                            }
                        }
                    }
                }
                .onAppear {
                    updateInspectorWidth(for: geo.size.width)
                }
                .onChange(of: geo.size.width) { _, newWidth in
                    updateInspectorWidth(for: newWidth)
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            // Keep every control in one toolbar group. The native toolbar
            // highlights groups as a unit on hover; with separate .navigation
            // and .primaryAction groups only one side lights up, which reads
            // as a split header after a scan changes the content layout.
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    explorer.goUp()
                    detailPath = explorer.current?.url.path
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(explorer.stack.isEmpty)
                .keyboardShortcut("[", modifiers: .command)
                .help("返回上一层 (⌘[)")

                Button {
                    detailPath = nil
                    explorer.scan(useCache: false)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .help("重新扫描 (⌘R)")

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        inspectorVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .help("显示/隐藏右侧栏 (⌘⌥R)")

                Button {
                    showMoreMenu.toggle()
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help("更多操作")
                .popover(isPresented: $showMoreMenu, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Button {
                            showMoreMenu = false
                            showMarks = true
                        } label: {
                            Label("标记", systemImage: "bookmark")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                    }
                    .padding(4)
                    .frame(minWidth: 150)
                }
            }
        }
        .background(WindowFrameAccessor())
        .task {
            if explorer.root == nil && !explorer.isScanning {
                explorer.scan()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .spaceVacRescanRequested)) { note in
            if note.userInfo?["includeSensitive"] as? Bool == true {
                explorer.scan(policy: ScanPolicy.current.includingSensitive(), useCache: false)
            } else {
                explorer.scan(useCache: false)
            }
        }
        .alert(
            "扫描失败",
            isPresented: Binding(
                get: { explorer.errorMessage != nil },
                set: { if !$0 { explorer.errorMessage = nil } }
            )
        ) {
            Button("好") { explorer.errorMessage = nil }
        } message: {
            Text(explorer.errorMessage ?? "")
        }
        .sheet(isPresented: Binding(
            get: { appPreviewURL != nil },
            set: { if !$0 { appPreviewURL = nil } }
        )) {
            if let url = appPreviewURL {
                AppInfoPreview(url: url) { appPreviewURL = nil }
            }
        }
        .sheet(isPresented: $showMarks) {
            MarkListView(
                notes: notes,
                onSelect: { path in select(path: path) },
                onAdd: { chooseDirectory(forScan: false) }
            )
        }
    }

    private func updateInspectorWidth(for mainWidth: CGFloat) {
        let maxAllowed = max(280, min(620, mainWidth - 420))
        if inspectorCustomized {
            inspectorWidth = min(max(240, inspectorWidth), maxAllowed)
        } else {
            inspectorWidth = min(max(260, mainWidth * 0.25), maxAllowed)
        }
    }

    private func select(path: String) {
        detailPath = path
        explorer.navigateIfAvailable(path: path)
    }

    private func chooseDirectory(forScan: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = forScan ? "扫描" : "选择"
        panel.message = forScan ? "选择要分析磁盘占用的目录" : "选择要标记和备注的目录"
        panel.directoryURL = explorer.scanRoot

        guard panel.runModal() == .OK, let url = panel.url else { return }

        if forScan {
            detailPath = nil
            explorer.scan(url: url, useCache: false)
        } else {
            select(path: url.path)
        }
    }
}
