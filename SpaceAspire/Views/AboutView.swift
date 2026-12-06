import AppKit
import SwiftUI

enum AboutWindow {
    static let id = "about"
}

struct AboutView: View {
    @AppStorage(AppSettings.languageKey) private var appLanguage = AppLanguage.system.rawValue

    private let repositoryURL = URL(string: "https://github.com/whynbnb/SpaceAspire")!
    private let licenseURL = URL(string: "https://github.com/whynbnb/SpaceAspire/blob/main/LICENSE")!

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)

            VStack(spacing: 4) {
                Text("SpaceAspire")
                    .font(.system(size: 27, weight: .bold))
                Text("v\(version)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Text(L("原生 macOS 磁盘空间可视化工具", "A native macOS disk space visualizer"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Divider()
                .padding(.horizontal, 36)

            VStack(spacing: 8) {
                Link(destination: repositoryURL) {
                    Label("github.com/whynbnb/SpaceAspire", systemImage: "link")
                        .font(.system(size: 11))
                }
                .help(L("在浏览器中打开 GitHub 仓库", "Open the GitHub repository in your browser"))

                HStack(spacing: 5) {
                    Image(systemName: "checkmark.seal")
                    Text("MIT License")
                    Text("·")
                    Link(L("查看许可证", "View License"), destination: licenseURL)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            Text(L("Copyright © 2026 0x574859 · 开源项目",
                   "Copyright © 2026 0x574859 · Open source"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .padding(.horizontal, 30)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .frame(width: 400)
    }
}

struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(L("关于 SpaceAspire", "About SpaceAspire")) {
                openWindow(id: AboutWindow.id)
            }
        }
    }
}
