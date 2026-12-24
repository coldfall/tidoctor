import Foundation

enum L10n {
    // Chinese source keys remain readable when a translation has not been added.
    static func text(_ key:String, language:AppLanguage = .saved) -> String {
        let code:String
        switch language {
        case .chinese:code="zh-Hans"
        case .english:code="en"
        case .system:
            let preferred=Locale.preferredLanguages.first ?? "zh-Hans"
            code=preferred.lowercased().hasPrefix("zh") ? "zh-Hans" : "en"
        }
        guard let path=Bundle.main.path(forResource:code,ofType:"lproj"),
              let bundle=Bundle(path:path) else {return key}
        return bundle.localizedString(forKey:key,value:key,table:"Localizable")
    }
}
