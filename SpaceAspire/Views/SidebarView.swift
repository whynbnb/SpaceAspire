import AppKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var explorer: ExplorerModel
    let onScan: (URL) -> Void
    let onSelectPath: (String) -> Void
    let onAddDirectory: () -> Void
    let ruleGroups: [ScanRuleGroup]
    let selectedRuleID: UUID?
    let onAddRule: () -> Void
    let onEditRule: (ScanRuleGroup) -> Void
    let onDisplayRule: (ScanRuleGroup) -> Void
    let onDeleteRule: (ScanRuleGroup) -> Void
    let onSelectRule: (ScanRuleGroup) -> Void

    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue
    @State private var existingPaths: Set<String> = []

    var body: some View {
        List {
            Section(L("扫描", "Scan")) {
                ForEach(QuickLocation.scanRoots) { location in
                    Button {
                        onScan(location.url)
                    } label: {
                        HStack(spacing: 6) {
                            Label(location.title, systemImage: location.systemImage)
                            Spacer(minLength: 4)
                            if selectedRuleID == nil && isCurrentRoot(location) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(location.url.path)
                }

                Button {
                    onAddDirectory()
                } label: {
                    Label(L("选择文件夹…", "Choose Folder…"), systemImage: "folder.badge.plus")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Section(L("应用数据", "App Data")) {
                ForEach(QuickLocation.appData) { location in
                    Button {
                        onSelectPath(location.url.path)
                    } label: {
                        HStack(spacing: 6) {
                            Label(location.title, systemImage: location.systemImage)
                            Spacer(minLength: 4)
                            if selectedRuleID == nil && isCurrentPath(location) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            } else if !existingPaths.contains(location.url.path) {
                                Image(systemName: "questionmark.circle")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(location.url.path)
                }
            }

            Section {
                ForEach(ruleGroups) { group in
                    Button {
                        onSelectRule(group)
                    } label: {
                        HStack(spacing: 6) {
                            Label(group.displayName, systemImage: "line.3.horizontal.decrease.circle")
                            Spacer(minLength: 4)
                            if selectedRuleID == group.id {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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
            }

        }
        .listStyle(.sidebar)
        .background(.regularMaterial)
        .onAppear { refreshExistingPaths() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshExistingPaths()
        }
    }

    private func isCurrentRoot(_ location: QuickLocation) -> Bool {
        PathUtils.canonical(explorer.scanRoot.path) == PathUtils.canonical(location.url.path)
    }

    private func isCurrentPath(_ location: QuickLocation) -> Bool {
        guard let current = explorer.current else { return false }
        return PathUtils.canonical(current.path) == PathUtils.canonical(location.url.path)
    }

    private func refreshExistingPaths() {
        var paths = Set<String>()
        for location in QuickLocation.appData {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: location.url.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                paths.insert(location.url.path)
            }
        }
        existingPaths = paths
    }

}
