import Foundation
import SwiftUI

/// Interface language, independent of the speech language below.
/// Switching takes effect immediately: pages observe the stored value
/// with @AppStorage and every string goes through L.t.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, zhHans, english
    var id: String { rawValue }
    static let key = "flight.uiLanguage"
    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }
    var chinese: Bool {
        switch self {
        case .zhHans: return true
        case .english: return false
        case .system:
            let first = Locale.preferredLanguages.first ?? "en"
            return first.hasPrefix("zh")
        }
    }
    /// Shown in its own words, whichever language the interface is in.
    var name: String {
        switch self {
        case .system: return L.t("Follow system", "跟随系统")
        case .zhHans: return "简体中文"
        case .english: return "English"
        }
    }
}

/// The language the owner speaks: iOS recognition locale, SenseVoice
/// language parameter, Gemini Live instruction and spoken replies.
enum SpeechLanguage: String, CaseIterable, Identifiable {
    case mandarin, english, cantonese, japanese, korean
    var id: String { rawValue }
    static let key = "flight.speechLanguage"
    static var current: SpeechLanguage {
        SpeechLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .mandarin
    }
    var name: String {
        switch self {
        case .mandarin: return "中文（普通话）"
        case .english: return "English"
        case .cantonese: return "粤语"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        }
    }
    var note: String {
        switch self {
        case .mandarin: return L.t("Mandarin Chinese", "普通话识别与播报")
        case .english: return L.t("English recognition and replies", "英语识别与播报")
        case .cantonese: return L.t("Cantonese (zh-HK / yue)", "粤语识别与播报")
        case .japanese: return L.t("Japanese recognition and replies", "日语识别与播报")
        case .korean: return L.t("Korean recognition and replies", "韩语识别与播报")
        }
    }
    /// SFSpeechRecognizer locale.
    var iosLocale: String {
        switch self {
        case .mandarin: return "zh-CN"
        case .english: return "en-US"
        case .cantonese: return "zh-HK"
        case .japanese: return "ja-JP"
        case .korean: return "ko-KR"
        }
    }
    /// SenseVoice language parameter.
    var senseCode: String {
        switch self {
        case .mandarin: return "zh"
        case .english: return "en"
        case .cantonese: return "yue"
        case .japanese: return "ja"
        case .korean: return "ko"
        }
    }
    /// Spoken-reply voice language.
    var voiceCode: String { iosLocale }
    /// For model instructions, in English so any model follows it.
    var promptName: String {
        switch self {
        case .mandarin: return "Mandarin Chinese (Simplified)"
        case .english: return "English"
        case .cantonese: return "Cantonese"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        }
    }
}

/// The one localization entry point: English first (the original copy),
/// Simplified Chinese second. Untranslated long copy stays English and
/// is listed in Docs/MiniSkydive-stages.md.
enum L {
    static func t(_ english: String, _ chinese: String) -> String {
        AppLanguage.current.chinese ? chinese : english
    }
}

extension L {
    /// For rows and sections typed as LocalizedStringKey: the resolved
    /// string is shown verbatim (no .strings table is consulted).
    static func key(_ english: String, _ chinese: String) -> LocalizedStringKey {
        LocalizedStringKey(t(english, chinese))
    }
}
