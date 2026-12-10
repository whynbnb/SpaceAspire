import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage("skipProtectedPaths") private var skipProtected = true
    @AppStorage("skipSensitivePaths") private var skipSensitive = true
    @AppStorage("customExcludedPaths") private var customExclusions = ""
    @AppStorage("liveTreemap") private var liveTreemap = true
    @AppStorage(AppSettings.animationsKey) private var animationsEnabled = true
    @AppStorage(AppSettings.recursiveDisplayKey) private var recursiveTreemap = true
    @AppStorage(AppSettings.paletteKey) private var palette = TreemapPalette.family.rawValue
    @AppStorage("useSystemPreview") private var useSystemPreview = false
    @AppStorage("cacheEnabled") private var cacheEnabled = true
    @AppStorage("cacheLifetime") private var cacheLifetime = 86400.0

    @AppStorage(AppSettings.languageKey) private var language = AppLanguage.system.rawValue
    @AppStorage(AppSettings.themeKey) private var theme = AppTheme.system.rawValue
    @AppStorage(AppSettings.appDataSectionKey) private var showAppDataSection = true
    @AppStorage(AppSettings.customGroupsSectionKey) private var showCustomGroupsSection = true
    @AppStorage(AppSettings.hiddenAppDataKey) private var hiddenAppDataIDs = ""
    @AppStorage(AppSettings.confirmTrashKey) private var confirmTrash = true
    @ObservedObject private var pinnedDirectories = PinnedDirectoryStore.shared

    @State private var tab: SettingsTab = .general
    @State private var newPath = ""
    @State private var cacheSize: Int64 = 0
    @State private var showClearCache = false
    @State private var lastClearedBytes: Int64?

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general
        case sidebar
        case display
        case cache
        case scanning
        case exclusions

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: L("通用", "General")
            case .sidebar: L("侧边栏", "Sidebar")
            case .display: L("显示", "Display")
            case .cache: L("缓存", "Cache")
            case .scanning: L("扫描", "Scanning")
            case .exclusions: L("排除", "Exclusions")
            }
        }

        var systemImage: String {
            switch self {
            case .general: "gearshape"
            case .sidebar: "sidebar.left"
            case .display: "paintpalette"
            case .cache: "externaldrive"
            case .scanning: "magnifyingglass"
            case .exclusions: "nosign"
            }
        }
    }

    private var paths: [String] {
        customExclusions
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        TabView(selection: $tab) {
            Form { generalSettings }
                .formStyle(.grouped)
                .tabItem {
                    Label(SettingsTab.general.title,
                          systemImage: SettingsTab.general.systemImage)
                }
                .tag(SettingsTab.general)

            Form { sidebarSettings }
                .formStyle(.grouped)
                .tabItem {
                    Label(SettingsTab.sidebar.title,
                          systemImage: SettingsTab.sidebar.systemImage)
                }
                .tag(SettingsTab.sidebar)

            Form { displaySettings }
                .formStyle(.grouped)
                .tabItem {
                    Label(SettingsTab.display.title,
                          systemImage: SettingsTab.display.systemImage)
                }
                .tag(SettingsTab.display)

            Form { cacheSettings }
                .formStyle(.grouped)
                .tabItem {
                    Label(SettingsTab.cache.title,
                          systemImage: SettingsTab.cache.systemImage)
                }
                .tag(SettingsTab.cache)

            Form { scanningSettings }
                .formStyle(.grouped)
                .tabItem {
                    Label(SettingsTab.scanning.title,
                          systemImage: SettingsTab.scanning.systemImage)
                }
                .tag(SettingsTab.scanning)

            Form { exclusionSettings }
                .formStyle(.grouped)
                .tabItem {
                    Label(SettingsTab.exclusions.title,
                          systemImage: SettingsTab.exclusions.systemImage)
                }
                .tag(SettingsTab.exclusions)
        }
        .frame(minWidth: 720, minHeight: 520)
        .background(SettingsWindowTitle(title: tab.title))
        .onAppear { refreshCacheSize() }
        .alert(L("清理缓存", "Clear Cache"), isPresented: $showClearCache) {
            Button(L("取消", "Cancel"), role: .cancel) {}
            Button(L("清理", "Clear"), role: .destructive) { clearCache() }
        } message: {
            Text(L("删除所有已缓存的扫描结果；下次扫描需要重新读取磁盘。",
                   "Delete all cached scan results. The next scan will need to read the disk again."))
        }
    }

    private var selectedPalette: TreemapPalette {
        TreemapPalette(rawValue: palette) ?? .family
    }

    private func paletteCard(_ option: TreemapPalette) -> some View {
        let selected = palette == option.rawValue
        return Button {
            palette = option.rawValue
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(Array(option.swatches.enumerated()), id: \.offset) { _, color in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(color)
                            .frame(maxWidth: .infinity)
                            .frame(height: 16)
                            .overlay {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.4)
                            }
                    }
                }
                HStack(spacing: 4) {
                    Text(option.title)
                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected
                          ? Color.accentColor.opacity(0.12)
                          : Color.primary.opacity(0.04))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        selected ? Color.accentColor.opacity(0.75)
                            : Color.primary.opacity(0.08),
                        lineWidth: selected ? 1.3 : 0.6
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var generalSettings: some View {
        Section(L("语言", "Language")) {
            Picker(L("界面语言", "Interface Language"), selection: $language) {
                ForEach(AppLanguage.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(L("切换后立即生效，无需重新启动。", "Changes apply immediately; no restart needed."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section(L("外观", "Appearance")) {
            Picker(L("主题", "Theme"), selection: $theme) {
                ForEach(AppTheme.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(L("跟随系统会随 macOS 自动切换浅色或深色。", "System follows the macOS light or dark appearance automatically."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section(L("删除", "Deletion")) {
            Toggle(L("移到废纸篓前确认", "Confirm before moving to Trash"), isOn: $confirmTrash)
            Text(L("默认开启。关闭后，“移到废纸篓”会立即执行。永久删除始终需要二次确认，不受此选项影响。",
                   "On by default. When off, Move to Trash happens immediately. Permanent deletion always requires confirmation and is not affected by this setting."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var sidebarSettings: some View {
        Section(L("常用目录", "Pinned Folders")) {
            if pinnedDirectories.paths.isEmpty {
                Text(L("尚未固定任何目录。使用侧边栏“扫描”标题右侧的按钮，或在此添加。",
                       "No pinned folders yet. Use the button next to the Scan header, or add one here."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(pinnedDirectories.paths, id: \.self) { path in
                    HStack(spacing: 8) {
                        Label(pinnedTitle(for: path), systemImage: "pin")
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(PathUtils.abbreviated(path))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button(role: .destructive) {
                            pinnedDirectories.remove(path)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help(L("取消固定 \(pinnedTitle(for: path))",
                                "Unpin \(pinnedTitle(for: path))"))
                    }
                }
            }

            HStack(spacing: 8) {
                Button(L("添加常用目录…", "Add Pinned Folder…")) {
                    choosePinnedDirectory()
                }
                Text(L("常用目录始终使用全局显示设置。", "Pinned folders always use the global display settings."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        Section(L("侧边栏分组", "Sidebar Sections")) {
            Toggle(L("显示应用数据", "Show App Data"), isOn: $showAppDataSection)
            Text(L("关闭后整个“应用数据”分组会从侧边栏隐藏，不影响已扫描的内容。",
                   "When off, the entire App Data section is hidden from the sidebar without affecting the current scan."))
                .font(.caption)
                .foregroundStyle(.secondary)

            if showAppDataSection {
                ForEach(QuickLocation.appData) { location in
                    Toggle(isOn: appDataVisibilityBinding(for: location.id)) {
                        Label(location.title, systemImage: location.systemImage)
                    }
                    .padding(.leading, 14)
                }
            }

            Toggle(L("显示自定义分组", "Show Custom Groups"), isOn: $showCustomGroupsSection)
            Text(L("关闭后“自定义分组”标题和其中的规则组都会从侧边栏隐藏；已有的规则组不会删除。",
                   "When off, the Custom Groups header and its rule groups are hidden from the sidebar; existing groups are kept."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var hiddenAppDataSet: Set<String> {
        Set(hiddenAppDataIDs
            .split(separator: ",")
            .map(String.init))
    }

    private func appDataVisibilityBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { !hiddenAppDataSet.contains(id) },
            set: { visible in
                var hidden = hiddenAppDataSet
                if visible {
                    hidden.remove(id)
                } else {
                    hidden.insert(id)
                }
                hiddenAppDataIDs = hidden.sorted().joined(separator: ",")
            }
        )
    }

    private func pinnedTitle(for path: String) -> String {
        FinderNames.displayName(for: path,
                                fallback: PathUtils.displayName(for: path))
    }

    private func choosePinnedDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("添加", "Add")
        panel.message = L("选择要固定到侧边栏的目录",
                          "Choose folders to pin to the sidebar")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            pinnedDirectories.add(url.path)
        }
    }

    @ViewBuilder
    private var displaySettings: some View {
        Section(L("显示", "Display")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("配色方案", "Color palette"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8),
                              GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(TreemapPalette.allCases) { option in
                        paletteCard(option)
                    }
                }
            }

            Text(selectedPalette.detail)
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(L("递归显示子项", "Show nested items recursively"), isOn: $recursiveTreemap)
            Text(L("开启后，文件夹色块内部会继续绘制子文件夹和文件；关闭后每个色块只显示当前层级。自定义分组可在规则编辑器中单独设置，不使用此全局选项。",
                   "When enabled, every folder tile draws its children inside it; when disabled, tiles show only the current level. Custom groups set this independently in the rule editor and ignore this global option."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(L("扫描时动态显示色块", "Show tiles progressively while scanning"), isOn: $liveTreemap)
            Text(L("开启后，色块会随扫描进度分批更新。有缓存时先显示上次的结果，随后平滑更新。扫描期间仍可进入目录和预览。",
                   "When enabled, tiles update in batches as the scan progresses. If a cache exists, the previous result appears first and then refreshes smoothly. You can still browse and preview while scanning."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(L("启用动画", "Enable animations"), isOn: $animationsEnabled)
            Text(L("控制扫描过程中的色块更新、侧栏切换等界面过渡。关闭后更新会立即完成，不再播放动画。",
                   "Controls tile updates while scanning and interface transitions such as the inspector. When disabled, updates complete immediately without animation."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(L("使用系统 Quick Look 预览", "Use system Quick Look previews"), isOn: $useSystemPreview)
            Text(L("默认关闭：应用包使用内置只读预览，避免 macOS 弹出“阻止修改 App”提示。开启后对所有项目使用系统预览。",
                   "Off by default: app bundles use the built-in read-only preview to avoid macOS asking to allow modifying the app. When enabled, all items use the system preview."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var cacheSettings: some View {
        Section(L("缓存", "Cache")) {
            Toggle(L("启动时先显示缓存结果", "Show cached results on launch"), isOn: $cacheEnabled)
            Text(L("启动时先显示上次的快照。有可靠的本地磁盘变更记录时，后台只重扫变化的目录；否则执行全量扫描。",
                   "Show the previous snapshot at launch. When reliable local disk change records exist, only changed folders are rescanned in the background; otherwise a full scan runs."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker(L("缓存有效期", "Cache lifetime"), selection: $cacheLifetime) {
                Text(L("永不过期", "Never expire")).tag(0.0)
                Text(L("1 小时", "1 hour")).tag(3600.0)
                Text(L("6 小时", "6 hours")).tag(21600.0)
                Text(L("1 天", "1 day")).tag(86400.0)
                Text(L("7 天", "7 days")).tag(604800.0)
            }
            Text(L("过期的缓存仍会先显示，但会标注为已过期，并在后台扫描完成后刷新。",
                   "Expired caches are still shown first, marked as expired, and refreshed after the background scan completes."))
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(L("当前缓存 \(cacheSize.fileSizeString)", "Current cache \(cacheSize.fileSizeString)"))
                    .monospacedDigit()
                Spacer(minLength: 8)
                Button(L("清理缓存", "Clear Cache"), role: .destructive) {
                    showClearCache = true
                }
            }

            if let lastClearedBytes {
                Text(L("已清理 \(lastClearedBytes.fileSizeString)", "Cleared \(lastClearedBytes.fileSizeString)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var scanningSettings: some View {
        Section(L("扫描排除", "Scan Exclusions")) {
            Toggle(L("排除受保护目录", "Exclude protected folders"), isOn: $skipProtected)
            Text(L("默认排除桌面、文稿、下载、iCloud Drive、外置卷，以及音乐、照片图库和 Apple 媒体容器，避免 macOS 反复弹出授权提示。",
                   "By default, Desktop, Documents, Downloads, iCloud Drive, external volumes, Music, Photos libraries, and Apple media containers are excluded to avoid repeated macOS authorization prompts."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(L("不访问敏感路径", "Skip sensitive paths"), isOn: $skipSensitive)
            Text(L("默认跳过 /System、/private、/Library 等系统目录。",
                   "By default, system folders such as /System, /private, and /Library are skipped."))
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button(L("应用并重新扫描", "Apply and Rescan")) {
                    NotificationCenter.default.post(name: .spaceAspireRescanRequested, object: nil)
                }
                Button(L("临时扫描（包含敏感路径）", "Temporary Scan (Include Sensitive Paths)")) {
                    NotificationCenter.default.post(
                        name: .spaceAspireRescanRequested,
                        object: nil,
                        userInfo: ["includeSensitive": true]
                    )
                }
                .help(L("只影响本次扫描，不修改设置", "Affects only this scan and does not change settings"))
            }
        }
    }

    @ViewBuilder
    private var exclusionSettings: some View {
        Section(L("自定义排除目录", "Custom Excluded Folders")) {
            if paths.isEmpty {
                Text(L("尚未添加自定义排除目录。", "No custom excluded folders yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(paths, id: \.self) { path in
                    HStack(spacing: 8) {
                        Text(path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button(role: .destructive) {
                            remove(path)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help(L("移除 \(path)", "Remove \(path)"))
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(L("绝对路径", "Absolute path"), text: $newPath)
                Button(L("添加", "Add")) {
                    add(newPath)
                }
                .disabled(newPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L("选择…", "Choose…")) {
                    chooseDirectory()
                }
            }
        }
    }

    private func clearCache() {
        let freed = ScanCache.clear()
        refreshCacheSize()
        lastClearedBytes = freed
        NotificationCenter.default.post(name: .spaceAspireRescanRequested, object: nil,
                                        userInfo: ["clearIncrementalBaseline": true])
    }

    private func refreshCacheSize() {
        cacheSize = ScanCache.sizeInBytes
    }

    private func add(_ path: String) {
        let canonical = PathUtils.canonical(path)
        guard !canonical.isEmpty, !paths.contains(canonical) else { return }
        var all = paths
        all.append(canonical)
        customExclusions = all.joined(separator: "\n")
        newPath = ""
    }

    private func remove(_ path: String) {
        customExclusions = paths
            .filter { $0 != path }
            .joined(separator: "\n")
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("选择", "Choose")
        panel.message = L("选择扫描时要排除的目录", "Choose folders to exclude from scanning")
        guard panel.runModal() == .OK else { return }
        var all = paths
        for url in panel.urls {
            let canonical = PathUtils.canonical(url.path)
            if !all.contains(canonical) {
                all.append(canonical)
            }
        }
        customExclusions = all.joined(separator: "\n")
    }
}

/// Replaces the default "SpaceAspire Settings" title with the selected category,
/// matching the compact preferences layout used by native utility apps.
private struct SettingsWindowTitle: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> SettingsTitleView {
        let view = SettingsTitleView()
        view.title = title
        return view
    }

    func updateNSView(_ nsView: SettingsTitleView, context: Context) {
        nsView.title = title
    }
}

private final class SettingsTitleView: NSView {
    var title: String = "" {
        didSet { applyTitle() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyTitle()
    }

    private func applyTitle() {
        guard let window else { return }
        window.title = title
    }
}
