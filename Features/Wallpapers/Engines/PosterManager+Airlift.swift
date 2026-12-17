import AirliftFFI
import Compression
import SwiftUI
import UIKit

private final class PosterContainerCache: @unchecked Sendable {
    static let shared = PosterContainerCache()
    private let lock = NSLock()
    private var cachedPath: String?

    func get(pairingPath: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let path = cachedPath, !path.isEmpty else { return nil }
        return path
    }

    func set(_ path: String, pairingPath: String) {
        lock.lock()
        defer { lock.unlock() }
        cachedPath = path
    }
}

extension PosterManager {
    func applyViaEscape(fileURL: URL) async throws {
        await MainActor.run {
            self.isInstalling = true
            self.oldVal = 0.01
            self.progress = 0.01
            self.currentTargetProgress = 0.01
            self.statusMessage = "Поиск контейнера PosterBoard через EscapeEngine..."
            self.startLiveProgressEngine()
        }

        guard let pbContainer = EscapeEngine.posterBoardContainer() else {
            stopLiveProgressEngine()
            throw NSError(domain: "EscapeError", code: 404, userInfo: [NSLocalizedDescriptionKey: L("Не удалось обнаружить контейнер PosterBoard через EscapeEngine.")])
        }

        await MainActor.run { self.setTargetProgress(0.15, text: L("Сброс коллекций в фоне перед применением...")) }

        let structVersion = currentStructVersion()

        let bundlesToPurge = [
            collectionsBundleID,
            "com.apple.Posters.CollectionsPosterApp",
            "com.apple.MercuryPoster",
            "com.apple.Posters.MercuryPosterApp",
            "com.apple.PhotosUIPrivate.PhotosPosterProvider"
        ]

        await Task.detached(priority: .userInitiated) {
            for bundleID in bundlesToPurge {
                let targetParentDir = "\(pbContainer)/Library/Application Support/PRBPosterExtensionDataStore/\(structVersion)/Extensions/\(bundleID)/descriptors"
                _ = EscapeEngine.clearDirectory(atPath: targetParentDir)
            }
        }.value

        await MainActor.run { self.setTargetProgress(0.30, text: "Подготовка путей через EscapeEngine...") }

        let targetDescriptorsDir = "\(pbContainer)/Library/Application Support/PRBPosterExtensionDataStore/\(structVersion)/Extensions/\(collectionsBundleID)/descriptors"

        let escapeRes = EscapeEngine.escapePath(targetDescriptorsDir, write: true)
        if escapeRes != .success {
            let parentDir = (targetDescriptorsDir as NSString).deletingLastPathComponent
            _ = EscapeEngine.escapePath(parentDir, write: true)
        }

        await MainActor.run { self.setTargetProgress(0.50, text: L("Распаковка пакета обоев (.tendies)...")) }

        let isSecured = fileURL.startAccessingSecurityScopedResource()
        defer { if isSecured { fileURL.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        let tempExtractDir = fm.temporaryDirectory.appendingPathComponent("escape_extract_\(UUID().uuidString)")
        try? fm.createDirectory(at: tempExtractDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempExtractDir) }

        let unzippedFolder = try unzipFile(at: fileURL)

        _ = try? TendiesDepthFix.apply(to: unzippedFolder)

        let descriptors = findDescriptors(in: unzippedFolder, defaultExt: collectionsBundleID)

        await MainActor.run { self.setTargetProgress(0.75, text: L("Копирование в раздел Коллекций...")) }

        _ = EscapeEngine.escapePath(targetDescriptorsDir, write: true)

        var totalFiles = 0
        for desc in descriptors {
            guard let enumerator = fm.enumerator(
                at: desc.url,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            while let sourceFileURL = enumerator.nextObject() as? URL {
                let values = try? sourceFileURL.resourceValues(forKeys: [.isRegularFileKey])
                if values?.isRegularFile == true { totalFiles += 1 }
            }
        }
        var completedFiles = 0

        for desc in descriptors {
            let sourceURL = desc.url
            let descName = sourceURL.lastPathComponent
            let targetDescDir = (targetDescriptorsDir as NSString).appendingPathComponent(descName)

            let workingDescURL = tempExtractDir.appendingPathComponent("work_\(UUID().uuidString)")
            try? fm.copyItem(at: sourceURL, to: workingDescURL)
            try? randomizeWallpaperId(url: workingDescURL)

            if let enumerator = fm.enumerator(at: workingDescURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                while let fileURL = enumerator.nextObject() as? URL {
                    if let attrs = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]), attrs.isRegularFile == true {
                        let relPath = fileURL.path.replacingOccurrences(of: workingDescURL.path + "/", with: "")
                        let targetFilePath = (targetDescDir as NSString).appendingPathComponent(relPath)
                        if let fileData = try? Data(contentsOf: fileURL) {
                            _ = EscapeEngine.escapeWrite(fileData, toPath: targetFilePath)
                        }
                        completedFiles += 1
                        self.reportItemProgress(
                            completed: completedFiles,
                            total: totalFiles,
                            start: 0.75,
                            end: 0.90,
                            text: L("Копирование в раздел Коллекций...")
                        )
                    }
                }
            }
            try? fm.removeItem(at: workingDescURL)
        }

        try? fm.removeItem(at: unzippedFolder.deletingLastPathComponent())

        await MainActor.run { self.setTargetProgress(0.90, text: L("Очистка кэшей и перезапуск служб...")) }
        cleanDatabases()
        reloadPosterServices()

        stopLiveProgressEngine()
        await MainActor.run {
            self.currentTargetProgress = 1.0
            self.oldVal = 1.0
            self.progress = 1.0
            self.statusMessage = "Успешно применено через Escape!"
            self.isInstalling = false
        }
    }

    func fixBugViaEscape() async throws {
        await MainActor.run {
            self.isInstalling = true
            self.oldVal = 0.01
            self.progress = 0.01
            self.currentTargetProgress = 0.01
            self.statusMessage = "Поиск контейнера PosterBoard через EscapeEngine..."
            self.startLiveProgressEngine()
        }

        guard let pbContainer = EscapeEngine.posterBoardContainer() else {
            stopLiveProgressEngine()
            throw NSError(domain: "EscapeError", code: 404, userInfo: [NSLocalizedDescriptionKey: L("Не удалось обнаружить контейнер PosterBoard через EscapeEngine.")])
        }

        await MainActor.run { self.setTargetProgress(0.30, text: "Сброс коллекций через Escape...") }

        let structVersion = currentStructVersion()

        let bundlesToPurge = [
            collectionsBundleID,
            "com.apple.Posters.CollectionsPosterApp",
            "com.apple.MercuryPoster",
            "com.apple.Posters.MercuryPosterApp",
            "com.apple.PhotosUIPrivate.PhotosPosterProvider"
        ]

        for bundleID in bundlesToPurge {
            let targetParentDir = "\(pbContainer)/Library/Application Support/PRBPosterExtensionDataStore/\(structVersion)/Extensions/\(bundleID)/descriptors"
            _ = EscapeEngine.clearDirectory(atPath: targetParentDir)
        }

        await MainActor.run { self.setTargetProgress(0.70, text: "Запись системных настроек через Escape...") }

        let prefDict: [String: Any] = [
            "PBF_RESET_FILE_PROTECTIONS": true,
            "PBF_LOCALE_DID_CHANGE": true,
            "PersistedPosterContainerBundleIdentifiers": [
                "com.apple.Posters.CollectionsPosterApp",
                "com.apple.WallpaperKit.CollectionsPoster",
                "com.apple.MercuryPoster",
                "com.apple.Posters.MercuryPosterApp",
                "com.apple.PhotosUIPrivate.PhotosPosterProvider"
            ]
        ]
        if let plistData = try? PropertyListSerialization.data(fromPropertyList: prefDict, format: .binary, options: 0) {
            let prefPath = "\(pbContainer)/Library/Preferences/com.apple.PosterBoard.unprotectedUserDefaults.plist"
            _ = EscapeEngine.escapeWrite(plistData, toPath: prefPath)
        }

        await MainActor.run { self.setTargetProgress(0.90, text: "Перезапуск служб...") }
        cleanDatabases()
        reloadPosterServices()

        stopLiveProgressEngine()
        await MainActor.run {
            self.currentTargetProgress = 1.0
            self.oldVal = 1.0
            self.progress = 1.0
            self.statusMessage = "Коллекции успешно сброшены через Escape!"
            self.isInstalling = false
        }
    }

    func applyViaAirlift(fileURL: URL) async throws {
        await MainActor.run {
            self.isInstalling = true
            self.oldVal = 0.01
            self.progress = 0.01
            self.currentTargetProgress = 0.01
            self.statusMessage = L("Подготовка пакета обоев...")
            self.startLiveProgressEngine()
        }

        let pairingPath = PairingController.pairingFilePath()
        guard FileManager.default.fileExists(atPath: pairingPath),
              let pairingData = try? Data(contentsOf: URL(fileURLWithPath: pairingPath)), !pairingData.isEmpty else {
            stopLiveProgressEngine()
            throw NSError(domain: "AirliftError", code: 404, userInfo: [NSLocalizedDescriptionKey: L("Файл сопряжения не найден. Выполните сопряжение устройства.")])
        }

        let isSecured = fileURL.startAccessingSecurityScopedResource()
        defer { if isSecured { fileURL.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        let tempExtractDir = fm.temporaryDirectory.appendingPathComponent("tendie_extract_\(UUID().uuidString)")
        try? fm.createDirectory(at: tempExtractDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempExtractDir) }

        async let containerTask = resolvePosterBoardContainer(pairingPath: pairingPath)

        try TendiesExporter.extractSafely(archiveURL: fileURL, to: tempExtractDir)

        let containerPath = try await containerTask
        let structVersion = currentStructVersion()
        let targetParentDir = "\(containerPath)/Library/Application Support/PRBPosterExtensionDataStore/\(structVersion)/Extensions/\(collectionsBundleID)/descriptors"

        _ = try? TendiesDepthFix.apply(to: tempExtractDir)
        let descriptors = findDescriptors(in: tempExtractDir, defaultExt: collectionsBundleID)

        await MainActor.run { self.setTargetProgress(0.35, text: "Airlift: " + L("Запись в %@...", "PosterBoard")) }

        try await AirliftFastEngine.shared.executeParallelInjection(
            pairingPath: pairingPath,
            targetParentDir: targetParentDir,
            descriptors: descriptors,
            concurrentLimit: 32,
            enableFFILogs: false
        ) { progressVal, statusText in
            self.reportProgress(progressVal, text: statusText)
        }

        stopLiveProgressEngine()

        await MainActor.run {
            self.currentTargetProgress = 1.0
            self.oldVal = 1.0
            self.progress = 1.0
            self.statusMessage = L("Успешно применено!")
            self.isInstalling = false
        }
    }

    private func resolvePosterBoardContainer(pairingPath: String) async throws -> String {
        if let cached = PosterContainerCache.shared.get(pairingPath: pairingPath) {
            return cached
        }
        let detected = try await detectPosterBoardContainer(pairingPath: pairingPath)
        PosterContainerCache.shared.set(detected, pairingPath: pairingPath)
        return detected
    }

    private func findDescriptors(in rootURL: URL, defaultExt: String) -> [(ext: String, url: URL)] {
        let fileManager = FileManager.default
        var results: [(ext: String, url: URL)] = []

        if isDescriptorFolder(rootURL) {
            return [(ext: defaultExt, url: rootURL)]
        }

        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [(ext: defaultExt, url: rootURL)] }

        while let itemURL = enumerator.nextObject() as? URL {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: itemURL.path, isDirectory: &isDir), isDir.boolValue else { continue }
            if itemURL.lastPathComponent.hasPrefix(".") || itemURL.lastPathComponent == "__MACOSX" {
                enumerator.skipDescendants()
                continue
            }
            if isDescriptorFolder(itemURL) {
                results.append((ext: defaultExt, url: itemURL))
                enumerator.skipDescendants()
            }
        }
        return results.isEmpty ? [(ext: defaultExt, url: rootURL)] : results
    }

    private func isDescriptorFolder(_ url: URL) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return false }
        let name = url.lastPathComponent
        if name.hasPrefix(".") || name == "__MACOSX" { return false }
        return fm.fileExists(atPath: url.appendingPathComponent("versions").path) ||
              fm.fileExists(atPath: url.appendingPathComponent("providerInfo.plist").path) ||
              fm.fileExists(atPath: url.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier").path) ||
              fm.fileExists(atPath: url.appendingPathComponent("Wallpaper.plist").path) ||
              url.pathExtension.lowercased() == "wallpaper"
    }

    func detectPosterBoardContainer(pairingPath: String) async throws -> String {
        try await AirliftFastEngine.shared.findAppContainer(pairingPath: pairingPath)
    }

    func purgeAllSections(completion: @escaping (Bool, String) -> Void) {
        isInstalling = true
        updateStatus(L("Остановка системных служб обоев..."))
        DispatchQueue.global(qos: .userInteractive).async {
            self.killPosterProcessesSynchronously()
            self.updateStatus(L("Тотальное удаление постеров и кэшей..."))
            self.executeTotalWallpaperPurge()
            self.reloadPosterServices()
            self.startContinuousPurgeLoop()

            DispatchQueue.main.async {
                self.isInstalling = false
                self.statusMessage = L("Все обои полностью удалены")
                completion(true, L("Все системные обои, постеры и кэши полностью очищены!"))
            }
        }
    }

    func applyTendiesWithPreReset(fileURL: URL, completion: @escaping (Bool, String) -> Void) {
        let engine = ExploitEngine.selected
        guard engine.supports(.wallpapers, sandboxReady: SwissKnifeManager.shared.sbxready) else {
            isInstalling = false
            completion(false, L("Движок %@ не поддерживает изменение PosterBoard. Системные файлы не изменены.", engine.rawValue))
            return
        }
        stopContinuousPurgeLoop()
        let selectedExploit = UserDefaults.standard.string(forKey: "selectedExploitEngine") ?? "DarkSword"
        let isJailbreak = selectedExploit == "Jailbreak" || selectedExploit == "Root" || PosterJailbreakHelper.hasRootPrivileges

        if isJailbreak {
            Task {
                do {
                    try await applyViaJailbreak(fileURL: fileURL)
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Готово")
                        completion(true, "Коллекции успешно обновлены через Jailbreak!")
                    }
                } catch {
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Ошибка")
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }

        if selectedExploit == "Airlift" {
            Task {
                do {
                    try await applyViaAirlift(fileURL: fileURL)
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Готово")
                        completion(true, L("Коллекции успешно обновлены через Airlift!"))
                    }
                } catch {
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Ошибка")
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }

        if selectedExploit == "Escape" {
            Task {
                do {
                    try await applyViaEscape(fileURL: fileURL)
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Готово")
                        completion(true, "Коллекции успешно обновлены через Escape!")
                    }
                } catch {
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Ошибка")
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }

        isInstalling = true
        updateStatus(L("Сброс раздела коллекций..."))
        DispatchQueue.global(qos: .userInteractive).async {
            self.killPosterProcessesSynchronously()
            self.resetCollectionsOnly()
            self.reloadPosterServices()
            usleep(50_000)
            self.updateStatus(L("Установка обоев в коллекции..."))
            self.applyTendies(fileURL: fileURL, isResetOnly: false) { success, msg in
                completion(success, success ? L("Коллекции обновлены! Другие разделы не затронуты.") : msg)
            }
        }
    }

    func fixBugWithDummyArchive(completion: @escaping (Bool, String) -> Void) {
        let engine = ExploitEngine.selected
        guard engine.supports(.wallpapers, sandboxReady: SwissKnifeManager.shared.sbxready) else {
            isInstalling = false
            completion(false, L("Движок %@ не поддерживает сброс PosterBoard. Системные файлы не изменены.", engine.rawValue))
            return
        }
        stopContinuousPurgeLoop()
        isInstalling = true
        updateStatus(L("Подготовка служебного пакета..."))
        let selectedExploit = UserDefaults.standard.string(forKey: "selectedExploitEngine") ?? "DarkSword"
        let isJailbreak = selectedExploit == "Jailbreak" || selectedExploit == "Root" || PosterJailbreakHelper.hasRootPrivileges

        if isJailbreak {
            Task {
                do {
                    try await fixBugViaJailbreak()
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Готово")
                        completion(true, "Коллекции успешно сброшены через Jailbreak!")
                    }
                } catch {
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Ошибка")
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }

        if selectedExploit == "Airlift" {
            Task {
                do {
                    let pairingPath = PairingController.pairingFilePath()
                    let containerPath = try await resolvePosterBoardContainer(pairingPath: pairingPath)
                    let structVersion = currentStructVersion()

                    let bundlesToPurge = [
                        collectionsBundleID,
                        "com.apple.Posters.CollectionsPosterApp",
                        "com.apple.MercuryPoster",
                        "com.apple.Posters.MercuryPosterApp",
                        "com.apple.PhotosUIPrivate.PhotosPosterProvider"
                    ]

                    for bundleID in bundlesToPurge {
                        let targetParentDir = "\(containerPath)/Library/Application Support/PRBPosterExtensionDataStore/\(structVersion)/Extensions/\(bundleID)/descriptors"
                        let resetStageDir = FileManager.default.temporaryDirectory.appendingPathComponent("airlift_reset_\(UUID().uuidString)")
                        try? FileManager.default.createDirectory(at: resetStageDir.appendingPathComponent("descriptors"), withIntermediateDirectories: true)

                        _ = await AirliftFastEngine.shared.executeSingleWriteDir(
                            pairingPath: pairingPath,
                            sourceDir: resetStageDir.path,
                            targetDir: targetParentDir,
                            enableFFILogs: false
                        )
                        try? FileManager.default.removeItem(at: resetStageDir)
                    }

                    let stagePrefDir = FileManager.default.temporaryDirectory.appendingPathComponent("tendie_pref_\(UUID().uuidString)")
                    try? FileManager.default.createDirectory(at: stagePrefDir, withIntermediateDirectories: true)
                    defer { try? FileManager.default.removeItem(at: stagePrefDir) }

                    let prefPlistURL = stagePrefDir.appendingPathComponent("com.apple.PosterBoard.unprotectedUserDefaults.plist")
                    let prefDict: [String: Any] = [
                        "PBF_RESET_FILE_PROTECTIONS": true,
                        "PBF_LOCALE_DID_CHANGE": true,
                        "PersistedPosterContainerBundleIdentifiers": [
                            "com.apple.Posters.CollectionsPosterApp",
                            "com.apple.WallpaperKit.CollectionsPoster",
                            "com.apple.MercuryPoster",
                            "com.apple.Posters.MercuryPosterApp",
                            "com.apple.PhotosUIPrivate.PhotosPosterProvider"
                        ]
                    ]
                    let plistData = try PropertyListSerialization.data(fromPropertyList: prefDict, format: .binary, options: 0)
                    try plistData.write(to: prefPlistURL)

                    let targetPrefDir = "\(containerPath)/Library/Preferences"
                    _ = await AirliftFastEngine.shared.executeSingleWriteDir(
                        pairingPath: pairingPath,
                        sourceDir: stagePrefDir.path,
                        targetDir: targetPrefDir,
                        enableFFILogs: false
                    )

                    _ = await AirliftFastEngine.shared.respring(pairingPath: pairingPath)

                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Готово")
                        completion(true, L("Все обои успешно удалены, устройство перезапускает службы (Respring)!"))
                    }
                } catch {
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Ошибка")
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }

        if selectedExploit == "Escape" {
            Task {
                do {
                    try await fixBugViaEscape()
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Готово")
                        completion(true, "Коллекции успешно сброшены через Escape!")
                    }
                } catch {
                    await MainActor.run {
                        self.isInstalling = false
                        self.statusMessage = L("Ошибка")
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }

        DispatchQueue.global(qos: .userInteractive).async {
            var tempFolderToDelete: URL?
            do {
                let dummyZip = try self.createDummyResetTendiesArchive()
                tempFolderToDelete = dummyZip.deletingLastPathComponent()
                self.killPosterProcessesSynchronously()
                self.updateStatus(L("Сброс раздела коллекций..."))
                self.resetCollectionsOnly()
                self.reloadPosterServices()
                usleep(50_000)
                self.updateStatus(L("Применение пакета восстановления..."))
                self.applyTendies(fileURL: dummyZip, isResetOnly: false) { success, msg in
                    if let folder = tempFolderToDelete { try? FileManager.default.removeItem(at: folder) }
                    completion(success, success ? L("Баг коллекций исправлен: коллекции успешно сброшены!") : msg)
                }
            } catch {
                if let folder = tempFolderToDelete { try? FileManager.default.removeItem(at: folder) }
                DispatchQueue.main.async {
                    self.isInstalling = false
                    self.statusMessage = L("Ошибка")
                    completion(false, L("Сбой создания архива: %@", error.localizedDescription))
                }
            }
        }
    }

    func applyTendies(fileURL: URL, isResetOnly: Bool = false, completion: @escaping (Bool, String) -> Void) {
        isInstalling = true
        oldVal = 0.01
        progress = 0.01
        currentTargetProgress = 0.01
        startLiveProgressEngine()
        statusMessage = isResetOnly ? L("Очистка системных лимитов...") : L("Распаковка пакета обоев...")
        DispatchQueue.global(qos: .userInteractive).async {
            let fm = FileManager.default
            let tempDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let extensionRoots = self.getAllExtensionRoots()
            do {
                try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let isSecured = fileURL.startAccessingSecurityScopedResource()
                defer { if isSecured { fileURL.stopAccessingSecurityScopedResource() } }
                let localArchive = tempDir.appendingPathComponent(fileURL.lastPathComponent)
                if let fileData = try? Data(contentsOf: fileURL) { try fileData.write(to: localArchive) } else { try fm.copyItem(at: fileURL, to: localArchive) }

                if !isResetOnly {
                    let unzippedDir = try self.unzipFile(at: localArchive)

                    _ = try? TendiesDepthFix.apply(to: unzippedDir)

                    let descriptorsFolders = try self.extractCollectionDescriptors(from: unzippedDir)
                    let copyStatus = L("Копирование в раздел Коллекций...")
                    self.reportProgress(0.55, text: copyStatus)

                    var copyJobs: [(source: URL, targetDirectory: String)] = []
                    for root in extensionRoots {
                        let targetDir = "\(root)/\(self.collectionsBundleID)/descriptors"
                        try? fm.createDirectory(atPath: targetDir, withIntermediateDirectories: true, attributes: nil)
                        for sourceDir in descriptorsFolders {
                            let items = try fm.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                            for item in items where item.lastPathComponent != "__MACOSX" {
                                copyJobs.append((source: item, targetDirectory: targetDir))
                            }
                        }
                    }

                    var completedItems = 0
                    for job in copyJobs {
                        let item = job.source
                        try? self.randomizeWallpaperId(url: item)
                        let targetItemURL = URL(fileURLWithPath: job.targetDirectory).appendingPathComponent(item.lastPathComponent)
                        if fm.fileExists(atPath: targetItemURL.path) { try? fm.removeItem(at: targetItemURL) }
                        try fm.copyItem(at: item, to: targetItemURL)
                        completedItems += 1
                        self.reportItemProgress(
                            completed: completedItems,
                            total: copyJobs.count,
                            start: 0.55,
                            end: 0.90,
                            text: copyStatus
                        )
                    }
                    try? fm.removeItem(at: unzippedDir.deletingLastPathComponent())
                }
                self.reportProgress(0.95, text: L("Очистка баз и кэшей..."))
                self.cleanDatabases()
                self.reloadPosterServices()
                try? fm.removeItem(at: tempDir)
                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.currentTargetProgress = 1.0
                    self.oldVal = 1.0
                    self.progress = 1.0
                    self.isInstalling = false
                    self.statusMessage = L("Готово")
                    let msg = isResetOnly ? L("Лимиты успешно сброшены!") : L("Обои успешно применены!")
                    completion(true, msg)
                }
            } catch {
                try? fm.removeItem(at: tempDir)
                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.isInstalling = false
                    self.statusMessage = L("Ошибка")
                    completion(false, error.localizedDescription)
                }
            }
        }
    }
}
