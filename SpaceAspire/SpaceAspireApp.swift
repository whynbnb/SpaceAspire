import AppKit
import SwiftUI

@main
struct SpaceAspireApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        UserDefaults.standard.register(defaults: [
            AppSettings.languageKey: AppLanguage.system.rawValue,
            AppSettings.themeKey: AppTheme.system.rawValue,
            AppSettings.recursiveDisplayKey: true,
            AppSettings.ignoredDisplayKey: true,
            AppSettings.paletteKey: TreemapPalette.family.rawValue
        ])

        Task.detached(priority: .utility) {
            ScanCache.prune()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1060, minHeight: 640)
                .appTheme()
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            SidebarCommands()
            AboutCommands()
        }

        Window("SpaceAspire", id: AboutWindow.id) {
            AboutView()
                .appTheme()
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Settings {
            SettingsView()
                .appTheme()
        }
        .defaultSize(width: 760, height: 560)
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        ScanCache.flushPendingWrites()
        return .terminateNow
    }
}
