import SwiftUI

@main
struct SpaceVacApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1060, minHeight: 640)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            SidebarCommands()
        }

        Settings {
            SettingsView()
        }
    }
}
