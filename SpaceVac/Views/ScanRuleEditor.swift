import AppKit
import SwiftUI

struct ScanRuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var group: ScanRuleGroup
    let otherGroups: [ScanRuleGroup]
    let onSave: (ScanRuleGroup) -> Void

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
                Text("规则组会依次匹配路径；包含规则只保留匹配项及其祖先目录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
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

    private var groupSettings: some View {
        GroupBox {
            VStack(spacing: 10) {
                LabeledContent("规则组名称") {
                    TextField("例如：应用", text: $group.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }

                LabeledContent("规则用途") {
                    Picker("规则用途", selection: $group.effect) {
                        ForEach(ScanRuleEffect.allCases) { effect in
                            Text(effect.title).tag(effect)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 160)
                }

                LabeledContent("平铺层级") {
                    Picker("平铺层级", selection: $group.flattenMatches) {
                        Text("保留原始层级").tag(false)
                        Text("平铺到匹配项").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 200)
                    .disabled(group.effect == .exclude)
                }

                if group.effect == .exclude {
                    Text("平铺匹配项仅适用于包含规则；排除规则会直接移除命中项。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if group.flattenMatches {
                    Text("规则命中的目录或文件会直接作为顶层色块。例如“应用”规则会平铺显示所有 .app 的大小。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                LabeledContent("对整个规则组取反") {
                    Toggle("对整个规则组取反", isOn: $group.negated)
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
                    Text("匹配逻辑")
                        .font(.headline)
                    Spacer()
                    Picker("匹配逻辑", selection: $group.joinOperator) {
                        Text("任一（或）").tag(ScanRuleOperator.or)
                        Text("全部（且）").tag(ScanRuleOperator.and)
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
                        Label("添加条件", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)

                    if group.conditions.isEmpty {
                        Text("尚未添加条件。包含规则至少需要一个条件。")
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
            Toggle("非", isOn: condition.negated)
                .toggleStyle(.checkbox)
                .fixedSize()

            Picker("类型", selection: condition.kind) {
                ForEach(ScanRuleConditionKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 165)

            if condition.wrappedValue.kind == .ruleReference {
                Picker("引用规则组", selection: condition.value) {
                    Text("选择规则组").tag("")
                    ForEach(otherGroups) { referenced in
                        Text(referenced.name).tag(referenced.id.uuidString)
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
                        .help("选择路径")
                    }
                }
            }

            Button(role: .destructive) {
                group.conditions.removeAll { $0.id == condition.wrappedValue.id }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("删除条件")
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
        panel.prompt = "选择"
        panel.message = "选择要匹配的目录、文件或应用"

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
        case .pathPattern: "匹配完整路径。* 匹配单层，** 匹配任意层级，? 匹配单个字符。"
        case .namePattern: "只匹配文件或目录名称。例如 *.app。"
        case .bundleIdentifierPattern: "匹配应用包内的 CFBundleIdentifier。"
        case .ruleReference: "引用另一个规则组的匹配结果。"
        }
    }
}
