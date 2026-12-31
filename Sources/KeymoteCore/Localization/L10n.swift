import Foundation

/// User-selectable UI language preference persisted in `UserDefaults` (kept out of `config.jsonc`).
public enum AppLanguage: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    /// Native display name for language pickers:
    /// `"System Default"` / `"系统默认"` follows the active UI language, while explicit languages always
    /// display their native autonym (`简体中文` / `English`) so users can always find their way back.
    public var pickerLabel: String {
        switch self {
        case .system: return L10n.tr("lang.system")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

/// Concrete runtime localization bundle selected after resolving `AppLanguage`.
public enum ResolvedLanguage: String, Codable, CaseIterable, Hashable, Sendable {
    case en = "en"
    case zhHans = "zh-Hans"

    public var localeIdentifier: String { rawValue }

    public var locale: Locale {
        Locale(identifier: rawValue)
    }

    public var nativeDisplayName: String {
        switch self {
        case .en: return "English"
        case .zhHans: return "简体中文"
        }
    }

    /// Resolves `preference` against OS preferred languages.
    /// - `.en` -> `.en`
    /// - `.zhHans` -> `.zhHans`
    /// - `.system` -> `.zhHans` only when the primary system language is Simplified Chinese
    ///   (`zh-Hans`, `zh-Hans-*`, `zh-CN`, `zh-SG`); all other languages (including `zh-Hant` / `zh-TW` / `zh-HK`)
    ///   strictly fall back to `.en`.
    public static func resolve(
        preference: AppLanguage,
        preferredLanguages: [String] = L10n.systemPreferredLanguages()
    ) -> ResolvedLanguage {
        switch preference {
        case .en:
            return .en
        case .zhHans:
            return .zhHans
        case .system:
            guard let first = preferredLanguages.first else { return .en }
            return isSimplifiedChineseIdentifier(first) ? .zhHans : .en
        }
    }

    public static func isSimplifiedChineseIdentifier(_ identifier: String) -> Bool {
        let normalized = identifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        return normalized == "zh-hans"
            || normalized.hasPrefix("zh-hans-")
            || normalized == "zh-cn"
            || normalized.hasPrefix("zh-cn-")
            || normalized == "zh-sg"
            || normalized.hasPrefix("zh-sg-")
    }
}

/// Lightweight, CLT-only-safe, zero-dependency localization engine shared across
/// `KeymoteCore`, `KeymoteMac`, and `KeymoteApp`.
///
/// - Loads JSON tables from `Resources/Localization/{en,zh-Hans}.json` with 3-tier resolution
///   (packaged `.app` -> SwiftPM `Bundle.module` -> dev CWD fallback).
/// - Guarantees English (`en`) fallback for any missing key or unsupported system locale.
/// - Supports live instant switching without restarting the app.
/// - Uses Swift 6 `@TaskLocal` scoping so parallel unit tests never race on global language state.
public enum L10n {
    public static let languageDefaultsKey = "keymote.ui.language.v1"

    /// Task-local language override for race-free concurrent unit tests.
    @TaskLocal public static var scopedLanguage: ResolvedLanguage?

    private final class StateBox: @unchecked Sendable {
        let lock = NSLock()
        var preference: AppLanguage = .system
        var resolved: ResolvedLanguage = ResolvedLanguage.resolve(preference: .system)
        var tablesLoaded = false
        var tables: [ResolvedLanguage: [String: String]] = [:]
    }

    private static let state = StateBox()

    /// Reads the host OS's true preferred languages (ignoring any app-domain `AppleLanguages` override on macOS).
    public static func systemPreferredLanguages() -> [String] {
        if let globalDomain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain),
           let langs = globalDomain["AppleLanguages"] as? [String],
           !langs.isEmpty {
            return langs
        }
        return Locale.preferredLanguages
    }

    /// Current persisted/active user preference (`system`, `zhHans`, or `en`).
    public static var preference: AppLanguage {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.preference
    }

    /// Effective runtime language (honors `@TaskLocal scopedLanguage` first for test isolation).
    public static var resolvedLanguage: ResolvedLanguage {
        if let scoped = scopedLanguage {
            return scoped
        }
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.resolved
    }

    /// Updates the active UI language preference immediately (does not write `UserDefaults` unless requested).
    @discardableResult
    public static func setPreference(
        _ language: AppLanguage,
        preferredLanguages: [String]? = nil
    ) -> ResolvedLanguage {
        let resolved = ResolvedLanguage.resolve(
            preference: language,
            preferredLanguages: preferredLanguages ?? systemPreferredLanguages()
        )
        state.lock.lock()
        state.preference = language
        state.resolved = resolved
        state.lock.unlock()
        return resolved
    }

    /// Loads saved language preference from `UserDefaults` and activates it.
    @discardableResult
    public static func loadSavedPreference(from defaults: UserDefaults = .standard) -> AppLanguage {
        let saved = defaults.string(forKey: languageDefaultsKey).flatMap(AppLanguage.init(rawValue:)) ?? .system
        _ = setPreference(saved)
        return saved
    }

    /// Persists preference into `UserDefaults` and activates it immediately.
    @discardableResult
    public static func saveAndApplyPreference(
        _ language: AppLanguage,
        defaults: UserDefaults = .standard
    ) -> ResolvedLanguage {
        defaults.set(language.rawValue, forKey: languageDefaultsKey)
        // Mirror to app-domain AppleLanguages so AppKit system panels (e.g. NSOpenPanel) match on next launch.
        switch language {
        case .system:
            defaults.removeObject(forKey: "AppleLanguages")
        case .zhHans:
            defaults.set(["zh-Hans"], forKey: "AppleLanguages")
        case .en:
            defaults.set(["en"], forKey: "AppleLanguages")
        }
        return setPreference(language)
    }

    /// Runs `body` under a task-local resolved language without touching global state (safe for parallel tests).
    public static func withLanguage<T>(_ language: ResolvedLanguage, _ body: () throws -> T) rethrows -> T {
        try $scopedLanguage.withValue(language, operation: body)
    }

    /// Looks up a localized string with automatic English fallback (`active -> en -> key`).
    public static func tr(_ key: String) -> String {
        let lang = resolvedLanguage
        let tables = loadTablesIfNeeded()
        if let hit = tables[lang]?[key] {
            return hit
        }
        if lang != .en, let fallback = tables[.en]?[key] {
            return fallback
        }
        return key
    }

    /// Looks up a localized string and interpolates indexed placeholders `{0}`, `{1}`, ...
    /// Safe against argument reordering across languages and immune to C varargs type mismatches.
    public static func tr(_ key: String, _ args: Any...) -> String {
        var result = tr(key)
        for (idx, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(idx)}", with: String(describing: arg))
        }
        return result
    }

    /// Returns the raw loaded catalog for `language` (used by parity unit tests).
    public static func rawTable(for language: ResolvedLanguage) -> [String: String] {
        loadTablesIfNeeded()[language] ?? [:]
    }

    /// Verifies all canonical localization JSON files are packaged and loadable (used by `--self-test`).
    public static func missingLocalizationResources() -> [String] {
        let loaded = loadTablesIfNeeded()
        return ResolvedLanguage.allCases.compactMap { lang in
            guard let table = loaded[lang], !table.isEmpty else {
                return "\(lang.rawValue).json"
            }
            return nil
        }
    }

    // MARK: - 3-Tier Resource Loading

    private static func loadTablesIfNeeded() -> [ResolvedLanguage: [String: String]] {
        state.lock.lock()
        if state.tablesLoaded {
            let cached = state.tables
            state.lock.unlock()
            return cached
        }
        state.lock.unlock()

        var loaded: [ResolvedLanguage: [String: String]] = [:]
        for lang in ResolvedLanguage.allCases {
            if let url = resolveJSONURL(code: lang.rawValue),
               let data = try? Data(contentsOf: url),
               let dict = try? JSONDecoder().decode([String: String].self, from: data) {
                loaded[lang] = dict
            }
        }

        state.lock.lock()
        if !state.tablesLoaded {
            state.tables = loaded
            state.tablesLoaded = true
        }
        let result = state.tables
        state.lock.unlock()
        return result
    }

    private static func resolveJSONURL(code: String) -> URL? {
        // 1. Packaged `.app` bundle (`Keymote.app/Contents/Resources/Localization/<code>.json`)
        if let appURL = Bundle.main.resourceURL?
            .appendingPathComponent("Localization", isDirectory: true)
            .appendingPathComponent("\(code).json"),
           FileManager.default.fileExists(atPath: appURL.path) {
            return appURL
        }

        // 2. SwiftPM resource bundle (`swift test` / `swift run`)
        #if SWIFT_PACKAGE
        if let modURL = Bundle.module.url(forResource: code, withExtension: "json", subdirectory: "Localization") {
            return modURL
        }
        if let modFlatURL = Bundle.module.url(forResource: code, withExtension: "json") {
            return modFlatURL
        }
        #endif

        // 3. Development fallback relative to current working directory
        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/KeymoteCore/Resources/Localization/\(code).json")
        if FileManager.default.fileExists(atPath: devURL.path) {
            return devURL
        }

        return nil
    }
}
