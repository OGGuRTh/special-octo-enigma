import AirliftFFI
import Darwin
import SwiftUI

struct AppLanguagePickerView: View {
    @Binding var selectedLanguage: String
    @Environment(\.dismiss) private var dismiss

    private let languages = [
        ("Русский (RU)", "ru"),
        ("English (EN)", "en"),
        ("中文 (ZH)", "zh-Hans"),
        ("Español (ES)", "es"),
        ("हिन्दी (HI)", "hi"),
        ("العربية (AR)", "ar"),
        ("Français (FR)", "fr"),
        ("বাংলা (BN)", "bn"),
        ("Português (PT)", "pt-BR"),
        ("اردو (UR)", "ur")
    ]

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Выберите язык")) {
                    ForEach(languages, id: \.1) { name, code in
                        Button {
                            selectedLanguage = code
                            dismiss()
                        } label: {
                            HStack {
                                Text(name)
                                    .foregroundColor(.primary)
                                Spacer()
                                if selectedLanguage == code {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                        .font(.body.weight(.semibold))
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Язык приложения")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}


