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

    private var appName: String {
        FileManager.default.displayName(atPath: url.path)
    }

    private var icon: NSImage {
        NSWorkspace.shared.icon(forFile: url.path)
    }

    private var info: [(String, String)] {
        var result: [(String, String)] = []
        if let bundle = Bundle(url: url) {
            if let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                result.append((L("版本", "Version"), version))
            }
            if let identifier = bundle.object(forInfoDictionaryKey: "CFBundleIdentifier") as? String {
                result.append(("Bundle ID", identifier))
            }
        }
        result.append((L("路径", "Path"), url.path))
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: 6) {
                    Text(appName)
                        .font(.system(size: 20, weight: .semibold))
                    Text(L("应用程序", "Application"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            ForEach(info, id: \.0) { key, value in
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
    }
}
