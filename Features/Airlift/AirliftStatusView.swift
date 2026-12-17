import Combine
import Network
import SwiftUI
import UniformTypeIdentifiers

struct AirliftStatusView: View {
    @ObservedObject var mgr: SwissKnifeManager
    @StateObject private var pairingController = PairingController.shared
    @ObservedObject private var networkStatus = NetworkStatus.shared

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    @State private var showFileImporter = false
    @State private var hasValidFile = false
    @State private var fileSizeStr: String = L("%@ байт", "0")
    @State private var isCheckingFile = false
    @State private var showPairingInstruction = false
    @State private var hasFileExists: Bool = false
    @State private var validationFailureCount: Int = 0
    @State private var isValidationHalted = false
    @State private var showILoaderInstruction = false
    @State private var showActions = false
    @StateObject private var wifiMonitor = WiFiConnectionMonitor.shared
    @State private var validationTask: Task<Void, Never>? = nil

    private var isStandardWiFiMode: Bool {
        wifiMonitor.isConnected && networkStatus.isVPNActive
    }

    private var isOfflineVPNMode: Bool {
        !wifiMonitor.isConnected && !wifiMonitor.isCellularConnected && networkStatus.isVPNActive
    }

    private var isCellularConflictMode: Bool {
        !wifiMonitor.isConnected && wifiMonitor.isCellularConnected && networkStatus.isVPNActive
    }

    private var isNetworkReadyForExploit: Bool {
        isStandardWiFiMode || isOfflineVPNMode
    }

    var body: some View {
        Section(header: HeaderLabel(text: "Сетевой туннель & Сопряжение", icon: "network")) {
            VStack(spacing: 14) {
                networkStatusCard

                if !wifiMonitor.isConnected && !isOfflineVPNMode {
                    cellularTutorialCard
                }

                vpnStatusCard

                if !networkStatus.isVPNActive {
                    Button {
                        openLocalDevVPNOrAppStore()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "shield.lefthalf.filled")
                            Text("Открыть LocalDevVPN")
                                .fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.bold())
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Color.orange.opacity(0.15))
                        .foregroundColor(.orange)
                        .cornerRadius(10)
                    }
                    .buttonStyle(FluidPressButtonStyle())
                    .padding(.vertical, 2)
                }

                pairingFileStatusCard

                if let pin = pairingController.pairingPIN {
                    pinCodeCard(pin: pin)
                }

                pairingManagementSection
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color(.separator), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.04), radius: 10, x: 0, y: 4)
            )
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .hideRowSeparatorCompat()
        }
        .onAppear {
            let path = PairingController.pairingFilePath()
            let fileExists = FileManager.default.fileExists(atPath: path)
            hasFileExists = fileExists
            showActions = !fileExists

            if !hasValidFile && !isValidationHalted {
                startValidationLoop()
            }
        }
        .onDisappear {
            validationTask?.cancel()
            validationTask = nil
        }
        .compatibleOnChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                isValidationHalted = false
                validationFailureCount = 0
                if !hasValidFile {
                    startValidationLoop()
                }
            }
        }
        .compatibleOnChange(of: wifiMonitor.isConnected) { _, isConnected in
            if !isConnected {
                showPairingInstruction = false
            }
            isValidationHalted = false
            validationFailureCount = 0
            if isNetworkReadyForExploit && !hasValidFile {
                startValidationLoop()
            }
        }
        .compatibleOnChange(of: wifiMonitor.isCellularConnected) { _, isCellular in
            isValidationHalted = false
            validationFailureCount = 0
            if !isCellular && networkStatus.isVPNActive && !wifiMonitor.isConnected {
                startValidationLoop()
            }
        }
        .compatibleOnChange(of: networkStatus.isVPNActive) { _, isVPNActive in
            hasValidFile = false
            validationFailureCount = 0
            isValidationHalted = false
            if isVPNActive && isNetworkReadyForExploit {
                startValidationLoop()
            }
        }
        .compatibleOnChange(of: hasValidFile) { _, isValid in
            if isValid && isNetworkReadyForExploit {
                validationFailureCount = 0
                isValidationHalted = false
                showActions = false
                validationTask?.cancel()
                validationTask = nil
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [UTType.propertyList, UTType.data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }

                let canonical = PairingController.syncCanonicalPairingFile(from: url.path)
                let size = (try? FileManager.default.attributesOfItem(atPath: canonical)[.size] as? Int64) ?? 0
                let isValid = PairingController.isPairingFileValid(at: canonical)

                hasFileExists = true
                fileSizeStr = L("%@ байт", String(size))
                hasValidFile = isValid
                validationFailureCount = 0
                isValidationHalted = false
                showActions = !isValid

                if isValid && isNetworkReadyForExploit {
                    showDirectiveClose()
                } else {
                    startValidationLoop()
                }
            case .failure(let error):
                print("Ошибка импорта: \(Logger.russianDescription(of: error))")
            }
        }
    }



    @ViewBuilder
    private var networkStatusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(networkStatusColor.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: networkStatusIcon)
                    .foregroundColor(networkStatusColor)
                    .font(.system(size: 15, weight: .semibold))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(networkTitleText)
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                Text(networkSubtitleText)
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Circle()
                .fill(networkStatusColor)
                .frame(width: 7, height: 7)
        }
    }

    @ViewBuilder
    private var cellularTutorialCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: isCellularConflictMode ? "exclamationmark.triangle.fill" : "antenna.radiowaves.left.and.right")
                    .foregroundColor(isCellularConflictMode ? .orange : .blue)
                    .font(.system(size: 14, weight: .semibold))

                Text("Как запустить без Wi-Fi (через сотовую сеть)")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)

                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                cellularStepRow(step: "1", text: "Включите **мобильную сеть**, если рядом нет Wi-Fi.", isDone: wifiMonitor.isCellularConnected || networkStatus.isVPNActive, isActive: !wifiMonitor.isCellularConnected && !networkStatus.isVPNActive)
                cellularStepRow(step: "2", text: "Включите **LocalDevVPN** при активной мобильной сети.", isDone: networkStatus.isVPNActive, isActive: wifiMonitor.isCellularConnected && !networkStatus.isVPNActive)
                cellularStepRow(step: "3", text: "**Отключите мобильную сеть** в пункте управления.", isDone: isOfflineVPNMode, isActive: isCellularConflictMode)

                if isCellularConflictMode {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.system(size: 13, weight: .semibold))
                        Text("Выключите сотовые данные для работы туннеля.")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.orange)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.1))
                    .cornerRadius(10)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isCellularConflictMode ? Color.orange.opacity(0.06) : Color.blue.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isCellularConflictMode ? Color.orange.opacity(0.2) : Color.blue.opacity(0.12), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var vpnStatusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(vpnStatusColor.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: vpnStatusIcon)
                    .foregroundColor(vpnStatusColor)
                    .font(.system(size: 15, weight: .semibold))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(networkStatus.isVPNActive ? "Local Dev VPN активен" : "Local Dev VPN отключен")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                Text(isCellularConflictMode ? "Выключите мобильную сеть" : (networkStatus.isVPNActive ? "Подсеть 10.7.x.x подключена" : "Включите подсеть 10.7.x.x"))
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundColor(isCellularConflictMode ? .orange : .secondary)
            }

            Spacer()

            Circle()
                .fill(vpnStatusColor)
                .frame(width: 7, height: 7)
        }
    }

    @ViewBuilder
    private var pairingFileStatusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(pairingStatusColor.opacity(0.12))
                    .frame(width: 36, height: 36)

                if isCheckingFile {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .orange))
                        .scaleEffect(0.8)
                } else {
                    Image(systemName: pairingStatusIcon)
                        .foregroundColor(pairingStatusColor)
                        .font(.system(size: 15, weight: .semibold))
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(statusText)
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                Text(hasValidFile && isNetworkReadyForExploit ? L("Размер кеша: %@", fileSizeStr) : subtitleText)
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Circle()
                .fill(pairingStatusColor)
                .frame(width: 7, height: 7)
        }
    }

    @ViewBuilder
    private func pinCodeCard(pin: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: "key.fill")
                    .foregroundColor(.blue)
                    .font(.system(size: 15, weight: .semibold))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Код подтверждения")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                Text(pin)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
            }

            Spacer()

            Button {
                UIPasteboard.general.string = pin
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.blue)
                    .padding(8)
                    .background(Circle().fill(Color.blue.opacity(0.08)))
            }
            .buttonStyle(FluidPressButtonStyle())
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.blue.opacity(0.06))
        )
    }

    @ViewBuilder
    private var pairingManagementSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showActions.toggle()
            } label: {
                HStack {
                    Image(systemName: "link.circle.fill")
                        .foregroundColor(.accentColor)
                        .font(.system(size: 15, weight: .semibold))
                    Text("Управление сопряжением")
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: showActions ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(FluidPressButtonStyle())
            .transaction { $0.animation = nil }

            if showActions {
                VStack(spacing: 10) {
                    Button {
                        guard wifiMonitor.isConnected else { return }

                        if pairingController.running {
                            pairingController.softCancel()
                            showPairingInstruction = false
                        } else {
                            validationTask?.cancel()
                            validationTask = nil
                            showPairingInstruction = true
                            hasValidFile = false
                            validationFailureCount = 0
                            isValidationHalted = false
                            Task {
                                do {
                                    let path = try await pairingController.startAndWait()
                                    let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
                                    let isValid = PairingController.isPairingFileValid(at: path)
                                    hasFileExists = true
                                    fileSizeStr = L("%@ байт", String(size))
                                    hasValidFile = isValid
                                    validationFailureCount = 0
                                    isValidationHalted = false
                                    if isValid && isNetworkReadyForExploit {
                                        showDirectiveClose()
                                    } else {
                                        startValidationLoop()
                                    }
                                } catch {
                                    print("Ошибка сопряжения: \(Logger.russianDescription(of: error))")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Spacer()
                            Image(systemName: pairingController.running ? "stop.circle.fill" : "play.circle.fill")
                                .font(.system(size: 15, weight: .semibold))
                            Text(pairingController.running ? "Остановить сопряжение" : "Получить файл через настройки")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(
                            (wifiMonitor.isConnected ? (pairingController.running ? Color.red : Color.blue) : Color.gray)
                        )
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(FluidPressButtonStyle())
                    .disabled(!wifiMonitor.isConnected)

                    if !wifiMonitor.isConnected {
                        Text("Требуется Wi-Fi. Без Wi-Fi используйте импорт файла ниже.")
                            .font(.system(size: 11.5, design: .rounded))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 4)
                    }

                    if showPairingInstruction && wifiMonitor.isConnected {
                        VStack(alignment: .center, spacing: 10) {
                            HStack(spacing: 4) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                Text("Только для iOS 27")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundColor(.orange)
                            }

                            Text("Инструкция по сопряжению:")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(.secondary)

                            VStack(alignment: .leading, spacing: 8) {
                                instructionStep(number: "1", text: "Подключитесь к Wi-Fi и включите Local Dev VPN.")
                                instructionStep(number: "2", text: "Откройте **Настройки** > **Конфиденциальность и безопасность** > **Режим разработчика**.")
                                instructionStep(number: "3", text: "Нажмите **Pair with Swiss Knife** и введите PIN-код.")
                            }

                            Button {
                                if let url = URL(string: "App-Prefs:") {
                                    if UIApplication.shared.canOpenURL(url) {
                                        UIApplication.shared.open(url, options: [:], completionHandler: nil)
                                        return
                                    }
                                }
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "gearshape.fill")
                                    Text("Открыть настройки")
                                }
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.blue)
                                )
                            }
                            .buttonStyle(FluidPressButtonStyle())
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.secondary.opacity(0.06))
                        )
                        .transaction { $0.animation = nil }
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        HStack(spacing: 6) {
                            Spacer()
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 15, weight: .semibold))
                            Text("Импортировать файл сопряжения")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Color.purple)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(FluidPressButtonStyle())

                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            showILoaderInstruction.toggle()
                        } label: {
                            HStack {
                                Image(systemName: "questionmark.circle")
                                    .foregroundColor(.accentColor)
                                Text("Как получить файл через iLoader?")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundColor(.primary)
                                Spacer()
                                Image(systemName: showILoaderInstruction ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(FluidPressButtonStyle())
                        .transaction { $0.animation = nil }

                        if showILoaderInstruction {
                            VStack(alignment: .leading, spacing: 6) {
                                instructionStep(number: "1", text: "В программе **iLoader** нажмите **«Файлы сопряжения»**.")
                                instructionStep(number: "2", text: "Нажмите **«Экспорт»** и перекиньте файл на телефон.")
                                instructionStep(number: "3", text: "Импортируйте файл с помощью кнопки выше.")
                            }
                            .padding(.top, 4)
                            .font(.system(size: 12.5, design: .rounded))
                            .transaction { $0.animation = nil }
                        }
                    }
                    .transaction { $0.animation = nil }
                }
                .padding(.top, 6)
                .padding(.bottom, 4)
                .clipped()
            }
        }
        .padding(.horizontal, 4)
    }



    private var networkStatusIcon: String {
        if wifiMonitor.isConnected {
            return "wifi"
        } else if isOfflineVPNMode {
            return "bolt.shield.fill"
        } else if wifiMonitor.isCellularConnected {
            return "antenna.radiowaves.left.and.right"
        } else {
            return "wifi.slash"
        }
    }

    private var networkStatusColor: Color {
        if wifiMonitor.isConnected || isOfflineVPNMode {
            return .green
        } else if isCellularConflictMode {
            return .orange
        } else if wifiMonitor.isCellularConnected {
            return .blue
        } else {
            return .orange
        }
    }

    private var networkTitleText: String {
        if wifiMonitor.isConnected {
            return L("Wi-Fi сеть подключена")
        } else if isOfflineVPNMode {
            return L("Автономный туннель активен")
        } else if isCellularConflictMode {
            return L("Отключите мобильную сеть!")
        } else if wifiMonitor.isCellularConnected {
            return L("Мобильная сеть")
        } else {
            return L("Нет подключения к Wi-Fi")
        }
    }

    private var networkSubtitleText: String {
        if wifiMonitor.isConnected {
            return L("Беспроводной интерфейс доступен")
        } else if isOfflineVPNMode {
            return L("Wi-Fi и сотовая сеть выключены • Работа через VPN")
        } else if isCellularConflictMode {
            return L("Выключите сотовые данные, оставив LocalDevVPN включенным")
        } else if wifiMonitor.isCellularConnected {
            return L("Запустите LocalDevVPN и затем выключите мобильную сеть")
        } else {
            return L("Подключитесь к Wi-Fi или используйте сотовую сеть")
        }
    }

    private var vpnStatusIcon: String {
        networkStatus.isVPNActive ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
    }

    private var vpnStatusColor: Color {
        if networkStatus.isVPNActive {
            return isCellularConflictMode ? .orange : .green
        } else {
            return .orange
        }
    }

    private var pairingStatusIcon: String {
        if hasValidFile && isNetworkReadyForExploit {
            return "checkmark.seal.fill"
        } else if validationFailureCount >= 5 {
            return "xmark.octagon.fill"
        } else if isCellularConflictMode {
            return "antenna.radiowaves.left.and.right.slash"
        } else {
            return "exclamationmark.circle.fill"
        }
    }

    private var pairingStatusColor: Color {
        if hasValidFile && isNetworkReadyForExploit {
            return .green
        } else if validationFailureCount >= 5 {
            return .red
        } else {
            return .orange
        }
    }

    private var statusText: String {
        if isCellularConflictMode {
            return L("Ожидание отключения сотовой сети")
        } else if !wifiMonitor.isConnected && !networkStatus.isVPNActive {
            return wifiMonitor.isCellularConnected ? L("Запустите Local Dev VPN...") : L("Ожидание Wi-Fi или сотовой сети")
        } else if !networkStatus.isVPNActive {
            return L("Ожидание Local Dev VPN...")
        } else if isCheckingFile {
            return L("Проверка работоспособности файла...")
        } else if hasValidFile {
            return L("Файл сопряжения активен")
        } else if validationFailureCount >= 5 {
            return L("Неверный файл")
        } else {
            return hasFileExists ? L("Проверка файла сопряжения...") : L("Ожидание файла сопряжения...")
        }
    }

    private var subtitleText: String {
        if isCellularConflictMode {
            return L("Отключите мобильные данные, чтобы туннель заработал")
        } else if !wifiMonitor.isConnected && !networkStatus.isVPNActive {
            return wifiMonitor.isCellularConnected
                ? L("Включите подсеть 10.7.x.x, затем выключите сотовую сеть")
                : L("Подключитесь к Wi-Fi или следуйте инструкции выше")
        } else if !networkStatus.isVPNActive {
            return L("Включите подсеть 10.7.x.x для проверки")
        } else if validationFailureCount >= 5 {
            return L("Если уверены, что файл верный, перезагрузите телефон")
        } else if hasFileExists {
            return L("Проверка файла сопряжения...")
        } else {
            return L("Импортируйте или создайте файл сопряжения")
        }
    }



    private func startValidationLoop() {
        guard !hasValidFile && !isValidationHalted && !pairingController.running else { return }
        validationTask?.cancel()

        validationTask = Task {
            while !Task.isCancelled && !isValidationHalted && !hasValidFile {
                let canTestLive = isNetworkReadyForExploit
                await performLiveValidation(forceLive: canTestLive)

                if hasValidFile || isValidationHalted || Task.isCancelled {
                    break
                }

                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func performLiveValidation(forceLive: Bool) async {
        guard isNetworkReadyForExploit else {
            isCheckingFile = false
            return
        }

        let path = PairingController.pairingFilePath()
        let fm = FileManager.default
        let fileExists = fm.fileExists(atPath: path)
        hasFileExists = fileExists
        showActions = !fileExists

        guard fileExists,
              let attrs = try? fm.attributesOfItem(atPath: path),
              let size = attrs[.size] as? Int64, size > 0 else {
            hasValidFile = false
            fileSizeStr = L("%@ байт", "0")
            isCheckingFile = false
            validationFailureCount += 1
            if validationFailureCount >= 5 {
                isValidationHalted = true
            }
            return
        }

        guard forceLive && networkStatus.isVPNActive else {
            let isValid = PairingController.isPairingFileValid(at: path)
            hasValidFile = isValid
            fileSizeStr = L("%@ байт", String(size))
            isCheckingFile = false
            if !isValid {
                validationFailureCount += 1
                if validationFailureCount >= 5 {
                    isValidationHalted = true
                }
            }
            return
        }

        isCheckingFile = true
        let isLiveWorking = await PairingController.testPairingFileLive(at: path)

        hasValidFile = isLiveWorking
        fileSizeStr = L("%@ байт", String(size))
        isCheckingFile = false

        if isLiveWorking {
            validationFailureCount = 0
            isValidationHalted = false
            showDirectiveClose()
        } else {
            validationFailureCount += 1
            if validationFailureCount >= 5 {
                isValidationHalted = true
            }
        }
    }

    private func showDirectiveClose() {
        showPairingInstruction = false
        showActions = false
    }

    private func openLocalDevVPNOrAppStore() {
        if let url = URL(string: "localdevvpn://") {
            UIApplication.shared.open(url, options: [:]) { success in
                if !success {
                    if let appStoreURL = URL(string: "https://apps.apple.com/ru/app/localdevvpn/id6755608044") {
                        UIApplication.shared.open(appStoreURL, options: [:], completionHandler: nil)
                    }
                }
            }
        }
    }



    @ViewBuilder
    private func cellularStepRow(step: String, text: String, isDone: Bool, isActive: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ZStack {
                Circle()
                    .fill(isDone ? Color.green : (isActive ? Color.orange : Color.secondary.opacity(0.3)))
                    .frame(width: 16, height: 16)

                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                } else {
                    Text(step)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
            }

            Text(.init(text))
                .font(.system(size: 12.5, design: .rounded))
                .foregroundColor(isDone ? .secondary : .primary)
                .multilineTextAlignment(.leading)
        }
    }

    @ViewBuilder
    private func instructionStep(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.blue))

            Text(.init(text))
                .font(.system(size: 12.5, design: .rounded))
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)
        }
    }
}

final class WiFiConnectionMonitor: ObservableObject {
    static let shared = WiFiConnectionMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "WiFiConnectionMonitorQueue")

    @Published var isConnected: Bool = false
    @Published var isCellularConnected: Bool = false

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isConnected = path.usesInterfaceType(.wifi)
                self?.isCellularConnected = path.usesInterfaceType(.cellular)
            }
        }
        monitor.start(queue: queue)
    }
}
