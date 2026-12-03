import AppKit
import SwiftUI

struct ContentView: View {
    @StateObject private var explorer = ExplorerModel()
    @StateObject private var notes = NoteStore()
    @State private var detailPath: String?

    private var effectivePath: String? {
        detailPath ?? explorer.current?.url.path
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(
                explorer: explorer,
                notes: notes,
                detailPath: effectivePath,
                onScan: { url in
                    detailPath = nil
                    explorer.scan(url: url)
                },
                onSelectPath: { path in
                    select(path: path)
                },
                onAddDirectory: {
                    chooseDirectory(forScan: false)
                }
            )
            .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 360)
        } detail: {
            HSplitView {
                VStack(spacing: 0) {
                    BreadcrumbBar(
                        nodes: explorer.breadcrumb,
                        onSelect: { index in
                            explorer.jump(to: index)
                            detailPath = explorer.current?.url.path
                        }
                    )

                    Divider()

                    TreemapView(
                        node: explorer.current,
                        selectedID: explorer.selectedNode?.id,
                        isLoading: explorer.isScanning,
                        onSelect: { node in
                            detailPath = node.url.path
                            explorer.select(node)
                        },
                        onDrill: { node in
                            explorer.open(node)
                        }
                    )

                    Divider()
                    StatusBarView(explorer: explorer)
                }
                .frame(minWidth: 500)

                MarkDetailView(
                    path: effectivePath,
                    notes: notes,
                    onScanHere: { url in
                        detailPath = nil
                        explorer.scan(url: url)
                    }
                )
                .id(effectivePath ?? "empty")
                .frame(minWidth: 300, idealWidth: 340, maxWidth: 440)
            }
        }
        .navigationTitle("SpaceVac")
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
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
                    explorer.scan()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .help("重新扫描 (⌘R)")
            }

            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Section("扫描位置") {
                        ForEach(QuickLocation.scanRoots) { location in
                            Button(location.title) {
                                detailPath = nil
                                explorer.scan(url: location.url)
                            }
                        }
                    }
                    Divider()
                    Button("选择文件夹…") {
                        chooseDirectory(forScan: true)
                    }
                    .keyboardShortcut("o", modifiers: .command)
                } label: {
                    Label("扫描", systemImage: "scope")
                }
                .help("选择扫描位置")
            }
        }
        .task {
            if explorer.root == nil && !explorer.isScanning {
                explorer.scan()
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
            explorer.scan(url: url)
        } else {
            select(path: url.path)
        }
    }
}
