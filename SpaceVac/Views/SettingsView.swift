import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage("skipProtectedPaths") private var skipProtected = true
    @AppStorage("skipSensitivePaths") private var skipSensitive = true
    @AppStorage("customExcludedPaths") private var customExclusions = ""
    @AppStorage("liveTreemap") private var liveTreemap = true
    @AppStorage("useSystemPreview") private var useSystemPreview = false
    @AppStorage("cacheEnabled") private var cacheEnabled = true
    @AppStorage("cacheLifetime") private var cacheLifetime = 86400.0

    @State private var newPath = ""
    @State private var cacheSize: Int64 = 0
    @State private var showClearCache = false
    @State private var clearMessage = ""

    private var paths: [String] {
        customExclusions
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        Form {
            Section("显示") {
                Toggle("扫描时动态显示色块", isOn: $liveTreemap)
                Text("开启后，色块会随扫描进度分批更新。有缓存时先显示上次的结果，随后平滑更新。扫描期间仍可进入目录和预览。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("使用系统 Quick Look 预览", isOn: $useSystemPreview)
                Text("默认关闭：应用包使用内置只读预览，避免 macOS 弹出“阻止修改 App”提示。开启后对所有项目使用系统预览。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("缓存") {
                Toggle("启动时先显示缓存结果", isOn: $cacheEnabled)
                Text("启动时先显示上次的快照。有可靠的本地磁盘变更记录时，后台只重扫变化的目录；否则执行全量扫描。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("缓存有效期", selection: $cacheLifetime) {
                    Text("永不过期").tag(0.0)
                    Text("1 小时").tag(3600.0)
                    Text("6 小时").tag(21600.0)
                    Text("1 天").tag(86400.0)
                    Text("7 天").tag(604800.0)
                }
                Text("过期的缓存仍会先显示，但会标注为已过期，并在后台扫描完成后刷新。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Text("当前缓存 \(cacheSize.fileSizeString)")
                        .monospacedDigit()
                    Spacer(minLength: 8)
                    Button("清理缓存", role: .destructive) {
                        showClearCache = true
                    }
                }
                if !clearMessage.isEmpty {
                    Text(clearMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("扫描排除") {
                Toggle("排除受保护目录", isOn: $skipProtected)
                Text("默认排除桌面、文稿、下载、iCloud Drive、外置卷，以及音乐、照片图库和 Apple 媒体容器，避免 macOS 反复弹出授权提示。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("不访问敏感路径", isOn: $skipSensitive)
                Text("默认跳过 /System、/private、/Library 等系统目录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Button("应用并重新扫描") {
                        NotificationCenter.default.post(name: .spaceVacRescanRequested, object: nil)
                    }
                    Button("临时扫描（包含敏感路径）") {
                        NotificationCenter.default.post(
                            name: .spaceVacRescanRequested,
                            object: nil,
                            userInfo: ["includeSensitive": true]
                        )
                    }
                    .help("只影响本次扫描，不修改设置")
                }
            }

            Section("自定义排除目录") {
                if paths.isEmpty {
                    Text("尚未添加自定义排除目录。")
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
                            .help("移除 \(path)")
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("绝对路径", text: $newPath)
                    Button("添加") {
                        add(newPath)
                    }
                    .disabled(newPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("选择…") {
                        chooseDirectory()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(16)
        .frame(minWidth: 520, minHeight: 360)
        .onAppear { refreshCacheSize() }
        .alert("清理缓存", isPresented: $showClearCache) {
            Button("取消", role: .cancel) {}
            Button("清理", role: .destructive) { clearCache() }
        } message: {
            Text("删除所有已缓存的扫描结果；下次扫描需要重新读取磁盘。")
        }
    }

    private func clearCache() {
        let freed = ScanCache.clear()
        refreshCacheSize()
        clearMessage = "已清理 \(freed.fileSizeString)"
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
        panel.prompt = "选择"
        panel.message = "选择扫描时要排除的目录"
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
