import AppKit
import Quartz

/// Bridges SwiftUI to the system Quick Look preview panel (the same preview
/// you get from pressing Space in Finder).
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

    // MARK: - QLPreviewPanelDataSource

    func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem {
        urls[index] as QLPreviewItem
    }

    // MARK: - QLPreviewPanelDelegate

    func previewPanel(_ panel: QLPreviewPanel, handle event: NSEvent) -> Bool {
        false
    }

    func previewPanel(_ panel: QLPreviewPanel, sourceFrameOnScreenFor item: QLPreviewItem) -> NSRect {
        .zero
    }

    func previewPanel(_ panel: QLPreviewPanel, transitionImageFor item: QLPreviewItem, contentRect: UnsafeMutablePointer<NSRect>?) -> Any {
        NSImage()
    }
}
