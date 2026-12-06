import Foundation

struct QuickLocation: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let url: URL
}

extension QuickLocation {
    static var homeDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
    }

    static var scanRoots: [QuickLocation] {
        let home = homeDirectory
        return [
            QuickLocation(
                id: "home",
                title: L("主目录", "Home"),
                systemImage: "house",
                url: home
            ),
            QuickLocation(
                id: "applications",
                title: L("应用程序", "Applications"),
                systemImage: "square.grid.2x2",
                url: URL(fileURLWithPath: "/Applications", isDirectory: true)
            ),
            QuickLocation(
                id: "library",
                title: L("用户资源库", "User Library"),
                systemImage: "books.vertical",
                url: home.appendingPathComponent("Library", isDirectory: true)
            ),
            QuickLocation(
                id: "root",
                title: L("整个磁盘", "Entire Disk"),
                systemImage: "internaldrive",
                url: URL(fileURLWithPath: "/", isDirectory: true)
            )
        ]
    }

    static var appData: [QuickLocation] {
        let home = homeDirectory
        let library = home.appendingPathComponent("Library", isDirectory: true)
        return [
            QuickLocation(
                id: "app-support",
                title: "Application Support",
                systemImage: "shippingbox",
                url: library.appendingPathComponent("Application Support", isDirectory: true)
            ),
            QuickLocation(
                id: "containers",
                title: "Containers",
                systemImage: "cube",
                url: library.appendingPathComponent("Containers", isDirectory: true)
            ),
            QuickLocation(
                id: "group-containers",
                title: "Group Containers",
                systemImage: "cube.fill",
                url: library.appendingPathComponent("Group Containers", isDirectory: true)
            ),
            QuickLocation(
                id: "caches",
                title: "Caches",
                systemImage: "archivebox",
                url: library.appendingPathComponent("Caches", isDirectory: true)
            ),
            QuickLocation(
                id: "preferences",
                title: "Preferences",
                systemImage: "gearshape",
                url: library.appendingPathComponent("Preferences", isDirectory: true)
            ),
            QuickLocation(
                id: "saved-state",
                title: "Saved Application State",
                systemImage: "clock.arrow.circlepath",
                url: library.appendingPathComponent("Saved Application State", isDirectory: true)
            ),
            QuickLocation(
                id: "logs",
                title: "Logs",
                systemImage: "doc.text",
                url: library.appendingPathComponent("Logs", isDirectory: true)
            )
        ]
    }
}
