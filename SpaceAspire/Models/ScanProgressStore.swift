import Foundation

/// High-frequency scanning counters live outside `ExplorerModel` so progress
/// updates only invalidate the status bar instead of the whole window.
@MainActor
final class ScanProgressStore: ObservableObject {
    @Published private(set) var files = 0
    @Published private(set) var bytes: Int64 = 0

    func reset() {
        guard files != 0 || bytes != 0 else { return }
        files = 0
        bytes = 0
    }

    func apply(_ progress: ScanProgress) {
        guard progress.files > files else { return }
        files = progress.files
        bytes = progress.bytes
    }
}
