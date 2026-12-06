import SwiftUI

struct SidebarView: View {
    @ObservedObject var explorer: ExplorerModel
    let onScan: (URL) -> Void
    let onSelectPath: (String) -> Void
    let onOpenDirectory: () -> Void
    let onPinDirectory: () -> Void
    let onUnpinDirectory: (String) -> Void
    @ObservedObject var pinnedDirectories: PinnedDirectoryStore
    let ruleGroups: [ScanRuleGroup]
    let selectedRuleID: UUID?
    let onAddRule: () -> Void
    let onEditRule: (ScanRuleGroup) -> Void
    let onDisplayRule: (ScanRuleGroup) -> Void
    let onDeleteRule: (ScanRuleGroup) -> Void
    let onSelectRule: (ScanRuleGroup) -> Void

    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue
    @AppStorage(AppSettings.appDataSectionKey) private var showAppDataSection = true
    @AppStorage(AppSettings.customGroupsSectionKey) private var showCustomGroupsSection = true
    @AppStorage(AppSettings.hiddenAppDataKey) private var hiddenAppDataIDs = ""

    /// App Data entries that the user chose to hide in Settings.
    private var visibleAppData: [QuickLocation] {
        let hidden = Set(hiddenAppDataIDs
            .split(separator: ",")
            .map(String.init))
        guard !hidden.isEmpty else { return QuickLocation.appData }
        return QuickLocation.appData.filter { !hidden.contains($0.id) }
    }

    /// A single sidebar row can be active at a time. The scan root stays
    /// selected while browsing inside it, and an app-data location takes over
    /// once the current folder is at or below it. Choosing the most specific
    /// match keeps a parent from being highlighted together with a child.
    private enum SidebarSelection: Hashable {
        case scanLocation(String)
        case appDataLocation(String)
        case pinnedDirectory(String)
        case rule(UUID)
    }

    private var selection: Binding<SidebarSelection?> {
        Binding(
            get: { currentSelection },
            set: { value in
                guard let value else { return }
                // List selection is reconciled as part of a view update.
                // Starting a scan (and resetting its progress) synchronously
                // from here publishes changes during that update, which
                // SwiftUI reports as undefined behavior.
                Task { @MainActor in
                    perform(value)
                }
            }
        )
    }

    private func perform(_ value: SidebarSelection) {
        switch value {
        case .scanLocation(let id):
            guard let location = QuickLocation.scanRoots.first(where: { $0.id == id }) else { return }
            onScan(location.url)
        case .appDataLocation(let id):
            guard let location = visibleAppData.first(where: { $0.id == id }) else { return }
            onSelectPath(location.url.path)
        case .pinnedDirectory(let path):
            onSelectPath(path)
        case .rule(let id):
            guard let group = ruleGroups.first(where: { $0.id == id }) else { return }
            onSelectRule(group)
        }
    }

    private var currentSelection: SidebarSelection? {
        if let missing = explorer.unavailablePath {
            let key = PathUtils.canonical(missing)
            if pinnedDirectories.paths.contains(where: { PathUtils.canonical($0) == key }) {
                return .pinnedDirectory(key)
            }
            if let location = QuickLocation.scanRoots.first(where: {
                PathUtils.canonical($0.url.path) == key
            }) {
                return .scanLocation(location.id)
            }
            if let location = visibleAppData.first(where: {
                PathUtils.canonical($0.url.path) == key
            }) {
                return .appDataLocation(location.id)
            }
            return nil
        }

        if let selectedRuleID, ruleGroups.contains(where: { $0.id == selectedRuleID }) {
            return .rule(selectedRuleID)
        }

        let currentPath = PathUtils.canonical(explorer.current?.path ?? explorer.scanRoot.path)
        let scanPath = PathUtils.canonical(explorer.scanRoot.path)

        var best: (depth: Int, selection: SidebarSelection)?
        if let location = QuickLocation.scanRoots.first(where: {
            PathUtils.canonical($0.url.path) == scanPath
        }) {
            best = (scanPath.count, .scanLocation(location.id))
        }

        for location in visibleAppData {
            let root = PathUtils.canonical(location.url.path)
            guard isAtOrInside(currentPath, root) else { continue }
            if root.count > (best?.depth ?? -1) {
                best = (root.count, .appDataLocation(location.id))
            }
        }

        for path in pinnedDirectories.paths {
            let root = PathUtils.canonical(path)
            guard isAtOrInside(currentPath, root) else { continue }
            if root.count >= (best?.depth ?? -1) {
                best = (root.count, .pinnedDirectory(root))
            }
        }
        return best?.selection
    }

    private func isAtOrInside(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root + "/")
    }

    private func pinnedTitle(for path: String) -> String {
        let canonical = PathUtils.canonical(path)
        return FinderNames.localizedName(for: canonical) ?? PathUtils.displayName(for: canonical)
    }

    var body: some View {
        List(selection: selection) {
            Section {
                ForEach(QuickLocation.scanRoots) { location in
                    Label(location.title, systemImage: location.systemImage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .tag(SidebarSelection.scanLocation(location.id))
                        .help(location.url.path)
                }
            } header: {
                HStack {
                    Text(L("扫描", "Scan"))
                    Spacer()
                    Button(action: onOpenDirectory) {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help(L("临时打开文件夹…", "Open Folder Temporarily…"))
                    Button(action: onPinDirectory) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help(L("添加到左侧栏…", "Add to Sidebar…"))
                }
                .padding(.trailing, 6)
            }

            if !pinnedDirectories.paths.isEmpty {
                Section(L("常用目录", "Pinned Folders")) {
                    ForEach(pinnedDirectories.paths, id: \.self) { path in
                        Label(pinnedTitle(for: path), systemImage: "pin")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .tag(SidebarSelection.pinnedDirectory(path))
                            .contextMenu {
                                Button {
                                    onUnpinDirectory(path)
                                } label: {
                                    Label(L("取消固定", "Unpin"), systemImage: "pin.slash")
                                }
                            }
                            .help(path)
                    }
                }
            }

            if showAppDataSection, !visibleAppData.isEmpty {
                Section(L("应用数据", "App Data")) {
                    ForEach(visibleAppData) { location in
                        Label(location.title, systemImage: location.systemImage)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .tag(SidebarSelection.appDataLocation(location.id))
                            .help(location.url.path)
                    }
                }
            }

            if showCustomGroupsSection {
                Section {
                    ForEach(ruleGroups) { group in
                        Label(group.displayName, systemImage: "line.3.horizontal.decrease.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .tag(SidebarSelection.rule(group.id))
                            .contextMenu {
                                Button(L("编辑规则组…", "Edit Rule Group…")) { onEditRule(group) }
                                Button(L("显示设置…", "Display Settings…")) { onDisplayRule(group) }
                                Button(L("删除规则组…", "Delete Rule Group…"), role: .destructive) { onDeleteRule(group) }
                            }
                            .help(L("选择并应用规则组", "Select and apply this rule group"))
                    }
                } header: {
                    HStack {
                        Text(L("自定义分组", "Custom Groups"))
                        Spacer()
                        Button(action: onAddRule) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.borderless)
                        .help(L("添加规则组", "Add rule group"))
                    }
                    .padding(.trailing, 6)
                }
            }

        }
        .listStyle(.sidebar)
        .background(.regularMaterial)
    }

}
