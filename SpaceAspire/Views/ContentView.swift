import AppKit
import Combine
import SwiftUI

struct ContentView: View {
    @StateObject private var explorer = ExplorerModel()
    @StateObject private var notes = NoteStore()
    @StateObject private var ignoredFolders = IgnoreStore()
    @StateObject private var pinnedDirectories = PinnedDirectoryStore.shared
    @State private var detailPath: String?
    @State private var quickLook = QuickLookPreviewer()
    @State private var appPreviewURL: URL?
    @State private var showMarks = false
    @State private var showMoreMenu = false
    @State private var ruleGroups = ScanRuleStore.groups
    @State private var selectedRuleID = ScanRuleStore.selectedGroupID
    @State private var editingRule: ScanRuleGroup?
    @State private var displayRule: ScanRuleGroup?
    @State private var pendingDeleteRule: ScanRuleGroup?

    @AppStorage("inspectorVisible") private var inspectorVisible = true
    @AppStorage("useSystemPreview") private var useSystemPreview = false
    @AppStorage(AppSettings.recursiveDisplayKey) private var recursiveTreemap = true
    @AppStorage(AppSettings.ignoredDisplayKey) private var showIgnoredFolders = true
    /// A per-launch inspection aid; intentionally not persisted.
    @State private var hiddenTopCounts: [String: Int] = [:]
    @AppStorage(AppSettings.paletteKey) private var treemapPalette = TreemapPalette.family.rawValue
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    @State private var sidebarWidth: CGFloat
    @State private var inspectorWidth: CGFloat

    init() {
        let savedSidebar = UserDefaults.standard.double(forKey: "sidebarWidth")
        _sidebarWidth = State(initialValue: savedSidebar >= 220 ? CGFloat(savedSidebar) : 264)

        let savedInspector = UserDefaults.standard.double(forKey: "inspectorWidth")
        _inspectorWidth = State(initialValue: savedInspector >= 240 ? CGFloat(savedInspector) : 320)
    }

    private var effectivePath: String? {
        detailPath ?? explorer.current?.path
    }

    /// The hide-top count is remembered per visited folder for this launch.
    /// Scan root and rule group are part of the key so different views of the
    /// same path do not share a filter value.
    private var hiddenTopContextKey: String {
        [PathUtils.canonical(explorer.scanRoot.path),
         selectedRuleID?.uuidString ?? "",
         explorer.unavailablePath ?? explorer.current?.path ?? ""]
            .joined(separator: "|")
    }

    private var hiddenTopCountBinding: Binding<Int> {
        Binding(
            get: { hiddenTopCounts[hiddenTopContextKey] ?? 0 },
            set: { newValue in
                hiddenTopCounts[hiddenTopContextKey] = max(0, newValue)
            }
        )
    }

    /// The scanned node that matches the inspector's path, so the inspector can
    /// show the scan's size and item counts without touching the disk.
    private var effectiveNode: DiskNode? {
        guard let path = effectivePath else { return explorer.current }
        if let selected = explorer.selectedNode, selected.path == path {
            return selected
        }
        if let current = explorer.current, current.path == path {
            return current
        }
        return nil
    }

    /// The group currently selected in the sidebar, if any.
    private var selectedRuleGroup: ScanRuleGroup? {
        guard let selectedRuleID else { return nil }
        return ruleGroups.first { $0.id == selectedRuleID }
    }

    /// A selected custom group can override nesting; otherwise the global
    /// Settings → Display value applies.
    private var recursiveDisplayEnabled: Bool {
        selectedRuleGroup?.display.recursiveDisplay ?? recursiveTreemap
    }

    private var effectivePalette: TreemapPalette {
        selectedRuleGroup?.display.palette
            ?? TreemapPalette(rawValue: treemapPalette)
            ?? .family
    }

    private var effectiveUseSystemPreview: Bool {
        selectedRuleGroup?.display.useSystemPreview ?? useSystemPreview
    }

    private var canGoBack: Bool {
        if let missing = explorer.unavailablePath {
            return parentPath(of: missing) != nil
        }
        return !explorer.stack.isEmpty
    }

    private func parentPath(of path: String) -> String? {
        let canonical = PathUtils.canonical(path)
        guard canonical != "/" else { return nil }
        let parent = (canonical as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }

    /// Rebuilds the default policy but keeps the current root accessible even
    /// when it lives under a TCC-protected folder such as Downloads.
    private func policyForCurrentRoot(includingSensitive: Bool = false) -> ScanPolicy {
        let base = includingSensitive ? ScanPolicy.current.includingSensitive() : ScanPolicy.current
        return base.includingSelectedRoot(explorer.scanRoot)
    }

    /// Deletions come from both the treemap context menu and the inspector.
    /// Rescan in place so the rest of the tree stays usable; deleting the scan
    /// root itself switches to the missing-folder state instead.
    private func handleDeletedPath(_ path: String) {
        detailPath = nil
        if PathUtils.canonical(path) == PathUtils.canonical(explorer.scanRoot.path) {
            explorer.showUnavailable(path: path)
        } else {
            // Keep the existing tree on screen and reuse the cached tree as an
            // incremental baseline. The deleted path is marked explicitly so
            // the node disappears even when no journal cursor is available.
            let invalidated = relativeScanPath(for: path).map { [$0] } ?? []
            explorer.scan(policy: policyForCurrentRoot(),
                          cache: .baselineOnly, keepNavigation: true,
                          invalidatedPaths: invalidated)
        }
    }

    /// Converts an absolute path inside the current scan root into the
    /// relative form expected by `ScanChanges`.
    private func relativeScanPath(for path: String) -> String? {
        let root = PathUtils.canonical(explorer.scanRoot.path)
        let target = PathUtils.canonical(path)
        if target == root { return "" }
        if root == "/" {
            return target.hasPrefix("/") ? String(target.dropFirst()) : nil
        }
        let prefix = root + "/"
        guard target.hasPrefix(prefix) else { return nil }
        return String(target.dropFirst(prefix.count))
    }

    private var mainPane: some View {
        VStack(spacing: 0) {
            BreadcrumbBar(
                nodes: explorer.breadcrumb,
                emptyTitle: explorer.isScanning
                    ? L("正在扫描 \(PathUtils.abbreviated(explorer.scanRoot.path))…",
                        "Scanning \(PathUtils.abbreviated(explorer.scanRoot.path))…")
                    : L("没有可显示的内容", "Nothing to display"),
                ignoredDisplay: $showIgnoredFolders,
                hiddenTopCount: hiddenTopCountBinding
            ) { index in
                let nodes = explorer.breadcrumb
                guard index >= 0, index < nodes.count else { return }
                // If the clicked folder was deleted, fall back to the nearest
                // surviving ancestor in the same tree instead of discarding
                // the scan and stranding the user.
                var target = index
                while target >= 0 {
                    var isDirectory: ObjCBool = false
                    if FileManager.default.fileExists(atPath: nodes[target].path,
                                                      isDirectory: &isDirectory) {
                        explorer.jump(to: target)
                        detailPath = explorer.current?.path
                        return
                    }
                    target -= 1
                }
                select(path: nodes[index].path)
            }
            .frame(maxWidth: .infinity)

            Divider()

            TreemapView(
                node: explorer.current,
                revision: explorer.treeRevision,
                selectedID: explorer.selectedNode?.id,
                isLoading: explorer.isScanning,
                recursive: recursiveDisplayEnabled,
                applyIgnored: showIgnoredFolders,
                hiddenTopCount: hiddenTopCounts[hiddenTopContextKey] ?? 0,
                palette: effectivePalette,
                ignores: ignoredFolders,
                notes: notes,
                onSelect: { node in
                    detailPath = node.path
                    explorer.select(node)
                },
                onDrill: { node in
                    if !explorer.navigateIfAvailable(path: node.path) {
                        explorer.open(node)
                    }
                    detailPath = explorer.current?.path
                },
                onOpenInFinder: { node in
                    NSWorkspace.shared.activateFileViewerSelecting([node.url])
                },
                onCopyPath: { node in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(node.path, forType: .string)
                },
                onScanHere: { node in
                    clearRuleSelection()
                    detailPath = nil
                    explorer.scan(url: node.url,
                                  policy: ScanPolicy.current.includingSelectedRoot(node.url))
                },
                onPreview: { node in
                    if !effectiveUseSystemPreview, node.url.pathExtension.lowercased() == "app" {
                        appPreviewURL = node.url
                    } else {
                        quickLook.preview(node.url)
                    }
                },
                onDeleted: { path in
                    handleDeletedPath(path)
                }
            )

            Divider()
            StatusBarView(explorer: explorer, progress: explorer.progress)
        }
    }

    private func updateInspectorWidth(for mainWidth: CGFloat) {
        let savedWidth = UserDefaults.standard.double(forKey: "inspectorWidth")
        let preferredWidth = savedWidth >= 240 ? CGFloat(savedWidth) : mainWidth * 0.25
        let range = inspectorWidthRange(for: mainWidth)
        inspectorWidth = min(max(preferredWidth, range.lowerBound), range.upperBound)
    }

    private func inspectorWidthRange(for mainWidth: CGFloat) -> ClosedRange<CGFloat> {
        260...max(260, min(620, mainWidth - 420))
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(
                explorer: explorer,
                onScan: { url in
                    scanLocation(url)
                },
                onSelectPath: { path in
                    selectSidebarPath(path)
                },
                onOpenDirectory: openDirectoryTemporarily,
                onPinDirectory: pinDirectoryToSidebar,
                onUnpinDirectory: { path in
                    pinnedDirectories.remove(path)
                },
                pinnedDirectories: pinnedDirectories,
                ruleGroups: ruleGroups,
                selectedRuleID: selectedRuleID,
                onAddRule: { editingRule = ScanRuleGroup() },
                onEditRule: { editingRule = $0 },
                onDisplayRule: { displayRule = $0 },
                onDeleteRule: { pendingDeleteRule = $0 },
                onSelectRule: selectRule
            )
            .navigationSplitViewColumnWidth(min: 220, ideal: sidebarWidth, max: 400)
            .background(WidthSaver(key: "sidebarWidth"))
        } detail: {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    if let missing = explorer.unavailablePath {
                        MissingDirectoryView(path: missing) { path in
                            select(path: path)
                        }
                        .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        mainPane
                            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if inspectorVisible {
                        PaneDivider(width: $inspectorWidth, range: inspectorWidthRange(for: geo.size.width)) {
                            UserDefaults.standard.set(Double(inspectorWidth), forKey: "inspectorWidth")
                        }

                        MarkDetailView(
                            path: effectivePath,
                            node: effectiveNode,
                            scanRootPath: explorer.scanRoot.path,
                            notes: notes,
                            pinnedDirectories: pinnedDirectories,
                            onScanHere: { url in
                                clearRuleSelection()
                                detailPath = nil
                                explorer.scan(url: url,
                                              policy: ScanPolicy.current.includingSelectedRoot(url))
                            },
                            onEnter: { path in
                                if explorer.navigateIfAvailable(path: path) {
                                    detailPath = explorer.current?.path
                                }
                            },
                            onGoToRoot: {
                                detailPath = nil
                                if explorer.root != nil {
                                    explorer.jump(to: 0)
                                } else {
                                    explorer.scan(policy: policyForCurrentRoot())
                                }
                            },
                            onDeleted: { deletedPath in
                                handleDeletedPath(deletedPath)
                            }
                        )
                        .id(effectivePath ?? "empty")
                        .frame(width: inspectorWidth)
                    }
                }
                .overlay(alignment: .top) {
                    Divider()
                        .allowsHitTesting(false)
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
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    if let missing = explorer.unavailablePath {
                        if let parent = parentPath(of: missing) {
                            select(path: parent)
                        }
                    } else {
                        explorer.goUp()
                        detailPath = explorer.current?.path
                    }
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!canGoBack)
                .keyboardShortcut("[", modifiers: .command)
                .help(L("返回上一层 (⌘[)", "Go back (⌘[)"))

                Button {
                    if let missing = explorer.unavailablePath {
                        select(path: missing)
                    } else {
                        detailPath = nil
                        explorer.scan(policy: policyForCurrentRoot(),
                                      cache: .baselineOnly, keepNavigation: true)
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .help(L("重新扫描 (⌘R)", "Rescan (⌘R)"))
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    withAnimation(AppSettings.animationsEnabled
                                  ? .easeInOut(duration: 0.18) : nil) {
                        inspectorVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .help(L("显示/隐藏右侧栏 (⌘⌥R)", "Show/Hide Inspector (⌘⌥R)"))

                Button {
                    showMoreMenu.toggle()
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help(L("更多操作", "More"))
                .popover(isPresented: $showMoreMenu, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Button {
                            showMoreMenu = false
                            showMarks = true
                        } label: {
                            Label(L("标记", "Marks"), systemImage: "bookmark")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)

                        if let selectedRuleGroup {
                            Divider()
                            Button {
                                showMoreMenu = false
                                displayRule = selectedRuleGroup
                            } label: {
                                Label(L("分组显示设置…", "Group Display Settings…"),
                                      systemImage: "paintpalette")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                        }
                    }
                    .padding(4)
                    .frame(minWidth: 190)
                }
            }
        }
        .background(WindowFrameAccessor())
        .task {
            guard explorer.root == nil, !explorer.isScanning else { return }
            // Let the initial view transaction finish before publishing scan
            // progress from the model.
            await Task.yield()
            guard explorer.root == nil, !explorer.isScanning else { return }
            if let selectedRuleID, ruleGroups.contains(where: { $0.id == selectedRuleID }) {
                explorer.scan(url: URL(fileURLWithPath: "/", isDirectory: true))
            } else {
                explorer.scan(policy: ScanPolicy.current.includingSelectedRoot(explorer.scanRoot))
            }
        }
        .onDisappear {
            explorer.cancelScan()
            quickLook.detach()
        }
        .onReceive(NotificationCenter.default.publisher(for: .spaceAspireRescanRequested)) { note in
            ruleGroups = ScanRuleStore.groups
            selectedRuleID = ScanRuleStore.selectedGroupID
            if let missing = explorer.unavailablePath {
                select(path: missing)
                return
            }
            if note.userInfo?["clearIncrementalBaseline"] as? Bool == true {
                explorer.resetIncrementalBaseline()
            }
            if note.userInfo?["includeSensitive"] as? Bool == true {
                explorer.scan(policy: policyForCurrentRoot(includingSensitive: true),
                              cache: .baselineOnly, keepNavigation: true)
            } else {
                explorer.scan(policy: policyForCurrentRoot(),
                              cache: .baselineOnly, keepNavigation: true)
            }
        }
        .alert(
            L("扫描失败", "Scan Failed"),
            isPresented: Binding(
                get: { explorer.errorMessage != nil },
                set: { if !$0 { explorer.errorMessage = nil } }
            )
        ) {
            Button(L("好", "OK")) { explorer.errorMessage = nil }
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
        .confirmationDialog(
            L("删除规则组？", "Delete Rule Group?"),
            isPresented: Binding(
                get: { pendingDeleteRule != nil },
                set: { if !$0 { pendingDeleteRule = nil } }
            ),
            presenting: pendingDeleteRule
        ) { group in
            Button(L("删除", "Delete"), role: .destructive) {
                deleteRule(group)
                pendingDeleteRule = nil
            }
            Button(L("取消", "Cancel"), role: .cancel) { pendingDeleteRule = nil }
        } message: { group in
            Text(L("“\(group.displayName)”及其条件将被永久删除。",
                   "“\(group.displayName)” and its conditions will be permanently deleted."))
        }
        .sheet(item: $editingRule) { group in
            ScanRuleEditor(group: group, otherGroups: ruleGroups.filter { $0.id != group.id }) { updated in
                var groups = ruleGroups
                let isNew = !groups.contains { $0.id == updated.id }
                if let index = groups.firstIndex(where: { $0.id == updated.id }) {
                    groups[index] = updated
                } else {
                    groups.append(updated)
                }
                ruleGroups = groups
                ScanRuleStore.save(groups)
                if isNew {
                    selectedRuleID = updated.id
                    ScanRuleStore.selectedGroupID = updated.id
                }
                rescanForRules()
            }
        }
        .sheet(item: $displayRule) { group in
            ScanRuleDisplayEditor(groupName: group.displayName,
                                  display: group.display) { updated in
                saveRuleDisplay(updated, for: group)
            }
        }
    }

    private func saveRuleDisplay(_ display: ScanRuleDisplaySettings,
                                 for group: ScanRuleGroup) {
        guard let index = ruleGroups.firstIndex(where: { $0.id == group.id }) else { return }
        let previous = ruleGroups[index].display
        ruleGroups[index].display = display
        ScanRuleStore.save(ruleGroups)
        if selectedRuleID == group.id, previous.liveTreemap != display.liveTreemap {
            // Progressive tiles are chosen when a scan starts.
            rescanForRules()
        }
    }

    private func select(path: String) {
        detailPath = path

        // Check the disk first. A missing folder may still exist in an older
        // cached tree; navigating to that stale node would hide the problem.
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            clearRuleSelection()
            explorer.showUnavailable(path: path)
            return
        }

        if explorer.navigateIfAvailable(path: path) { return }

        // The path can be missing from the current tree when a rule group is
        // flattening the view, or when the scan has not reached that branch
        // yet. Shortcuts in the sidebar must still respond, so fall back to
        // scanning the selected folder directly.
        let url = URL(fileURLWithPath: path, isDirectory: isDirectory.boolValue)
        if isDirectory.boolValue {
            clearRuleSelection()
            explorer.scan(url: url, policy: ScanPolicy.current.includingSelectedRoot(url))
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    /// Sidebar pinned folders and app-data entries always use the app-wide
    /// display settings. If a rule group is active, leave it before opening
    /// the path; otherwise the group could keep styling the new location when
    /// the path happens to exist in the flattened tree.
    private func selectSidebarPath(_ path: String) {
        guard selectedRuleID != nil else {
            select(path: path)
            return
        }

        clearRuleSelection()
        detailPath = path
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            explorer.showUnavailable(path: path)
            return
        }

        detailPath = nil
        let url = URL(fileURLWithPath: path, isDirectory: true)
        explorer.scan(url: url, policy: ScanPolicy.current.includingSelectedRoot(url))
    }

    /// Sidebar scan roots should also be selectable when they are missing, so
    /// the main pane can explain the situation instead of leaving the previous
    /// location on screen.
    private func scanLocation(_ url: URL) {
        clearRuleSelection()
        detailPath = nil
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            detailPath = url.path
            explorer.showUnavailable(path: url.path)
            return
        }
        explorer.scan(url: url, policy: ScanPolicy.current.includingSelectedRoot(url))
    }

    private func clearRuleSelection() {
        selectedRuleID = nil
        ScanRuleStore.selectedGroupID = nil
    }

    private func deleteRule(_ group: ScanRuleGroup) {
        var groups = ruleGroups
        groups.removeAll { $0.id == group.id }
        ruleGroups = groups
        ScanRuleStore.save(groups)
        if selectedRuleID == group.id {
            clearRuleSelection()
            detailPath = nil
            explorer.scan(url: FileManager.default.homeDirectoryForCurrentUser)
        } else {
            rescanForRules()
        }
    }

    private func selectRule(_ group: ScanRuleGroup) {
        selectedRuleID = group.id
        ScanRuleStore.selectedGroupID = group.id
        detailPath = nil
        // Rules describe a view over the whole disk, so selecting one starts
        // from the volume root and lets the include/exclude conditions prune.
        explorer.scan(url: URL(fileURLWithPath: "/", isDirectory: true))
    }

    private func rescanForRules() {
        detailPath = nil
        if let selectedRuleID, ruleGroups.contains(where: { $0.id == selectedRuleID }) {
            explorer.scan(url: URL(fileURLWithPath: "/", isDirectory: true))
        } else {
            explorer.scan(policy: policyForCurrentRoot())
        }
    }

    private func openDirectoryTemporarily() {
        guard let url = pickDirectory(
            prompt: L("打开", "Open"),
            message: L("临时分析该目录，不会添加到左侧栏。",
                       "Analyze this folder without adding it to the sidebar.")
        ) else { return }
        clearRuleSelection()
        detailPath = nil
        explorer.scan(url: url, policy: ScanPolicy.current.includingSelectedRoot(url))
    }

    private func pinDirectoryToSidebar() {
        guard let url = pickDirectory(
            prompt: L("添加", "Add"),
            message: L("将该目录固定到左侧栏，使用软件当前的显示设置。",
                       "Pin this folder to the sidebar and use the app's display settings.")
        ) else { return }
        guard let path = pinnedDirectories.add(url.path) else { return }
        selectSidebarPath(path)
    }

    private func chooseDirectory(forScan: Bool) {
        let prompt = forScan ? L("扫描", "Scan") : L("选择", "Choose")
        let message = forScan
            ? L("选择要分析磁盘占用的目录", "Choose a folder to analyze disk usage")
            : L("选择要标记和备注的目录", "Choose a folder to mark and annotate")
        guard let url = pickDirectory(prompt: prompt, message: message) else { return }

        if forScan {
            clearRuleSelection()
            detailPath = nil
            explorer.scan(url: url, policy: ScanPolicy.current.includingSelectedRoot(url))
        } else {
            select(path: url.path)
        }
    }

    private func pickDirectory(prompt: String, message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = prompt
        panel.message = message
        panel.directoryURL = explorer.scanRoot
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
}
