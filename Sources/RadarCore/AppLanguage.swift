import Foundation

/// Which language the app uses: macOS's own choice, or one of the bundled localizations.
///
/// Selecting a specific language writes `AppleLanguages` into the app's own `UserDefaults` domain,
/// the same key macOS System Settings uses for per-app language overrides. Selecting `.system`
/// clears that override so macOS picks from the user's preferred languages again.
public enum AppLanguage: String, CaseIterable, Equatable, Sendable {
    case system
    case english = "en"
    case italian = "it"
    case spanish = "es"
    case french = "fr"
    case german = "de"
    case simplifiedChinese = "zh-Hans"

    /// The bundled languages in display order, excluding `.system`.
    public static let bundled: [AppLanguage] = [
        .english, .italian, .spanish, .french, .german, .simplifiedChinese,
    ]

    /// Each bundled language written in that language, so a user can always find their way back.
    /// Nil for `.system`, whose label is localized in the active UI language.
    public var nativeName: String? {
        switch self {
        case .system: nil
        case .english: "English"
        case .italian: "Italiano"
        case .spanish: "Español"
        case .french: "Français"
        case .german: "Deutsch"
        case .simplifiedChinese: "简体中文"
        }
    }

    /// Matches the first language tag in an `AppleLanguages` override, such as `"it-IT"` or `"zh-Hans-CN"`.
    /// Unknown or absent tags read as `.system`.
    public static func matching(appleLanguages: [String]?) -> AppLanguage {
        guard let raw = appleLanguages?.first?.trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else {
            return .system
        }
        let normalized = raw.replacingOccurrences(of: "_", with: "-").lowercased()
        if normalized == "zh-hans" || normalized.hasPrefix("zh-hans-")
            || normalized == "zh-cn" || normalized.hasPrefix("zh-cn-")
            || normalized == "zh-sg" || normalized.hasPrefix("zh-sg-")
        {
            return .simplifiedChinese
        }
        let primary = normalized.split(separator: "-").first.map(String.init) ?? normalized
        switch primary {
        case "en": return .english
        case "it": return .italian
        case "es": return .spanish
        case "fr": return .french
        case "de": return .german
        default: return .system
        }
    }
}

/// Persistence for the per-app `AppleLanguages` override.
public protocol AppLanguageStore {
    func load() -> AppLanguage
    func save(_ language: AppLanguage)
}

/// Reads and writes `AppleLanguages` in the app's persistent `UserDefaults` domain only,
/// never falling through to `NSGlobalDomain`'s system language list.
public struct UserDefaultsAppLanguageStore: AppLanguageStore {
    private let defaults: UserDefaults
    private let domainName: String?

    public init(defaults: UserDefaults = .standard, domainName: String? = Bundle.main.bundleIdentifier) {
        self.defaults = defaults
        self.domainName = domainName
    }

    public func load() -> AppLanguage {
        guard let domainName else { return .system }
        let languages = defaults.persistentDomain(forName: domainName)?["AppleLanguages"] as? [String]
        return AppLanguage.matching(appleLanguages: languages)
    }

    public func save(_ language: AppLanguage) {
        switch language {
        case .system:
            defaults.removeObject(forKey: "AppleLanguages")
        case .english, .italian, .spanish, .french, .german, .simplifiedChinese:
            defaults.set([language.rawValue], forKey: "AppleLanguages")
        }
    }
}
