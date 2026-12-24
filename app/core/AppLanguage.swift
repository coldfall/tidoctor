import Foundation

// Persist stable language identifiers, independent of translated UI labels.
enum AppLanguage:String,CaseIterable {
    case system, chinese="zh-Hans", english="en"
    static let preferenceKey="appLanguage"

    var locale:Locale {
        switch self {
        case .system:return Locale(identifier:Locale.preferredLanguages.first ?? "zh-Hans")
        case .chinese:return Locale(identifier:"zh-Hans")
        case .english:return Locale(identifier:"en")
        }
    }
    var answerGuidance:String {
        switch self {
        case .system:return "默认参考系统语言，优先使用用户当前问题所用的语言回答。"
        case .chinese:return "界面首选简体中文。优先使用用户当前问题所用的语言回答，无法判断时使用简体中文。"
        case .english:return "The interface preference is English. Reply in the language of the current user question, or English when unclear."
        }
    }
    static var saved:Self {
        Self(rawValue:UserDefaults.standard.string(forKey:preferenceKey) ?? "") ?? .system
    }
}
