import Foundation

enum PathUtils {
    static func canonical(_ path: String) -> String {
        guard !path.isEmpty else { return path }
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
