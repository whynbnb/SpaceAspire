import AppKit
import SwiftUI

/// User-facing interface language. The app uses an explicit in-app switch
/// instead of relying on the process localization so changes apply at once.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case chinese
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("跟随系统", "System")
        case .chinese: "中文"
        case .english: "English"
        }
    }
}

enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("跟随系统", "System")
        case .light: L("浅色", "Light")
        case .dark: L("深色", "Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum AppSettings {
    static let languageKey = "appLanguage"
    static let themeKey = "appTheme"
    static let recursiveDisplayKey = "recursiveTreemap"
    static let ignoredDisplayKey = "showIgnoredFolders"
    static let paletteKey = "treemapPalette"
    static let animationsKey = "animationsEnabled"
    static let appDataSectionKey = "showAppDataSection"
    static let customGroupsSectionKey = "showCustomGroupsSection"
    static let hiddenAppDataKey = "hiddenAppDataLocationIDs"
    static let confirmTrashKey = "confirmBeforeTrash"

    /// Animations are on by default and can be disabled for users who prefer
    /// instant updates or are sensitive to motion.
    static var animationsEnabled: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: animationsKey) == nil
            || defaults.bool(forKey: animationsKey)
    }
}

enum AppLocalization {
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var language: AppLanguage?
        private var english: Bool?
        private var localeEnglish: Bool?
        private var locale: Locale?

        func isEnglish(_ language: AppLanguage) -> Bool {
            lock.lock()
            if self.language == language, let english {
                lock.unlock()
                return english
            }
            lock.unlock()

            let value: Bool
            switch language {
            case .english:
                value = true
            case .chinese:
                value = false
            case .system:
                value = !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
            }

            lock.lock()
            self.language = language
            english = value
            lock.unlock()
            return value
        }

        func locale(isEnglish: Bool) -> Locale {
            lock.lock()
            if localeEnglish == isEnglish, let locale {
                lock.unlock()
                return locale
            }
            lock.unlock()

            let value = Locale(identifier: isEnglish ? "en_US" : "zh_CN")
            lock.lock()
            localeEnglish = isEnglish
            locale = value
            lock.unlock()
            return value
        }

        func invalidate() {
            lock.lock()
            language = nil
            english = nil
            localeEnglish = nil
            locale = nil
            lock.unlock()
        }
    }

    private static let cache = Cache()

    static var language: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: AppSettings.languageKey) ?? "")
            ?? .system
    }

    static var isEnglish: Bool {
        cache.isEnglish(language)
    }

    static var locale: Locale {
        cache.locale(isEnglish: isEnglish)
    }

    static func invalidate() {
        cache.invalidate()
    }
}

/// Returns the string for the currently selected interface language.
/// Keeping both variants at the call site makes the translations easy to
/// audit and avoids a separate localization bundle.
func L(_ chinese: String, _ english: String) -> String {
    AppLocalization.isEnglish ? english : chinese
}

/// Applies the selected appearance to both SwiftUI and AppKit. The AppKit
/// side matters for native panels such as NSOpenPanel that are presented
/// outside the SwiftUI view hierarchy.
struct AppThemeModifier: ViewModifier {
    @AppStorage(AppSettings.themeKey) private var themeRaw = AppTheme.system.rawValue
    @AppStorage(AppSettings.languageKey) private var languageRaw = AppLanguage.system.rawValue

    private var theme: AppTheme {
        AppTheme(rawValue: themeRaw) ?? .system
    }

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(theme.colorScheme)
            .environment(\.locale, AppLocalization.locale)
            .onAppear {
                AppLocalization.invalidate()
                apply()
            }
            .onChange(of: themeRaw) { _, _ in apply() }
            .onChange(of: languageRaw) { _, _ in
                AppLocalization.invalidate()
                apply()
            }
    }

    @MainActor
    private func apply() {
        NSApp.appearance = theme.appearance
    }
}

extension View {
    func appTheme() -> some View {
        modifier(AppThemeModifier())
    }
}
