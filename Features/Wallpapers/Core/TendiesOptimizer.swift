import AVFoundation
import CoreImage
import CoreMedia
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZIPFoundation

nonisolated struct TendiesOptimizationReport: Sendable {
    var descriptors = 0
    var identifiers = 0
    var depthLayers = 0
    var foundImages = 0
    var foundVideos = 0
    var validatedImages = 0
    var normalizedImages = 0
    var validatedVideos = 0
    var transcodedVideos = 0
    var notes: [String] = []

    var summary: String {
        String(format: L("Descriptors: %1$ld. Синхронизированы ID: %2$ld. Слои глубины: %3$ld. Изображения нормализованы: %4$ld из %5$ld. Видео перекодированы: %6$ld из %7$ld."),
               Int64(descriptors), Int64(identifiers), Int64(depthLayers), Int64(normalizedImages), Int64(foundImages), Int64(transcodedVideos), Int64(foundVideos))
    }

    var displayText: String {
        var lines = [summary]
        if notes.isEmpty {
            lines.append(L("Явных повреждений не обнаружено. Итог применения зависит от версии iOS и выбранного движка."))
        } else {
            lines.append(String(format: L("Предупреждения: %ld"), Int64(notes.count)))
            lines.append(contentsOf: notes.prefix(6))
            if notes.count > 6 {
                lines.append(String(format: L("Ещё предупреждений: %ld"), Int64(notes.count - 6)))
            }
        }
        return lines.joined(separator: "\n")
    }
}

nonisolated struct TendiesOptimizedPackage: Sendable {
    let archiveURL: URL
    let workspaceURL: URL
    let report: TendiesOptimizationReport
}

nonisolated enum TendiesOptimizerError: LocalizedError {
    case noDescriptors
    case invalidArchive
    case image(String)
    case video(String)

    var errorDescription: String? {
        switch self {
        case .noDescriptors:
            return L("В архиве нет ни одного пригодного descriptor с Wallpaper.plist. Исходный файл не изменён.")
        case .invalidArchive:
            return L("Не удалось проверить оптимизированный архив .tendies. Исходный файл не изменён.")
        case .image(let detail):
            return L("Изображение не удалось нормализовать: %@", detail)
        case .video(let detail):
            return L("Видео не удалось перекодировать: %@", detail)
        }
    }
}

nonisolated enum TendiesOptimizer {
    typealias ProgressHandler = @Sendable (Double, String) -> Void

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "bmp", "gif"]
    private static let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    static func optimize(
        sourceURL: URL,
        progress: @escaping ProgressHandler
    ) async throws -> TendiesOptimizedPackage {
        let fm = FileManager.default
        let workspace = fm.temporaryDirectory.appendingPathComponent("SwissKnife-TendiesOptimizer-\(UUID().uuidString)", isDirectory: true)
        let payload = workspace.appendingPathComponent("payload", isDirectory: true)
        var handedOff = false
        defer { if !handedOff { try? fm.removeItem(at: workspace) } }
        try fm.createDirectory(at: payload, withIntermediateDirectories: true)

        progress(0.02, L("Безопасная распаковка и проверка структуры .tendies…"))
        try TendiesExporter.extractSafely(archiveURL: sourceURL, to: payload)
        try Task.checkCancellation()

        var report = TendiesOptimizationReport()
        let wallpaperPlists = try regularFiles(in: payload).filter { $0.lastPathComponent == "Wallpaper.plist" }
        guard !wallpaperPlists.isEmpty else { throw TendiesOptimizerError.noDescriptors }
        let grouped = Dictionary(grouping: wallpaperPlists) { descriptorRoot(for: $0, packageRoot: payload) }
        let validGroups = grouped.compactMap { key, value -> (URL, [URL])? in
            guard let key else { return nil }
            return (key, value)
        }.sorted { $0.0.path < $1.0.path }
        guard !validGroups.isEmpty else { throw TendiesOptimizerError.noDescriptors }
        report.descriptors = validGroups.count
        if grouped[nil]?.isEmpty == false {
            report.notes.append(L("Часть Wallpaper.plist находится вне descriptor; её идентификаторы не изменялись."))
        }

        var usedIdentifiers = Set<Int>()
        for (index, group) in validGroups.enumerated() {
            try Task.checkCancellation()
            var identifier = Int.random(in: 10_000...99_999)
            while usedIdentifiers.contains(identifier) { identifier = Int.random(in: 10_000...99_999) }
            usedIdentifiers.insert(identifier)
            do {
                try normalizeDescriptor(at: group.0, wallpaperPlists: group.1, identifier: identifier)
                report.identifiers += 1
            } catch {
                report.notes.append(L("ID не синхронизирован в %@: %@", relative(group.0, to: payload), error.localizedDescription))
            }
            progress(0.08 + 0.22 * Double(index + 1) / Double(validGroups.count), L("Синхронизация идентификаторов descriptor…"))
        }

        for (index, plist) in wallpaperPlists.enumerated() {
            do {
                report.depthLayers += try TendiesDepthFix.apply(toWallpaper: plist)
            } catch {
                report.notes.append(L("Глубина не исправлена в %@: %@", relative(plist, to: payload), error.localizedDescription))
            }
            progress(0.30 + 0.16 * Double(index + 1) / Double(wallpaperPlists.count), L("Проверка слоёв анимации и глубины…"))
        }

        try Task.checkCancellation()
        let files = try regularFiles(in: payload)
        let images = files.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
        report.foundImages = images.count
        for (index, image) in images.enumerated() {
            autoreleasepool {
                do {
                    if try normalizeImageIfNeeded(at: image) {
                        report.normalizedImages += 1
                    }
                    report.validatedImages += 1
                } catch {
                    report.notes.append(L("Изображение сохранено без изменений: %@ — %@", relative(image, to: payload), error.localizedDescription))
                }
            }
            progress(0.46 + 0.18 * Double(index + 1) / Double(max(images.count, 1)), L("Проверка изображений и ориентации…"))
        }

        let videos = files.filter { videoExtensions.contains($0.pathExtension.lowercased()) }
        report.foundVideos = videos.count
        for (index, video) in videos.enumerated() {
            try Task.checkCancellation()
            do {
                if try transcodeVideoIfNeeded(at: video) {
                    report.transcodedVideos += 1
                }
                report.validatedVideos += 1
            } catch {
                report.notes.append(L("Видео сохранено без изменений: %@ — %@", relative(video, to: payload), error.localizedDescription))
            }
            progress(0.64 + 0.16 * Double(index + 1) / Double(max(videos.count, 1)), L("Проверка совместимости видео…"))
        }

        validateCAMLReferences(in: files, root: payload, report: &report)
        progress(0.82, L("Повторная упаковка исправленного .tendies…"))
        let output = workspace.appendingPathComponent("Optimized.tendies")
        try TendiesExporter.zipDirectory(payload, to: output) { fraction in
            progress(0.82 + fraction * 0.15, L("Повторная упаковка исправленного .tendies…"))
        }
        try validateOptimizedArchive(at: output)
        try Task.checkCancellation()
        progress(1.0, L("Оптимизированная копия готова к применению."))
        handedOff = true
        return TendiesOptimizedPackage(archiveURL: output, workspaceURL: workspace, report: report)
    }

    private static func regularFiles(in root: URL) throws -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { throw TendiesOptimizerError.invalidArchive }
        var result: [URL] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true { throw TendiesEditorError.unsafeArchive }
            if values.isRegularFile == true { result.append(url) }
        }
        return result.sorted { $0.path < $1.path }
    }

    private static func descriptorRoot(for wallpaperPlist: URL, packageRoot: URL) -> URL? {
        let fm = FileManager.default
        var current = wallpaperPlist.deletingLastPathComponent()
        let rootPath = packageRoot.standardizedFileURL.path
        for _ in 0..<16 {
            let path = current.standardizedFileURL.path
            guard path == rootPath || path.hasPrefix(rootPath + "/") else { return nil }
            if current.lastPathComponent == "versions" {
                return current.deletingLastPathComponent()
            }
            if fm.fileExists(atPath: current.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier").path) {
                return current
            }
            if path == rootPath { break }
            current = current.deletingLastPathComponent()
        }
        return nil
    }

    private static func normalizeDescriptor(at descriptor: URL, wallpaperPlists: [URL], identifier: Int) throws {
        let fm = FileManager.default
        var changes: [URL: Data] = [:]
        for plistURL in wallpaperPlists {
            let data = try Data(contentsOf: plistURL)
            var format = PropertyListSerialization.PropertyListFormat.binary
            guard let root = try PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format) as? NSMutableDictionary else {
                throw TendiesEditorError.unsupportedWallpaper
            }
            root["identifier"] = identifier
            if let assets = root["assets"] as? NSMutableDictionary {
                normalizeAssetIdentifiers(assets, identifier: identifier)
                if let lockAndHome = assets["lockAndHome"] as? NSMutableDictionary,
                   let defaultAsset = lockAndHome["default"] as? NSMutableDictionary {
                    defaultAsset["identifier"] = identifier
                }
            }
            changes[plistURL] = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
        }

        let descriptorFiles = try regularFiles(in: descriptor)
        for userInfo in descriptorFiles where userInfo.lastPathComponent == "com.apple.posterkit.provider.contents.userInfo" {
            let data = try Data(contentsOf: userInfo)
            var format = PropertyListSerialization.PropertyListFormat.binary
            guard let root = try PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format) as? NSMutableDictionary else {
                throw TendiesEditorError.unsupportedWallpaper
            }
            root["wallpaperRepresentingIdentifier"] = identifier
            changes[userInfo] = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
        }
        let identifierURL = descriptor.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier")
        changes[identifierURL] = Data(String(identifier).utf8)

        var backups: [(URL, Data?)] = []
        var written: [URL] = []
        do {
            for (url, data) in changes {
                backups.append((url, try? Data(contentsOf: url)))
                try data.write(to: url, options: .atomic)
                written.append(url)
            }
        } catch {
            for (url, original) in backups {
                if let original {
                    try? original.write(to: url, options: .atomic)
                } else if written.contains(url) {
                    try? fm.removeItem(at: url)
                }
            }
            throw error
        }
    }

    private static func normalizeAssetIdentifiers(_ node: Any, identifier: Int) {
        if let dictionary = node as? NSMutableDictionary {
            if dictionary["identifier"] != nil { dictionary["identifier"] = identifier }
            for value in dictionary.allValues { normalizeAssetIdentifiers(value, identifier: identifier) }
        } else if let array = node as? NSMutableArray {
            for value in array { normalizeAssetIdentifiers(value, identifier: identifier) }
        }
    }

    private static func normalizeImageIfNeeded(at url: URL) throws -> Bool {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue > 0, height.intValue > 0,
              width.doubleValue * height.doubleValue <= 80_000_000,
              let image = CGImageSourceCreateImageAtIndex(source, 0, options) else {
            throw TendiesOptimizerError.image(L("файл повреждён, слишком велик или имеет неподдерживаемый формат"))
        }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        guard orientation > 1 && orientation <= 8 else { return false }
        let supportedDestinationTypes = CGImageDestinationCopyTypeIdentifiers() as? [CFString] ?? []
        guard supportedDestinationTypes.contains(type) else {
            throw TendiesOptimizerError.image(L("формат не поддерживает сохранение нормализованной ориентации"))
        }
        let oriented = CIImage(cgImage: image).oriented(forExifOrientation: orientation)
        guard let outputImage = ciContext.createCGImage(oriented, from: oriented.extent) else {
            throw TendiesOptimizerError.image(L("не удалось применить ориентацию"))
        }
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).\(url.pathExtension)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, type, 1, nil) else {
            throw TendiesOptimizerError.image(L("не удалось создать выходной файл"))
        }
        let metadata = (properties as NSDictionary).mutableCopy() as? NSMutableDictionary ?? NSMutableDictionary()
        metadata[kCGImagePropertyOrientation] = 1
        if type == UTType.jpeg.identifier as CFString {
            metadata[kCGImageDestinationLossyCompressionQuality] = 1.0
        }
        CGImageDestinationAddImage(destination, outputImage, metadata)
        guard CGImageDestinationFinalize(destination) else {
            throw TendiesOptimizerError.image(L("не удалось записать нормализованные пиксели"))
        }
        guard let check = CGImageSourceCreateWithURL(temporary as CFURL, options),
              CGImageSourceCreateImageAtIndex(check, 0, options) != nil else {
            throw TendiesOptimizerError.image(L("проверка результата не пройдена"))
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        return true
    }

    private static func transcodeVideoIfNeeded(at url: URL) throws -> Bool {
        let asset = AVURLAsset(url: url)
        let videoTracks = asset.tracks(withMediaType: .video)
        guard !videoTracks.isEmpty else {
            throw TendiesOptimizerError.video(L("отсутствует видеодорожка"))
        }
        let compatibleVideo = videoTracks.allSatisfy {
            let codec = codecIdentifier(for: $0)
            return codec == kCMVideoCodecType_H264 || codec == kCMVideoCodecType_HEVC
        }
        let audioTracks = asset.tracks(withMediaType: .audio)
        let compatibleAudio = audioTracks.allSatisfy {
            let codec = codecIdentifier(for: $0)
            return codec == fourCC("mp4a") || codec == fourCC("alac")
        }
        if asset.isPlayable && compatibleVideo && compatibleAudio { return false }

        let fm = FileManager.default
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).\(url.pathExtension)")
        defer { try? fm.removeItem(at: temporary) }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw TendiesOptimizerError.video(L("система не смогла создать сеанс преобразования"))
        }
        let outputType: AVFileType = url.pathExtension.lowercased() == "mov" ? .mov : .mp4
        guard session.supportedFileTypes.contains(outputType) else {
            throw TendiesOptimizerError.video(L("контейнер не поддерживается системным кодеком"))
        }
        session.outputURL = temporary
        session.outputFileType = outputType
        session.shouldOptimizeForNetworkUse = true
        let semaphore = DispatchSemaphore(value: 0)
        session.exportAsynchronously { semaphore.signal() }
        guard semaphore.wait(timeout: .now() + 300) == .success else {
            session.cancelExport()
            throw TendiesOptimizerError.video(L("превышено время обработки"))
        }
        guard session.status == .completed else {
            let detail = session.error?.localizedDescription ?? L("кодек или контейнер не поддерживается")
            throw TendiesOptimizerError.video(detail)
        }
        let result = AVURLAsset(url: temporary)
        guard result.isPlayable, !result.tracks(withMediaType: .video).isEmpty else {
            throw TendiesOptimizerError.video(L("результат не прошёл проверку воспроизведения"))
        }
        _ = try fm.replaceItemAt(url, withItemAt: temporary)
        return true
    }

    private static func codecIdentifier(for track: AVAssetTrack) -> FourCharCode {
        guard let rawDescription = track.formatDescriptions.first else { return 0 }
        let object = rawDescription as AnyObject
        guard CFGetTypeID(object) == CMFormatDescriptionGetTypeID() else { return 0 }
        let description = unsafeDowncast(object, to: CMFormatDescription.self)
        return CMFormatDescriptionGetMediaSubType(description)
    }

    private static func fourCC(_ value: String) -> FourCharCode {
        value.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
    }

    private static func validateCAMLReferences(in files: [URL], root: URL, report: inout TendiesOptimizationReport) {
        for file in files where file.pathExtension.lowercased() == "caml" {
            guard let data = try? Data(contentsOf: file), data.count <= 16 * 1024 * 1024,
                  let text = String(data: data, encoding: .utf8),
                  text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") else { continue }
            let delegate = TendiesOptimizerReferenceParser()
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false
            parser.delegate = delegate
            guard parser.parse() else {
                report.notes.append(L("XML-структура повреждена: %@", relative(file, to: root)))
                continue
            }
            for reference in delegate.paths {
                let decoded = reference.removingPercentEncoding ?? reference
                guard let safe = TendiesExporter.safeRelativePath(decoded) else {
                    report.notes.append(L("Небезопасная ссылка в %@: %@", relative(file, to: root), reference))
                    continue
                }
                let target = file.deletingLastPathComponent().appendingPathComponent(safe)
                if !FileManager.default.fileExists(atPath: target.path) {
                    report.notes.append(L("Отсутствует ресурс %@, указанный в %@", safe, relative(file, to: root)))
                }
            }
        }
    }

    private static func validateOptimizedArchive(at url: URL) throws {
        do {
            let archive = try Archive(url: url, accessMode: .read)
            var plists = 0
            var entries = 0
            for entry in archive {
                entries += 1
                guard entries <= 1024, TendiesExporter.safeRelativePath(entry.path) != nil || entry.path.hasPrefix("__MACOSX/") else {
                    throw TendiesOptimizerError.invalidArchive
                }
                if entry.path.hasSuffix("/Wallpaper.plist") { plists += 1 }
            }
            guard plists > 0 else { throw TendiesOptimizerError.invalidArchive }
        } catch let error as TendiesOptimizerError {
            throw error
        } catch {
            throw TendiesOptimizerError.invalidArchive
        }
    }

    private static func relative(_ url: URL, to root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return url.lastPathComponent }
        return String(path.dropFirst(rootPath.count + 1))
    }
}

nonisolated private final class TendiesOptimizerReferenceParser: NSObject, XMLParserDelegate {
    var paths: [String] = []
    private var seen = Set<String>()

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let isResource = elementName == "CGImage" || elementName == "AVPlayerItem" || elementName == "contents"
        guard isResource, let src = attributeDict["src"], seen.insert(src).inserted else { return }
        paths.append(src)
    }
}
