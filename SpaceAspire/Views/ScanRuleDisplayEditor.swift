import SwiftUI

/// A dedicated place for a custom group's display overrides. Keeping this out
/// of the rule editor makes matching rules and presentation settings separate
/// concerns, and every option can fall back to the app-wide value.
struct ScanRuleDisplayEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var display: ScanRuleDisplaySettings
    let groupName: String
    let onSave: (ScanRuleDisplaySettings) -> Void

    @AppStorage(AppSettings.paletteKey) private var globalPalette = TreemapPalette.family.rawValue
    @AppStorage(AppSettings.recursiveDisplayKey) private var globalRecursive = true
    @AppStorage("liveTreemap") private var globalLiveTreemap = true
    @AppStorage("useSystemPreview") private var globalUseSystemPreview = false

    init(groupName: String, display: ScanRuleDisplaySettings,
         onSave: @escaping (ScanRuleDisplaySettings) -> Void) {
        _display = State(initialValue: display)
        self.groupName = groupName
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                Divider()
                rows
            }
            .padding(20)

            Spacer(minLength: 0)

            Divider()

            HStack(spacing: 10) {
                Text(L("只影响此分组；选择“继承软件设置”后会实时跟随设置 → 显示。",
                       "Applies to this group only. “Use app setting” follows Settings → Display."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button(L("取消", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L("保存", "Save")) {
                    onSave(display)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 580, height: 370)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "paintpalette.fill")
                .font(.system(size: 25, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text(L("显示设置", "Display Settings"))
                    .font(.title3.weight(.semibold))
                Text(groupName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(L("全部继承", "Reset to App Settings")) {
                withAnimation(AppSettings.animationsEnabled
                              ? .easeInOut(duration: 0.15) : nil) {
                    display = ScanRuleDisplaySettings()
                }
            }
            .disabled(display == ScanRuleDisplaySettings())
        }
    }

    private var rows: some View {
        VStack(spacing: 14) {
            LabeledContent(L("配色方案", "Color palette")) {
                HStack(spacing: 8) {
                    swatchStrip
                    Picker(L("配色方案", "Color palette"), selection: paletteBinding) {
                        Text(L("继承软件设置（\(globalPaletteTitle)）",
                               "Use app setting (\(globalPaletteTitle))"))
                            .tag(TreemapPalette?.none)
                        ForEach(TreemapPalette.allCases) { option in
                            Text(option.title).tag(Optional(option))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 230)
                }
            }

            LabeledContent(L("递归显示子项", "Show nested items recursively")) {
                booleanOverridePicker(\.recursiveDisplay, global: globalRecursive)
            }

            LabeledContent(L("扫描时动态显示色块", "Show tiles progressively while scanning")) {
                booleanOverridePicker(\.liveTreemap, global: globalLiveTreemap)
            }

            LabeledContent(L("使用系统 Quick Look 预览", "Use system Quick Look previews")) {
                booleanOverridePicker(\.useSystemPreview, global: globalUseSystemPreview)
            }

            Text(L("扫描时动态显示色块会在下一次扫描时生效；其他选项在选中此分组时立即生效。",
                   "Progressive tiles apply to the next scan; other options take effect immediately while this group is selected."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var swatchStrip: some View {
        HStack(spacing: 3) {
            ForEach(Array(effectivePalette.swatches.enumerated()), id: \.offset) { _, color in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(color)
                    .frame(width: 20, height: 13)
                    .overlay {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.4)
                    }
            }
        }
        .help(effectivePalette.detail)
    }

    private var effectivePalette: TreemapPalette {
        display.palette ?? (TreemapPalette(rawValue: globalPalette) ?? .family)
    }

    private var globalPaletteTitle: String {
        (TreemapPalette(rawValue: globalPalette) ?? .family).title
    }

    private var paletteBinding: Binding<TreemapPalette?> {
        Binding(
            get: { display.palette },
            set: { display.palette = $0 }
        )
    }

    private func booleanOverridePicker(
        _ keyPath: WritableKeyPath<ScanRuleDisplaySettings, Bool?>,
        global: Bool
    ) -> some View {
        Picker(L("覆盖方式", "Override"), selection: overrideBinding(keyPath)) {
            Text(global
                 ? L("继承软件设置（当前开启）", "Use app setting (On)")
                 : L("继承软件设置（当前关闭）", "Use app setting (Off)"))
                .tag(0)
            Text(L("开启", "On")).tag(1)
            Text(L("关闭", "Off")).tag(2)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: 230)
    }

    private func overrideBinding(
        _ keyPath: WritableKeyPath<ScanRuleDisplaySettings, Bool?>
    ) -> Binding<Int> {
        Binding(
            get: {
                switch display[keyPath: keyPath] {
                case true: return 1
                case false: return 2
                case nil: return 0
                }
            },
            set: { value in
                switch value {
                case 1: display[keyPath: keyPath] = true
                case 2: display[keyPath: keyPath] = false
                default: display[keyPath: keyPath] = nil
                }
            }
        )
    }
}
