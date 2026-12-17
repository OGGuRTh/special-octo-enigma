import Foundation
import UIKit

nonisolated enum DialerEngine {
    typealias ProgressHandler = (Int, Int) -> Void

    private static let mobilePhoneBundleID = "com.apple.mobilephone"
    private static let cachesRelativePath = "Library/Caches"
    private static let airliftCacheRelativePath = "Library/Caches/TelephonyUI-10"
    private static let containerMetadataName = ".com.apple.mobile_container_manager.metadata.plist"
    private static let containerRoots = [
        "/var/mobile/Containers/Data/Application",
        "/var/containers/Data/System",
        "/var/mobile/Containers/Data/InternalDaemon",
        "/var/mobile/Containers/Data/PluginKitPlugin"
    ]
    private static let createdFilesDefaultsKey = "DialerEngine.createdSystemFiles.v1"
    private static let createdFilesLock = NSLock()

    private static var canCreateMissingFiles: Bool {
        PasscodeCombinedConstants.isEscapeMode ||
            PasscodeCombinedConstants.isWorseQueryMode ||
            PasscodeCombinedConstants.isJailbreakOrRootMode
    }

    private static func createdSystemFiles() -> Set<String> {
        createdFilesLock.lock()
        defer { createdFilesLock.unlock() }
        return Set(UserDefaults.standard.stringArray(forKey: createdFilesDefaultsKey) ?? [])
    }

    private static func updateCreatedSystemFiles(_ update: (inout Set<String>) -> Void) {
        createdFilesLock.lock()
        defer { createdFilesLock.unlock() }
        var paths = Set(UserDefaults.standard.stringArray(forKey: createdFilesDefaultsKey) ?? [])
        update(&paths)
        UserDefaults.standard.set(paths.sorted(), forKey: createdFilesDefaultsKey)
    }

    private static func rememberCreatedSystemFile(_ path: String) {
        let canonical = URL(fileURLWithPath: path).standardizedFileURL.path
        updateCreatedSystemFiles { $0.insert(canonical) }
    }

    private static func metadataIdentifier(at containerPath: String, fileManager: FileManager = .default) -> String? {
        let metadataURL = URL(fileURLWithPath: containerPath).appendingPathComponent(containerMetadataName)
        guard let data = try? Data(contentsOf: metadataURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return plist["MCMMetadataIdentifier"] as? String
    }

    private static func findDirectContainer() -> String? {
        let fm = FileManager.default
        for root in containerRoots {
            guard let containers = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for name in containers {
                let path = (root as NSString).appendingPathComponent(name)
                if metadataIdentifier(at: path, fileManager: fm) == mobilePhoneBundleID { return path }
            }
        }
        return nil
    }

    private static func findEscapeContainer() throws -> String {
        guard BQCoreInit() else {
            throw DialerOperationError.writeFailed(L("Escape не запущен. Проверьте App Group, entitlements и подпись приложения."))
        }
        var findError: NSString?
        guard let container = BQFindMobilePhoneContainer(&findError), !container.isEmpty else {
            throw DialerOperationError.containerNotFound
        }
        return container
    }

    private static func resolveContainer() throws -> String {
        if PasscodeCombinedConstants.isEscapeMode { return try findEscapeContainer() }
        if PasscodeCombinedConstants.isWorseQueryMode {
            guard let path = PosterManager.resolveMobilePhoneContainerPath() else { throw DialerOperationError.containerNotFound }
            return path
        }
        if PasscodeCombinedConstants.isHotd0gMode {
            return try Hotd0gEngine.findContainer(exactBundleID: mobilePhoneBundleID)
        }
        guard let path = findDirectContainer() else { throw DialerOperationError.containerNotFound }
        return path
    }

    private static func telephonyCacheNames(in accessibleCachesPath: String) throws -> [String] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: accessibleCachesPath) else {
            throw DialerOperationError.cacheNotFound
        }
        let names = entries.filter { entry in
            guard entry.lowercased().hasPrefix("telephonyui") else { return false }
            var isDirectory: ObjCBool = false
            let path = (accessibleCachesPath as NSString).appendingPathComponent(entry)
            return fm.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }.sorted { $0.localizedStandardCompare($1) == .orderedDescending }
        guard !names.isEmpty else { throw DialerOperationError.cacheNotFound }
        return names
    }

    private static func scanTargets(accessibleCachesPath: String) throws -> (targets: [DialerTarget], regionCode: String) {
        let fm = FileManager.default
        let cacheNames = try telephonyCacheNames(in: accessibleCachesPath)
        var targets: [DialerTarget] = []
        var discoveredKeys = Set<DialerKey>()
        var regionCode = "other"
        var foundRegionCode = false

        for cacheName in cacheNames {
            let cachePath = (accessibleCachesPath as NSString).appendingPathComponent(cacheName)
            guard let files = try? fm.contentsOfDirectory(atPath: cachePath) else { continue }
            for file in files.sorted() {
                guard let key = DialerKey.key(forFileName: file) else { continue }
                let relativePath = (cacheName as NSString).appendingPathComponent(file)
                let path = (accessibleCachesPath as NSString).appendingPathComponent(relativePath)
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                      let image = UIImage(data: data), let cgImage = image.cgImage else { continue }
                targets.append(DialerTarget(
                    key: key,
                    relativePath: relativePath,
                    pixelSize: CGSize(width: cgImage.width, height: cgImage.height)
                ))
                discoveredKeys.insert(key)
                if !foundRegionCode, let prefix = file.split(separator: "-").first, !prefix.isEmpty {
                    regionCode = String(prefix)
                    foundRegionCode = true
                }
            }
        }

        let missingKeys = DialerKey.allCases.filter { !discoveredKeys.contains($0) }
        if !missingKeys.isEmpty && !canCreateMissingFiles {
            throw DialerOperationError.missingKeys(missingKeys.map(\.label))
        }
        if canCreateMissingFiles {
            let cacheName = cacheNames.first(where: { $0.caseInsensitiveCompare("TelephonyUI-10") == .orderedSame }) ?? cacheNames[0]
            let fallbackSize = targets.first?.pixelSize ?? CGSize(width: 512, height: 512)
            var knownPaths = Set(targets.map(\.relativePath))


            for key in DialerKey.allCases {
                for fileName in key.generatedFileNames(regionCode: regionCode) {
                    let relativePath = (cacheName as NSString).appendingPathComponent(fileName)
                    guard knownPaths.insert(relativePath).inserted else { continue }
                    targets.append(DialerTarget(key: key, relativePath: relativePath, pixelSize: fallbackSize))
                }
            }
        }
        guard !targets.isEmpty else { throw DialerOperationError.cacheNotFound }
        return (targets, regionCode)
    }

    private static func writeAccessible(
        renderedKeys: [String: Data],
        canonicalCachesPath: String,
        accessibleCachesPath: String,
        progress: ProgressHandler?
    ) throws {
        let scanned = try scanTargets(accessibleCachesPath: accessibleCachesPath)
        let total = scanned.targets.count
        let usesOpenedAccess = PasscodeCombinedConstants.isEscapeMode || PasscodeCombinedConstants.isWorseQueryMode || PasscodeCombinedConstants.isHotd0gMode
        var renderedVariants: [String: Data] = [:]
        var firstError: Error?
        var succeeded = 0

        for (index, target) in scanned.targets.enumerated() {
            autoreleasepool {
                do {
                    let width = Int(target.pixelSize.width.rounded())
                    let height = Int(target.pixelSize.height.rounded())
                    let variantKey = "\(target.key.label):\(width)x\(height)"
                    let png: Data
                    if let cached = renderedVariants[variantKey] {
                        png = cached
                    } else {
                        guard let keyData = renderedKeys[target.key.label],
                              let rendered = DialerImageRenderer.resizeRenderedKey(from: keyData, pixelSize: target.pixelSize) else {
                            throw DialerOperationError.invalidImage
                        }
                        renderedVariants[variantKey] = rendered
                        png = rendered
                    }
                    let canonicalPath = (canonicalCachesPath as NSString).appendingPathComponent(target.relativePath)
                    let accessiblePath = (accessibleCachesPath as NSString).appendingPathComponent(target.relativePath)
                    let fileAlreadyExisted = FileManager.default.fileExists(atPath: accessiblePath)
                    try PasscodeThemeManager.applyImage(data: png, to: canonicalPath, accessPath: usesOpenedAccess ? accessiblePath : nil)


                    if !fileAlreadyExisted,
                       canCreateMissingFiles,
                       PasscodeThemeManager.savedOriginalData(for: canonicalPath) == nil {
                        rememberCreatedSystemFile(canonicalPath)
                    }
                    succeeded += 1
                } catch {
                    if firstError == nil { firstError = error }
                    let message = error.localizedDescription
                    DispatchQueue.main.async {
                        globallogger.log("[Звонилка] Не удалось записать \(target.relativePath): \(message)")
                    }
                }
                progress?(index + 1, total)
            }
        }

        guard succeeded == total, firstError == nil else {
            throw DialerOperationError.writeFailed(firstError?.localizedDescription ?? L("Записано файлов: %lld из %lld.", Int64(succeeded), Int64(total)))
        }
    }

    private static var requiresMainActorWrites: Bool {
        PasscodeCombinedConstants.isMDCMode ||
            (!PasscodeCombinedConstants.isEscapeMode && !PasscodeCombinedConstants.isWorseQueryMode && !PasscodeCombinedConstants.isHotd0gMode && !PasscodeCombinedConstants.isJailbreakOrRootMode)
    }

    private static func applyResolved(renderedKeys: [String: Data], progress: ProgressHandler?) throws {
        let container = try resolveContainer()
        let cachesPath = (container as NSString).appendingPathComponent(cachesRelativePath)
        if PasscodeCombinedConstants.isEscapeMode {
            try PasscodeThemeManager.withEscapeAccess(targetPath: cachesPath) { accessibleCachesPath in
                try writeAccessible(renderedKeys: renderedKeys, canonicalCachesPath: cachesPath, accessibleCachesPath: accessibleCachesPath, progress: progress)
            }
        } else if PasscodeCombinedConstants.isWorseQueryMode {
            try PosterManager.withWorseQueryAccess(path: cachesPath, createDir: false) {
                try writeAccessible(renderedKeys: renderedKeys, canonicalCachesPath: cachesPath, accessibleCachesPath: cachesPath, progress: progress)
            }
        } else if PasscodeCombinedConstants.isHotd0gMode {
            try Hotd0gEngine.withAccess(path: cachesPath, requireWritable: true) { accessibleCachesPath in
                try writeAccessible(renderedKeys: renderedKeys, canonicalCachesPath: cachesPath, accessibleCachesPath: accessibleCachesPath, progress: progress)
            }
        } else {
            try writeAccessible(renderedKeys: renderedKeys, canonicalCachesPath: cachesPath, accessibleCachesPath: cachesPath, progress: progress)
        }
    }

    static func apply(renderedKeys: [String: Data], regionCode: String, progress: ProgressHandler? = nil) async throws {
        let engine = ExploitEngine(rawValue: PasscodeCombinedConstants.currentEngine) ?? .darkSword
        let sandboxReady = await MainActor.run { SwissKnifeManager.shared.sbxready }
        guard engine.supports(.dialer, sandboxReady: sandboxReady) else {
            throw DialerOperationError.writeFailed(L("Движок %@ не поддерживает изменение звонилки. Системные файлы не изменены.", engine.rawValue))
        }
        let missing = DialerKey.allCases.filter { renderedKeys[$0.label]?.isEmpty != false }.map(\.label)
        guard missing.isEmpty else { throw DialerOperationError.missingRenderedKeys(missing) }

        if PasscodeCombinedConstants.isAirliftMode {
            try await applyAirlift(renderedKeys: renderedKeys, regionCode: regionCode, progress: progress)
            return
        }
        if PasscodeCombinedConstants.isBookRestoreMode {
            try await applyBookRestore(renderedKeys: renderedKeys, regionCode: regionCode, progress: progress)
            return
        }
        if PasscodeCombinedConstants.isSparseRestoreMode {
            try await applySparseRestore(renderedKeys: renderedKeys, regionCode: regionCode, progress: progress)
            return
        }

        if requiresMainActorWrites {
            try await MainActor.run { try applyResolved(renderedKeys: renderedKeys, progress: progress) }
        } else {
            try await Task.detached { try applyResolved(renderedKeys: renderedKeys, progress: progress) }.value
        }
        DispatchQueue.main.async { globallogger.log("[Звонилка] Все необходимые варианты клавиш записаны успешно.") }
    }

    private static func applyAirlift(renderedKeys: [String: Data], regionCode: String, progress: ProgressHandler?) async throws {
        let pairingPath = PairingController.pairingFilePath()
        guard FileManager.default.fileExists(atPath: pairingPath) else { throw DialerOperationError.pairingMissing }
        let container = try await AirliftFastEngine.shared.findAppContainer(pairingPath: pairingPath, bundleID: mobilePhoneBundleID)
        let cachePath = (container as NSString).appendingPathComponent(airliftCacheRelativePath)
        let stage = FileManager.default.temporaryDirectory.appendingPathComponent("SwissKnife-Dialer-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)

        var completed = 0
        let total = DialerKey.allCases.count * 6
        for key in DialerKey.allCases {
            guard let keyData = renderedKeys[key.label],
                  let png = DialerImageRenderer.resizeRenderedKey(from: keyData, pixelSize: CGSize(width: 512, height: 512)) else {
                throw DialerOperationError.invalidImage
            }
            for name in key.generatedFileNames(regionCode: regionCode) {
                try png.write(to: stage.appendingPathComponent(name), options: .atomic)
                completed += 1
                progress?(completed, total)
            }
        }

        DispatchQueue.main.async { globallogger.log("[Звонилка/Airlift] Запись \(total) файлов в контейнер «Телефона».") }
        let ok = await AirliftFastEngine.shared.executeSingleWriteDir(
            pairingPath: pairingPath,
            sourceDir: stage.path,
            targetDir: cachePath,
            enableFFILogs: true
        )
        guard ok else { throw DialerOperationError.writeFailed(L("Airlift завершил запись с ошибкой. Подробности есть в системном журнале.")) }
        DispatchQueue.main.async { globallogger.log("[Звонилка/Airlift] Запись клавиш завершена.") }
    }

    private static func sparseContainerPath() async throws -> String {
        let pairingPath = PairingController.pairingFilePath()
        guard FileManager.default.fileExists(atPath: pairingPath) else { throw DialerOperationError.pairingMissing }
        let path = try await AirliftFastEngine.shared.findAppContainer(pairingPath: pairingPath, bundleID: mobilePhoneBundleID)
        if path.hasPrefix("/private/var/") { return String(path.dropFirst(8)) }
        return path
    }

    private static func makeSparseProgressReporter(progress: ProgressHandler?) async -> SparseRestoreProgressReporter {
        await MainActor.run {
            SparseRestoreProgressReporter(start: 0.05, end: 0.98) { value, percent in
                progress?(Int((value * 1000).rounded()), 1000)
                globallogger.log("[Звонилка/SparseRestore] Передача: \(percent)%")
            }
        }
    }

    private static func applySparseRestore(renderedKeys: [String: Data], regionCode: String, progress: ProgressHandler?) async throws {
        let container = try await sparseContainerPath()
        let cachePath = (container as NSString).appendingPathComponent(airliftCacheRelativePath)
        var files: [SparseRestoreFile] = []
        for key in DialerKey.allCases {
            guard let keyData = renderedKeys[key.label],
                  let png = DialerImageRenderer.resizeRenderedKey(from: keyData, pixelSize: CGSize(width: 512, height: 512)) else {
                throw DialerOperationError.invalidImage
            }
            for name in key.generatedFileNames(regionCode: regionCode) {
                files.append(SparseRestoreFile(targetPath: (cachePath as NSString).appendingPathComponent(name), contents: png))
            }
        }
        progress?(0, 1000)
        let reporter = await makeSparseProgressReporter(progress: progress)
        DispatchQueue.main.async {
            globallogger.log("[Звонилка/SparseRestore] Подготовлено \(files.count) файлов для контейнера «Телефона».")
        }
        try await SparseRestoreEngine.restore(files: files, allowedTargetPaths: Set(files.map(\.targetPath))) { fraction in
            DispatchQueue.main.async { reporter.update(transportFraction: fraction) }
        }
        await MainActor.run { reporter.update(transportFraction: 1.0) }
        progress?(1000, 1000)
        DispatchQueue.main.async { globallogger.log("[Звонилка/SparseRestore] Передача клавиш завершена; проверьте результат после Respring.") }
    }

    private static func restoreSparseRestore(regionCode: String, progress: ProgressHandler?) async throws {
        let container = try await sparseContainerPath()
        let cachePath = (container as NSString).appendingPathComponent(airliftCacheRelativePath)
        let regions = Array(Set([regionCode, "other", "ru", "en"])).sorted()
        var files: [SparseRestoreFile] = []
        for region in regions {
            for key in DialerKey.allCases {
                for name in key.generatedFileNames(regionCode: region) {
                    let path = (cachePath as NSString).appendingPathComponent(name)
                    guard let original = PasscodeThemeManager.savedOriginalData(for: path) else { continue }
                    files.append(SparseRestoreFile(targetPath: path, contents: original))
                }
            }
        }
        guard !files.isEmpty else {
            throw DialerOperationError.writeFailed(L("Нет сохранённых оригиналов клавиш. SparseRestore не может прочитать текущие системные файлы, поэтому восстановление не выполнено."))
        }
        progress?(0, 1000)
        let reporter = await makeSparseProgressReporter(progress: progress)
        try await SparseRestoreEngine.restore(files: files, allowedTargetPaths: Set(files.map(\.targetPath))) { fraction in
            DispatchQueue.main.async { reporter.update(transportFraction: fraction) }
        }
        await MainActor.run { reporter.update(transportFraction: 1.0) }
        progress?(1000, 1000)
        DispatchQueue.main.async { globallogger.log("[Звонилка/SparseRestore] Отправлено сохранённых оригиналов: \(files.count).") }
    }

    private static func removeCreatedFiles(
        canonicalCachesPath: String,
        accessibleCachesPath: String,
        progress: ProgressHandler?
    ) throws -> Int {
        let fm = FileManager.default
        let canonicalBase = URL(fileURLWithPath: canonicalCachesPath).standardizedFileURL.path
        let candidates = createdSystemFiles().filter { path in
            URL(fileURLWithPath: path).standardizedFileURL.path.hasPrefix(canonicalBase + "/")
        }.sorted()
        guard !candidates.isEmpty else { return 0 }

        var handledPaths = Set<String>()
        var firstError: Error?
        var cleared = 0
        for (index, storedPath) in candidates.enumerated() {
            autoreleasepool {
                let canonicalPath = URL(fileURLWithPath: storedPath).standardizedFileURL.path
                guard canonicalPath.hasPrefix(canonicalBase + "/") else { return }
                let relativePath = String(canonicalPath.dropFirst(canonicalBase.count + 1))
                guard let cacheName = relativePath.split(separator: "/", maxSplits: 1).first,
                      cacheName.lowercased().hasPrefix("telephonyui"),
                      DialerKey.matchesAnyKey(fileName: relativePath) else {
                    if firstError == nil {
                        firstError = DialerOperationError.writeFailed(L("Список созданных файлов повреждён. Удаление остановлено, системные файлы не затронуты."))
                    }
                    return
                }

                let accessiblePath = (accessibleCachesPath as NSString).appendingPathComponent(relativePath)
                do {
                    if fm.fileExists(atPath: accessiblePath) {
                        try fm.removeItem(atPath: accessiblePath)
                    }
                    guard !fm.fileExists(atPath: accessiblePath) else {
                        throw DialerOperationError.writeFailed(L("Не удалось удалить созданный файл клавиши: %@", relativePath))
                    }
                    handledPaths.insert(storedPath)
                    handledPaths.insert(canonicalPath)
                    cleared += 1
                } catch {
                    if firstError == nil { firstError = error }
                    let message = error.localizedDescription
                    DispatchQueue.main.async {
                        globallogger.log("[Звонилка] Не удалось удалить \(relativePath): \(message)")
                    }
                }
                progress?(index + 1, candidates.count)
            }
        }
        updateCreatedSystemFiles { $0.subtract(handledPaths) }
        if let firstError { throw firstError }
        return cleared
    }

    private static func restoreAccessible(
        canonicalCachesPath: String,
        accessibleCachesPath: String,
        usesOpenedAccess: Bool,
        progress: ProgressHandler?
    ) throws -> (restored: Int, removed: Int) {
        _ = try telephonyCacheNames(in: accessibleCachesPath)
        let matcher: (String) -> Bool = { relativePath in
            guard let cacheName = relativePath.split(separator: "/", maxSplits: 1).first,
                  cacheName.lowercased().hasPrefix("telephonyui") else { return false }
            return DialerKey.matchesAnyKey(fileName: relativePath)
        }

        let hasCreatedFiles = createdSystemFiles().contains { path in
            URL(fileURLWithPath: path).standardizedFileURL.path.hasPrefix(
                URL(fileURLWithPath: canonicalCachesPath).standardizedFileURL.path + "/"
            )
        }
        var restored = 0
        var restoreError: Error?
        do {
            restored = try PasscodeThemeManager.restoreAll(
                basePath: canonicalCachesPath,
                accessPath: usesOpenedAccess ? accessibleCachesPath : nil,
                keyMatcher: matcher,
                progress: hasCreatedFiles ? nil : progress
            )
        } catch {
            restoreError = error
        }

        var removed = 0
        var removalError: Error?
        do {
            removed = try removeCreatedFiles(
                canonicalCachesPath: canonicalCachesPath,
                accessibleCachesPath: accessibleCachesPath,
                progress: hasCreatedFiles ? progress : nil
            )
        } catch {
            removalError = error
        }

        if let restoreError {
            let nsError = restoreError as NSError
            let originalsMissing = nsError.domain == "PasscodeThemeError" && nsError.code == 413
            if !originalsMissing { throw restoreError }
            if let removalError { throw removalError }
            if removed == 0 { throw restoreError }
        } else if let removalError {
            throw removalError
        }
        return (restored, removed)
    }

    private static func restoreResolved(progress: ProgressHandler?) throws -> (restored: Int, removed: Int) {
        let container = try resolveContainer()
        let cachesPath = (container as NSString).appendingPathComponent(cachesRelativePath)
        if PasscodeCombinedConstants.isEscapeMode {
            return try PasscodeThemeManager.withEscapeAccess(targetPath: cachesPath) { accessibleCachesPath in
                try restoreAccessible(
                    canonicalCachesPath: cachesPath,
                    accessibleCachesPath: accessibleCachesPath,
                    usesOpenedAccess: true,
                    progress: progress
                )
            }
        }
        if PasscodeCombinedConstants.isWorseQueryMode {
            return try PosterManager.withWorseQueryAccess(path: cachesPath, createDir: false) {
                try restoreAccessible(
                    canonicalCachesPath: cachesPath,
                    accessibleCachesPath: cachesPath,
                    usesOpenedAccess: true,
                    progress: progress
                )
            }
        }
        if PasscodeCombinedConstants.isHotd0gMode {
            return try Hotd0gEngine.withAccess(path: cachesPath, requireWritable: true) { accessibleCachesPath in
                try restoreAccessible(
                    canonicalCachesPath: cachesPath,
                    accessibleCachesPath: accessibleCachesPath,
                    usesOpenedAccess: true,
                    progress: progress
                )
            }
        }
        return try restoreAccessible(
            canonicalCachesPath: cachesPath,
            accessibleCachesPath: cachesPath,
            usesOpenedAccess: false,
            progress: progress
        )
    }

    static func restore(regionCode: String, progress: ProgressHandler? = nil) async throws {
        let engine = ExploitEngine(rawValue: PasscodeCombinedConstants.currentEngine) ?? .darkSword
        let sandboxReady = await MainActor.run { SwissKnifeManager.shared.sbxready }
        guard engine.supports(.dialer, sandboxReady: sandboxReady) else {
            throw DialerOperationError.writeFailed(L("Движок %@ не поддерживает восстановление звонилки.", engine.rawValue))
        }
        if PasscodeCombinedConstants.isAirliftMode {
            try await resetAirlift(regionCode: regionCode, progress: progress)
            return
        }
        if PasscodeCombinedConstants.isBookRestoreMode {
            try await restoreBookRestore(regionCode: regionCode, progress: progress)
            return
        }
        if PasscodeCombinedConstants.isSparseRestoreMode {
            try await restoreSparseRestore(regionCode: regionCode, progress: progress)
            return
        }

        let result: (restored: Int, removed: Int)
        if requiresMainActorWrites {
            result = try await MainActor.run { try restoreResolved(progress: progress) }
        } else {
            result = try await Task.detached { try restoreResolved(progress: progress) }.value
        }
        DispatchQueue.main.async {
            globallogger.log("[Звонилка] Восстановлено оригинальных файлов: \(result.restored); удалено созданных файлов: \(result.removed).")
        }
    }

    private static func resetAirlift(regionCode: String, progress: ProgressHandler?) async throws {
        let pairingPath = PairingController.pairingFilePath()
        guard FileManager.default.fileExists(atPath: pairingPath) else { throw DialerOperationError.pairingMissing }
        let container = try await AirliftFastEngine.shared.findAppContainer(pairingPath: pairingPath, bundleID: mobilePhoneBundleID)
        let cachePath = (container as NSString).appendingPathComponent(airliftCacheRelativePath)
        let stage = FileManager.default.temporaryDirectory.appendingPathComponent("SwissKnife-DialerReset-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)

        let invalidPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0xDE, 0xAD, 0xBE, 0xEF])
        var completed = 0
        let total = DialerKey.allCases.count * 6
        for key in DialerKey.allCases {
            for name in key.generatedFileNames(regionCode: regionCode) {
                try invalidPNG.write(to: stage.appendingPathComponent(name), options: .atomic)
                completed += 1
                progress?(completed, total)
            }
        }

        DispatchQueue.main.async { globallogger.log("[Звонилка/Airlift] Сброс кэша клавиш; это не восстановление сохранённых оригиналов.") }
        let ok = await AirliftFastEngine.shared.executeSingleWriteDir(pairingPath: pairingPath, sourceDir: stage.path, targetDir: cachePath)
        guard ok else { throw DialerOperationError.writeFailed(L("Airlift не смог сбросить кэш звонилки.")) }
    }
}
