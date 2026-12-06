import Foundation

enum PathUtils {
    static func canonical(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        // Most callers pass already-normalized absolute paths from scan
        // results. Avoid creating a URL for those; fall back to URL
        // standardization when the path contains dot components, repeated
        // separators, a trailing slash, or percent escapes.
        if path == "/" { return path }
        if path.hasPrefix("/"),
           !path.hasSuffix("/"),
           !path.hasSuffix("/."),
           !path.hasSuffix("/.."),
           !path.contains("//"),
           !path.contains("/./"),
           !path.contains("/../"),
           !path.contains("%") {
            return path
        }

        var normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        if normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    static func abbreviated(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        return (path as NSString).abbreviatingWithTildeInPath
    }

    static func displayName(for path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let localized = FileManager.default.displayName(atPath: path)
        return localized.isEmpty ? url.lastPathComponent : localized
    }
}
