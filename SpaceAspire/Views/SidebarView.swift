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

    /// A single sidebar row can be active at a time. Quick locations are
    /// matched by their exact path, so a parent root never stays selected
    /// while a child location is active.
    private enum SidebarSelection: Hashable {
        case scanLocation(String)
        case appDataLocation(String)
        case rule(UUID)
    }

    private var selection: Binding<SidebarSelection?> {
        Binding(
            get: { currentSelection },
            set: { value in
                guard let value else { return }
                switch value {
                case .scanLocation(let id):
                    guard let location = QuickLocation.scanRoots.first(where: { $0.id == id }) else { return }
                    onScan(location.url)
                case .appDataLocation(let id):
                    guard let location = QuickLocation.appData.first(where: { $0.id == id }) else { return }
                    onSelectPath(location.url.path)
                case .rule(let id):
                    guard let group = ruleGroups.first(where: { $0.id == id }) else { return }
                    onSelectRule(group)
                }
            }
        )
    }

    private var currentSelection: SidebarSelection? {
        if let selectedRuleID, ruleGroups.contains(where: { $0.id == selectedRuleID }) {
            return .rule(selectedRuleID)
        }
        guard let path = explorer.current?.path else { return nil }
        let key = PathUtils.canonical(path)
        if let location = QuickLocation.appData.first(where: { PathUtils.canonical($0.url.path) == key }) {
            return .appDataLocation(location.id)
        }
        if let location = QuickLocation.scanRoots.first(where: { PathUtils.canonical($0.url.path) == key }) {
            return .scanLocation(location.id)
        }
        return nil
    }

    var body: some View {
        List(selection: selection) {
            Section(L("扫描", "Scan")) {
                ForEach(QuickLocation.scanRoots) { location in
                    Label(location.title, systemImage: location.systemImage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .tag(SidebarSelection.scanLocation(location.id))
                        .help(location.url.path)
                }

                Button {
                    onAddDirectory()
                } label: {
                    Label(L("选择文件夹…", "Choose Folder…"), systemImage: "folder.badge.plus")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .selectionDisabled()
            }

            Section(L("应用数据", "App Data")) {
                ForEach(QuickLocation.appData) { location in
                    HStack(spacing: 6) {
                        Label(location.title, systemImage: location.systemImage)
                        Spacer(minLength: 4)
                        if !existingPaths.contains(location.url.path) {
                            Image(systemName: "questionmark.circle")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .tag(SidebarSelection.appDataLocation(location.id))
                    .help(location.url.path)
                }
            }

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
            }

        }
        .listStyle(.sidebar)
        .background(.regularMaterial)
        .onAppear { refreshExistingPaths() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshExistingPaths()
        }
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
