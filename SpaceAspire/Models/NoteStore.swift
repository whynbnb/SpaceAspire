import Foundation

@MainActor
final class NoteStore: ObservableObject {
    @Published private(set) var marks: [FolderMark] = []

    let storeURL: URL
    private var saveTask: Task<Void, Never>?
    private var marksByPath: [String: FolderMark] = [:]
    private var pathIndex: [(path: String, mark: FolderMark)] = []

    init() {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support", isDirectory: true)

        let directory = support.appendingPathComponent("SpaceAspire", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.storeURL = directory.appendingPathComponent("marks.json")
        load()
    }

    var sortedMarks: [FolderMark] {
        marks.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    func mark(for path: String) -> FolderMark? {
        if let direct = marksByPath[path] { return direct }
        return marksByPath[PathUtils.canonical(path)]
    }

    /// Most recently updated mark inside this directory, at any depth. Used
    /// to hint that a folder contains marked items even when the folder itself
    /// is not marked. The sorted path index makes this a binary search instead
    /// of a full scan for every visible tile.
    func descendantMark(for path: String) -> FolderMark? {
        var best: FolderMark?
        for entry in descendantEntries(for: path) {
            if best == nil || entry.mark.updatedAt > best!.updatedAt {
                best = entry.mark
            }
        }
        return best
    }

    func descendantMarkCount(for path: String) -> Int {
        descendantEntries(for: path).count
    }

    private func descendantEntries(for path: String) -> ArraySlice<(path: String, mark: FolderMark)> {
        let prefix = descendantPrefix(for: path)
        var low = 0
        var high = pathIndex.count
        while low < high {
            let mid = (low + high) / 2
            if pathIndex[mid].path < prefix {
                low = mid + 1
            } else {
                high = mid
            }
        }
        var end = low
        while end < pathIndex.count, pathIndex[end].path.hasPrefix(prefix) {
            end += 1
        }
        return pathIndex[low..<end]
    }

    private func descendantPrefix(for path: String) -> String {
        let base = PathUtils.canonical(path)
        return base == "/" ? "/" : base + "/"
    }

    private func rebuildIndex() {
        var byPath: [String: FolderMark] = [:]
        byPath.reserveCapacity(marks.count)
        for mark in marks { byPath[mark.path] = mark }
        marksByPath = byPath
        pathIndex = marks
            .map { (path: $0.path, mark: $0) }
            .sorted { $0.path < $1.path }
    }

    @discardableResult
    func upsert(
        path: String,
        displayName: String,
        note: String,
        tag: MarkTag,
        isPinned: Bool = false
    ) -> FolderMark {
        let key = PathUtils.canonical(path)
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? PathUtils.displayName(for: key) : trimmedName
        let now = Date()

        if let index = marks.firstIndex(where: { $0.path == key }) {
            marks[index].displayName = finalName
            marks[index].note = note
            marks[index].tag = tag
            marks[index].isPinned = isPinned
            marks[index].updatedAt = now
            rebuildIndex()
            scheduleSave()
            return marks[index]
        }

        let mark = FolderMark(
            path: key,
            displayName: finalName,
            note: note,
            tag: tag,
            isPinned: isPinned,
            createdAt: now,
            updatedAt: now
        )
        marks.append(mark)
        rebuildIndex()
        scheduleSave()
        return mark
    }

    func setPinned(_ pinned: Bool, for path: String) {
        let key = PathUtils.canonical(path)
        guard let index = marks.firstIndex(where: { $0.path == key }) else { return }
        marks[index].isPinned = pinned
        marks[index].updatedAt = Date()
        rebuildIndex()
        scheduleSave()
    }

    func remove(path: String) {
        let key = PathUtils.canonical(path)
        marks.removeAll { $0.path == key }
        rebuildIndex()
        scheduleSave()
    }

    func remove(_ mark: FolderMark) {
        marks.removeAll { $0.id == mark.id }
        rebuildIndex()
        scheduleSave()
    }

    private func load() {
        guard let data = try? Data(contentsOf: storeURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        marks = (try? decoder.decode([FolderMark].self, from: data)) ?? []
        rebuildIndex()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveNow() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(marks) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }
}
