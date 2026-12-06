import Foundation

/// A small user-managed list of frequently used folders. Unlike custom scan
/// groups these have no matching rules or per-item display settings; opening
/// one simply scans it with the app-wide settings.
@MainActor
final class PinnedDirectoryStore: ObservableObject {
    static let shared = PinnedDirectoryStore()

    @Published private(set) var paths: [String]

    private static let key = "pinnedDirectoryPaths"

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
        var seen = Set<String>()
        paths = saved
            .map(PathUtils.canonical)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    func contains(_ path: String) -> Bool {
        paths.contains(PathUtils.canonical(path))
    }

    /// Adds the folder once and keeps the user's insertion order.
    @discardableResult
    func add(_ path: String) -> String? {
        let canonical = PathUtils.canonical(path)
        guard !canonical.isEmpty else { return nil }
        guard !paths.contains(canonical) else { return canonical }
        paths.append(canonical)
        save()
        return canonical
    }

    func remove(_ path: String) {
        let canonical = PathUtils.canonical(path)
        guard let index = paths.firstIndex(of: canonical) else { return }
        paths.remove(at: index)
        save()
    }

    private func save() {
        UserDefaults.standard.set(paths, forKey: Self.key)
    }
}
