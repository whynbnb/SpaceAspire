import Foundation
import SwiftUI

/// Folders the user marked as ignored. Ignored folders keep their real size
/// label but are drawn with a much smaller area while the display switch is on.
@MainActor
final class IgnoreStore: ObservableObject {
    @Published private(set) var paths: Set<String>

    private static let key = "ignoredFolderPaths"

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
        paths = Set(saved.map(PathUtils.canonical))
    }

    func contains(_ path: String) -> Bool {
        paths.contains(PathUtils.canonical(path))
    }

    func toggle(_ path: String) {
        let canonical = PathUtils.canonical(path)
        guard !canonical.isEmpty else { return }
        if paths.contains(canonical) {
            paths.remove(canonical)
        } else {
            paths.insert(canonical)
        }
        UserDefaults.standard.set(paths.sorted(), forKey: Self.key)
    }
}
