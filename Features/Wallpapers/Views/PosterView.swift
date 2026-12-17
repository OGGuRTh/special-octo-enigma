import AirliftFFI
import Compression
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PosterView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var mgr: SwissKnifeManager
    @ObservedObject private var posterMgr = PosterManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("selectedExploitEngine") private var selectedExploitRaw: String = "DarkSword"
    @AppStorage(PosterRestoreEngine.containerUUIDDefaultsKey) private var posterRestoreContainerUUID: String = ""

    init(mgr: SwissKnifeManager) { self.mgr = mgr }

    @State private var showFilePicker = false
    @State private var isReadingPosterUUID = false
    @State private var activeInstruction: PosterInstructionType? = nil
    @State private var showPurgeConfirmation = false
    @State private var errorMessage: String? = nil
    @State private var isSuccessFinished: Bool = false
    @State private var showProgressBar: Bool = false
    @State private var isOptimizingTendies: Bool = false
    @State private var tendiesReport: String? = nil

    private var theme: PosterAdaptivePalette {
        PosterAdaptivePalette(isDark: colorScheme == .dark)
    }

    private var isAirliftMode: Bool {
        PasscodeConstants.isAirliftMode
    }

    private var isEscapeMode: Bool {
        selectedExploitRaw == "Escape"
    }

    private var isWorseQueryMode: Bool {
        selectedExploitRaw == "WorseQuery"
    }

    private var isHotd0gMode: Bool {
        selectedExploitRaw == "hotd0g"
    }

    private var isPosterRestoreMode: Bool {
        selectedExploit == .posterRestore
    }

    private var isJailbreakMode: Bool {
        selectedExploitRaw == "Jailbreak" || selectedExploitRaw == "Root" || PosterJailbreakHelper.hasRootPrivileges
    }

    private var selectedExploit: ExploitEngine {
        ExploitEngine(rawValue: selectedExploitRaw) ?? .darkSword
    }

    private var usesDedicatedContainerResolver: Bool {
        isEscapeMode || isWorseQueryMode || isHotd0gMode || isPosterRestoreMode
    }



    private func withAppHashIfNeeded(_ action: @escaping () -> Void) {
        if isPosterRestoreMode {
            guard PosterRestoreEngine.normalizedContainerUUID(posterRestoreContainerUUID) != nil else {
                withAnimation(PosterFluidSpring.smooth) {
                    showProgressBar = true
                    errorMessage = PosterRestoreError.invalidContainerUUID.errorDescription
                }
                return
            }
            action()
        } else if usesDedicatedContainerResolver {
            action()
        } else {
            posterMgr.fetchAppHash(completion: action)
        }
    }

    private var canRunPosterActions: Bool {
        selectedExploit.supports(.wallpapers, sandboxReady: mgr.sbxready)
    }

    private var canPurgeWallpapers: Bool {
        canRunPosterActions && selectedExploit != .airlift && !isPosterRestoreMode
    }

    @ViewBuilder
    private func badgeRowLabel(_ title: String, icon: String, tint: Color, textColor: Color = .primary, isSemibold: Bool = false) -> some View {
        ActionRowLabel(title: title, systemImage: icon, tint: tint, titleColor: textColor, isEmphasized: isSemibold)
    }

    @ViewBuilder
    private var contentForm: some View {
        Form {
            if !canRunPosterActions {
                Section {
                    ActionRowLabel(
                        title: "Установка обоев недоступна",
                        subtitle: L("Движок %@ не имеет подтверждённого доступа к PosterBoard. Каталог и редактор можно использовать, но системные файлы не будут изменены.", selectedExploit.rawValue),
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .orange
                    )
                }
            }

            if isPosterRestoreMode {
                Section(header: Text("PosterRestore · Beta")) {
                    ActionRowLabel(
                        title: "Экспериментальный режим для iOS 16",
                        subtitle: "Поддерживаются только descriptors. Container-пакеты и часть обоев на iOS 16 не работают; сброс и удаление через этот движок недоступны.",
                        systemImage: "flask.fill",
                        tint: .orange
                    )

                    TextField(L("UUID контейнера PosterBoard"), text: $posterRestoreContainerUUID)
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .disabled(posterMgr.isInstalling || isOptimizingTendies)

                    Button(action: readPosterRestoreUUID) {
                        ActionRowLabel(
                            title: "Прочитать UUID из Nugget",
                            subtitle: "Экспортируйте PosterBoard App Hash в Nugget, затем нажмите эту кнопку",
                            systemImage: "arrow.down.doc.fill",
                            tint: .mint,
                            isBusy: isReadingPosterUUID
                        )
                    }
                    .disabled(isReadingPosterUUID || posterMgr.isInstalling)

                    if !posterRestoreContainerUUID.isEmpty,
                       PosterRestoreEngine.normalizedContainerUUID(posterRestoreContainerUUID) != nil {
                        Label(L("UUID проверен и сохранён"), systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.footnote)
                    }
                }
            }

            Section(header: Text("Управление обоями")) {
                ZStack(alignment: .leading) {
                    NavigationLink(destination: WallpaperExploreView { url in
                        importTendies(url)
                    }) { EmptyView() }
                    .opacity(0)

                    HStack(spacing: 12) {
                        badgeRowLabel("Каталог обоев", icon: "square.grid.2x2.fill", tint: .blue)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .disabled(posterMgr.isInstalling || isOptimizingTendies)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))

                ZStack(alignment: .leading) {
                    NavigationLink(destination: TendiesEditorView(
                        canInstall: canRunPosterActions,
                        onInstall: { url in importTendies(url) }
                    )) { EmptyView() }
                    .opacity(0)

                    HStack(spacing: 12) {
                        badgeRowLabel(L("Создать обои"), icon: "photo.badge.plus", tint: .purple)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .disabled(posterMgr.isInstalling || isOptimizingTendies)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))

                Button {
                    clearState()
                    withAppHashIfNeeded {
                        showFilePicker = true
                    }
                } label: {
                    badgeRowLabel("Импорт .tendies", icon: "square.and.arrow.down.fill", tint: .indigo)
                }
                .disabled(posterMgr.isInstalling || isOptimizingTendies || !canRunPosterActions)

                if !isPosterRestoreMode {
                    Button {
                        clearState()
                        withAnimation(PosterFluidSpring.smooth) { showProgressBar = true }
                        withAppHashIfNeeded {
                            if isEscapeMode {
                            posterMgr.fixBugEscape { success, msg in
                                handleOperationResult(success: success, msg: msg, instruction: .fixBugReset)
                            }
                        } else if isWorseQueryMode {
                            posterMgr.fixBugWithDummyArchiveWorseQuery { success, msg in
                                handleOperationResult(success: success, msg: msg, instruction: .fixBugReset)
                            }
                        } else if isHotd0gMode {
                            posterMgr.fixBugHotd0g { success, msg in
                                handleOperationResult(success: success, msg: msg, instruction: .fixBugReset)
                            }
                        } else {
                            posterMgr.fixBugWithDummyArchive { success, msg in
                                handleOperationResult(success: success, msg: msg, instruction: .fixBugReset)
                            }
                        }
                    }
                } label: {
                    badgeRowLabel("Сбросить коллекции", icon: "arrow.counterclockwise.circle.fill", tint: .orange, textColor: .orange)
                }
                    .disabled(posterMgr.isInstalling || isOptimizingTendies || !canRunPosterActions)
                }

                if !isPosterRestoreMode && (!isAirliftMode || isEscapeMode || isJailbreakMode || isWorseQueryMode || isHotd0gMode) {
                    Button(role: .destructive) {
                        clearState()
                        showPurgeConfirmation = true
                    } label: {
                        badgeRowLabel("Удалить все обои", icon: "trash.fill", tint: .red, textColor: .red)
                    }
                    .disabled(posterMgr.isInstalling || isOptimizingTendies || !canPurgeWallpapers)
                }
            }

            if let tendiesReport {
                Section(header: Text(L("Результат оптимизации .tendies"))) {
                    Text(tendiesReport)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            if showProgressBar {
                Section {
                    RunningProgressBar(
                        isSuccess: isSuccessFinished,
                        isError: errorMessage != nil,
                        errorMessage: errorMessage,
                        customStatus: ((posterMgr.isInstalling || isOptimizingTendies) && !posterMgr.statusMessage.isEmpty) ? posterMgr.statusMessage : nil,
                        fraction: posterMgr.progress
                    )
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                }
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .applyiOS16ListHeaderProminence()
        .navigationTitle("Обои и постеры")
        .navigationBarTitleDisplayMode(.inline)
        .compatibleOnChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && posterMgr.isContinuousPurgeActive {
                posterMgr.stopContinuousPurgeLoop()
            }
        }
        .modifier(PurgeConfirmationModifier(isPresented: $showPurgeConfirmation) {
            clearState()
            withAnimation(PosterFluidSpring.smooth) { showProgressBar = true }
            withAppHashIfNeeded {
                if isJailbreakMode {
                    posterMgr.purgeAllSectionsJailbreak { success, msg in
                        handleOperationResult(success: success, msg: msg, instruction: .purgeAll)
                    }
                } else if isEscapeMode {
                    posterMgr.purgeAllSectionsEscape { success, msg in
                        handleOperationResult(success: success, msg: msg, instruction: .purgeAll)
                    }
                } else if isWorseQueryMode {
                    posterMgr.purgeAllSectionsWorseQuery { success, msg in
                        handleOperationResult(success: success, msg: msg, instruction: .purgeAll)
                    }
                } else if isHotd0gMode {
                    posterMgr.purgeAllSectionsHotd0g { success, msg in
                        handleOperationResult(success: success, msg: msg, instruction: .purgeAll)
                    }
                } else {
                    posterMgr.purgeAllSections { success, msg in
                        handleOperationResult(success: success, msg: msg, instruction: .purgeAll)
                    }
                }
            }
        })
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [UTType(filenameExtension: "tendies") ?? .zip, .zip],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                importTendies(url)
            case .failure(let error):
                withAnimation(PosterFluidSpring.smooth) {
                    showProgressBar = true
                    errorMessage = "Ошибка выбора файла: \(error.localizedDescription)"
                }
            }
        }
        .sheet(item: $activeInstruction) { type in
            PosterInstructionSheet(type: type) {
                _ = posterMgr.openPosterBoard()
            }
        }
    }

    var body: some View {
        contentForm
    }

    private func importTendies(_ url: URL) {
        guard !posterMgr.isInstalling, !isOptimizingTendies else { return }
        clearState()
        tendiesReport = nil
        guard canRunPosterActions else {
            withAnimation(PosterFluidSpring.smooth) {
                showProgressBar = true
                errorMessage = L("Ошибка выполнения")
            }
            return
        }

        isOptimizingTendies = true
        posterMgr.oldVal = 0
        posterMgr.currentTargetProgress = 0
        posterMgr.progress = 0.01
        posterMgr.statusMessage = L("Подготовка оптимизатора .tendies…")
        withAnimation(PosterFluidSpring.smooth) { showProgressBar = true }
        let accessing = url.startAccessingSecurityScopedResource()
        Task {
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let package = try await TendiesOptimizer.optimize(sourceURL: url) { fraction, text in
                    Task { @MainActor in
                        PosterManager.shared.setTargetProgress(fraction, text: text)
                    }
                }
                tendiesReport = package.report.displayText
                isOptimizingTendies = false
                posterMgr.oldVal = 0
                posterMgr.currentTargetProgress = 0
                posterMgr.progress = 0.01
                applyOptimizedTendies(package)
            } catch {
                isOptimizingTendies = false
                posterMgr.errorMessage = error.localizedDescription
                withAnimation(PosterFluidSpring.smooth) {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func applyOptimizedTendies(_ package: TendiesOptimizedPackage) {
        let uuid = PosterRestoreEngine.normalizedContainerUUID(posterRestoreContainerUUID)
        if isPosterRestoreMode && uuid == nil {
            try? FileManager.default.removeItem(at: package.workspaceURL)
            errorMessage = PosterRestoreError.invalidContainerUUID.errorDescription
            return
        }
        let action = {
            if self.isPosterRestoreMode, let uuid {
                self.posterRestoreContainerUUID = uuid
                self.posterMgr.applyTendiesPosterRestore(fileURL: package.archiveURL, containerUUID: uuid) { success, msg in
                    self.completeOptimizedTendies(package, success: success, message: msg)
                }
            } else if self.isEscapeMode {
                self.posterMgr.applyTendiesEscape(fileURL: package.archiveURL) { success, msg in
                    self.completeOptimizedTendies(package, success: success, message: msg)
                }
            } else if self.isWorseQueryMode {
                self.posterMgr.applyTendiesWorseQuery(fileURL: package.archiveURL) { success, msg in
                    self.completeOptimizedTendies(package, success: success, message: msg)
                }
            } else if self.isHotd0gMode {
                self.posterMgr.applyTendiesHotd0g(fileURL: package.archiveURL) { success, msg in
                    self.completeOptimizedTendies(package, success: success, message: msg)
                }
            } else {
                self.posterMgr.applyTendiesWithPreReset(fileURL: package.archiveURL) { success, msg in
                    self.completeOptimizedTendies(package, success: success, message: msg)
                }
            }
        }
        if isPosterRestoreMode || usesDedicatedContainerResolver {
            action()
        } else {
            posterMgr.fetchAppHash(completion: action)
        }
    }

    private func completeOptimizedTendies(_ package: TendiesOptimizedPackage, success: Bool, message: String) {
        try? FileManager.default.removeItem(at: package.workspaceURL)
        handleOperationResult(success: success, msg: message, instruction: .importTendies)
    }

    private func readPosterRestoreUUID() {
        guard !isReadingPosterUUID else { return }
        clearState()
        isReadingPosterUUID = true

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PosterRestoreEngine.readContainerUUIDFromHelper() }
            DispatchQueue.main.async {
                isReadingPosterUUID = false
                switch result {
                case .success(let uuid):
                    posterRestoreContainerUUID = uuid
                    errorMessage = nil
                case .failure(let error):
                    withAnimation(PosterFluidSpring.smooth) {
                        showProgressBar = true
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }

    private func handleOperationResult(success: Bool, msg: String, instruction: PosterInstructionType) {
        if success {
            withAnimation(PosterFluidSpring.snappy) {
                isSuccessFinished = true
                activeInstruction = instruction
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                withAnimation(PosterFluidSpring.smooth) {
                    showProgressBar = false
                    isSuccessFinished = false
                }
            }
        } else {
            withAnimation(PosterFluidSpring.smooth) {
                errorMessage = msg
            }
        }
    }

    private func clearState() {
        tendiesReport = nil
        withAnimation(PosterFluidSpring.smooth) {
            errorMessage = nil
            isSuccessFinished = false
            showProgressBar = false
        }
    }
}
