import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum method: String, CaseIterable {
    case vfs = "VFS"
    case sbx = "SBX"
    case hybrid = "Hybrid"
}

enum fmAppsDisplayMode: String, CaseIterable {
    case UUID = "UUID"
    case bundleID = "Bundle ID"
    case appName = "Название программы"
}

enum logsdisplaymode: String, CaseIterable {
    case tabs = "Во вкладках"
    case toolbar = "В панели инструментов"
    case content = "На главном экране"
}

struct SettingsView: View {
    @EnvironmentObject var mgr: SwissKnifeManager

    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @AppStorage("keepAlive") private var keepAlive: Bool = false
    @AppStorage("stashKRW") private var stashKRW: Bool = false
    @AppStorage("keepSpringBoardRemoteCallAliveIOS16") private var keepSpringBoardRemoteCallAliveIOS16: Bool = false

    @AppStorage("logsdisplaymode") private var selectedlogdisplaymode: logsdisplaymode = .toolbar
    @AppStorage("loggerNoBS") private var loggerNoBS: Bool = true

    @AppStorage("showFMInTabs") private var showFMInTabs: Bool = true
    @AppStorage("selectedFMAppsDisplayMode") private var selectedFMAppsDisplayMode: fmAppsDisplayMode = .appName
    @AppStorage("fmRecursiveSearch") private var fmRecursiveSearch: Bool = false
    @AppStorage("rcDockUnlimited") private var rcDockUnlimited: Bool = false

    @State private var dlingkcache: Bool = false
    @State private var showkcacheimport: Bool = false
    @State private var importingkcache: Bool = false
    @State private var showkcachetips: Bool = false
    @State private var stashingKRWNow: Bool = false
    @State private var kcacheErrorMessage: String? = nil

    var body: some View {
        NavigationView {
            List {
                aboutSection
                exploitMethodSection
                kernelcacheSection
                applicationPreferencesSection
                fileManagerPreferencesSection
                remoteCallSection
            }
            .navigationTitle("Настройки")
            .fileImporter(
                isPresented: $showkcacheimport,
                allowedContentTypes: [.data],
                allowsMultipleSelection: false
            ) { result in
                handleKernelcacheImport(result: result)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var aboutSection: some View {
        Section {
            AppInfoCell()
        } header: {
            HeaderLabel(text: "О программе", icon: "info.circle")
        }
    }

    private var exploitMethodSection: some View {
        Section {
            Picker("", selection: $selectedMethod) {
                ForEach(method.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            HeaderLabel(text: "Метод эксплойта", icon: "ant")
        } footer: {
            Text("Инструкция: выберите режим обхода ограничений системы. Для большинства устройств рекомендуется Hybrid.")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    private var kernelcacheSection: some View {
        Section {
            if !mgr.hasOffsets {
                Button {
                    fetchKernelcachePipeline()
                } label: {
                    ActionRowLabel(
                        title: dlingkcache ? "Загрузка кэша ядра..." : "Загрузить Kernelcache",
                        systemImage: "arrow.down.circle.fill",
                        isBusy: dlingkcache
                    )
                }
                .disabled(dlingkcache || !mgr.dsready)

                Button {
                    guard !importingkcache else { return }
                    showkcacheimport = true
                } label: {
                    ActionRowLabel(
                        title: "Импортировать файл Kernelcache",
                        systemImage: "square.and.arrow.down.fill",
                        tint: .indigo,
                        isBusy: importingkcache
                    )
                }
                .disabled(dlingkcache || importingkcache)

                Button {
                    withAnimation { showkcachetips.toggle() }
                } label: {
                    ActionRowLabel(
                        title: showkcachetips ? "Скрыть подсказку" : "Инструкция по ручной выгрузке",
                        systemImage: "lightbulb.fill",
                        tint: .orange
                    )
                }

                if dlingkcache || importingkcache || kcacheErrorMessage != nil {
                    RunningProgressBar(
                        isSuccess: mgr.hasOffsets,
                        isError: kcacheErrorMessage != nil,
                        errorMessage: kcacheErrorMessage,
                        isActive: dlingkcache || importingkcache,
                        onDismiss: { kcacheErrorMessage = nil }
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
            } else {
                ActionRowLabel(
                    title: "Смещения кэша ядра активны",
                    systemImage: "checkmark.shield.fill",
                    tint: .green,
                    titleColor: .green
                )

                Button(role: .destructive) {
                    Alertinator.shared.alert(
                        title: "Сбросить Kernelcache?",
                        body: "Все загруженные смещения и кэш ядра будут удалены. Потребуется повторная инициализация.",
                        actionLabel: "Удалить",
                        action: { clearKcacheData() }
                    )
                } label: {
                    ActionRowLabel(
                        title: "Удалить Kernelcache и сбросить смещения",
                        systemImage: "trash.fill",
                        tint: .red,
                        titleColor: .red
                    )
                }
            }
        } header: {
            HeaderLabel(text: "Кэш ядра (Kernelcache)", icon: "cpu")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if showkcachetips {
                    Text("1. Скачайте утилиту ipsw (github.com/blacktop/ipsw)\n2. Извлеките ядро: ./ipsw extract --kernel <ipsw>\n3. Импортируйте полученный файл через кнопку выше.")
                        .foregroundColor(.secondary)
                        .padding(.vertical, 2)
                }
                Text("Инструкция: наличие оффсетов ядра необходимо для прямого доступа к закрытым разделам системы.")
            }
        }
    }

    private var applicationPreferencesSection: some View {
        Section {
            Toggle("Работа в фоне (Keep Alive)", isOn: $keepAlive)
            Toggle("Компактный вывод журнала (без разделителей)", isOn: $loggerNoBS)

            Picker("Отображение журнала", selection: $selectedlogdisplaymode) {
                ForEach(logsdisplaymode.allCases, id: \.self) { mode in
                    Text(L(mode.rawValue)).tag(mode)
                }
            }
            .pickerStyle(.menu)
        } header: {
            HeaderLabel(text: "Приложение", icon: "gearshape")
        } footer: {
            Text("Инструкция: фоновый режим удерживает активные соединения эксплойта после сворачивания программы.")
        }
    }

    private var fileManagerPreferencesSection: some View {
        Section {
            Picker("Отображение названий программ", selection: $selectedFMAppsDisplayMode) {
                ForEach(fmAppsDisplayMode.allCases, id: \.self) { mode in
                    Text(L(mode.rawValue)).tag(mode)
                }
            }
            .pickerStyle(.menu)

            Toggle("Рекурсивный поиск в проводнике", isOn: $fmRecursiveSearch)
            Toggle("Отображать проводник в нижней панели", isOn: $showFMInTabs)
        } header: {
            HeaderLabel(text: "Файловый менеджер", icon: "folder")
        }
    }

    private var remoteCallSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Кэшировать примитивы KRW (Stash)", isOn: $stashKRW)
                Toggle("Удерживать вызовы SpringBoard (iOS 16)", isOn: $keepSpringBoardRemoteCallAliveIOS16)

                Button {
                    stashKRWPipeline()
                } label: {
                    ActionRowLabel(
                        title: stashingKRWNow ? "Кэширование в launchd..." : "Отправить примитивы в launchd сейчас",
                        systemImage: "tray.and.arrow.down.fill",
                        tint: .teal,
                        isBusy: stashingKRWNow
                    )
                }
                .disabled(!mgr.dsready || mgr.rcrunning || stashingKRWNow)

                Toggle("Разрешить больше 10 иконок в Dock", isOn: $rcDockUnlimited)
            }
            .padding(.vertical, 4)
        } header: {
            HeaderLabel(text: "Системные инъекции (RemoteCall)", icon: "syringe")
        } footer: {
            Text("Инструкция: функции прямого вызова системных демонов через launchd.")
        }
    }

    private func fetchKernelcachePipeline() {
        guard !dlingkcache else { return }
        dlingkcache = true
        kcacheErrorMessage = nil

        DispatchQueue.global(qos: .userInitiated).async {
            let fetched = fetchkcache()
            if fetched {
                let dlkc = dlkcache()
                DispatchQueue.main.async {
                    self.mgr.hasOffsets = dlkc
                    self.dlingkcache = false
                    if !dlkc {
                        self.kcacheErrorMessage = L("Не удалось извлечь смещения из кэша")
                    }
                }
                return
            }
            DispatchQueue.main.async {
                self.mgr.hasOffsets = false
                self.dlingkcache = false
                self.kcacheErrorMessage = L("Ошибка загрузки файла Kernelcache")
            }
        }
    }

    private func handleKernelcacheImport(result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            importingkcache = true
            kcacheErrorMessage = nil

            DispatchQueue.global(qos: .userInitiated).async {
                var ok = false
                let shouldStopAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if shouldStopAccess { url.stopAccessingSecurityScopedResource() }
                }
                let fm = FileManager.default
                if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
                    let dest = docs.appendingPathComponent("kernelcache")
                    do {
                        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                        try fm.copyItem(at: url, to: dest)
                        ok = dlkcache()
                    } catch {
                        ok = false
                    }
                }
                DispatchQueue.main.async {
                    self.mgr.hasOffsets = ok
                    self.importingkcache = false
                    if !ok {
                        self.kcacheErrorMessage = L("Ошибка обработки импортированного файла")
                    }
                }
            }
        case .failure(let error):
            kcacheErrorMessage = error.localizedDescription
        }
    }

    private func stashKRWPipeline() {
        guard !stashingKRWNow else { return }
        stashingKRWNow = true

        mgr.stashKRWToLaunchd { success in
            self.stashingKRWNow = false
            Alertinator.shared.alert(
                title: success ? "Успешно" : "Ошибка",
                body: success ? "Примитивы KRW успешно зафиксированы в launchd." : (self.mgr.rcLastError ?? "Неизвестная ошибка инъекции"),
                actionLabel: "ОК",
                action: {}
            )
        }
    }

    private func clearKcacheData() {
        let fm = FileManager.default
        UserDefaults.standard.removeObject(forKey: "swissknife.kernelcache_path")
        UserDefaults.standard.removeObject(forKey: "swissknife.kernelcache_size")
        UserDefaults.standard.removeObject(forKey: "lara.kernelcache_path")
        UserDefaults.standard.removeObject(forKey: "lara.kernelcache_size")

        if let docsPath = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let kernelcacheDocPath = docsPath.appendingPathComponent("kernelcache")
            try? fm.removeItem(at: kernelcacheDocPath)
        }
        mgr.hasOffsets = false
        kcacheErrorMessage = nil
    }
}
