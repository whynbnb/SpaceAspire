import AppKit
import SwiftUI

struct MarkDetailView: View {
    let path: String?
    let node: DiskNode?
    let scanRootPath: String
    @ObservedObject var notes: NoteStore
    @ObservedObject var pinnedDirectories: PinnedDirectoryStore
    let onScanHere: (URL) -> Void
    let onEnter: (String) -> Void
    let onGoToRoot: () -> Void
    let onDeleted: (String) -> Void

    @State private var name: String
    @State private var noteText: String
    @State private var tag: MarkTag
    @State private var isPinned: Bool
    @State private var info: PathInfo
    @State private var showSaved = false
    @State private var showCopied = false
    @State private var confirmRemove = false
    @State private var confirmDelete = false
    @State private var confirmPermanentDelete = false
    @State private var deleteError: String?
    @State private var isMarkEditorExpanded = false
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue
    @AppStorage(AppSettings.confirmTrashKey) private var confirmTrash = true

    private struct PathInfo {
        let exists: Bool
        let isDirectory: Bool
        let fileSize: Int64?
        let creationDate: Date?
        let modificationDate: Date?
        let displayName: String

        init(path: String?) {
            guard let path, !path.isEmpty else {
                self.exists = false
                self.isDirectory = false
                self.fileSize = nil
                self.creationDate = nil
                self.modificationDate = nil
                self.displayName = ""
                return
            }

            var directory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path, isDirectory: &directory)
            self.exists = exists
            self.isDirectory = exists && directory.boolValue
            self.displayName = FinderNames.displayName(for: path,
                                                      fallback: PathUtils.displayName(for: path))

            let values = exists
                ? try? URL(fileURLWithPath: path).resourceValues(forKeys: [
                    .creationDateKey, .contentModificationDateKey, .totalFileAllocatedSizeKey
                ])
                : nil
            self.creationDate = values?.creationDate
            self.modificationDate = values?.contentModificationDate
            if exists, !directory.boolValue, let size = values?.totalFileAllocatedSize {
                self.fileSize = Int64(size)
            } else {
                self.fileSize = nil
            }
        }
    }

    init(path: String?, node: DiskNode?, scanRootPath: String, notes: NoteStore,
         pinnedDirectories: PinnedDirectoryStore,
         onScanHere: @escaping (URL) -> Void,
         onEnter: @escaping (String) -> Void,
         onGoToRoot: @escaping () -> Void,
         onDeleted: @escaping (String) -> Void) {
        self.path = path
        self.node = node
        self.scanRootPath = scanRootPath
        self.notes = notes
        self.pinnedDirectories = pinnedDirectories
        self.onScanHere = onScanHere
        self.onEnter = onEnter
        self.onGoToRoot = onGoToRoot
        self.onDeleted = onDeleted

        let canonical = path.map { PathUtils.canonical($0) }
        let existing = canonical.flatMap { notes.mark(for: $0) }
        _name = State(initialValue: existing?.displayName ?? canonical.map {
            FinderNames.displayName(for: $0, fallback: PathUtils.displayName(for: $0))
        } ?? "")
        _noteText = State(initialValue: existing?.note ?? "")
        _tag = State(initialValue: existing?.tag ?? .blue)
        _isPinned = State(initialValue: existing?.isPinned ?? false)
        _info = State(initialValue: PathInfo(path: canonical))
    }

    var body: some View {
        Group {
            if let path {
                if #available(macOS 26, *) {
                    details(for: path)
                        .scrollEdgeEffectHidden(true, for: .top)
                } else {
                    details(for: path)
                }
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Color(nsColor: .windowBackgroundColor)
        }
        .confirmationDialog(L("移除标记？", "Remove Mark?"), isPresented: $confirmRemove, titleVisibility: .visible) {
            Button(L("移除", "Remove"), role: .destructive) {
                if let path {
                    notes.remove(path: path)
                    noteText = ""
                    tag = .blue
                    isPinned = false
                    name = info.displayName
                }
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("备注会一起删除，磁盘上的文件不受影响。",
                   "The note will also be deleted. Files on disk are not affected."))
        }
        .confirmationDialog(L("移到废纸篓？", "Move to Trash?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("移到废纸篓", "Move to Trash"), role: .destructive) {
                if let path {
                    delete(path: path)
                }
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("该项目会被移到废纸篓，随后重新扫描当前目录。",
                   "The item will be moved to the Trash and the current folder rescanned."))
        }
        .confirmationDialog(L("永久删除？", "Delete Permanently?"), isPresented: $confirmPermanentDelete, titleVisibility: .visible) {
            Button(L("永久删除", "Delete Permanently"), role: .destructive) {
                if let path {
                    deletePermanently(path: path)
                }
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("此操作不可撤销，不会移到废纸篓。删除后无法恢复。",
                   "This cannot be undone. The item will not be moved to the Trash and cannot be recovered."))
        }
        .alert(L("无法删除", "Unable to Delete"),
               isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
               )) {
            Button(L("好", "OK")) { deleteError = nil }
        } message: {
            Text(deleteError ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if let path {
                info = PathInfo(path: path)
            }
        }
    }

    private func details(for path: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(path: path)

                if info.exists {
                    metadata
                }

                if info.exists || isMarked(path) {
                    markSection(path: path)

                    Divider()

                    actions(path: path)
                } else {
                    missingInfo(path: path)
                }
            }
            .padding(16)
        }
    }

    /// Creation and modification dates come from the filesystem so the
    /// inspector matches Finder instead of only showing scan sizes.
    private var metadata: some View {
        VStack(alignment: .leading, spacing: 6) {
            metadataRow(L("创建时间", "Created"), value: info.creationDate?.shortDateTimeString)
            metadataRow(L("更新时间", "Modified"), value: info.modificationDate?.shortDateTimeString)
            if !info.isDirectory, let size = info.fileSize {
                metadataRow(L("文件大小", "File size"), value: size.fileSizeString)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private func metadataRow(_ label: String, value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            Text(value ?? "—")
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.system(size: 10))
    }

    private var placeholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "sidebar.right")
                .font(.system(size: 30, weight: .light))
            Text(L("选择一个目录", "Select a Folder"))
                .font(.headline)
            Text(L("单击面积图中的文件或文件夹，即可查看信息、添加标记和备注。双击可进入文件夹。",
                   "Click a file or folder in the treemap to view details and add marks or notes. Double-click to open folders."))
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
            Image(systemName: info.isDirectory ? "folder.fill" : "doc.fill")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(info.isDirectory ? Color.accentColor : Color.secondary)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(info.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(PathUtils.abbreviated(path))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                if info.exists, let node {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(node.size.fileSizeString, systemImage: "internaldrive")
                        if info.isDirectory {
                            Text(L("\(node.visibleChildCount) 项 · \(node.fileCount) 个文件",
                                   "\(node.visibleChildCount) items · \(node.fileCount) files"))
                        }
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 0)
        }
    }

    /// Collapsed by default so labeling tools do not take over the inspector.
    /// The summary keeps the current mark name and color visible.
    private func markSection(path: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(AppSettings.animationsEnabled
                              ? .easeInOut(duration: 0.16) : nil) {
                    isMarkEditorExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bookmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(L("标记与备注", "Mark & Note"))
                        .font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 8)
                    if let mark = notes.mark(for: path) {
                        Circle()
                            .fill(mark.tag.color)
                            .frame(width: 8, height: 8)
                        Text(mark.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if !mark.note.isEmpty {
                            Image(systemName: "note.text")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(L("未标记", "Not marked"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: isMarkEditorExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isMarkEditorExpanded {
                markEditor(path: path)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func markEditor(path: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !info.exists {
                Label(L("路径当前不存在（可能已被删除或尚未创建），标记和备注仍会保留。",
                        "This path no longer exists (it may have been deleted or not created yet). The mark and note will be kept."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(L("显示名称", "Display name"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(L("目录名称", "Folder name"), text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L("标记颜色", "Mark color"))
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
                Text(L("备注", "Note"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                ZStack(alignment: .topLeading) {
                    if noteText.isEmpty {
                        Text(L("例如：微信聊天记录与缓存，缓存可清理；聊天记录保留。",
                               "For example: WeChat chats and caches; caches can be cleared, chats kept."))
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
                    Label(isMarked(path) ? L("保存修改", "Save Changes") : L("添加标记", "Add Mark"),
                          systemImage: "bookmark.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)

                if showSaved {
                    Label(L("已保存", "Saved"), systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .transition(.opacity)
                }

                Spacer(minLength: 0)
            }

            if isMarked(path) {
                Toggle(L("在标记列表中置顶", "Pin in mark list"), isOn: $isPinned)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: isPinned) { _, newValue in
                        guard notes.mark(for: path) != nil else { return }
                        notes.setPinned(newValue, for: path)
                    }

                if let mark = notes.mark(for: path) {
                    Text(L("更新于 \(mark.updatedAt.shortDateTimeString)",
                           "Updated \(mark.updatedAt.shortDateTimeString)"))
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }

            if isMarked(path) {
                Divider()

                Button(role: .destructive) {
                    confirmRemove = true
                } label: {
                    Label(L("移除标记", "Remove Mark"), systemImage: "bookmark.slash")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func missingInfo(path: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L("目录当前不存在（可能已被删除或尚未创建）。",
                    "This folder no longer exists (it may have been deleted or not created yet)."),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)

            Text(L("标记会保留，路径重新出现后仍然有效。",
                   "The mark is kept and will work again if the path reappears."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()
            actions(path: path)
        }
    }

    private var isScanRoot: Bool {
        guard let path else { return true }
        return PathUtils.canonical(path) == PathUtils.canonical(scanRootPath)
    }

    private func actions(path: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if info.isDirectory || !isScanRoot {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        enterButton(path)
                        rootButton
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        enterButton(path)
                        rootButton
                    }
                }
            }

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

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    pinButton(path)
                    copyButton(path)
                }

                VStack(alignment: .leading, spacing: 8) {
                    pinButton(path)
                    copyButton(path)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    deleteButton(path)
                    permanentDeleteButton(path)
                }

                VStack(alignment: .leading, spacing: 8) {
                    deleteButton(path)
                    permanentDeleteButton(path)
                }
            }
        }
    }

    @ViewBuilder
    private func enterButton(_ path: String) -> some View {
        if info.isDirectory, info.exists {
            Button {
                onEnter(path)
            } label: {
                Label(L("进入", "Open"), systemImage: "arrow.right.circle")
            }
            .buttonStyle(.bordered)
            .help(L("进入文件夹", "Open folder"))
        }
    }

    @ViewBuilder
    private var rootButton: some View {
        if !isScanRoot {
            Button {
                onGoToRoot()
            } label: {
                Label(L("根目录", "Root"), systemImage: "arrow.up.to.line")
            }
            .buttonStyle(.bordered)
            .help(L("回到扫描根目录", "Go to the scan root"))
        }
    }

    @ViewBuilder
    private func pinButton(_ path: String) -> some View {
        if info.isDirectory {
            let pinned = pinnedDirectories.contains(path)
            Button {
                if pinned {
                    pinnedDirectories.remove(path)
                } else {
                    pinnedDirectories.add(path)
                }
            } label: {
                Label(pinned ? L("取消固定", "Unpin") : L("固定", "Pin"),
                      systemImage: pinned ? "pin.slash" : "pin")
            }
            .buttonStyle(.bordered)
            .disabled(!info.exists)
            .help(pinned
                  ? L("从侧边栏取消固定", "Unpin from the sidebar")
                  : L("固定到侧边栏", "Pin to the sidebar"))
        }
    }

    @ViewBuilder
    private func deleteButton(_ path: String) -> some View {
        if info.exists {
            Button(role: .destructive) {
                if confirmTrash {
                    confirmDelete = true
                } else {
                    delete(path: path)
                }
            } label: {
                Label(confirmTrash ? L("废纸篓…", "Trash…") : L("废纸篓", "Trash"),
                      systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .help(L("移到废纸篓", "Move to the Trash"))
        }
    }

    @ViewBuilder
    private func permanentDeleteButton(_ path: String) -> some View {
        if info.exists {
            Button(role: .destructive) {
                confirmPermanentDelete = true
            } label: {
                Label(L("永久删除…", "Delete…"), systemImage: "trash.slash")
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .help(L("永久删除，不经过废纸篓", "Delete permanently without using the Trash"))
        }
    }

    private func copyButton(_ path: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
            showCopied = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                showCopied = false
            }
        } label: {
            Label(showCopied ? L("已复制", "Copied") : L("复制", "Copy"),
                  systemImage: "doc.on.doc")
        }
        .buttonStyle(.bordered)
        .help(L("复制路径", "Copy path"))
    }

    private func revealButton(_ path: String) -> some View {
        Button {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } label: {
            Label(L("显示", "Reveal"), systemImage: "finder")
        }
        .buttonStyle(.bordered)
        .help(L("在 Finder 中显示", "Show in Finder"))
    }

    @ViewBuilder
    private func scanButton(_ path: String) -> some View {
        if info.isDirectory {
            Button {
                onScanHere(URL(fileURLWithPath: path, isDirectory: true))
            } label: {
                Label(L("扫描", "Scan"), systemImage: "scope")
            }
            .buttonStyle(.bordered)
            .disabled(!info.exists)
            .help(L("以该目录重新扫描", "Rescan from this folder"))
        }
    }

    private func delete(path: String) {
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path),
                                              resultingItemURL: nil)
            info = PathInfo(path: path)
            onDeleted(path)
        } catch {
            deleteError = error.localizedDescription
        }
    }

    private func deletePermanently(path: String) {
        do {
            try FileManager.default.removeItem(at: URL(fileURLWithPath: path))
            info = PathInfo(path: path)
            onDeleted(path)
        } catch {
            deleteError = error.localizedDescription
        }
    }

    private func save(path: String) {
        notes.upsert(
            path: path,
            displayName: name,
            note: noteText,
            tag: tag,
            isPinned: isPinned
        )
        withAnimation(AppSettings.animationsEnabled
                      ? .easeOut(duration: 0.15) : nil) {
            showSaved = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation(AppSettings.animationsEnabled
                          ? .easeOut(duration: 0.2) : nil) {
                showSaved = false
            }
        }
    }

    private func isMarked(_ path: String) -> Bool {
        notes.mark(for: path) != nil
    }
}
