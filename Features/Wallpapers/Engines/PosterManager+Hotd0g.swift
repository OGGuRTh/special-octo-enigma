import SwiftUI
import UIKit

private enum PosterHotd0gError: LocalizedError {
    case containerNotFound
    case emptyPackage
    case partialWrite(written: Int, total: Int, reason: String)

    var errorDescription: String? {
        switch self {
        case .containerNotFound:
            return L("Не удалось найти контейнер PosterBoard. Откройте экран выбора обоев на iPhone и повторите попытку.")
        case .emptyPackage:
            return L("В пакете .tendies не найдены элементы для установки.")
        case .partialWrite(let written, let total, let reason):
            return L("Через hotd0g записано элементов: %lld из %lld. %@ Исходные элементы восстановлены из временной копии, если это было возможно.", Int64(written), Int64(total), reason)
        }
    }
}

extension PosterManager {
    private nonisolated static let hotd0gContainerMetadataName = ".com.apple.mobile_container_manager.metadata.plist"

    private nonisolated static func hotd0gPosterContainer() throws -> String {


        if let exact = try? Hotd0gEngine.findContainer(exactBundleID: "com.apple.PosterBoard") {
            return exact
        }
        return try Hotd0gEngine.findContainer(
            bundleIDKeywords: ["PosterBoard"],
            requiredRelativePath: "Library/Application Support/PRBPosterExtensionDataStore",
            allowRequiredPathWithoutMetadata: true
        )
    }

    private nonisolated static func hotd0gDetectSection(in extractedRoot: URL) -> PosterStoreSection {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: extractedRoot, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for item in items {
            let lower = item.lastPathComponent.lowercased()
            if lower.contains("video-descriptor") { return .photos }
            if let subItems = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: .skipsHiddenFiles),
               subItems.contains(where: { $0.lastPathComponent == "VideoCAML" }) {
                return .photos
            }
        }
        return .wpKit
    }

    private nonisolated static func hotd0gPurgeContents(
        ofDirectory targetPath: String,
        fileManager: FileManager
    ) -> (removed: Int, errors: [String]) {
        let items = (try? fileManager.contentsOfDirectory(atPath: targetPath)) ?? []
        var removed = 0
        var errors: [String] = []
        for item in items where item != hotd0gContainerMetadataName {
            let path = (targetPath as NSString).appendingPathComponent(item)
            _ = path.withCString { chflags($0, 0) }
            do {
                try fileManager.removeItem(atPath: path)
                removed += 1
            } catch {
                errors.append("\(item): \(Logger.russianDescription(of: error))")
            }
        }
        return (removed, errors)
    }

    private nonisolated static func hotd0gBackupContents(
        ofDirectory sourcePath: String,
        to backupURL: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(at: backupURL, withIntermediateDirectories: true)
        guard fileManager.fileExists(atPath: sourcePath) else { return }
        for item in try fileManager.contentsOfDirectory(atPath: sourcePath) where item != hotd0gContainerMetadataName {
            try fileManager.copyItem(
                at: URL(fileURLWithPath: sourcePath).appendingPathComponent(item),
                to: backupURL.appendingPathComponent(item)
            )
        }
    }

    private nonisolated static func hotd0gRestoreContents(
        from backupURL: URL,
        to targetPath: String,
        fileManager: FileManager
    ) throws {
        _ = hotd0gPurgeContents(ofDirectory: targetPath, fileManager: fileManager)
        guard fileManager.fileExists(atPath: backupURL.path) else { return }
        for item in try fileManager.contentsOfDirectory(atPath: backupURL.path) {
            try fileManager.copyItem(
                at: backupURL.appendingPathComponent(item),
                to: URL(fileURLWithPath: targetPath).appendingPathComponent(item)
            )
        }
    }

    func applyTendiesHotd0g(fileURL: URL, completion: @escaping (Bool, String) -> Void) {
        guard !isInstalling else { return }
        isInstalling = true
        errorMessage = nil
        oldVal = 0.01
        progress = 0.01
        currentTargetProgress = 0.01
        statusMessage = L("Подготовка пакета для hotd0g...")
        startLiveProgressEngine()

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let tempDir = fm.temporaryDirectory.appendingPathComponent("hotd0g_tendies_\(UUID().uuidString)", isDirectory: true)
            var copied = 0
            var total = 0

            do {
                try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: tempDir) }

                let secured = fileURL.startAccessingSecurityScopedResource()
                defer { if secured { fileURL.stopAccessingSecurityScopedResource() } }
                let localArchive = tempDir.appendingPathComponent(fileURL.lastPathComponent)
                try fm.copyItem(at: fileURL, to: localArchive)

                DispatchQueue.main.async {
                    self.setTargetProgress(0.25, text: L("Распаковка пакета обоев (.tendies)..."))
                }
                let unzipped = try self.unzipFile(at: localArchive)
                _ = try? TendiesDepthFix.apply(to: unzipped)
                let section = Self.hotd0gDetectSection(in: unzipped)
                let descriptorFolders = try self.extractCollectionDescriptors(from: unzipped)
                var sourceItems: [URL] = []
                for folder in descriptorFolders {
                    let items = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                    sourceItems.append(contentsOf: items.filter { $0.lastPathComponent != "__MACOSX" })
                }
                guard !sourceItems.isEmpty else { throw PosterHotd0gError.emptyPackage }
                total = sourceItems.count

                DispatchQueue.main.async {
                    self.setTargetProgress(0.45, text: L("hotd0g: поиск PosterBoard и проверка доступа..."))
                }
                let container = try Self.hotd0gPosterContainer()
                let version = self.currentStructVersion()
                let targetPath = "\(container)/\(section.relativeDescriptorsPath(version: version))"
                let backupURL = tempDir.appendingPathComponent("descriptor-backup", isDirectory: true)

                try Hotd0gEngine.withAccess(path: targetPath, createDir: true) { accessibleTarget in
                    try fm.createDirectory(atPath: accessibleTarget, withIntermediateDirectories: true)
                    try Self.hotd0gBackupContents(ofDirectory: accessibleTarget, to: backupURL, fileManager: fm)

                    do {
                        let purge = Self.hotd0gPurgeContents(ofDirectory: accessibleTarget, fileManager: fm)
                        if purge.removed == 0 && !purge.errors.isEmpty {
                            throw PosterHotd0gError.partialWrite(written: 0, total: total, reason: purge.errors.joined(separator: "; "))
                        }

                        var firstError = ""
                        for item in sourceItems {
                            do {
                                if section != .mercury { try self.randomizeWallpaperId(url: item) }
                                let destination = URL(fileURLWithPath: accessibleTarget)
                                    .appendingPathComponent(section == .mercury ? item.lastPathComponent : UUID().uuidString)
                                try fm.copyItem(at: item, to: destination)
                                guard fm.fileExists(atPath: destination.path) else {
                                    throw CocoaError(.fileWriteUnknown)
                                }
                                copied += 1
                            } catch {
                                if firstError.isEmpty { firstError = error.localizedDescription }
                            }
                            DispatchQueue.main.async {
                                self.reportItemProgress(
                                    completed: copied,
                                    total: total,
                                    start: 0.65,
                                    end: 0.95,
                                    text: L("Запись обоев через hotd0g...")
                                )
                            }
                        }
                        if copied != total {
                            throw PosterHotd0gError.partialWrite(
                                written: copied,
                                total: total,
                                reason: firstError.isEmpty ? L("Не все элементы удалось скопировать.") : firstError
                            )
                        }
                    } catch {
                        try? Self.hotd0gRestoreContents(from: backupURL, to: accessibleTarget, fileManager: fm)
                        throw error
                    }
                }

                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.currentTargetProgress = 1.0
                    self.oldVal = 1.0
                    self.progress = 1.0
                    self.isInstalling = false
                    self.statusMessage = L("Обои применены через hotd0g")
                    completion(true, L("Установлено элементов: %lld в раздел %@. Откройте PosterBoard.", Int64(copied), section.rawValue))
                }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.isInstalling = false
                    self.errorMessage = message
                    self.statusMessage = message
                    completion(false, message)
                }
            }
        }
    }

    func fixBugHotd0g(completion: @escaping (Bool, String) -> Void) {
        purgeSectionHotd0g(.wpKit, completion: completion)
    }

    private func purgeSectionHotd0g(_ section: PosterStoreSection, completion: @escaping (Bool, String) -> Void) {
        guard !isInstalling else { return }
        isInstalling = true
        errorMessage = nil
        oldVal = 0.01
        progress = 0.01
        currentTargetProgress = 0.01
        statusMessage = L("Сброс раздела обоев через hotd0g...")
        startLiveProgressEngine()

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let container = try Self.hotd0gPosterContainer()
                let target = "\(container)/\(section.relativeDescriptorsPath(version: self.currentStructVersion()))"
                let removed = try Hotd0gEngine.withAccess(path: target, requireWritable: true) { accessibleTarget -> Int in
                    guard FileManager.default.fileExists(atPath: accessibleTarget) else { return 0 }
                    let result = Self.hotd0gPurgeContents(ofDirectory: accessibleTarget, fileManager: .default)
                    if result.removed == 0 && !result.errors.isEmpty {
                        throw PosterHotd0gError.partialWrite(written: 0, total: result.errors.count, reason: result.errors.joined(separator: "; "))
                    }
                    return result.removed
                }
                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.isInstalling = false
                    self.currentTargetProgress = 1.0
                    self.oldVal = 1.0
                    self.progress = 1.0
                    self.statusMessage = L("Раздел сброшен через hotd0g")
                    completion(true, L("Удалено элементов: %lld. Раздел %@ сброшен.", Int64(removed), section.rawValue))
                }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.isInstalling = false
                    self.errorMessage = message
                    self.statusMessage = message
                    completion(false, message)
                }
            }
        }
    }

    func purgeAllSectionsHotd0g(completion: @escaping (Bool, String) -> Void) {
        guard !isInstalling else { return }
        isInstalling = true
        errorMessage = nil
        oldVal = 0.01
        progress = 0.01
        currentTargetProgress = 0.01
        statusMessage = L("Очистка PosterBoard через hotd0g...")
        startLiveProgressEngine()

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let container = try Self.hotd0gPosterContainer()
                let targets = [
                    "Library/Application Support/PRBPosterExtensionDataStore",
                    "Library/Caches",
                    "Documents"
                ]
                var removedTotal = 0
                var errors: [String] = []

                for (index, relativePath) in targets.enumerated() {
                    let target = (container as NSString).appendingPathComponent(relativePath)
                    do {
                        let removed = try Hotd0gEngine.withAccess(path: target, requireWritable: true) { accessibleTarget -> Int in
                            guard FileManager.default.fileExists(atPath: accessibleTarget) else { return 0 }
                            let result = Self.hotd0gPurgeContents(ofDirectory: accessibleTarget, fileManager: .default)
                            errors.append(contentsOf: result.errors)
                            return result.removed
                        }
                        removedTotal += removed
                    } catch {
                        errors.append("\(relativePath): \(error.localizedDescription)")
                    }
                    DispatchQueue.main.async {
                        self.reportItemProgress(
                            completed: index + 1,
                            total: targets.count,
                            start: 0.30,
                            end: 0.95,
                            text: L("Очистка PosterBoard через hotd0g...")
                        )
                    }
                }

                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.isInstalling = false
                    if removedTotal > 0 && errors.isEmpty {
                        self.currentTargetProgress = 1.0
                        self.oldVal = 1.0
                        self.progress = 1.0
                        self.statusMessage = L("PosterBoard очищен через hotd0g")
                        completion(true, L("Удалено объектов: %lld.", Int64(removedTotal)))
                    } else if removedTotal > 0 {
                        let message = L("Удалено объектов: %lld. Некоторые элементы не удалось удалить:\n%@", Int64(removedTotal), errors.joined(separator: "\n"))
                        self.errorMessage = message
                        self.statusMessage = L("Очищено частично")
                        completion(true, message)
                    } else {
                        let message = errors.isEmpty
                            ? L("В доступных разделах PosterBoard не найдено элементов для удаления.")
                            : errors.joined(separator: "\n")
                        self.errorMessage = message
                        self.statusMessage = message
                        completion(false, message)
                    }
                }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    self.stopLiveProgressEngine()
                    self.isInstalling = false
                    self.errorMessage = message
                    self.statusMessage = message
                    completion(false, message)
                }
            }
        }
    }
}
