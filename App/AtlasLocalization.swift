import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable, Hashable {
    case system
    case zh
    case en
    case fr

    var id: String { rawValue }

    var resolved: ResolvedLanguage {
        switch self {
        case .zh: return .zh
        case .en: return .en
        case .fr: return .fr
        case .system: return ResolvedLanguage.fromSystem()
        }
    }

    var displayName: String {
        switch self {
        case .system: return L10n.t(zh: "跟随系统", en: "System Default", fr: "Système")
        case .zh: return "简体中文"
        case .en: return "English"
        case .fr: return "Français"
        }
    }
}

enum ResolvedLanguage: String, Hashable {
    case zh
    case en
    case fr

    var locale: Locale {
        switch self {
        case .zh: return Locale(identifier: "zh_Hans")
        case .en: return Locale(identifier: "en_US")
        case .fr: return Locale(identifier: "fr_FR")
        }
    }

    static func fromSystem() -> ResolvedLanguage {
        for identifier in Locale.preferredLanguages {
            let lower = identifier.lowercased()
            if lower.hasPrefix("zh") { return .zh }
            if lower.hasPrefix("fr") { return .fr }
            if lower.hasPrefix("en") { return .en }
        }
        return .en
    }
}

enum L10n {
    static let storageKey = "metro.app.language"

    static var selected: AppLanguage {
        get {
            AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: storageKey)
        }
    }

    static var current: ResolvedLanguage {
        selected.resolved
    }

    static var locale: Locale {
        current.locale
    }

    static func t(zh: String, en: String, fr: String) -> String {
        switch current {
        case .zh: return zh
        case .en: return en
        case .fr: return fr
        }
    }

    static func count(_ value: Int, zh: String, enSingular: String, enPlural: String, frSingular: String, frPlural: String) -> String {
        switch current {
        case .zh:
            return "\(value) \(zh)"
        case .en:
            return "\(value) \(value == 1 ? enSingular : enPlural)"
        case .fr:
            return "\(value) \(value <= 1 ? frSingular : frPlural)"
        }
    }

    static func rides(_ count: Int) -> String {
        self.count(count, zh: "趟", enSingular: "ride", enPlural: "rides", frSingular: "trajet", frPlural: "trajets")
    }

    static func times(_ count: Int) -> String {
        switch current {
        case .zh: return "\(count) 次"
        case .en: return "\(count)×"
        case .fr: return "\(count) fois"
        }
    }

    static func stops(_ count: Int) -> String {
        self.count(count, zh: "站", enSingular: "stop", enPlural: "stops", frSingular: "arrêt", frPlural: "arrêts")
    }

    static func segments(_ count: Int) -> String {
        self.count(count, zh: "段", enSingular: "segment", enPlural: "segments", frSingular: "tronçon", frPlural: "tronçons")
    }

    static func lines(_ count: Int) -> String {
        self.count(count, zh: "条线", enSingular: "line", enPlural: "lines", frSingular: "ligne", frPlural: "lignes")
    }

    static func transfers(_ count: Int) -> String {
        self.count(count, zh: "次换乘", enSingular: "transfer", enPlural: "transfers", frSingular: "correspondance", frPlural: "correspondances")
    }
}

private struct AtlasLanguageEnvironmentKey: EnvironmentKey {
    static let defaultValue: ResolvedLanguage = .en
}

extension EnvironmentValues {
    var atlasLanguage: ResolvedLanguage {
        get { self[AtlasLanguageEnvironmentKey.self] }
        set { self[AtlasLanguageEnvironmentKey.self] = newValue }
    }
}
