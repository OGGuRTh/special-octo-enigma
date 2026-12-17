















import Foundation
import SwiftUI

@inline(__always)
nonisolated func L(_ key: String) -> String {
    String(localized: String.LocalizationValue(key))
}

@inline(__always)
nonisolated func L(_ key: String, _ args: CVarArg...) -> String {
    let format = String(localized: String.LocalizationValue(key))
    return String(format: format, arguments: args)
}



struct AppLocalization {
    static var systemLanguageCode: String {
        let preferredLanguage = Locale.preferredLanguages.first ?? "en"
        let code = String(preferredLanguage.prefix(2)).lowercased()

        let supportedLanguages = ["ru", "en", "zh-Hans", "es", "hi", "ar", "fr", "bn", "pt-BR", "ur"]
        if code == "zh" { return "zh-Hans" }
        if code == "pt" { return "pt-BR" }
        if supportedLanguages.contains(code) {
            return code
        }
        return "en"
    }
}

func applyAppLanguage(_ languageCode: String) {
    UserDefaults.standard.set([languageCode], forKey: "AppleLanguages")
    UserDefaults.standard.synchronize()
}
