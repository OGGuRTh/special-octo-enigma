import AirliftFFI
import Compression
import Darwin
import SwiftUI
import UIKit
import ZIPFoundation

nonisolated enum PosterStoreSection: String, CaseIterable {
    case wpKit
    case mercury
    case photos

    func relativeDescriptorsPath(version: Int) -> String {
        switch self {
        case .wpKit:
            return "Library/Application Support/PRBPosterExtensionDataStore/\(version)/Extensions/com.apple.WallpaperKit.CollectionsPoster/descriptors"
        case .mercury:
            return "Library/Application Support/PRBPosterExtensionDataStore/\(version)/Extensions/com.apple.MercuryPoster/descriptors"
        case .photos:
            return "Library/Application Support/PRBPosterExtensionDataStore/\(version)/Extensions/com.apple.PhotosUIPrivate.PhotosPosterProvider/descriptors"
        }
    }
}

enum PosterWorseQueryError: LocalizedError {
    case missingAppGroup
    case containerNotFound
    case emptyPackage
    case grantFailed(code: Int64, target: String, group: String)
    case notReadableOrWritable(target: String, group: String)

    var errorDescription: String? {
        switch self {
        case .missingAppGroup:
            return "Нет доступа к App Group (код -1). Проверьте entitlements и подпись."
        case .containerNotFound:
            return "Не удалось найти контейнер PosterBoard на устройстве."
        case .emptyPackage:
            return "В пакете .tendies не найдены элементы для установки."
        case .grantFailed(let code, let target, let group):
            return "WorseQuery не выдал доступ (\(code)) к \(target) [группа: \(group)]."
        case .notReadableOrWritable(let target, let group):
            return "Дескриптор получен, но путь недоступен для чтения/записи из песочницы: \(target) [группа: \(group)]."
        }
    }
}

nonisolated private final class PosterWorseQueryResolverCache: @unchecked Sendable {
    private let lock = NSLock()
    private var appGroup: String?
    private var containerPath: String?
    private var mobilePhoneContainerPath: String?
    private var directoryPaths: [String: [String]] = [:]

    func cachedAppGroup() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return appGroup
    }

    func store(appGroup: String) {
        lock.lock()
        self.appGroup = appGroup
        lock.unlock()
    }

    func cachedContainerPath() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return containerPath
    }

    func store(containerPath: String) {
        lock.lock()
        self.containerPath = containerPath
        lock.unlock()
    }

    func cachedMobilePhoneContainerPath() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return mobilePhoneContainerPath
    }

    func store(mobilePhoneContainerPath: String) {
        lock.lock()
        self.mobilePhoneContainerPath = mobilePhoneContainerPath
        lock.unlock()
    }

    func paths(in root: String) -> [String]? {
        lock.lock()
        if let cached = directoryPaths[root] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let fm = FileManager.default
        let baselineURL = fm.temporaryDirectory.appendingPathComponent(".wq-baseline-\(UUID().uuidString)")
        do {
            try Data("worse_query".utf8).write(to: baselineURL, options: .atomic)
        } catch {
            return nil
        }
        defer { try? fm.removeItem(at: baselineURL) }

        var baselineInfo = stat()
        guard stat(baselineURL.path, &baselineInfo) == 0, baselineInfo.st_ino > 0 else { return nil }
        let maximumInode = UInt64(baselineInfo.st_ino)
        let startedAt = Date()
        DispatchQueue.main.async {
            globallogger.log("[WorseQuery] Поиск контейнеров в \(root): проверка inode до \(maximumInode).")
        }

        guard let resolved = pathleak(root, baselineURL.path, maximumInode, nil, { message in
            DispatchQueue.main.async {
                globallogger.log("[WorseQuery] \(message ?? "без подробностей")")
            }
        }) else { return nil }
        let elapsed = String(format: "%.1f", Date().timeIntervalSince(startedAt))
        DispatchQueue.main.async {
            globallogger.log("[WorseQuery] Найдено кандидатов: \(resolved.count), время: \(elapsed) с.")
        }
        lock.lock()
        directoryPaths[root] = resolved
        lock.unlock()
        return resolved
    }
}

extension PosterManager {
    nonisolated private static let resolverCache = PosterWorseQueryResolverCache()
    nonisolated private static let protectedContainerMetadataName = ".com.apple.mobile_container_manager.metadata.plist"

    nonisolated static func resolveWorseQueryAppGroup() -> String? {
        if let cached = Self.resolverCache.cachedAppGroup() { return cached }
        let fm = FileManager.default

        if let task = SecTaskCreateFromSelf(nil),
           let groups = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String] {
            for identifier in groups {
                if fm.containerURL(forSecurityApplicationGroupIdentifier: identifier) != nil {
                    Self.resolverCache.store(appGroup: identifier)
                    return identifier
                }
            }
        }

        let bundleID = Bundle.main.bundleIdentifier ?? "com.werpon.swissknife"
        let candidates = [
            "group.com.jbdotparty.Erosion.WQ",
            "group.\(bundleID)",
            "group.com.jbdotparty.Erosion"
        ]
        if let found = candidates.first(where: { fm.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }) {
            Self.resolverCache.store(appGroup: found)
            return found
        }

        let root = "/var/mobile/Containers/Shared/AppGroup"
        if let dirs = Self.resolverCache.paths(in: root) {
            for dir in dirs {
                let metaPlist = URL(fileURLWithPath: dir).appendingPathComponent(Self.protectedContainerMetadataName)
                if let data = try? Data(contentsOf: metaPlist),
                   let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                   let identifier = plist["MCMMetadataIdentifier"] as? String,
                   identifier.hasPrefix("group.\(bundleID)") || identifier.contains("Erosion") || identifier.contains("swissknife"),
                   fm.containerURL(forSecurityApplicationGroupIdentifier: identifier) != nil {
                    Self.resolverCache.store(appGroup: identifier)
                    return identifier
                }
            }
        }
        return nil
    }

    nonisolated private static func normalizedContainerPath(_ path: String) -> String {
        let standardized = (path as NSString).standardizingPath
        if standardized.hasPrefix("/private/var/") {
            return String(standardized.dropFirst("/private".count))
        }
        return standardized
    }

    nonisolated private static func metadataIdentifier(at containerPath: String) -> String? {
        let metadataURL = URL(fileURLWithPath: containerPath).appendingPathComponent(protectedContainerMetadataName)
        guard let data = try? Data(contentsOf: metadataURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return plist["MCMMetadataIdentifier"] as? String
    }



    nonisolated private static func grantedContainerIdentifier(at containerPath: String) -> String? {
        var buffer = [CChar](repeating: 0, count: 512)
        let length = getxattr(containerPath, "com.apple.containermanager.identifier", &buffer, 511, 0, 0)
        if length > 0 {
            buffer[min(Int(length), 511)] = 0
            if let identifier = String(validatingUTF8: buffer), !identifier.isEmpty {
                return identifier
            }
        }
        return metadataIdentifier(at: containerPath)
    }

    nonisolated private static func containerCacheKey(identifier: String, roots: [String]) -> String {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.werpon.swissknife"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        return "PosterManager.WorseQuery.container.v2|\(bundleID)|\(os)|\(identifier)|\(roots.joined(separator: ","))"
    }

    nonisolated private static func validatedCachedContainerPath(
        identifier: String,
        roots: [String],
        group: String
    ) -> String? {
        let defaults = UserDefaults.standard
        let key = containerCacheKey(identifier: identifier, roots: roots)
        guard let candidate = defaults.string(forKey: key),
              FileManager.default.fileExists(atPath: candidate) else { return nil }
        let normalized = normalizedContainerPath(candidate)
        guard roots.contains(where: {
            let root = normalizedContainerPath($0)
            return normalized == root || normalized.hasPrefix(root + "/")
        }) else {
            defaults.removeObject(forKey: key)
            return nil
        }

        do {
            let matches = try withTargetAccess(path: candidate, group: group, createDir: false, requireWritable: false) {
                grantedContainerIdentifier(at: candidate) == identifier
            }
            if matches { return candidate }
        } catch {


        }
        defaults.removeObject(forKey: key)
        return nil
    }

    nonisolated private static func discoverContainerPath(
        identifier: String,
        roots: [String],
        fallbackValidation: ((String) -> Bool)? = nil
    ) -> String? {
        guard let group = resolveWorseQueryAppGroup() else { return nil }
        if let cached = validatedCachedContainerPath(identifier: identifier, roots: roots, group: group) {
            return cached
        }

        var candidates: [String] = []
        var seen = Set<String>()
        for root in roots {
            for candidate in resolverCache.paths(in: root) ?? [] {
                let normalized = normalizedContainerPath(candidate)
                if seen.insert(normalized).inserted { candidates.append(candidate) }
            }
        }



        for candidate in candidates where metadataIdentifier(at: candidate) == identifier {
            UserDefaults.standard.set(candidate, forKey: containerCacheKey(identifier: identifier, roots: roots))
            return candidate
        }

        var grantedCount = 0
        for candidate in candidates {
            do {
                let match = try withTargetAccess(path: candidate, group: group, createDir: false, requireWritable: false) { () -> Bool in
                    if grantedContainerIdentifier(at: candidate) == identifier { return true }
                    return fallbackValidation?(candidate) ?? false
                }
                if match {
                    grantedCount += 1
                    UserDefaults.standard.set(candidate, forKey: containerCacheKey(identifier: identifier, roots: roots))
                    return candidate
                }
                grantedCount += 1
            } catch {
                continue
            }
        }
        DispatchQueue.main.async {
            globallogger.log("[WorseQuery] Контейнер \(identifier) не найден: кандидатов \(candidates.count), доступ открыт для \(grantedCount).")
        }
        return nil
    }

    func resolvePosterBoardContainerPath() -> String? {
        let fm = FileManager.default
        if let cached = Self.resolverCache.cachedContainerPath(), fm.fileExists(atPath: cached) {
            return cached
        }

        let roots = ["/var/mobile/Containers/Data/Application"]
        let dataStore = "Library/Application Support/PRBPosterExtensionDataStore"
        if let resolved = Self.discoverContainerPath(
            identifier: "com.apple.PosterBoard",
            roots: roots,
            fallbackValidation: { candidate in
                fm.fileExists(atPath: (candidate as NSString).appendingPathComponent(dataStore))
            }
        ) {
            Self.resolverCache.store(containerPath: resolved)
            return resolved
        }

        let fallback = "/var/mobile/Library/Application Support/PosterBoard"
        if fm.fileExists(atPath: fallback) {
            Self.resolverCache.store(containerPath: fallback)
            return fallback
        }
        return nil
    }

    nonisolated static func resolveMobilePhoneContainerPath() -> String? {
        let fm = FileManager.default
        if let cached = resolverCache.cachedMobilePhoneContainerPath(), fm.fileExists(atPath: cached) {
            return cached
        }
        let roots = [
            "/var/mobile/Containers/Data/Application",
            "/var/containers/Data/System",
            "/var/mobile/Containers/Data/InternalDaemon",
            "/var/mobile/Containers/Data/PluginKitPlugin"
        ]

        func hasTelephonyCache(at containerPath: String) -> Bool {
            let cachesPath = (containerPath as NSString).appendingPathComponent("Library/Caches")
            guard let entries = try? fm.contentsOfDirectory(atPath: cachesPath) else { return false }
            return entries.contains { entry in
                guard entry.lowercased().hasPrefix("telephonyui") else { return false }
                var isDirectory: ObjCBool = false
                let path = (cachesPath as NSString).appendingPathComponent(entry)
                return fm.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
            }
        }

        guard let resolved = discoverContainerPath(
            identifier: "com.apple.mobilephone",
            roots: roots,
            fallbackValidation: hasTelephonyCache
        ) else { return nil }
        resolverCache.store(mobilePhoneContainerPath: resolved)
        return resolved
    }

    private func resolveAllWallpaperRelatedPaths(primaryContainer: String, version: Int) -> [(label: String, path: String)] {
        let fm = FileManager.default
        let base = (primaryContainer as NSString).standardizingPath
        var targets: [(String, String)] = []

        for section in PosterStoreSection.allCases {
            targets.append(("descriptors/\(section.rawValue)", "\(base)/\(section.relativeDescriptorsPath(version: version))"))
        }

        targets.append(("dataStore/version", "\(base)/Library/Application Support/PRBPosterExtensionDataStore/\(version)"))
        targets.append(("dataStore/root", "\(base)/Library/Application Support/PRBPosterExtensionDataStore"))
        targets.append(("posterBoard/caches", "\(base)/Library/Caches"))
        targets.append(("posterBoard/documents", "\(base)/Documents"))

        let extraBundleKeywords = ["PosterBoard", "WallpaperKit", "CollectionsPoster", "PhotosPosterProvider", "MercuryPoster"]
        let extraRoots = [
            "/var/mobile/Containers/Data/Application",
            "/var/mobile/Containers/Data/PluginKitPlugin"
        ]

        for root in extraRoots {
            for dir in Self.resolverCache.paths(in: root) ?? [] {
                let cleanDir = (dir as NSString).standardizingPath
                if cleanDir == base { continue }
                let metaPlist = URL(fileURLWithPath: cleanDir).appendingPathComponent(Self.protectedContainerMetadataName)
                guard let data = try? Data(contentsOf: metaPlist),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      let identifier = plist["MCMMetadataIdentifier"] as? String else {
                    continue
                }
                if extraBundleKeywords.contains(where: { identifier.localizedCaseInsensitiveContains($0) }) {
                    targets.append(("\(identifier)/dataStore", "\(cleanDir)/Library/Application Support/PRBPosterExtensionDataStore"))
                    targets.append(("\(identifier)/caches", "\(cleanDir)/Library/Caches"))
                    targets.append(("\(identifier)/documents", "\(cleanDir)/Documents"))
                }
            }
        }

        var seen = Set<String>()
        return targets.filter { item in
            let normalized = (item.1 as NSString).standardizingPath
            if seen.contains(normalized) { return false }
            seen.insert(normalized)
            return fm.fileExists(atPath: normalized) || item.0.hasPrefix("descriptors/")
        }
    }

    private func purgeContents(ofDirectory targetPath: String, fileManager: FileManager) -> (removedCount: Int, errorMessages: [String]) {
        var removedCount = 0
        var errorMessages: [String] = []
        let contents = (try? fileManager.contentsOfDirectory(atPath: targetPath)) ?? []

        for item in contents {
            if item == Self.protectedContainerMetadataName { continue }
            let fullPath = (targetPath as NSString).appendingPathComponent(item)
            do {
                try fileManager.removeItem(atPath: fullPath)
                removedCount += 1
            } catch {
                errorMessages.append("\(item): \(error.localizedDescription)")
            }
        }
        return (removedCount, errorMessages)
    }

    private func backupWorseQueryContents(
        ofDirectory sourcePath: String,
        to backupURL: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(at: backupURL, withIntermediateDirectories: true)
        guard fileManager.fileExists(atPath: sourcePath) else { return }
        for item in try fileManager.contentsOfDirectory(atPath: sourcePath) where item != Self.protectedContainerMetadataName {
            try fileManager.copyItem(
                at: URL(fileURLWithPath: sourcePath).appendingPathComponent(item),
                to: backupURL.appendingPathComponent(item)
            )
        }
    }

    private func restoreWorseQueryContents(
        from backupURL: URL,
        to targetPath: String,
        fileManager: FileManager
    ) throws {
        _ = purgeContents(ofDirectory: targetPath, fileManager: fileManager)
        guard fileManager.fileExists(atPath: backupURL.path) else { return }
        for item in try fileManager.contentsOfDirectory(atPath: backupURL.path) {
            try fileManager.copyItem(
                at: backupURL.appendingPathComponent(item),
                to: URL(fileURLWithPath: targetPath).appendingPathComponent(item)
            )
        }
    }

    private func detectTendiesSection(in extractedRoot: URL) -> PosterStoreSection {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: extractedRoot, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for item in items {
            let lower = item.lastPathComponent.lowercased()
            if lower.contains("video-descriptor") {
                return .photos
            }
            if let subItems = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: .skipsHiddenFiles),
               subItems.contains(where: { $0.lastPathComponent == "VideoCAML" }) {
                return .photos
            }
        }
        return .wpKit
    }

    nonisolated private static func acquireWorseQueryHandle(path: String, group: String, createDir: Bool) -> Int64 {
        let preferAlt = normalizedContainerPath(path).contains("/var/mobile/Containers/Shared/AppGroup") && ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
        var handle = worse_query(path, group, preferAlt, createDir)
        if handle < 0 {
            handle = worse_query(path, group, !preferAlt, createDir)
        }
        return handle
    }

    nonisolated static func withWorseQueryAccess<T>(path: String, createDir: Bool = false, body: () throws -> T) throws -> T {
        guard let group = Self.resolveWorseQueryAppGroup() else {
            throw PosterWorseQueryError.missingAppGroup
        }
        return try Self.withTargetAccess(path: path, group: group, createDir: createDir, body: body)
    }

    nonisolated private static func withTargetAccess<T>(path: String, group: String, createDir: Bool = true, requireWritable: Bool = true, body: () throws -> T) throws -> T {
        let handle = acquireWorseQueryHandle(path: path, group: group, createDir: createDir)
        guard handle >= 0 else {
            throw PosterWorseQueryError.grantFailed(code: handle, target: path, group: group)
        }
        defer { worse_query_release(handle) }

        let fm = FileManager.default
        if fm.fileExists(atPath: path) {
            let readable = fm.isReadableFile(atPath: path)
            let writable = !requireWritable || fm.isWritableFile(atPath: path)
            if !readable || !writable {
                throw PosterWorseQueryError.notReadableOrWritable(target: path, group: group)
            }
        }

        return try body()
    }

    func applyTendiesWorseQuery(fileURL: URL, completion: @escaping (Bool, String) -> Void) {
        guard !isInstalling else { return }

        guard let group = Self.resolveWorseQueryAppGroup() else {
            let msg = PosterWorseQueryError.missingAppGroup.localizedDescription
            DispatchQueue.main.async {
                self.errorMessage = msg
                self.statusMessage = msg
                completion(false, msg)
            }
            return
        }

        Task {
            await MainActor.run {
                self.isInstalling = true
                self.errorMessage = nil
                self.oldVal = 0.01
                self.progress = 0.01
                self.currentTargetProgress = 0.01
                self.statusMessage = "Поиск контейнера PosterBoard..."
                self.startLiveProgressEngine()
            }

            let fm = FileManager.default
            let tempDir = fm.temporaryDirectory.appendingPathComponent("wq_pb_\(UUID().uuidString)")

            do {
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
                    self.setTargetProgress(0.35, text: L("Распаковка пакета обоев (.tendies)..."))
                }

                let unzippedDir = try unzipFile(at: localArchive)
                _ = try? TendiesDepthFix.apply(to: unzippedDir)
                let section = detectTendiesSection(in: unzippedDir)
                let descriptorsFolders = try extractCollectionDescriptors(from: unzippedDir)

                guard let containerPath = resolvePosterBoardContainerPath() else {
                    throw PosterWorseQueryError.containerNotFound
                }

                let version = currentStructVersion()
                let targetPath = "\(containerPath)/\(section.relativeDescriptorsPath(version: version))"

                await MainActor.run {
                    self.setTargetProgress(0.55, text: L("Сброс коллекций..."))
                }

                var sourceItems: [URL] = []
                for sourceDir in descriptorsFolders {
                    let items = try fm.contentsOfDirectory(
                        at: sourceDir,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )
                    sourceItems.append(contentsOf: items.filter { $0.lastPathComponent != "__MACOSX" })
                }
                guard !sourceItems.isEmpty else { throw PosterWorseQueryError.emptyPackage }
                let copyStatus = L("Запись новых обоев через WorseQuery...")
                let backupURL = tempDir.appendingPathComponent("descriptor-backup", isDirectory: true)
                var completedItems = 0



                try Self.withTargetAccess(path: targetPath, group: group, createDir: true) {
                    try fm.createDirectory(atPath: targetPath, withIntermediateDirectories: true, attributes: nil)
                    try backupWorseQueryContents(ofDirectory: targetPath, to: backupURL, fileManager: fm)
                    do {
                        let purge = purgeContents(ofDirectory: targetPath, fileManager: fm)
                        if purge.removedCount == 0 && !purge.errorMessages.isEmpty {
                            throw NSError(
                                domain: "SwissKnife.PosterBoard",
                                code: -1,
                                userInfo: [NSLocalizedDescriptionKey: purge.errorMessages.joined(separator: "; ")]
                            )
                        }

                        DispatchQueue.main.async {
                            self.setTargetProgress(0.75, text: copyStatus)
                        }
                        for item in sourceItems {
                            if section != .mercury {
                                try randomizeWallpaperId(url: item)
                            }
                            let destURL = section == .mercury
                                ? URL(fileURLWithPath: targetPath).appendingPathComponent(item.lastPathComponent)
                                : URL(fileURLWithPath: targetPath).appendingPathComponent(UUID().uuidString)
                            try fm.copyItem(at: item, to: destURL)
                            guard fm.fileExists(atPath: destURL.path) else { throw CocoaError(.fileWriteUnknown) }
                            completedItems += 1
                            reportItemProgress(
                                completed: completedItems,
                                total: sourceItems.count,
                                start: 0.75,
                                end: 0.95,
                                text: copyStatus
                            )
                        }
                    } catch {
                        try? restoreWorseQueryContents(from: backupURL, to: targetPath, fileManager: fm)
                        throw error
                    }
                }

                stopLiveProgressEngine()
                await MainActor.run {
                    self.currentTargetProgress = 1.0
                    self.oldVal = 1.0
                    self.progress = 1.0
                    self.statusMessage = "Применено через WorseQuery (\(section.rawValue))"
                    self.isInstalling = false
                    completion(true, "Коллекции сброшены, обои добавлены в раздел \(section.rawValue). Откройте PosterBoard и перезапустите его.")
                }
            } catch {
                stopLiveProgressEngine()
                let errMsg = error.localizedDescription
                await MainActor.run {
                    self.isInstalling = false
                    self.errorMessage = errMsg
                    self.statusMessage = errMsg
                    completion(false, errMsg)
                }
            }
        }
    }

    func fixBugWithDummyArchiveWorseQuery(completion: @escaping (Bool, String) -> Void) {
        purgeSectionWorseQuery(.wpKit, completion: completion)
    }

    func purgeAllSectionsWorseQuery(completion: @escaping (Bool, String) -> Void) {
        guard !isInstalling else { return }

        guard let group = Self.resolveWorseQueryAppGroup() else {
            let msg = PosterWorseQueryError.missingAppGroup.localizedDescription
            DispatchQueue.main.async {
                self.errorMessage = msg
                self.statusMessage = msg
                completion(false, msg)
            }
            return
        }

        guard let containerPath = resolvePosterBoardContainerPath() else {
            let msg = PosterWorseQueryError.containerNotFound.localizedDescription
            DispatchQueue.main.async {
                self.errorMessage = msg
                self.statusMessage = msg
                completion(false, msg)
            }
            return
        }

        isInstalling = true
        errorMessage = nil
        updateStatus("Полная очистка данных обоев PosterBoard через WorseQuery...")

        DispatchQueue.global(qos: .userInteractive).async {
            let fm = FileManager.default
            let version = self.currentStructVersion()
            let targets = self.resolveAllWallpaperRelatedPaths(primaryContainer: containerPath, version: version)

            var totalRemoved = 0
            var clearedLabels: [String] = []
            var errors: [String] = []

            for target in targets {
                do {
                    try Self.withTargetAccess(path: target.path, group: group, createDir: false) {
                        guard fm.fileExists(atPath: target.path) else { return }
                        let res = self.purgeContents(ofDirectory: target.path, fileManager: fm)
                        totalRemoved += res.removedCount
                        if res.removedCount > 0 {
                            clearedLabels.append("\(target.label) (\(res.removedCount))")
                        }
                        if !res.errorMessages.isEmpty {
                            errors.append("\(target.label): \(res.errorMessages.joined(separator: "; "))")
                        }
                    }
                } catch {
                    errors.append("\(target.label): \(error.localizedDescription)")
                }
            }

            DispatchQueue.main.async {
                self.isInstalling = false
                if totalRemoved > 0 && errors.isEmpty {
                    let summary = "Удалено объектов: \(totalRemoved) (\(clearedLabels.joined(separator: ", "))). Перезапустите PosterBoard или устройство."
                    self.statusMessage = "Все данные обоев удалены"
                    completion(true, summary)
                } else if totalRemoved > 0 {
                    let summary = "Частично удалено объектов: \(totalRemoved) (\(clearedLabels.joined(separator: ", "))).\nОшибки доступа/удаления:\n\(errors.joined(separator: "\n"))"
                    self.errorMessage = summary
                    self.statusMessage = "Очищено частично"
                    completion(true, summary)
                } else {
                    let msg = errors.isEmpty
                        ? "Не найдено элементов для удаления в хранилище PosterBoard (группа: \(group))."
                        : errors.joined(separator: "\n")
                    self.errorMessage = msg
                    self.statusMessage = msg
                    completion(false, msg)
                }
            }
        }
    }

    private func purgeSectionWorseQuery(_ section: PosterStoreSection, completion: @escaping (Bool, String) -> Void) {
        guard !isInstalling else { return }

        guard let group = Self.resolveWorseQueryAppGroup() else {
            let msg = PosterWorseQueryError.missingAppGroup.localizedDescription
            DispatchQueue.main.async {
                self.errorMessage = msg
                self.statusMessage = msg
                completion(false, msg)
            }
            return
        }

        guard let containerPath = resolvePosterBoardContainerPath() else {
            let msg = PosterWorseQueryError.containerNotFound.localizedDescription
            DispatchQueue.main.async {
                self.errorMessage = msg
                self.statusMessage = msg
                completion(false, msg)
            }
            return
        }

        isInstalling = true
        errorMessage = nil
        updateStatus("Сброс раздела \(section.rawValue) через WorseQuery...")

        DispatchQueue.global(qos: .userInteractive).async {
            let fm = FileManager.default
            let targetPath = "\(containerPath)/\(section.relativeDescriptorsPath(version: self.currentStructVersion()))"
            do {
                try Self.withTargetAccess(path: targetPath, group: group, createDir: false) {
                    let res = self.purgeContents(ofDirectory: targetPath, fileManager: fm)
                    if res.removedCount == 0 && !res.errorMessages.isEmpty {
                        throw NSError(
                            domain: "SwissKnife.PosterBoard",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: res.errorMessages.joined(separator: "; ")]
                        )
                    }
                }
                DispatchQueue.main.async {
                    self.isInstalling = false
                    self.statusMessage = "Раздел \(section.rawValue) сброшен"
                    completion(true, "Раздел \(section.rawValue) успешно сброшен через WorseQuery.")
                }
            } catch {
                let errMsg = error.localizedDescription
                DispatchQueue.main.async {
                    self.isInstalling = false
                    self.errorMessage = errMsg
                    self.statusMessage = errMsg
                    completion(false, errMsg)
                }
            }
        }
    }
}
