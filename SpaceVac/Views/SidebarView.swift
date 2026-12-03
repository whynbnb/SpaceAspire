import AppKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var explorer: ExplorerModel
    @ObservedObject var notes: NoteStore
    let detailPath: String?
    let onScan: (URL) -> Void
    let onSelectPath: (String) -> Void
    let onAddDirectory: () -> Void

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
                            if isCurrentRoot(location) {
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
                if notes.marks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("还没有标记")
                            .font(.callout)
                        Text("在右侧为当前目录添加颜色和备注。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(notes.sortedMarks) { mark in
                        markRow(mark)
                    }
                }
            } header: {
                HStack {
                    Text("标记目录")
                    Spacer()
                    Button(action: onAddDirectory) {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("选择目录并添加标记")
                }
            }
        }
        .listStyle(.sidebar)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func isCurrentRoot(_ location: QuickLocation) -> Bool {
        PathUtils.canonical(explorer.scanRoot.path) == PathUtils.canonical(location.url.path)
    }

    private func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func markRow(_ mark: FolderMark) -> some View {
        let isSelected = detailPath.map(PathUtils.canonical) == mark.path
        let exists = directoryExists(mark.path)

        return HStack(spacing: 8) {
            Circle()
                .fill(mark.tag.color)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(mark.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    if mark.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(.secondary)
                    }
                    if !exists {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(.orange)
                            .help("目录当前不存在")
                    }
                }
                Text(mark.note.isEmpty ? PathUtils.abbreviated(mark.path) : mark.note)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectPath(mark.path)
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
}
