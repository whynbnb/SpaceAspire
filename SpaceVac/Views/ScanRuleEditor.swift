import AppKit
import SwiftUI

struct ScanRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var group: ScanRuleGroup
    @State private var showAdvanced: Bool
    let otherGroups: [ScanRuleGroup]
    let onSave: (ScanRuleGroup) -> Void
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    private static let advancedKinds: [ScanRuleConditionKind] = [
        .namePattern, .bundleIdentifierPattern, .ruleReference
    ]

    init(group: ScanRuleGroup, otherGroups: [ScanRuleGroup], onSave: @escaping (ScanRuleGroup) -> Void) {
        _group = State(initialValue: group)
        _showAdvanced = State(initialValue: group.negated
            || group.joinOperator == .and
            || group.conditions.contains { $0.kind != .pathPattern })
        self.otherGroups = otherGroups
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    groupSettings
                    pathSection
                    advancedSection
                }
                .padding(20)
            }

            Divider()

            HStack {
                Text(L("添加路径即可创建分组；高级逻辑用于组合名称、Bundle ID 或引用其他规则组。",
                       "Adding a path is all you need for most groups. Advanced logic combines names, Bundle IDs, or other rule groups."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L("保存", "Save")) {
                    onSave(group)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 520)
    }

    private var canSave: Bool {
        let hasName = !group.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let includeNeedsConditions = group.effect == .include && group.conditions.isEmpty
        return hasName && !includeNeedsConditions
    }

    private var pathConditionCount: Int {
        group.conditions.filter { $0.kind == .pathPattern }.count
    }

    private var advancedConditionCount: Int {
        group.conditions.filter { $0.kind != .pathPattern }.count
    }

    /// Shows built-in rule names in the interface language while preserving
    /// the stable internal name until the user actually edits it.
    private var nameBinding: Binding<String> {
        Binding(
            get: { group.displayName },
            set: { group.name = $0 }
        )
    }

    private var groupSettings: some View {
        GroupBox {
            VStack(spacing: 10) {
                LabeledContent(L("规则组名称", "Group name")) {
                    TextField(L("例如：应用", "e.g. Applications"), text: nameBinding)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }

                LabeledContent(L("规则用途", "Rule type")) {
                    Picker(L("规则用途", "Rule type"), selection: $group.effect) {
                        ForEach(ScanRuleEffect.allCases) { effect in
                            Text(effect.title).tag(effect)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 160)
                }

                LabeledContent(L("平铺层级", "Flattening")) {
                    Picker(L("平铺层级", "Flattening"), selection: $group.flattenMatches) {
                        Text(L("保留原始层级", "Keep original hierarchy")).tag(false)
                        Text(L("平铺到匹配项", "Flatten to matches")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 200)
                    .disabled(group.effect == .exclude)
                }

                if group.effect == .exclude {
                    Text(L("这些路径会从扫描结果中移除。",
                           "These paths will be removed from the scan results."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if group.flattenMatches {
                    Text(L("规则命中的目录或文件会直接作为顶层色块。例如“应用”规则会平铺显示所有 .app 的大小。",
                           "Matched folders or files become top-level tiles. For example, the Applications rule shows every .app by size."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Divider()

                Toggle(L("递归展示子项", "Show nested items recursively"), isOn: $group.recursiveDisplay)
                Text(L("开启后，此分组的文件夹色块内部会继续绘制子项；独立于“设置 → 显示”的全局选项。",
                       "When enabled, folder tiles in this group draw their children inside them. This is independent of the global option in Settings → Display."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(6)
        }
    }

    private var pathSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label(L("路径", "Paths"), systemImage: "folder")
                        .font(.headline)
                    Text(L("绝对路径", "Absolute paths"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(L("\(pathConditionCount) 项", "\(pathConditionCount) items"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                if pathConditionCount == 0 {
                    Text(L("还没有添加路径。点击“添加路径…”选择文件夹、文件或应用包。",
                           "No paths yet. Click “Add Path…” to choose a folder, file, or app bundle."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ForEach($group.conditions) { $condition in
                    if condition.kind == .pathPattern {
                        pathRow($condition)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        addPaths()
                    } label: {
                        Label(L("添加路径…", "Add Path…"), systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Text(L("支持一次选择多个路径。", "You can select multiple paths at once."))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 0)
                }

                Text(L("路径按绝对路径匹配；需要批量匹配时可在路径中使用 *、**、? 通配符。",
                       "Paths match absolute locations. Use *, **, or ? in a path when you need wildcard matching."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
        }
    }

    private var advancedSection: some View {
        GroupBox {
            DisclosureGroup(isExpanded: $showAdvanced) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L("匹配逻辑", "Match logic"))
                        Spacer()
                        Picker(L("匹配逻辑", "Match logic"), selection: $group.joinOperator) {
                            Text(L("任一（或）", "Any (OR)")).tag(ScanRuleOperator.or)
                            Text(L("全部（且）", "All (AND)")).tag(ScanRuleOperator.and)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }

                    Text(L("“任一”只需命中任意条件；“全部”要求同时满足所有条件和路径。",
                           "“Any” needs one condition to match; “All” requires every condition and path to match."))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if advancedConditionCount == 0 {
                        Text(L("尚未添加高级条件。日常使用通常只需要上面的路径。",
                               "No advanced conditions yet. Most groups only need the paths above."))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }

                    ForEach($group.conditions) { $condition in
                        if condition.kind != .pathPattern {
                            conditionRow($condition)
                            Divider()
                        }
                    }

                    Menu {
                        ForEach(Self.advancedKinds) { kind in
                            Button(kind.title) {
                                addAdvancedCondition(kind)
                            }
                        }
                    } label: {
                        Label(L("添加高级条件", "Add Advanced Condition"), systemImage: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Divider()

                    Toggle(L("对整个规则组取反", "Negate entire group"), isOn: $group.negated)
                    Text(L("开启后，整组匹配结果会反转；通常不需要。",
                           "Reverses the entire group result. This is rarely needed."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 8) {
                    Label(L("高级匹配逻辑", "Advanced Matching"), systemImage: "slider.horizontal.3")
                    Text(L("可选", "Optional"))
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if advancedConditionCount > 0 {
                        Text(L("\(advancedConditionCount) 个条件", "\(advancedConditionCount) conditions"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private func pathRow(_ condition: Binding<ScanRuleCondition>) -> some View {
        HStack(spacing: 8) {
            Toggle(L("非", "Not"), isOn: condition.negated)
                .toggleStyle(.checkbox)
                .fixedSize()
                .help(L("取反：排除该路径而不是包含它。",
                        "Negate: exclude this path instead of including it."))

            TextField(L("/绝对路径", "/absolute/path"), text: condition.value)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
                .help(helpText(for: .pathPattern))

            Button {
                choosePath(condition)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help(L("选择路径", "Choose path"))

            Button(role: .destructive) {
                remove(condition)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help(L("删除路径", "Delete path"))
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func conditionRow(_ condition: Binding<ScanRuleCondition>) -> some View {
        HStack(spacing: 10) {
            Toggle(L("非", "Not"), isOn: condition.negated)
                .toggleStyle(.checkbox)
                .fixedSize()

            Picker(L("类型", "Type"), selection: condition.kind) {
                ForEach(Self.advancedKinds) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 165)

            if condition.wrappedValue.kind == .ruleReference {
                Picker(L("引用规则组", "Referenced Group"), selection: condition.value) {
                    Text(L("选择规则组", "Select rule group")).tag("")
                    ForEach(otherGroups) { referenced in
                        Text(referenced.displayName).tag(referenced.id.uuidString)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            } else {
                TextField(placeholder(for: condition.wrappedValue.kind), text: condition.value)
                    .textFieldStyle(.roundedBorder)
                    .help(helpText(for: condition.wrappedValue.kind))
            }

            Button(role: .destructive) {
                remove(condition)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help(L("删除条件", "Delete condition"))
        }
        .onChange(of: condition.wrappedValue.kind) { _, newKind in
            if newKind == .ruleReference {
                if UUID(uuidString: condition.wrappedValue.value) == nil {
                    condition.wrappedValue.value = otherGroups.first?.id.uuidString ?? ""
                }
            } else if UUID(uuidString: condition.wrappedValue.value) != nil {
                condition.wrappedValue.value = ""
            }
        }
    }

    private func addPaths() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.prompt = L("添加", "Add")
        panel.message = L("选择要包含或排除的绝对路径",
                          "Choose absolute paths to include or exclude")
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        let wasUntitled = group.name == "新规则组" || group.name == "New Rule Group"
        for url in panel.urls {
            let canonical = PathUtils.canonical(url.path)
            guard !canonical.isEmpty else { continue }
            let alreadyAdded = group.conditions.contains {
                $0.kind == .pathPattern && PathUtils.canonical($0.value) == canonical
            }
            if !alreadyAdded {
                group.conditions.append(ScanRuleCondition(kind: .pathPattern, value: canonical))
            }
        }

        if wasUntitled, panel.urls.count == 1, let url = panel.urls.first {
            let displayName = FileManager.default.displayName(atPath: url.path)
            if !displayName.isEmpty {
                group.name = displayName
            }
        }
    }

    private func addAdvancedCondition(_ kind: ScanRuleConditionKind) {
        var condition = ScanRuleCondition()
        condition.kind = kind
        if kind == .ruleReference {
            condition.value = otherGroups.first?.id.uuidString ?? ""
        }
        group.conditions.append(condition)
        showAdvanced = true
    }

    private func remove(_ condition: Binding<ScanRuleCondition>) {
        group.conditions.removeAll { $0.id == condition.wrappedValue.id }
    }

    private func choosePath(_ condition: Binding<ScanRuleCondition>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = L("选择", "Choose")
        panel.message = L("选择要匹配的目录、文件或应用", "Choose a folder, file, or app to match")

        let current = condition.wrappedValue.value.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.hasPrefix("/"), !current.contains("*"), !current.contains("?"),
           FileManager.default.fileExists(atPath: current) {
            panel.directoryURL = URL(fileURLWithPath: current, isDirectory: true)
        } else {
            panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        condition.wrappedValue.value = PathUtils.canonical(url.path)
    }

    private func placeholder(for kind: ScanRuleConditionKind) -> String {
        switch kind {
        case .pathPattern: "/Applications/**/*.app"
        case .namePattern: "*.app"
        case .bundleIdentifierPattern: "com.example.*"
        case .ruleReference: ""
        }
    }

    private func helpText(for kind: ScanRuleConditionKind) -> String {
        switch kind {
        case .pathPattern: L("匹配完整路径。* 匹配单层，** 匹配任意层级，? 匹配单个字符。",
                              "Matches the full path. * matches one level, ** matches any depth, and ? matches a single character.")
        case .namePattern: L("只匹配文件或目录名称。例如 *.app。",
                             "Matches only the file or folder name, for example *.app.")
        case .bundleIdentifierPattern: L("匹配应用包内的 CFBundleIdentifier。",
                                         "Matches the CFBundleIdentifier inside an app bundle.")
        case .ruleReference: L("引用另一个规则组的匹配结果。",
                               "Reuses the match result of another rule group.")
        }
    }
}
