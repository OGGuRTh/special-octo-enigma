import SwiftUI
import UIKit



struct TweaksView: View {
    @ObservedObject var mgr: SwissKnifeManager
    @AppStorage("selectedExploitEngine") private var selectedExploitRaw: String = ExploitEngine.darkSword.rawValue

    private var selectedExploit: ExploitEngine {
        ExploitEngine(rawValue: selectedExploitRaw) ?? .darkSword
    }

    private func supports(_ feature: ExploitFeature) -> Bool {
        selectedExploit.supports(feature, sandboxReady: mgr.sbxready)
    }

    var body: some View {
        NavigationView {
            List {
                authorBannerSection
                customizationModulesSection
                actionsSection
            }
            .navigationTitle("Модификации")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }



    private var authorBannerSection: some View {
        Section {
            HStack {
                Spacer()
                AuthorBannerView()
                Spacer()
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
        }
    }

    private var customizationModulesSection: some View {
        Section {
            if supports(.passcode) {
                NavigationLink(destination: PasscodeView(mgr: mgr)) {
                    tweakRow(title: "Темы код-пароля", subtitle: "Инструкция: замена кнопок набора и калибровка сетки", iconName: "circle.grid.3x3.fill", color: .blue)
                }
            }
            if supports(.dialer) {
                NavigationLink(destination: DialerView(mgr: mgr)) {
                    tweakRow(title: "Картинки клавиш звонилки", subtitle: "Инструкция: разделение изображения на клавиши телефона", iconName: "phone.circle.fill", color: .teal)
                }
            }
            if supports(.wallpapers) {
                NavigationLink(destination: PosterView(mgr: mgr)) {
                    tweakRow(title: "Обои и постеры (PosterBoard)", subtitle: "Инструкция: установка пакетов и сброс экранов", iconName: "photo.stack.fill", color: .purple)
                }
            }
            if supports(.fonts) {
                NavigationLink(destination: FontCustomizerView(mgr: mgr)) {
                    tweakRow(title: "Системный шрифт", subtitle: "Инструкция: внедрение кастомных шрифтов OpenType / TrueType", iconName: "textformat.size", color: .orange)
                }
            }
            if supports(.lockscreenFootnote) {
                NavigationLink(destination: LockscreenFootnoteView(mgr: mgr)) {
                    tweakRow(title: "Подпись экрана блокировки", subtitle: "Инструкция: кастомная текстовая строка под полосой Home Bar", iconName: "character.cursor.ibeam", color: .green)
                }
            }
            if ExploitFeature.allCases.allSatisfy({ !supports($0) }) {
                ActionRowLabel(
                    title: "Нет доступных модификаций",
                    subtitle: "Выбранный движок не подтвердил запись системных файлов на этом устройстве.",
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange
                )
            }
        } header: {
            Text("Доступные модули")
        } footer: {
            Text(L("Список зависит от реальных возможностей движка %@.", selectedExploit.rawValue))
        }
    }

    private var actionsSection: some View {
        Section {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                mgr.respring()
            } label: {
                ActionRowLabel(
                    title: "Быстрый перезапуск UI (Respring)",
                    systemImage: "arrow.clockwise.circle.fill",
                    tint: .blue,
                    titleColor: .blue
                )
            }
        } header: {
            Text("Действия")
        } footer: {
            Text("Инструкция: после применения любых настроек используйте Respring для обновления кэшей интерфейса.")
        }
    }



    private func tweakRow(title: String, subtitle: String, iconName: String, color: Color) -> some View {
        ActionRowLabel(title: title, subtitle: subtitle, systemImage: iconName, tint: color)
    }
}
