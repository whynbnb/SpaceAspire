import Foundation

enum ScanRuleOperator: String, Codable, CaseIterable, Identifiable, Sendable {
    case and
    case or

    var id: String { rawValue }

    var title: String {
        switch self {
        case .and: "与（全部满足）"
        case .or: "或（任一满足）"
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
        case .pathPattern: "路径通配符"
        case .namePattern: "名称通配符"
        case .bundleIdentifierPattern: "Bundle ID 通配符"
        case .ruleReference: "引用规则组"
        }
    }
}

enum ScanRuleEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case include
    case exclude

    var id: String { rawValue }

    var title: String { self == .include ? "包含" : "排除" }
}

struct ScanRuleCondition: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var kind: ScanRuleConditionKind = .pathPattern
    var value = ""
    var negated = false
}

struct ScanRuleGroup: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name = "新规则组"
    var effect: ScanRuleEffect = .exclude
    var joinOperator: ScanRuleOperator = .or
    var negated = false
    var conditions: [ScanRuleCondition] = []
}

enum ScanRuleStore {
    private static let key = "scanRuleGroups"
    private static let selectedGroupKey = "selectedScanRuleGroupID"
    private static let migrationKey = "scanRuleGroupsSelectionMigration"

    static var selectedGroupID: UUID? {
        get {
            guard let rawValue = UserDefaults.standard.string(forKey: selectedGroupKey) else { return nil }
            return UUID(uuidString: rawValue)
        }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: selectedGroupKey) }
    }

    static var groups: [ScanRuleGroup] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let groups = try? JSONDecoder().decode([ScanRuleGroup].self, from: data) else {
            let defaults = starterGroups()
            save(defaults)
            return defaults
        }
        if !UserDefaults.standard.bool(forKey: migrationKey) {
            var migrated = groups
            for index in migrated.indices where ["应用", "系统文件"].contains(migrated[index].name) {
                migrated[index].effect = .include
            }
            save(migrated)
            UserDefaults.standard.set(true, forKey: migrationKey)
            return migrated
        }
        return groups
    }

    static func save(_ groups: [ScanRuleGroup]) {
        guard let data = try? JSONEncoder().encode(groups) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func starterGroups() -> [ScanRuleGroup] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            ScanRuleGroup(name: "应用", effect: .include, conditions: [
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
        guard let data = try? JSONEncoder().encode(groups) else { return "" }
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
                let probe = path == "/" ? "/__spacevac_probe__" : path + "/__spacevac_probe__"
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
