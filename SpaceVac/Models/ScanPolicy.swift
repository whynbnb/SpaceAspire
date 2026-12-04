import Foundation

enum ScanPolicyKeys {
    static let skipProtected = "skipProtectedPaths"
    static let skipSensitive = "skipSensitivePaths"
    static let customExclusions = "customExcludedPaths"
}

extension Notification.Name {
    static let spaceVacRescanRequested = Notification.Name("SpaceVacRescanRequested")
}

struct ScanPolicy: Sendable {
    let excludedPaths: Set<String>

    init(excludedPaths: Set<String>) {
        self.excludedPaths = excludedPaths
    }

    /// Checks a path against the exclusions, including the common macOS
    /// `/tmp` → `/private/tmp` and `/var` → `/private/var` symlink forms.
    func contains(_ url: URL) -> Bool {
        let path = url.path
        if excludedPaths.contains(path) { return true }

        let aliases: [(String, String)] = [
            ("/private/tmp/", "/tmp/"),
            ("/tmp/", "/private/tmp/"),
            ("/private/var/", "/var/"),
            ("/var/", "/private/var/")
        ]
        for (prefix, replacement) in aliases {
            if path.hasPrefix(prefix) {
                let alternate = replacement + String(path.dropFirst(prefix.count))
                if excludedPaths.contains(alternate) { return true }
            }
        }
        return false
    }

    /// Policy for one temporary scan that ignores the "skip sensitive paths"
    /// setting without changing it permanently.
    func includingSensitive() -> ScanPolicy {
        var paths = excludedPaths
        paths.subtract(Self.sensitivePaths)
        return ScanPolicy(excludedPaths: paths)
    }

    /// Always skipped to avoid duplicates or filesystem loops.
    static let alwaysExcluded: Set<String> = [
        "/System/Volumes",
        "/Volumes",
        "/dev",
        "/private/var/vm",
        "/.Spotlight-V100",
        "/.fseventsd",
        "/.DocumentRevisions-V100"
    ]

    /// System/private directories that usually require Full Disk Access.
    static let sensitivePaths: Set<String> = [
        "/System",
        "/private",
        "/Library",
        "/usr",
        "/bin",
        "/sbin",
        "/opt",
        "/cores",
        "/tmp"
    ]

    static func protectedPaths() -> Set<String> {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let relative = [
            // Standard TCC-protected folders on macOS.
            "Desktop",
            "Documents",
            "Downloads",
            "Library/Mobile Documents",
            // Apple Music / iTunes media libraries.
            "Music",
            "Music/iTunes",
            "Library/Music",
            "Library/Containers/com.apple.Music",
            "Library/Containers/com.apple.iTunes",
            "Library/Group Containers/com.apple.iTunes",
            "Library/Group Containers/com.apple.Music",
            "Library/Application Support/com.apple.musiclibrary",
            "Library/Application Support/com.apple.Music",
            "Library/Application Support/com.apple.iTunes",
            // Photos library and its helpers.
            "Pictures",
            "Library/Containers/com.apple.Photos",
            "Library/Containers/com.apple.photolibraryd",
            "Library/Group Containers/com.apple.Photos",
            "Library/Photos"
        ]
        return Set(relative.map { home.appendingPathComponent($0, isDirectory: true).path })
    }

    static var current: ScanPolicy {
        let defaults = UserDefaults.standard
        let skipProtected = defaults.object(forKey: ScanPolicyKeys.skipProtected) as? Bool ?? true
        let skipSensitive = defaults.object(forKey: ScanPolicyKeys.skipSensitive) as? Bool ?? true

        let custom = defaults.string(forKey: ScanPolicyKeys.customExclusions)?
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            ?? []

        var excluded = alwaysExcluded
        if skipProtected {
            excluded.formUnion(protectedPaths())
        }
        if skipSensitive {
            excluded.formUnion(sensitivePaths)
        }
        for path in custom {
            excluded.insert(PathUtils.canonical(path))
        }

        return ScanPolicy(excludedPaths: excluded)
    }
}
