import Foundation

/// Finder localizes a handful of standard folders (for example “Downloads”
/// becomes “下载” in Chinese) even though Foundation only exposes the on-disk
/// name. Map the canonical locations so the sidebar and treemap match Finder.
enum FinderNames {
    static func localizedName(for path: String) -> String? {
        let canonical = PathUtils.canonical(path)
        let home = PathUtils.canonical(
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        )

        switch canonical {
        case home: return L("主目录", "Home")
        case home + "/Desktop": return L("桌面", "Desktop")
        case home + "/Documents": return L("文稿", "Documents")
        case home + "/Downloads": return L("下载", "Downloads")
        case home + "/Library": return L("资源库", "Library")
        case home + "/Movies": return L("影片", "Movies")
        case home + "/Music": return L("音乐", "Music")
        case home + "/Pictures": return L("图片", "Pictures")
        case home + "/Public": return L("公共", "Public")
        case home + "/Applications": return L("应用程序", "Applications")
        case "/Applications": return L("应用程序", "Applications")
        case "/Applications/Utilities": return L("实用工具", "Utilities")
        case "/Library": return L("资源库", "Library")
        case "/System": return L("系统", "System")
        case "/Users": return L("用户", "Users")
        case "/Users/Shared": return L("共享", "Shared")
        default: return nil
        }
    }

    static func displayName(for path: String, fallback: String) -> String {
        localizedName(for: path) ?? fallback
    }

    /// Cheap gate for views that already have the leaf name and only need to
    /// rebuild the full path for the few standard folder names.
    static func needsPathLookup(_ name: String) -> Bool {
        standardNames.contains(name)
    }

    private static let standardNames: Set<String> = [
        "Desktop", "Documents", "Downloads", "Library", "Movies", "Music",
        "Pictures", "Public", "Applications", "Utilities", "System", "Users",
        "Shared"
    ]
}
