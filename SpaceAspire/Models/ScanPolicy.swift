import Foundation

enum ScanPolicyKeys {
    static let skipProtected = "skipProtectedPaths"
    static let skipSensitive = "skipSensitivePaths"
    static let customExclusions = "customExcludedPaths"
}

extension Notification.Name {
    static let spaceAspireRescanRequested = Notification.Name("SpaceAspireRescanRequested")
}

struct ScanPolicy: Sendable {
    let excludedPaths: Set<String>
    private let customExcludedPaths: Set<String>
    private let explicitlyIncludedRoot: String?
    let ruleEvaluator: ScanRuleEvaluator
    private let exclusionsByParent: [String: Set<String>]

    init(excludedPaths: Set<String>, customExcludedPaths: Set<String> = [], explicitlyIncludedRoot: String? = nil,
         ruleEvaluator: ScanRuleEvaluator = ScanRuleEvaluator(groups: [])) {
        self.excludedPaths = excludedPaths
        self.customExcludedPaths = customExcludedPaths
        self.explicitlyIncludedRoot = explicitlyIncludedRoot
        self.ruleEvaluator = ruleEvaluator
        self.exclusionsByParent = excludedPaths.reduce(into: [:]) { parents, path in
            let path = path as NSString
            parents[path.deletingLastPathComponent, default: []].insert(path.lastPathComponent)
        }
    }

    /// Identity used by the persistent snapshot cache. It covers everything
    /// that can change scan results, but deliberately excludes display-only
    /// settings so changing a palette does not invalidate a tree.
    var cacheIdentity: String {
        excludedPaths.sorted().joined(separator: "\n") + ruleEvaluator.cacheIdentity
    }

    /// Checks a path against the exclusions, including the common macOS
    /// `/tmp` → `/private/tmp` and `/var` → `/private/var` symlink forms.
    /// Also excludes any descendant of an excluded directory, and matches
    /// Apple media service identifiers by prefix so extensions such as
    /// `com.apple.Music.MusicCacheExtension` are covered automatically.
    func contains(_ url: URL) -> Bool {
        let path = url.path
        if Self.isAlwaysExcluded(path, explicitlyIncludedRoot: explicitlyIncludedRoot) { return true }
        if Self.isDescendantOfAny(path, in: customExcludedPaths) { return true }
        if ruleEvaluator.excludes(path: path, isDirectory: true) { return true }
        if ruleEvaluator.usesIncludeSelection, ruleEvaluator.includes(path: path, isDirectory: true) {
            return false
        }
        let ruleDecision = ruleEvaluator.decision(path: path)
        if ruleDecision != .include {
            if Self.isDescendantOfAny(path, in: excludedPaths) { return true }
            if !isExplicitlyIncluded(path), Self.isAppleMediaPath(path) { return true }
        }

        if let alternate = Self.alternatePath(path) {
            if ruleDecision == .include { return false }
            return Self.isDescendantOfAny(alternate, in: excludedPaths)
                || (!isExplicitlyIncluded(alternate) && Self.isAppleMediaPath(alternate))
        }
        return false
    }

    /// Always-excluded paths are normally skipped so scanning `/` cannot walk
    /// the same volume through an alias. An explicitly selected root such as
    /// an external volume under `/Volumes` must still be readable, so bypass
    /// only the alias that contains that root; nested aliases remain skipped.
    private static func isAlwaysExcluded(_ path: String, explicitlyIncludedRoot: String?) -> Bool {
        for excluded in alwaysExcluded {
            guard path == excluded || path.hasPrefix(excluded + "/") else { continue }
            if let explicitlyIncludedRoot,
               explicitlyIncludedRoot == excluded || explicitlyIncludedRoot.hasPrefix(excluded + "/"),
               path == explicitlyIncludedRoot || path.hasPrefix(explicitlyIncludedRoot + "/") {
                continue
            }
            return true
        }
        return false
    }

    private func isExplicitlyIncluded(_ path: String) -> Bool {
        guard let root = explicitlyIncludedRoot else { return false }
        return path == root || path.hasPrefix(root + "/")
    }

    struct ChildFilter {
        let excluded: Set<String>
        let mediaPrefixes: [String]
        let allowsMediaEntries: Bool
        let parentPath: String
        let explicitlyIncludedRoot: String?
        let ruleEvaluator: ScanRuleEvaluator
        let customExcludedPaths: Set<String>

        private func path(for name: String) -> String {
            parentPath == "/" ? "/" + name : parentPath + "/" + name
        }

        /// Single pass over the exclusions and the selected rule group. The
        /// previous code evaluated the same rule path up to four times per
        /// directory entry and always built the full path, even when no rule
        /// group was selected.
        func keeps(_ name: String, isDirectory: Bool) -> Bool {
            guard ruleEvaluator.hasSelectedGroup else {
                // Normal scans already index always-excluded names in
                // `excluded`. For an explicit root inside an alias, re-check
                // full paths so nested aliases (for example a volume below
                // another volume) are still skipped.
                if explicitlyIncludedRoot != nil {
                    let path = path(for: name)
                    if ScanPolicy.isAlwaysExcluded(path, explicitlyIncludedRoot: explicitlyIncludedRoot) {
                        return false
                    }
                }
                return !excluded.contains(name) && mediaAllowed(name)
            }

            let path = path(for: name)
            if ScanPolicy.isAlwaysExcluded(path, explicitlyIncludedRoot: explicitlyIncludedRoot) { return false }
            if ScanPolicy.isDescendantOfAny(path, in: customExcludedPaths) { return false }

            guard let evaluation = ruleEvaluator.evaluate(path: path, isDirectory: isDirectory) else {
                return !excluded.contains(name) && mediaAllowed(name)
            }
            if evaluation.effect == .include {
                return evaluation.matches
                    || (isDirectory && evaluation.mayMatchDescendant)
            }
            if evaluation.matches { return false }
            return !excluded.contains(name) && mediaAllowed(name)
        }

        private func mediaAllowed(_ name: String) -> Bool {
            if mediaPrefixes.contains(where: { name.hasPrefix($0) }) { return false }
            if !allowsMediaEntries, ScanPolicy.isMediaService(name) { return false }
            return true
        }
    }

    /// The parent has already passed the policy. Index the exact exclusions
    /// once per directory instead of walking the full rule list per file.
    func children(of path: String) -> ChildFilter {
        var names = exclusionsByParent[path] ?? []
        if let alternate = Self.alternatePath(path) { names.formUnion(exclusionsByParent[alternate] ?? []) }
        return ChildFilter(excluded: names,
                           mediaPrefixes: isExplicitlyIncluded(path) ? [] : Self.homeMediaByParent[path] ?? [],
                           allowsMediaEntries: isExplicitlyIncluded(path), parentPath: path,
                           explicitlyIncludedRoot: explicitlyIncludedRoot,
                           ruleEvaluator: ruleEvaluator, customExcludedPaths: customExcludedPaths)
    }

    private static func alternatePath(_ path: String) -> String? {
        let aliases: [(String, String)] = [
            ("/private/tmp/", "/tmp/"),
            ("/tmp/", "/private/tmp/"),
            ("/private/var/", "/var/"),
            ("/var/", "/private/var/")
        ]
        for (prefix, replacement) in aliases where path.hasPrefix(prefix) || path == prefix.dropLast() {
            return String(replacement.dropLast()) + String(path.dropFirst(prefix.count - 1))
        }
        return nil
    }

    /// Apple media service paths that trigger Music/Photos TCC prompts when
    /// merely listed. Matched by component prefixes so extension suffixes
    /// such as `.MusicCacheExtension` are covered.
    ///
    /// The markers are stored lowercase and the path is lowercased once.
    /// `localizedCaseInsensitiveContains` loads the ICU locale cache, which
    /// costs tens of megabytes for a check on ASCII identifiers.
    private static let mediaMarkers = [
        "com.apple.music",
        "com.apple.itunes",
        "com.apple.photos",
        "com.apple.photolibraryd",
        "com.apple.mediaplayback",
        "com.apple.amplibraryagent",
        "com.apple.photolibrary",
        "com.apple.musiclibrary",
        "com.apple.icloudlibrary"
    ]

    private static func isMediaService(_ path: String) -> Bool {
        let lowered = path.lowercased()
        guard lowered.contains("com.apple.") else { return false }
        return mediaMarkers.contains { lowered.contains($0) }
    }

    private static let homeMediaByParent: [String: [String]] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home: ["Music"], home + "/Library": ["Music"],
                home + "/Library/Application Support": ["Music", "Photos"]]
    }()

    private static func isAppleMediaPath(_ path: String) -> Bool {
        isMediaService(path) || homeMediaByParent.contains { parent, names in
            names.contains { path.hasPrefix(parent + "/" + $0) }
        }
    }

    fileprivate static func isDescendantOfAny(_ path: String, in excluded: Set<String>) -> Bool {
        if excluded.contains(path) { return true }
        for root in excluded {
            if path.hasPrefix(root + "/") { return true }
        }
        return false
    }

    /// Policy for one temporary scan that ignores the "skip sensitive paths"
    /// setting without changing it permanently.
    func includingSensitive() -> ScanPolicy {
        var paths = excludedPaths
        paths.subtract(Self.sensitivePaths)
        return ScanPolicy(excludedPaths: paths, customExcludedPaths: customExcludedPaths,
                          explicitlyIncludedRoot: explicitlyIncludedRoot, ruleEvaluator: ruleEvaluator)
    }

    /// Allows an explicitly selected TCC-protected folder, or a folder inside
    /// an always-excluded alias such as an external volume under `/Volumes`,
    /// to be scanned while keeping the default exclusions for all other roots.
    func includingSelectedRoot(_ root: URL) -> ScanPolicy {
        let selectedPath = PathUtils.canonical(root.path)
        let selectedProtectedPaths = Self.protectedPaths().filter { protectedPath in
            let protectedPath = PathUtils.canonical(protectedPath)
            return selectedPath == protectedPath || selectedPath.hasPrefix(protectedPath + "/")
        }
        // Remove excluded ancestors of the explicit root (for example
        // `/Volumes` for `/Volumes/External`) so the root itself is readable.
        // Protected descendants of a broader root are intentionally kept.
        var selectedExcludedAncestors = excludedPaths.filter { excluded in
            selectedPath == excluded || selectedPath.hasPrefix(excluded + "/")
        }
        selectedExcludedAncestors.formUnion(Self.alwaysExcluded.filter { excluded in
            selectedPath == excluded || selectedPath.hasPrefix(excluded + "/")
        })
        // The hidden root mirror is never a useful scan root; keep it blocked
        // even if someone reaches it through an open panel.
        selectedExcludedAncestors.remove("/.nofollow")
        guard !selectedProtectedPaths.isEmpty || !selectedExcludedAncestors.isEmpty else { return self }
        var paths = excludedPaths.subtracting(selectedProtectedPaths)
        paths.subtract(selectedExcludedAncestors)
        paths.formUnion(customExcludedPaths)
        return ScanPolicy(excludedPaths: paths, customExcludedPaths: customExcludedPaths,
                          explicitlyIncludedRoot: selectedPath, ruleEvaluator: ruleEvaluator)
    }

    /// Always skipped to avoid duplicates or filesystem loops.
    static let alwaysExcluded: Set<String> = [
        "/System/Volumes",
        "/Volumes",
        // Hidden mirror of the root filesystem used by firmlink traversal.
        // Scanning it counts Applications, Users, and System a second time.
        "/.nofollow",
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
        let customPaths = Set(custom.map(PathUtils.canonical))
        excluded.formUnion(customPaths)

        let groups = ScanRuleStore.groups
        return ScanPolicy(excludedPaths: excluded, customExcludedPaths: customPaths,
                          ruleEvaluator: ScanRuleEvaluator(groups: groups,
                                                           selectedGroupID: ScanRuleStore.selectedGroupID))
    }
}
