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
                    TextField("搜索标记、备注或路径", text: $query)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        dismiss()
                        onAdd()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("添加标记")
                }
                .padding(12)

                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 28, weight: .light))
                        Text(query.isEmpty ? "还没有标记" : "没有匹配的标记")
                            .font(.headline)
                        Text(query.isEmpty
                             ? "在右侧详情栏为文件或文件夹添加标记、颜色和备注。"
                             : "换个关键词再试一次。")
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
            .navigationTitle("标记")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        dismiss()
                        onAdd()
                    } label: {
                        Label("添加标记", systemImage: "plus")
                    }
                    .help("选择文件或文件夹添加标记")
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
                            .help("路径当前不存在")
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
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: mark.path)])
            }
            Button("复制路径") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(mark.path, forType: .string)
            }
            Divider()
            Button("移除标记", role: .destructive) {
                notes.remove(mark)
            }
        }
        .help(PathUtils.abbreviated(mark.path))
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}
