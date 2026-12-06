import AppKit
@preconcurrency import Quartz

/// Bridges SwiftUI to the system Quick Look preview panel (the same preview
/// you get from pressing Space in Finder).
@MainActor
final class QuickLookPreviewer: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var urls: [URL] = []

    func preview(_ url: URL) {
        preview([url])
    }

    func preview(_ urls: [URL]) {
        let valid = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !valid.isEmpty else { return }
        self.urls = valid

        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()

        if panel.isVisible {
            panel.currentPreviewItemIndex = 0
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// QLPreviewPanel keeps unowned dataSource/delegate pointers. Clear them
    /// when the owning window goes away so the shared panel cannot message a
    /// deallocated previewer.
    func detach() {
        urls = []
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.dataSource === self {
            panel.dataSource = nil
        }
        if panel.delegate === self {
            panel.delegate = nil
        }
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem {
        MainActor.assumeIsolated { urls[index] as QLPreviewItem }
    }

    // MARK: - QLPreviewPanelDelegate

    nonisolated func previewPanel(_ panel: QLPreviewPanel, handle event: NSEvent) -> Bool {
        false
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel, sourceFrameOnScreenFor item: QLPreviewItem) -> NSRect {
        .zero
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel, transitionImageFor item: QLPreviewItem, contentRect: UnsafeMutablePointer<NSRect>?) -> Any {
        MainActor.assumeIsolated { NSImage() }
    }
}
