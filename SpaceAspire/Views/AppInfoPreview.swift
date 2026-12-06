import AppKit
import SwiftUI

/// Lightweight, read-only preview for app bundles. System Quick Look exposes
/// editing/opening actions for .app packages, which makes macOS treat the
/// preview as an attempt to modify the app and raise a privacy alert. This
/// view only reads metadata and icons, so it never triggers that.
struct AppInfoPreview: View {
    let url: URL
    let onClose: () -> Void

    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue
    @State private var appName = ""
    @State private var icon: NSImage?
    @State private var version: String?
    @State private var bundleID: String?

    private var infoRows: [(String, String)] {
        var rows: [(String, String)] = []
        if let version {
            rows.append((L("版本", "Version"), version))
        }
        if let bundleID {
            rows.append(("Bundle ID", bundleID))
        }
        rows.append((L("路径", "Path"), url.path))
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 96, height: 96)
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                        .frame(width: 96, height: 96)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(appName.isEmpty ? url.lastPathComponent : appName)
                        .font(.system(size: 20, weight: .semibold))
                    Text(L("应用程序", "Application"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            ForEach(infoRows, id: \.0) { key, value in
                HStack(alignment: .top, spacing: 12) {
                    Text(key)
                        .frame(width: 72, alignment: .trailing)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12))
            }

            HStack {
                Spacer()
                Button(L("关闭", "Close")) { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onAppear { load() }
    }

    @MainActor
    private func load() {
        let path = url.path
        appName = FileManager.default.displayName(atPath: path)
        icon = NSWorkspace.shared.icon(forFile: path)

        if let bundle = Bundle(url: url) {
            version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            bundleID = bundle.object(forInfoDictionaryKey: "CFBundleIdentifier") as? String
        } else {
            version = nil
            bundleID = nil
        }
    }
}
