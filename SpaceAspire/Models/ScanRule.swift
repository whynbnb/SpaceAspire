import Foundation

enum ScanRuleOperator: String, Codable, CaseIterable, Identifiable, Sendable {
    case and
    case or

    var id: String { rawValue }

    var title: String {
        switch self {
        case .and: L("与（全部满足）", "All (AND)")
        case .or: L("或（任一满足）", "Any (OR)")
        }
    }
}

enum ScanRuleConditionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case pathPattern
    case namePattern
    case bundleIdentifierPattern
    case ruleReference

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pathPattern: L("路径通配符", "Path Wildcard")
        case .namePattern: L("名称通配符", "Name Wildcard")
        case .bundleIdentifierPattern: L("Bundle ID 通配符", "Bundle ID Wildcard")
        case .ruleReference: L("引用规则组", "Referenced Rule Group")
        }
    }
}

enum ScanRuleEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case include
    case exclude

    var id: String { rawValue }

    var title: String { self == .include ? L("包含", "Include") : L("排除", "Exclude") }
}

struct ScanRuleCondition: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var kind: ScanRuleConditionKind = .pathPattern
    var value = ""
    var negated = false
}

/// Per-group display overrides. A `nil` value means the group follows the
/// matching option in Settings → Display; a non-nil value applies only while
/// this group is selected.
struct ScanRuleDisplaySettings: Codable, Hashable, Sendable {
    var palette: TreemapPalette?
    var recursiveDisplay: Bool?
    var liveTreemap: Bool?
    var useSystemPreview: Bool?

    init() {}

    init(palette: TreemapPalette? = nil, recursiveDisplay: Bool? = nil,
         liveTreemap: Bool? = nil, useSystemPreview: Bool? = nil) {
        self.palette = palette
        self.recursiveDisplay = recursiveDisplay
        self.liveTreemap = liveTreemap
        self.useSystemPreview = useSystemPreview
    }
}

struct ScanRuleGroup: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name = L("新规则组", "New Rule Group")
    var effect: ScanRuleEffect = .include
    var joinOperator: ScanRuleOperator = .or
    var negated = false
    /// Shows matched items as top-level treemap tiles instead of their parent
    /// hierarchy. For the app rule this makes every `.app` a first-level tile.
    var flattenMatches = false
    /// Display options for this group. Individual values can inherit the
    /// global app setting or override it for this group only.
    var display = ScanRuleDisplaySettings()
    var conditions: [ScanRuleCondition] = []

    private enum CodingKeys: String, CodingKey {
        case id, name, effect, joinOperator, negated, flattenMatches, display,
             recursiveDisplay, conditions
    }

    init() {}

    init(id: UUID = UUID(), name: String, effect: ScanRuleEffect = .include,
         joinOperator: ScanRuleOperator = .or, negated: Bool = false,
         flattenMatches: Bool = false, display: ScanRuleDisplaySettings? = nil,
         conditions: [ScanRuleCondition] = []) {
        self.id = id
        self.name = name
        self.effect = effect
        self.joinOperator = joinOperator
        self.negated = negated
        self.flattenMatches = flattenMatches
        self.conditions = conditions
        if let display {
            self.display = display
        } else {
            // Flattened groups already show their matches as complete tiles,
            // so they start with nested drawing off. Other groups inherit the
            // app-wide preference.
            self.display.recursiveDisplay = flattenMatches ? false : nil
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        effect = try container.decodeIfPresent(ScanRuleEffect.self, forKey: .effect) ?? .exclude
        joinOperator = try container.decodeIfPresent(ScanRuleOperator.self, forKey: .joinOperator) ?? .or
        negated = try container.decodeIfPresent(Bool.self, forKey: .negated) ?? false
        let decodedFlatten = try container.decodeIfPresent(Bool.self, forKey: .flattenMatches) ?? false
        flattenMatches = decodedFlatten
        if let decodedDisplay = try container.decodeIfPresent(ScanRuleDisplaySettings.self,
                                                               forKey: .display) {
            display = decodedDisplay
        } else {
            // Older versions stored a single bool for recursive display. Keep
            // the user's existing choice instead of silently changing it.
            let legacyRecursive = try container.decodeIfPresent(Bool.self,
                                                                forKey: .recursiveDisplay)
            display = ScanRuleDisplaySettings(
                recursiveDisplay: legacyRecursive ?? !decodedFlatten
            )
        }
        conditions = try container.decodeIfPresent([ScanRuleCondition].self, forKey: .conditions) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(effect, forKey: .effect)
        try container.encode(joinOperator, forKey: .joinOperator)
        try container.encode(negated, forKey: .negated)
        try container.encode(flattenMatches, forKey: .flattenMatches)
        try container.encode(display, forKey: .display)
        try container.encode(conditions, forKey: .conditions)
    }
}

extension ScanRuleGroup {
    /// Built-in groups keep stable internal names so migrations and cache keys
    /// stay stable; only their visible title follows the interface language.
    var displayName: String {
        guard AppLocalization.isEnglish else { return name }
        switch name {
        case "应用": return "Applications"
        case "系统文件": return "System Files"
        case "新规则组": return "New Rule Group"
        default: return name
        }
    }
}

enum ScanRuleStore {
    private static let key = "scanRuleGroups"
    private static let selectedGroupKey = "selectedScanRuleGroupID"
    private static let migrationKey = "scanRuleGroupsSelectionMigration"
    private static let flattenMigrationKey = "scanRuleGroupsFlattenMigration"

    static var selectedGroupID: UUID? {
        get {
            guard let rawValue = UserDefaults.standard.string(forKey: selectedGroupKey) else { return nil }
            return UUID(uuidString: rawValue)
        }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: selectedGroupKey) }
    }

    static var groups: [ScanRuleGroup] {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: key),
              var groups = try? JSONDecoder().decode([ScanRuleGroup].self, from: data) else {
            let starters = starterGroups()
            save(starters)
            return starters
        }

        var changed = false
        if !defaults.bool(forKey: migrationKey) {
            for index in groups.indices where ["应用", "系统文件"].contains(groups[index].name) {
                groups[index].effect = .include
            }
            defaults.set(true, forKey: migrationKey)
            changed = true
        }
        if !defaults.bool(forKey: flattenMigrationKey) {
            for index in groups.indices where groups[index].name == "应用" {
                groups[index].flattenMatches = true
            }
            defaults.set(true, forKey: flattenMigrationKey)
            changed = true
        }
        if changed { save(groups) }
        return groups
    }

    static func save(_ groups: [ScanRuleGroup]) {
        guard let data = try? JSONEncoder().encode(groups) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func starterGroups() -> [ScanRuleGroup] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            ScanRuleGroup(name: "应用", effect: .include, flattenMatches: true, conditions: [
                ScanRuleCondition(value: "/Applications/**/*.app/**"),
                ScanRuleCondition(value: "/System/Applications/**/*.app/**"),
                ScanRuleCondition(value: home + "/Applications/**/*.app/**")
            ]),
            ScanRuleGroup(name: "系统文件", effect: .include, conditions: [
                ScanRuleCondition(value: "/System/**"),
                ScanRuleCondition(value: "/usr/**"),
                ScanRuleCondition(value: "/bin/**"),
                ScanRuleCondition(value: "/sbin/**")
            ])
        ]
    }
}

struct ScanRuleEvaluator: Sendable {
    let groups: [ScanRuleGroup]
    let selectedGroupID: UUID?
    private let groupsByID: [UUID: ScanRuleGroup]
    private let compiledPatterns: [UUID: NSRegularExpression]
    private let bundleIdentifiers = BundleIdentifierCache()

    var cacheIdentity: String {
        // Only matching rules affect scan results. Display-only settings must
        // not invalidate the cache when the user changes a palette or toggle.
        struct MatchingGroup: Codable {
            let id: UUID
            let effect: ScanRuleEffect
            let joinOperator: ScanRuleOperator
            let negated: Bool
            let conditions: [ScanRuleCondition]
        }
        let matching = groups.map {
            MatchingGroup(id: $0.id, effect: $0.effect, joinOperator: $0.joinOperator,
                          negated: $0.negated, conditions: $0.conditions)
        }
        // The cache key is a hash of this string, so it must be identical in
        // every process. JSONEncoder without sorted keys emits object keys in
        // hash order, which changes between launches; that made every cache
        // lookup miss even though the rules were unchanged.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(matching) else { return "" }
        return "\(selectedGroupID?.uuidString ?? "none"):\(data.base64EncodedString())"
    }

    init(groups: [ScanRuleGroup], selectedGroupID: UUID? = nil) {
        self.groups = groups
        self.selectedGroupID = selectedGroupID
        groupsByID = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        compiledPatterns = Dictionary(uniqueKeysWithValues: groups.flatMap(\.conditions).compactMap { condition in
            guard condition.kind != .ruleReference,
                  let expression = Self.regularExpression(for: condition.value, kind: condition.kind) else { return nil }
            return (condition.id, expression)
        })
    }

    func decision(path: String) -> ScanRuleEffect? {
        guard let selectedGroupID, let group = groupsByID[selectedGroupID],
              matchesOrAncestor(group, path: path, visiting: []) else { return nil }
        return group.effect
    }

    func excludes(path: String, isDirectory: Bool) -> Bool {
        guard let selectedGroupID, let group = groupsByID[selectedGroupID] else { return false }
        let matchesSelected = matchesOrAncestor(group, path: path, visiting: [])
        switch group.effect {
        case .exclude:
            return matchesSelected
        case .include:
            return !matchesSelected && (!isDirectory || !mayMatchIncludedDescendant(group, of: path, visiting: []))
        }
    }

    func includes(path: String, isDirectory: Bool) -> Bool {
        guard usesIncludeSelection else { return true }
        guard let selectedGroupID, let group = groupsByID[selectedGroupID] else { return true }
        // A matched directory includes its whole subtree, so a plain folder
        // condition behaves like "show this folder and everything inside".
        return matchesOrAncestor(group, path: path, visiting: [])
            || (isDirectory && mayMatchIncludedDescendant(group, of: path, visiting: []))
    }

    private func matchesOrAncestor(_ group: ScanRuleGroup, path: String, visiting: Set<UUID>) -> Bool {
        if matches(group, path: path, visiting: visiting) { return true }
        var ancestor = path
        while ancestor != "/", !ancestor.isEmpty {
            ancestor = (ancestor as NSString).deletingLastPathComponent
            if matches(group, path: ancestor, visiting: visiting) { return true }
        }
        return false
    }

    var usesIncludeSelection: Bool {
        guard let selectedGroupID, let group = groupsByID[selectedGroupID] else { return false }
        return group.effect == .include
    }

    var hasSelectedGroup: Bool {
        guard let selectedGroupID else { return false }
        return groupsByID[selectedGroupID] != nil
    }

    struct PathEvaluation {
        let effect: ScanRuleEffect
        let matches: Bool
        let mayMatchDescendant: Bool
    }

    /// Evaluates the selected group once per path so callers can derive both
    /// the exclusion and inclusion decision without repeating the ancestor
    /// walk and regular-expression matching.
    func evaluate(path: String, isDirectory: Bool) -> PathEvaluation? {
        guard let group = selectedGroup else { return nil }
        let matches = matchesOrAncestor(group, path: path, visiting: [])
        let mayMatch = group.effect == .include && isDirectory && !matches
            ? mayMatchIncludedDescendant(group, of: path, visiting: [])
            : false
        return PathEvaluation(effect: group.effect, matches: matches,
                              mayMatchDescendant: mayMatch)
    }

    var flattenMatches: Bool {
        guard let selectedGroup else { return false }
        return selectedGroup.effect == .include && selectedGroup.flattenMatches
    }

    private var selectedGroup: ScanRuleGroup? {
        guard let selectedGroupID else { return nil }
        return groupsByID[selectedGroupID]
    }

    /// Rebuilds a rule-pruned tree so each top-level rule match becomes a tile.
    /// For the app rule this turns the three parent folders into the actual
    /// `.app` bundles, which is what the user wants to compare by size.
    func flattenedRoot(_ root: DiskNode) -> DiskNode {
        guard let group = selectedGroup, group.effect == .include, group.flattenMatches else { return root }
        var matches: [DiskNode] = []
        var seenPaths = Set<String>()
        for child in root.children {
            collectTopLevelMatches(child, group: group, into: &matches, seenPaths: &seenPaths)
        }
        let totalSize = matches.reduce(Int64(0)) { $0 + $1.size }
        let totalFiles = matches.reduce(0) { $0 + $1.fileCount }
        matches.sort { lhs, rhs in
            if lhs.size == rhs.size {
                return lhs.name < rhs.name
            }
            return lhs.size > rhs.size
        }
        return DiskNode(
            path: root.path,
            name: group.displayName,
            isDirectory: true,
            size: totalSize,
            fileCount: totalFiles,
            children: matches
        )
    }

    private func collectTopLevelMatches(
        _ node: DiskNode,
        group: ScanRuleGroup,
        into matched: inout [DiskNode],
        seenPaths: inout Set<String>
    ) {
        let path = node.id
        if matches(group, path: path, visiting: []) {
            // Firmlink aliases can expose the same path more than once. Keep
            // one node so treemap IDs stay unique.
            if seenPaths.insert(path).inserted {
                matched.append(node)
            }
            return
        }
        guard node.isDirectory else { return }
        node.forEachChild { child in
            collectTopLevelMatches(child, group: group, into: &matched, seenPaths: &seenPaths)
        }
    }

    func excludes(path: String) -> Bool {
        decision(path: path) == .exclude
    }

    private func matches(_ group: ScanRuleGroup, path: String, visiting: Set<UUID>) -> Bool {
        guard !visiting.contains(group.id), !group.conditions.isEmpty else { return false }
        var nextVisiting = visiting
        nextVisiting.insert(group.id)
        let results = group.conditions.map { condition -> Bool in
            let result: Bool
            switch condition.kind {
            case .pathPattern:
                result = Self.matches(path: path, expression: compiledPatterns[condition.id])
            case .namePattern:
                result = Self.matches(path: URL(fileURLWithPath: path).lastPathComponent,
                                      expression: compiledPatterns[condition.id])
            case .bundleIdentifierPattern:
                let bundleID = bundleIdentifiers.value(for: path)
                result = bundleID.map { Self.matches(path: $0, expression: compiledPatterns[condition.id]) } ?? false
            case .ruleReference:
                guard let id = UUID(uuidString: condition.value), let referenced = groupsByID[id] else {
                    result = false
                    break
                }
                result = matches(referenced, path: path, visiting: nextVisiting)
            }
            return condition.negated ? !result : result
        }
        let result = group.joinOperator == .and ? results.allSatisfy { $0 } : results.contains(true)
        return group.negated ? !result : result
    }

    private func mayMatchIncludedDescendant(_ group: ScanRuleGroup, of path: String, visiting: Set<UUID>) -> Bool {
        guard !visiting.contains(group.id) else { return false }
        var nextVisiting = visiting
        nextVisiting.insert(group.id)
        return group.conditions.contains { condition in
            guard !condition.negated else { return false }
            switch condition.kind {
            case .pathPattern:
                let rawPrefix = String(condition.value.prefix { $0 != "*" && $0 != "?" })
                let prefix = rawPrefix.hasSuffix("/") ? String(rawPrefix.dropLast()) : rawPrefix
                guard !prefix.isEmpty else { return false }
                let pathPrefix = path == "/" ? "/" : path + "/"
                if prefix == path || prefix.hasPrefix(pathPrefix) { return true }
                let probe = path == "/" ? "/__spaceaspire_probe__" : path + "/__spaceaspire_probe__"
                return Self.matches(path: probe, expression: compiledPatterns[condition.id])
            case .namePattern, .bundleIdentifierPattern:
                return true
            case .ruleReference:
                guard let id = UUID(uuidString: condition.value), let referenced = groupsByID[id] else { return false }
                return mayMatchIncludedDescendant(referenced, of: path, visiting: nextVisiting)
            }
        }
    }

    private static func matches(path: String, expression: NSRegularExpression?) -> Bool {
        guard let expression else { return false }
        let range = NSRange(path.startIndex..<path.endIndex, in: path)
        return expression.firstMatch(in: path, range: range) != nil
    }

    private static func regularExpression(for pattern: String, kind: ScanRuleConditionKind) -> NSRegularExpression? {
        guard !pattern.isEmpty else { return nil }
        // Only absolute path patterns should be canonicalized; file names and
        // bundle identifiers are not filesystem paths.
        var normalizedPattern = pattern
        if kind == .pathPattern {
            if normalizedPattern == "~" {
                normalizedPattern = FileManager.default.homeDirectoryForCurrentUser.path
            } else if normalizedPattern.hasPrefix("~/") {
                normalizedPattern = FileManager.default.homeDirectoryForCurrentUser.path
                    + normalizedPattern.dropFirst(1)
            }
            normalizedPattern = PathUtils.canonical(normalizedPattern)
        }
        var expression = "^"
        var index = normalizedPattern.startIndex
        while index < normalizedPattern.endIndex {
            let character = normalizedPattern[index]
            let next = normalizedPattern.index(after: index)
            // A trailing "/**" includes the directory itself as well as its
            // contents, so /Applications/** matches /Applications too.
            if character == "/", next < normalizedPattern.endIndex, normalizedPattern[next] == "*" {
                let secondStar = normalizedPattern.index(after: next)
                if secondStar < normalizedPattern.endIndex, normalizedPattern[secondStar] == "*",
                   normalizedPattern.index(after: secondStar) == normalizedPattern.endIndex {
                    expression += "(?:/.*)?"
                    index = normalizedPattern.endIndex
                    continue
                }
            }
            if character == "*" {
                if next < normalizedPattern.endIndex, normalizedPattern[next] == "*" {
                    let afterStars = normalizedPattern.index(after: next)
                    if afterStars < normalizedPattern.endIndex, normalizedPattern[afterStars] == "/" {
                        let afterSlash = normalizedPattern.index(after: afterStars)
                        if afterSlash == normalizedPattern.endIndex {
                            expression += "(?:/.*)?"
                            index = afterSlash
                        } else {
                            expression += "(?:.*/)?"
                            index = afterSlash
                        }
                    } else {
                        expression += ".*"
                        index = afterStars
                    }
                } else {
                    expression += "[^/]*"
                    index = next
                }
            } else if character == "?" {
                expression += "[^/]"
                index = next
            } else {
                expression += NSRegularExpression.escapedPattern(for: String(character))
                index = next
            }
        }
        return try? NSRegularExpression(pattern: expression + "$")
    }
}

private final class BundleIdentifierCache: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func value(for path: String) -> String? {
        guard let bundlePath = Self.enclosingApplication(path) else { return nil }
        lock.lock()
        if let value = values[bundlePath] {
            lock.unlock()
            return value.isEmpty ? nil : value
        }
        lock.unlock()

        let infoURL = URL(fileURLWithPath: bundlePath).appendingPathComponent("Contents/Info.plist")
        let data = NSDictionary(contentsOf: infoURL)
        let identifier = data?["CFBundleIdentifier"] as? String ?? ""
        lock.lock()
        values[bundlePath] = identifier
        lock.unlock()
        return identifier.isEmpty ? nil : identifier
    }

    private static func enclosingApplication(_ path: String) -> String? {
        var candidate = URL(fileURLWithPath: path).standardizedFileURL
        while candidate.path != "/" {
            if candidate.pathExtension.lowercased() == "app" { return candidate.path }
            candidate.deleteLastPathComponent()
        }
        return nil
    }
}
