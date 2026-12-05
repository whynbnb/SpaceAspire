import AppKit
import SwiftUI

struct ScanRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var group: ScanRuleGroup
    let otherGroups: [ScanRuleGroup]
    let onSave: (ScanRuleGroup) -> Void
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    init(group: ScanRuleGroup, otherGroups: [ScanRuleGroup], onSave: @escaping (ScanRuleGroup) -> Void) {
        _group = State(initialValue: group)
        self.otherGroups = otherGroups
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    groupSettings
                    conditionList
                }
                .padding(20)
            }

            Divider()

            HStack {
                Text(L("规则组会依次匹配路径；包含规则只保留匹配项及其祖先目录。",
                       "Rule groups match paths in order. Include rules keep only matches and their ancestor folders."))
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
        .frame(minWidth: 680, idealWidth: 760, minHeight: 460)
    }

    private var canSave: Bool {
        let hasName = !group.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let includeNeedsConditions = group.effect == .include && group.conditions.isEmpty
        return hasName && !includeNeedsConditions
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
                    Text(L("平铺匹配项仅适用于包含规则；排除规则会直接移除命中项。",
                           "Flattening applies only to include rules; exclude rules remove matches."))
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

                LabeledContent(L("对整个规则组取反", "Negate entire group")) {
                    Toggle(L("对整个规则组取反", "Negate entire group"), isOn: $group.negated)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }
            .padding(6)
        }
    }

    private var conditionList: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L("匹配逻辑", "Match logic"))
                        .font(.headline)
                    Spacer()
                    Picker(L("匹配逻辑", "Match logic"), selection: $group.joinOperator) {
                        Text(L("任一（或）", "Any (OR)")).tag(ScanRuleOperator.or)
                        Text(L("全部（且）", "All (AND)")).tag(ScanRuleOperator.and)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                ForEach($group.conditions) { $condition in
                    conditionRow(condition: $condition)
                    Divider()
                }

                HStack {
                    Button {
                        group.conditions.append(ScanRuleCondition())
                    } label: {
                        Label(L("添加条件", "Add Condition"), systemImage: "plus")
                    }
                    .buttonStyle(.borderless)

                    if group.conditions.isEmpty {
                        Text(L("尚未添加条件。包含规则至少需要一个条件。",
                               "No conditions yet. Include rules need at least one condition."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(6)
        }
    }

    @ViewBuilder
    private func conditionRow(condition: Binding<ScanRuleCondition>) -> some View {
        HStack(spacing: 10) {
            Toggle(L("非", "Not"), isOn: condition.negated)
                .toggleStyle(.checkbox)
                .fixedSize()

            Picker(L("类型", "Type"), selection: condition.kind) {
                ForEach(ScanRuleConditionKind.allCases) { kind in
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
                HStack(spacing: 6) {
                    TextField(placeholder(for: condition.wrappedValue.kind), text: condition.value)
                        .textFieldStyle(.roundedBorder)
                        .help(helpText(for: condition.wrappedValue.kind))

                    if condition.wrappedValue.kind == .pathPattern {
                        Button {
                            choosePath(condition)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                        .help(L("选择路径", "Choose path"))
                    }
                }
            }

            Button(role: .destructive) {
                group.conditions.removeAll { $0.id == condition.wrappedValue.id }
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
