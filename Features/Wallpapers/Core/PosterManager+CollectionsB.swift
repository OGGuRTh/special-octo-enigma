import AirliftFFI
import Compression
import SwiftUI
import UIKit

extension PosterManager {
    func applyViaJailbreak(fileURL: URL) async throws {
        await MainActor.run {
            self.isInstalling = true
            self.oldVal = 0.01
            self.progress = 0.01
            self.currentTargetProgress = 0.01
            self.statusMessage = "Остановка служб обоев (Jailbreak)..."
            self.startLiveProgressEngine()
        }

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("jb_tendies_\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let isSecured = fileURL.startAccessingSecurityScopedResource()
        defer { if isSecured { fileURL.stopAccessingSecurityScopedResource() } }

        let localArchive = tempDir.appendingPathComponent(fileURL.lastPathComponent)
        if let fileData = try? Data(contentsOf: fileURL) {
            try fileData.write(to: localArchive, options: .atomic)
        } else {
            try fm.copyItem(at: fileURL, to: localArchive)
        }

        await MainActor.run {
            PosterJailbreakHelper.killPosterDaemons()
            self.resetCollectionsOnly()
            self.setTargetProgress(0.45, text: L("Распаковка пакета обоев (.tendies)..."))
        }

        let unzippedDir = try unzipFile(at: localArchive)
        _ = try? TendiesDepthFix.apply(to: unzippedDir)
        let descriptorsFolders = try extractCollectionDescriptors(from: unzippedDir)
        let extensionRoots = getAllExtensionRoots()

        await MainActor.run {
            self.setTargetProgress(0.75, text: L("Запись дескрипторов в хранилище PosterBoard..."))
        }

        let copyStatus = L("Запись дескрипторов в хранилище PosterBoard...")
        var copyJobs: [(source: URL, targetDirectory: String)] = []
        for root in extensionRoots {
            let targetDir = "\(root)/\(collectionsBundleID)/descriptors"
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
            try? randomizeWallpaperId(url: item)
            let targetItemURL = URL(fileURLWithPath: job.targetDirectory).appendingPathComponent(item.lastPathComponent)
            if fm.fileExists(atPath: targetItemURL.path) {
                _ = targetItemURL.path.withCString { chflags($0, 0) }
                try? fm.removeItem(at: targetItemURL)
            }
            try fm.copyItem(at: item, to: targetItemURL)
            completedItems += 1
            reportItemProgress(
                completed: completedItems,
                total: copyJobs.count,
                start: 0.75,
                end: 0.90,
                text: copyStatus
            )
        }

        try? fm.removeItem(at: unzippedDir.deletingLastPathComponent())

        await MainActor.run {
            self.setTargetProgress(0.90, text: L("Очистка баз и кэшей..."))
        }
        cleanDatabases()
        reloadPosterServices()
        _ = PosterJailbreakHelper.triggerRespringIfPossible()

        stopLiveProgressEngine()
        await MainActor.run {
            self.currentTargetProgress = 1.0
            self.oldVal = 1.0
            self.progress = 1.0
            self.statusMessage = "Успешно применено через Jailbreak!"
            self.isInstalling = false
        }
    }

    func fixBugViaJailbreak() async throws {
        await MainActor.run {
            self.isInstalling = true
            self.oldVal = 0.01
            self.progress = 0.01
            self.currentTargetProgress = 0.01
            self.statusMessage = "Сброс коллекций (Jailbreak)..."
            self.startLiveProgressEngine()
        }

        PosterJailbreakHelper.killPosterDaemons()
        resetCollectionsOnly()

        await MainActor.run {
            self.setTargetProgress(0.75, text: L("Очистка баз и кэшей PosterBoard..."))
        }
        cleanDatabases()
        reloadPosterServices()
        _ = PosterJailbreakHelper.triggerRespringIfPossible()

        stopLiveProgressEngine()
        await MainActor.run {
            self.currentTargetProgress = 1.0
            self.oldVal = 1.0
            self.progress = 1.0
            self.statusMessage = "Коллекции успешно сброшены через Jailbreak!"
            self.isInstalling = false
        }
    }

    func purgeAllSectionsJailbreak(completion: @escaping (Bool, String) -> Void) {
        isInstalling = true
        updateStatus("Остановка служб обоев (Jailbreak)...")
        DispatchQueue.global(qos: .userInteractive).async {
            PosterJailbreakHelper.killPosterDaemons()
            self.updateStatus(L("Удаление постеров и кэшей..."))
            self.executeTotalWallpaperPurge()
            self.reloadPosterServices()
            _ = PosterJailbreakHelper.triggerRespringIfPossible()
            DispatchQueue.main.async {
                self.isInstalling = false
                self.statusMessage = "Все обои полностью удалены (Jailbreak)"
                completion(true, "Все системные обои, постеры и кэши очищены через Jailbreak!")
            }
        }
    }
}
