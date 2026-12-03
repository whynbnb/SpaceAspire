import AppKit
import SwiftUI

struct MarkDetailView: View {
    let path: String?
    @ObservedObject var notes: NoteStore
    let onScanHere: (URL) -> Void

    @State private var name: String
    @State private var noteText: String
    @State private var tag: MarkTag
    @State private var isPinned: Bool
    @State private var showSaved = false
    @State private var showCopied = false
    @State private var confirmRemove = false

    init(path: String?, notes: NoteStore, onScanHere: @escaping (URL) -> Void) {
        self.path = path
        self.notes = notes
        self.onScanHere = onScanHere

        let canonical = path.map { PathUtils.canonical($0) }
        let existing = canonical.flatMap { notes.mark(for: $0) }
        _name = State(initialValue: existing?.displayName ?? canonical.map { PathUtils.displayName(for: $0) } ?? "")
        _noteText = State(initialValue: existing?.note ?? "")
        _tag = State(initialValue: existing?.tag ?? .blue)
        _isPinned = State(initialValue: existing?.isPinned ?? false)
    }

    var body: some View {
        Group {
            if let path {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header(path: path)

                        if isDirectory(path) || isMarked(path) {
                            directoryEditor(path: path)
                        } else if exists(path) {
                            fileInfo(path: path)
                        } else {
                            missingInfo(path: path)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(16)
                }
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .confirmationDialog("移除标记？", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("移除", role: .destructive) {
                if let path {
                    notes.remove(path: path)
                    noteText = ""
                    tag = .blue
                    isPinned = false
                    name = PathUtils.displayName(for: path)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("备注会一起删除，磁盘上的文件不受影响。")
        }
    }

    private var placeholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "sidebar.right")
                .font(.system(size: 30, weight: .light))
            Text("选择一个目录")
                .font(.headline)
            Text("点击面积图或侧边栏中的目录，即可添加标记和备注。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 240)
        }
        .foregroundStyle(.secondary)
        .padding(24)
    }

    private func header(path: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: (isDirectory(path) || isMarked(path)) ? "folder.fill" : "doc.fill")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(isDirectory(path) ? Color.accentColor : Color.secondary)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(PathUtils.displayName(for: path))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(PathUtils.abbreviated(path))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func directoryEditor(path: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !exists(path) {
                Label("目录当前不存在（可能已被删除或尚未创建），标记和备注仍会保留。", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("显示名称")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("目录名称", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("标记颜色")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(MarkTag.allCases) { candidate in
                        Button {
                            tag = candidate
                        } label: {
                            Circle()
                                .fill(candidate.color)
                                .frame(width: 20, height: 20)
                                .overlay {
                                    if tag == candidate {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .overlay {
                                    Circle()
                                        .stroke(
                                            tag == candidate ? Color.primary.opacity(0.55) : Color.clear,
                                            lineWidth: 1.5
                                        )
                                        .padding(-3)
                                }
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(candidate.title)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("备注")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                ZStack(alignment: .topLeading) {
                    if noteText.isEmpty {
                        Text("例如：微信聊天记录与缓存，缓存可清理；聊天记录保留。")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $noteText)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .padding(2)
                        .frame(minHeight: 120)
                }
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                )
            }

            HStack(spacing: 8) {
                Button {
                    save(path: path)
                } label: {
                    Label(isMarked(path) ? "保存修改" : "添加标记", systemImage: "bookmark.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)

                if showSaved {
                    Label("已保存", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .transition(.opacity)
                }

                Spacer(minLength: 0)
            }

            if isMarked(path) {
                Toggle("在标记列表中置顶", isOn: $isPinned)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: isPinned) { _, newValue in
                        guard notes.mark(for: path) != nil else { return }
                        notes.setPinned(newValue, for: path)
                    }

                if let mark = notes.mark(for: path) {
                    Text("更新于 \(mark.updatedAt.shortDateTimeString)")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }

            Divider()

            actions(path: path)

            if isMarked(path) {
                Button(role: .destructive) {
                    confirmRemove = true
                } label: {
                    Label("移除标记", systemImage: "bookmark.slash")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func fileInfo(path: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("文件不能添加标记，只能为目录添加标记和备注。", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let size = fileSize(path) {
                Text("文件大小：\(size.fileSizeString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()
            actions(path: path)
        }
    }

    private func missingInfo(path: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("目录当前不存在（可能已被删除或尚未创建）。", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)

            Text("标记会保留，目录重新出现后仍然有效。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()
            actions(path: path)
        }
    }

    private func actions(path: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    revealButton(path)
                    scanButton(path)
                }

                VStack(alignment: .leading, spacing: 8) {
                    revealButton(path)
                    scanButton(path)
                }
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(path, forType: .string)
                showCopied = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    showCopied = false
                }
            } label: {
                Label(showCopied ? "已复制" : "复制路径", systemImage: "doc.on.doc")
            }
            .buttonStyle(.bordered)
        }
    }

    private func revealButton(_ path: String) -> some View {
        Button {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } label: {
            Label("在 Finder 中显示", systemImage: "finder")
        }
        .buttonStyle(.bordered)
    }

    private func scanButton(_ path: String) -> some View {
        Button {
            onScanHere(URL(fileURLWithPath: path, isDirectory: true))
        } label: {
            Label("扫描此目录", systemImage: "scope")
        }
        .buttonStyle(.bordered)
        .disabled(!exists(path))
    }

    private func save(path: String) {
        notes.upsert(
            path: path,
            displayName: name,
            note: noteText,
            tag: tag,
            isPinned: isPinned
        )
        withAnimation(.easeOut(duration: 0.15)) {
            showSaved = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation(.easeOut(duration: 0.2)) {
                showSaved = false
            }
        }
    }

    private func isMarked(_ path: String) -> Bool {
        notes.mark(for: path) != nil
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    private func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func fileSize(_ path: String) -> Int64? {
        guard let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.totalFileAllocatedSizeKey]),
              let size = values.totalFileAllocatedSize else { return nil }
        return Int64(size)
    }
}
