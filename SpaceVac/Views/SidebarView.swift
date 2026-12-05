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
    let onDeleteRule: (ScanRuleGroup) -> Void
    let onSelectRule: (ScanRuleGroup) -> Void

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
                            if selectedRuleID == nil && isCurrentRoot(location) {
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
                ForEach(ruleGroups) { group in
                    Button {
                        onSelectRule(group)
                    } label: {
                        HStack(spacing: 6) {
                            Label(group.name, systemImage: "line.3.horizontal.decrease.circle")
                            Spacer(minLength: 4)
                            if selectedRuleID == group.id {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("编辑规则组…") { onEditRule(group) }
                        Button("删除规则组…", role: .destructive) { onDeleteRule(group) }
                    }
                    .help("选择并应用规则组")
                }
            } header: {
                HStack {
                    Text("自定义分组")
                    Spacer()
                    Button(action: onAddRule) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help("添加规则组")
                }
            }

        }
        .listStyle(.sidebar)
        .background(.regularMaterial)
    }

    private func isCurrentRoot(_ location: QuickLocation) -> Bool {
        PathUtils.canonical(explorer.scanRoot.path) == PathUtils.canonical(location.url.path)
    }

    private func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

}
