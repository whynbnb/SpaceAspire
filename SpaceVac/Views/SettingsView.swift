import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage("skipProtectedPaths") private var skipProtected = true
    @AppStorage("skipSensitivePaths") private var skipSensitive = true
    @AppStorage("customExcludedPaths") private var customExclusions = ""
    @AppStorage("liveTreemap") private var liveTreemap = true
    @AppStorage(AppSettings.recursiveDisplayKey) private var recursiveTreemap = true
    @AppStorage(AppSettings.paletteKey) private var palette = TreemapPalette.family.rawValue
    @AppStorage("useSystemPreview") private var useSystemPreview = false
    @AppStorage("cacheEnabled") private var cacheEnabled = true
    @AppStorage("cacheLifetime") private var cacheLifetime = 86400.0

    @AppStorage(AppSettings.languageKey) private var language = AppLanguage.system.rawValue
    @AppStorage(AppSettings.themeKey) private var theme = AppTheme.system.rawValue

    @State private var tab: SettingsTab = .general
    @State private var newPath = ""
    @State private var cacheSize: Int64 = 0
    @State private var showClearCache = false
    @State private var lastClearedBytes: Int64?

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general
        case cache
        case scanning
        case exclusions

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: L("通用", "General")
            case .cache: L("缓存", "Cache")
            case .scanning: L("扫描", "Scanning")
            case .exclusions: L("排除", "Exclusions")
            }
        }

        var systemImage: String {
            switch self {
            case .general: "gearshape"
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
        VStack(spacing: 0) {
            tabBar
            Divider()
            Form {
                switch tab {
                case .general:
                    generalSettings
                case .cache:
                    cacheSettings
                case .scanning:
                    scanningSettings
                case .exclusions:
                    exclusionSettings
                }
            }
            .formStyle(.grouped)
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

    private var tabBar: some View {
        HStack(spacing: 18) {
            ForEach(SettingsTab.allCases) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        tab = item
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 23, weight: .regular))
                            .frame(height: 27)
                        Text(item.title)
                            .font(.system(size: 11, weight: tab == item ? .semibold : .medium))
                    }
                    .foregroundStyle(tab == item ? Color.accentColor : Color.secondary)
                    .frame(width: 82, height: 68)
                    .background {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(tab == item
                                  ? Color(nsColor: .controlBackgroundColor)
                                  : Color.clear)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                tab == item ? Color.primary.opacity(0.09) : Color.clear,
                                lineWidth: 0.8
                            )
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Color(nsColor: .windowBackgroundColor))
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
                    NotificationCenter.default.post(name: .spaceVacRescanRequested, object: nil)
                }
                Button(L("临时扫描（包含敏感路径）", "Temporary Scan (Include Sensitive Paths)")) {
                    NotificationCenter.default.post(
                        name: .spaceVacRescanRequested,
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
        NotificationCenter.default.post(name: .spaceVacRescanRequested, object: nil)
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

/// Replaces the default "SpaceVac Settings" title with the selected category,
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
