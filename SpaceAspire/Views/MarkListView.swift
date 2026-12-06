import AppKit
import SwiftUI

/// Standalone window listing every mark. Replaces the old sidebar section so
/// the sidebar only contains scan locations and quick app-data folders.
struct MarkListView: View {
    @ObservedObject var notes: NoteStore
    let onSelect: (String) -> Void
    let onAdd: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    private var filtered: [FolderMark] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return notes.sortedMarks }
        return notes.sortedMarks.filter { mark in
            mark.displayName.localizedCaseInsensitiveContains(needle)
                || mark.note.localizedCaseInsensitiveContains(needle)
                || mark.path.localizedCaseInsensitiveContains(needle)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField(L("搜索标记、备注或路径", "Search marks, notes, or paths"), text: $query)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        dismiss()
                        onAdd()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help(L("添加标记", "Add mark"))
                }
                .padding(12)

                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 28, weight: .light))
                        Text(query.isEmpty
                             ? L("还没有标记", "No marks yet")
                             : L("没有匹配的标记", "No matching marks"))
                            .font(.headline)
                        Text(query.isEmpty
                             ? L("在右侧详情栏为文件或文件夹添加标记、颜色和备注。",
                                 "Add marks, colors, and notes to a file or folder in the inspector.")
                             : L("换个关键词再试一次。", "Try a different keyword."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(.secondary)
                } else {
                    List(filtered) { mark in
                        markRow(mark)
                    }
                    .listStyle(.inset)
                }
            }
            .navigationTitle(L("标记", "Marks"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成", "Done")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        dismiss()
                        onAdd()
                    } label: {
                        Label(L("添加标记", "Add Mark"), systemImage: "plus")
                    }
                    .help(L("选择文件或文件夹添加标记", "Choose a file or folder to mark"))
                }
            }
        }
        .frame(minWidth: 560, minHeight: 440)
    }

    private func markRow(_ mark: FolderMark) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(mark.tag.color)
                .frame(width: 10, height: 10)
                .overlay {
                    Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.6)
                }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(mark.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if mark.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.secondary)
                    }
                    if !exists(mark.path) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                            .help(L("路径当前不存在", "Path no longer exists"))
                    }
                }
                Text(mark.note.isEmpty ? PathUtils.abbreviated(mark.path) : mark.note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(mark.updatedAt.shortDateTimeString)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect(mark.path)
            dismiss()
        }
        .contextMenu {
            Button(L("在 Finder 中显示", "Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: mark.path)])
            }
            Button(L("复制路径", "Copy Path")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(mark.path, forType: .string)
            }
            Divider()
            Button(L("移除标记", "Remove Mark"), role: .destructive) {
                notes.remove(mark)
            }
        }
        .help(PathUtils.abbreviated(mark.path))
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}
