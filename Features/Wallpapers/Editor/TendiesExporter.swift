import CoreImage
import Foundation
import ImageIO
import UIKit
import ZIPFoundation

struct TendiesImportedPackage {
    let name: String
    let identifier: Int
    let lockData: Data
    let homeData: Data?
    let resolution: TendiesResolution?
}


// Подход к генерации CAML/NSKeyedArchiver: PosterLab (MIT), Copyright (c) 2026 gerdaroot.
enum TendiesExporter {
    typealias ProgressHandler = (Double, String) -> Void

    static func export(
        document: TendiesDocument,
        lockData: Data,
        homeData: Data,
        progress: @escaping ProgressHandler
    ) async throws -> URL {
        try Task.checkCancellation()
        let fm = FileManager.default
        let workspace = fm.temporaryDirectory.appendingPathComponent("SwissKnife-Tendies-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: workspace) }

        let package = workspace.appendingPathComponent("package", isDirectory: true)
        let descriptors = package.appendingPathComponent("descriptors", isDirectory: true)
        let descriptor = descriptors.appendingPathComponent(UUID().uuidString.uppercased(), isDirectory: true)
        let version = descriptor.appendingPathComponent("versions/1", isDirectory: true)
        let contents = version.appendingPathComponent("contents", isDirectory: true)
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)

        progress(0.04, L("Рендеринг экрана блокировки…"))
        let size = await MainActor.run { document.resolution.pixelSize() }
        let lockImage = try render(data: lockData, layer: document.lock, background: document.background, size: size)
        try Task.checkCancellation()
        let canReuseLock = homeData == lockData && document.home == document.lock
        progress(0.36, canReuseLock ? L("Экраны совпадают, повторный рендеринг не нужен…") : L("Рендеринг домашнего экрана…"))
        let homeImage: UIImage
        if canReuseLock {
            homeImage = lockImage
        } else {
            homeImage = try render(data: homeData, layer: document.home, background: document.background, size: size)
        }
        try Task.checkCancellation()

        let safeName = asciiName(document.name)
        let bundleName = "\(document.identifier).\(safeName)-any.wallpaper"
        let wallpaper = contents.appendingPathComponent(bundleName, isDirectory: true)
        let ca = wallpaper.appendingPathComponent("wallpaper.ca", isDirectory: true)
        let assets = ca.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)

        progress(0.60, L("Запись изображений без потери качества…"))
        guard let lockPNG = lockImage.pngData(), !lockPNG.isEmpty else {
            throw TendiesEditorError.exportFailed
        }
        let homePNG: Data
        if homeImage === lockImage {
            homePNG = lockPNG
        } else {
            guard let encoded = homeImage.pngData(), !encoded.isEmpty else { throw TendiesEditorError.exportFailed }
            homePNG = encoded
        }
        try lockPNG.write(to: assets.appendingPathComponent("lock.png"), options: .atomic)
        try homePNG.write(to: assets.appendingPathComponent("home.png"), options: .atomic)

        progress(0.68, L("Создание descriptor и метаданных…"))
        try writeMetadata(document: document, descriptor: descriptor, version: version, contents: contents, wallpaper: wallpaper, bundleName: bundleName)
        try CAML.assetManifest.write(to: ca.appendingPathComponent("assetManifest.caml"), atomically: true, encoding: .utf8)
        try CAML.indexXML.write(to: ca.appendingPathComponent("index.xml"), atomically: true, encoding: .utf8)
        try CAML.staticWallpaper.write(to: ca.appendingPathComponent("main.caml"), atomically: true, encoding: .utf8)

        let temporaryArchive = workspace.appendingPathComponent("wallpaper.tendies")
        try zipDirectory(package, to: temporaryArchive) { fraction in
            progress(0.74 + fraction * 0.22, L("Упаковка .tendies…"))
        }
        try Task.checkCancellation()
        progress(0.97, L("Проверка готового пакета…"))
        try validateArchive(at: temporaryArchive)
        let verified = try await importPackage(at: temporaryArchive)
        guard verified.homeData != nil else { throw TendiesEditorError.exportFailed }
        try Task.checkCancellation()

        let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let library = documents.appendingPathComponent("Wallpapers", isDirectory: true)
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        let destination = uniqueDestination(in: library, name: safeFileName(document.name), extension: "tendies")
        try fm.moveItem(at: temporaryArchive, to: destination)
        progress(1, L("Готово"))
        return destination
    }

    static func importPackage(at url: URL) async throws -> TendiesImportedPackage {
        let fm = FileManager.default
        let workspace = fm.temporaryDirectory.appendingPathComponent("SwissKnife-TendiesImport-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: workspace) }
        try fm.createDirectory(at: workspace, withIntermediateDirectories: true)
        try extractSafely(archiveURL: url, to: workspace)

        guard let wallpaperPlist = findFiles(named: "Wallpaper.plist", in: workspace).first else {
            throw TendiesEditorError.unsupportedWallpaper
        }
        let data = try Data(contentsOf: wallpaperPlist)
        guard data.count <= 2 * 1024 * 1024,
              let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let assets = plist["assets"] as? [String: Any],
              let lockAndHome = assets["lockAndHome"] as? [String: Any],
              let defaultAsset = lockAndHome["default"] as? [String: Any],
              let type = defaultAsset["type"] as? String else {
            throw TendiesEditorError.unsupportedWallpaper
        }

        let bundle = wallpaperPlist.deletingLastPathComponent()
        let name = (plist["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = name?.isEmpty == false ? name! : url.deletingPathExtension().lastPathComponent
        let identifier = (plist["identifier"] as? NSNumber)?.intValue
            ?? Int((plist["identifier"] as? String) ?? "")
            ?? Int.random(in: 8000...9999)

        if type == "ParameterizedCA" {
            let caName = (defaultAsset["assetFileName"] as? String) ?? "wallpaper.ca"
            let ca = bundle.appendingPathComponent(caName, isDirectory: true)
            let mainURL = ca.appendingPathComponent("main.caml")
            let mainData = try Data(contentsOf: mainURL)
            guard mainData.count <= 8 * 1024 * 1024,
                  let main = String(data: mainData, encoding: .utf8),
                  !main.localizedCaseInsensitiveContains("<animation") else {
                throw TendiesEditorError.unsupportedWallpaper
            }
            let parser = TendiesCAMLImageParser()
            let xml = XMLParser(data: mainData)
            xml.delegate = parser
            guard xml.parse(), !parser.paths.isEmpty else { throw TendiesEditorError.unsupportedWallpaper }
            var images: [String: Data] = [:]
            for path in parser.paths {
                guard let safe = safeRelativePath(path) else { continue }
                let imageURL = ca.appendingPathComponent(safe)
                guard let imageData = try? Data(contentsOf: imageURL), isImage(imageData) else { continue }
                images[safe] = imageData
            }
            let lock = images.first(where: { $0.key.lowercased().contains("lock") })?.value
                ?? images[images.keys.sorted().first ?? ""] ?? nil
            let home = images.first(where: { $0.key.lowercased().contains("home") })?.value
                ?? images[images.keys.sorted().dropFirst().first ?? ""] ?? nil
            guard let lock else { throw TendiesEditorError.unsupportedWallpaper }
            return TendiesImportedPackage(name: resolvedName, identifier: identifier, lockData: lock, homeData: home, resolution: resolution(from: plist))
        }


        let first = ["wallpaper_1.jpg", "wallpaper_1.jpeg", "wallpaper_1.png"]
            .map { bundle.appendingPathComponent($0) }
            .first(where: { fm.fileExists(atPath: $0.path) })
        guard let first, let lockData = try? Data(contentsOf: first), isImage(lockData) else {
            throw TendiesEditorError.unsupportedWallpaper
        }
        let second = ["wallpaper_2.jpg", "wallpaper_2.jpeg", "wallpaper_2.png"]
            .map { bundle.appendingPathComponent($0) }
            .first(where: { fm.fileExists(atPath: $0.path) })
        let homeData = second.flatMap { try? Data(contentsOf: $0) }
        return TendiesImportedPackage(name: resolvedName, identifier: identifier, lockData: lockData, homeData: homeData, resolution: resolution(from: plist))
    }

    private static func resolution(from plist: [String: Any]) -> TendiesResolution? {
        guard let logical = plist["logicalScreenClass"] as? String,
              let widthRange = logical.range(of: #"\d+(?=w-)"#, options: .regularExpression),
              let heightRange = logical.range(of: #"\d+(?=h@)"#, options: .regularExpression),
              let scaleRange = logical.range(of: #"\d+(?=x[~])"#, options: .regularExpression),
              let width = Double(logical[widthRange]), let height = Double(logical[heightRange]),
              let scale = Double(logical[scaleRange]), scale > 0 else { return nil }
        let pixels = "\(Int((width * scale).rounded()))x\(Int((height * scale).rounded()))"
        return TendiesResolution(rawValue: pixels)
    }

    private static func render(data: Data, layer: TendiesLayer, background: TendiesRGBColor, size: CGSize) throws -> UIImage {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else {
            throw TendiesEditorError.unsupportedImage
        }
        let target = CGSize(width: max(1, size.width.rounded()), height: max(1, size.height.rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let rendered = renderer.image { context in
            let rect = CGRect(origin: .zero, size: target)
            background.uiColor.setFill()
            context.fill(rect)
            let cg = context.cgContext
            cg.interpolationQuality = .high
            let widthRatio = target.width / image.size.width
            let heightRatio = target.height / image.size.height
            let base = layer.mode == .fill ? max(widthRatio, heightRatio) : min(widthRatio, heightRatio)
            let scale = base * layer.scale
            let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let center = CGPoint(
                x: target.width / 2 + layer.offsetX * target.width,
                y: target.height / 2 + layer.offsetY * target.height
            )
            cg.saveGState()
            cg.translateBy(x: center.x, y: center.y)
            cg.rotate(by: -layer.rotation * .pi / 180)
            image.draw(in: CGRect(x: -drawSize.width / 2, y: -drawSize.height / 2, width: drawSize.width, height: drawSize.height))
            cg.restoreGState()
        }
        guard layer.brightness != 0 || layer.blur > 0 else { return rendered }
        guard var ci = CIImage(image: rendered) else { throw TendiesEditorError.exportFailed }
        let extent = CGRect(origin: .zero, size: target)
        if layer.brightness != 0 {
            let filter = CIFilter(name: "CIColorControls")
            filter?.setValue(ci, forKey: kCIInputImageKey)
            filter?.setValue(layer.brightness * 0.35, forKey: kCIInputBrightnessKey)
            if let output = filter?.outputImage { ci = output }
        }
        if layer.blur > 0 {
            let radius = layer.blur * target.width / 390
            let clamped = ci.clampedToExtent()
            let filter = CIFilter(name: "CIGaussianBlur")
            filter?.setValue(clamped, forKey: kCIInputImageKey)
            filter?.setValue(radius, forKey: kCIInputRadiusKey)
            if let output = filter?.outputImage?.cropped(to: extent) { ci = output }
        }
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let cg = context.createCGImage(ci, from: extent) else { throw TendiesEditorError.exportFailed }
        return UIImage(cgImage: cg, scale: 1, orientation: .up)
    }

    private static func writeMetadata(document: TendiesDocument, descriptor: URL, version: URL, contents: URL, wallpaper: URL, bundleName: String) throws {
        try "PRPosterRoleLockScreen".write(to: descriptor.appendingPathComponent("com.apple.posterkit.role.identifier"), atomically: true, encoding: .utf8)
        try String(document.identifier).write(to: descriptor.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"), atomically: true, encoding: .utf8)
        try PosterArchive.providerInfo().write(to: descriptor.appendingPathComponent("providerInfo.plist"), options: .atomic)
        try PosterArchive.complicationLayout().write(to: version.appendingPathComponent("com.apple.posterkit.provider.instance.complicationLayout.plist"), options: .atomic)
        try PosterArchive.otherMetadata(name: document.name).write(to: contents.appendingPathComponent("com.apple.posterkit.provider.contents.otherMetadata.plist"), options: .atomic)
        try PosterArchive.configurableOptions().write(to: contents.appendingPathComponent(".com.apple.posterkit.provider.contents.configurableOptions.plist"), options: .atomic)
        let userInfo: [String: Any] = [
            "posterEnvironmentOverrides": Data("{}".utf8),
            "wallpaperRepresentingFileName": bundleName,
            "wallpaperRepresentingIdentifier": String(document.identifier)
        ]
        try PropertyListSerialization.data(fromPropertyList: userInfo, format: .binary, options: 0)
            .write(to: contents.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo"), options: .atomic)

        let wallpaperPlist: [String: Any] = [
            "appearanceAware": false,
            "assets": ["lockAndHome": ["default": [
                "assetFileName": "wallpaper.ca",
                "identifier": document.identifier,
                "name": document.name,
                "type": "ParameterizedCA"
            ]]],
            "contentVersion": 1.07,
            "family": "SwissKnife",
            "identifier": document.identifier,
            "logicalScreenClass": "any",
            "name": document.name,
            "preferredProminentColor": ["default": "#FFFFFF"],
            "version": 6
        ]
        try PropertyListSerialization.data(fromPropertyList: wallpaperPlist, format: .binary, options: 0)
            .write(to: wallpaper.appendingPathComponent("Wallpaper.plist"), options: .atomic)
    }

    nonisolated static func zipDirectory(_ source: URL, to destination: URL, progress: (Double) -> Void) throws {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: []) else {
            throw TendiesEditorError.exportFailed
        }
        let items = enumerator.compactMap { $0 as? URL }.sorted { $0.path < $1.path }
        let files = items.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        let totalBytes = max(1, files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) })
        let archive = try Archive(url: destination, accessMode: .create)
        var completedBytes: Int64 = 0
        for item in items {
            try Task.checkCancellation()
            let relative = String(item.path.dropFirst(source.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !relative.isEmpty else { continue }
            try archive.addEntry(with: relative, fileURL: item, compressionMethod: .deflate, bufferSize: 64 * 1024)
            if let fileSize = try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                completedBytes += Int64(fileSize)
                progress(min(1, Double(completedBytes) / Double(totalBytes)))
            }
        }
    }

    private static func validateArchive(at url: URL) throws {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 1000 else {
            throw TendiesEditorError.exportFailed
        }
        let archive = try Archive(url: url, accessMode: .read)
        var hasPlist = false
        var hasCAML = false
        var hasLock = false
        var hasHome = false
        for entry in archive where entry.type != .directory {
            let path = entry.path
            if path.hasSuffix("/Wallpaper.plist") { hasPlist = true }
            if path.hasSuffix("/main.caml") { hasCAML = true }
            if path.hasSuffix("/assets/lock.png") { hasLock = true }
            if path.hasSuffix("/assets/home.png") { hasHome = true }
        }
        guard hasPlist, hasCAML, hasLock, hasHome else { throw TendiesEditorError.exportFailed }
    }

    nonisolated static func extractSafely(archiveURL: URL, to destination: URL) throws {
        let archive: Archive
        do {
            archive = try Archive(url: archiveURL, accessMode: .read)
        } catch {
            throw TendiesEditorError.invalidArchive
        }
        var count = 0
        var total: UInt64 = 0
        for entry in archive {
            count += 1
            guard count <= 1024 else { throw TendiesEditorError.archiveTooLarge }
            let normalized = entry.path.replacingOccurrences(of: "\\", with: "/")
            let components = normalized.split(separator: "/").map(String.init)
            if components.first == "__MACOSX" || components.contains(where: { $0.hasPrefix("._") || $0 == ".DS_Store" }) { continue }
            guard entry.type != .symlink, let path = safeRelativePath(entry.path) else { throw TendiesEditorError.unsafeArchive }
            total += entry.uncompressedSize
            guard total <= 768 * 1024 * 1024 else { throw TendiesEditorError.archiveTooLarge }
            if entry.type == .directory { continue }
            let output = destination.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = try archive.extract(entry, to: output)
        }
    }

    nonisolated static func safeRelativePath(_ raw: String) -> String? {
        let path = raw.replacingOccurrences(of: "\\", with: "/")
        let components = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !path.hasPrefix("/"), !path.contains(":"), !path.contains("\0"), !components.isEmpty,
              !components.contains(where: { $0 == ".." || $0 == "." }),
              components.first != "__MACOSX",
              !components.contains(where: { $0.hasPrefix("._") || $0 == ".DS_Store" }) else { return nil }
        return components.joined(separator: "/")
    }

    private static func findFiles(named name: String, in root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter { $0.lastPathComponent == name }
    }

    private static func isImage(_ data: Data) -> Bool {
        guard data.count <= 160 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber else { return false }
        return width.intValue > 0 && height.intValue > 0 && width.doubleValue * height.doubleValue <= 80_000_000
    }

    private static func asciiName(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let result = String(folded.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        let compact = result.replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return compact.isEmpty ? "Custom" : String(compact.prefix(48))
    }

    private static func safeFileName(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let cleaned = String(value.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        return cleaned.isEmpty ? L("Мои обои") : String(cleaned.prefix(80))
    }

    private static func uniqueDestination(in directory: URL, name: String, extension ext: String) -> URL {
        let base = directory.appendingPathComponent(name)
        var candidate = base.appendingPathExtension(ext)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(name) \(index)").appendingPathExtension(ext)
            index += 1
        }
        return candidate
    }
}

private final class TendiesCAMLImageParser: NSObject, XMLParserDelegate {
    var paths: [String] = []
    private var seen: Set<String> = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let isImageElement = elementName == "CGImage" || (elementName == "contents" && attributeDict["type"] == "CGImage")
        guard isImageElement, let src = attributeDict["src"], !seen.contains(src) else { return }
        seen.insert(src)
        paths.append(src)
    }
}

private enum CAML {
    static let assetManifest = """
    <?xml version="1.0" encoding="UTF-8"?>
    <caml xmlns="http://www.apple.com/CoreAnimation/1.0">
      <MicaAssetManifest><modules type="NSArray"/></MicaAssetManifest>
    </caml>
    """

    static let indexXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
      <key>assetManifest</key><string>assetManifest.caml</string>
      <key>documentWidth</key><real>390</real>
      <key>documentHeight</key><real>844</real>
      <key>geometryFlipped</key><false/>
      <key>rootDocument</key><string>main.caml</string>
      <key>scalesToFitInPlayer</key><true/>
    </dict></plist>
    """

    static let staticWallpaper = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!-- Swiss Knife: static ParameterizedCA; CAML approach from PosterLab (MIT). -->
    <caml xmlns="http://www.apple.com/CoreAnimation/1.0">
      <CALayer id="root" name="Root Layer" bounds="0 0 390 844" position="195 422" geometryFlipped="0" backgroundColor="0 0 0 1" allowsEdgeAntialiasing="1" allowsGroupOpacity="1" contentsFormat="RGBA8" cornerCurve="circular">
        <style>
          <wallpaperBackgroundAssetNames type="NSArray"/>
          <wallpaperFloatingAssetNames type="NSArray"/>
          <wallpaperParallaxGroups type="NSArray"/>
          <wallpaperPropertyGroups type="NSArray">
            <NSDictionary>
              <image type="null"/><keyPath type="string" value="opacity"/>
              <layerName type="string" value="Lock Background"/>
              <v_home type="real" value="0"/><v_lock type="real" value="1"/><v_sleep type="real" value="1"/>
              <view type="string" value="Background"/>
            </NSDictionary>
            <NSDictionary>
              <image type="null"/><keyPath type="string" value="opacity"/>
              <layerName type="string" value="Home Background"/>
              <v_home type="real" value="1"/><v_lock type="real" value="0"/><v_sleep type="real" value="0"/>
              <view type="string" value="Background"/>
            </NSDictionary>
          </wallpaperPropertyGroups>
        </style>
        <sublayers>
          <CALayer id="background" name="BACKGROUND" bounds="0 0 390 844" position="195 422" geometryFlipped="0" masksToBounds="1">
            <sublayers>
              <CALayer id="lock" name="Lock Background" bounds="0 0 390 844" position="195 422" geometryFlipped="0" opacity="1">
                <contents type="CGImage" src="assets/lock.png"/>
              </CALayer>
              <CALayer id="home" name="Home Background" bounds="0 0 390 844" position="195 422" geometryFlipped="0" opacity="0">
                <contents type="CGImage" src="assets/home.png"/>
              </CALayer>
            </sublayers>
          </CALayer>
          <CALayer id="floating" name="FLOATING" bounds="0 0 390 844" position="195 422" geometryFlipped="0"/>
        </sublayers>
      </CALayer>
    </caml>
    """
}

private final class KeyedArchiveBuilder {
    private var objects: [Any] = ["$null"]
    var null: [String: Int] { ["CF$UID": 0] }

    @discardableResult
    func add(_ object: Any) -> [String: Int] {
        objects.append(object)
        return ["CF$UID": objects.count - 1]
    }

    func addClass(_ names: [String]) -> [String: Int] {
        add(["$classname": names[0], "$classes": names])
    }

    func data(root: [String: Int]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: [
            "$version": 100000,
            "$archiver": "NSKeyedArchiver",
            "$top": ["root": root],
            "$objects": objects
        ], format: .xml, options: 0)
    }
}

private enum PosterArchive {
    static func providerInfo() throws -> Data {
        let archive = KeyedArchiveBuilder()
        let dateClass = archive.addClass(["NSDate", "NSObject"])
        let dictionaryClass = archive.addClass(["NSMutableDictionary", "NSDictionary", "NSObject"])
        let key = archive.add("kConfigurationLastUseDateKey")
        let date = archive.add(["$class": dateClass, "NS.time": Date().timeIntervalSinceReferenceDate])
        let root = archive.add(["$class": dictionaryClass, "NS.keys": [key], "NS.objects": [date]])
        return try archive.data(root: root)
    }

    static func otherMetadata(name: String) throws -> Data {
        let archive = KeyedArchiveBuilder()
        let cls = archive.addClass(["PRPosterMetadata", "NSObject"])
        let displayName = archive.add(name)
        return try archive.data(root: archive.add(["$class": cls, "displayNameLocalizationKey": displayName]))
    }

    static func complicationLayout() throws -> Data {
        let archive = KeyedArchiveBuilder()
        let arrayClass = archive.addClass(["NSArray", "NSObject"])
        let layoutClass = archive.addClass(["PRPosterComplicationLayout", "NSObject"])
        let empty = archive.add(["NS.objects": [], "$class": arrayClass])
        return try archive.data(root: archive.add(["$class": layoutClass, "inlineComplication": archive.null, "complications": empty]))
    }

    static func configurableOptions() throws -> Data {
        let archive = KeyedArchiveBuilder()
        let arrayClass = archive.addClass(["NSArray", "NSObject"])
        let homeClass = archive.addClass(["PRPosterDescriptorHomeScreenConfiguration", "NSObject"])
        let optionsClass = archive.addClass(["PRPosterConfigurableOptions", "NSObject"])
        let empty = archive.add(["NS.objects": [], "$class": arrayClass])
        let home = archive.add([
            "$class": homeClass,
            "preferredStyle": 0,
            "preferredSolidColors": archive.null,
            "preferredGradientColors": archive.null,
            "allowsModifyingLegibilityBlur": true
        ])
        let root = archive.add([
            "$class": optionsClass,
            "preferredHomeScreenConfiguration": home,
            "displayNameLocalizationKey": archive.null,
            "preferredTimeFontConfigurations": empty,
            "preferredTitleColors": empty
        ])
        return try archive.data(root: root)
    }
}
