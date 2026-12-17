import AirliftFFI
import Compression
import SwiftUI
import UIKit
import ZIPFoundation

extension PosterManager {
    nonisolated func extractCollectionDescriptors(from url: URL) throws -> [URL] {
        let fm = FileManager.default
        let contents = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var resultDirs: [URL] = []
        let structVersion = currentStructVersion()
        for item in contents {
            let name = item.lastPathComponent.lowercased()
            if name == "container" {
                let extDir = item.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore/\(structVersion)/Extensions/com.apple.WallpaperKit.CollectionsPoster/descriptors")
                if fm.fileExists(atPath: extDir.path) { resultDirs.append(extDir) }
            } else if name == "descriptor" || name == "descriptors" || name.contains("ordered-descriptor") {
                resultDirs.append(item)
            }
        }
        if resultDirs.isEmpty { resultDirs.append(url) }
        return resultDirs
    }

    func reloadPosterServices() {
        let fm = FileManager.default
        try? fm.removeItem(atPath: "/var/mobile/Library/Caches/com.apple.PosterBoard")
        try? fm.removeItem(atPath: "/var/mobile/Library/SpringBoard/PosterBoard")

        if PosterJailbreakHelper.isJailbreakMode {
            _ = PosterJailbreakHelper.runBinary(named: "killall", args: ["-9", "PosterBoard", "posterboardd"])
            return
        }

        let killPath = "/usr/bin/killall"
        _ = killPath.withCString { binPath in
            "PosterBoard".withCString { arg1 in
                "posterboardd".withCString { arg2 in
                    var pid: pid_t = 0
                    let argv = [UnsafeMutablePointer(mutating: arg1), UnsafeMutablePointer(mutating: arg2), nil]
                    return argv.withUnsafeBufferPointer { ptr in
                        posix_spawn(&pid, binPath, nil, nil, UnsafeMutablePointer(mutating: ptr.baseAddress), nil)
                    }
                }
            }
        }
    }

    func openPosterBoard() -> Bool {
        if ExploitEngine.selected != .posterRestore {
            reloadPosterServices()
        }
        guard let obj = objc_getClass("LSApplicationWorkspace") as? NSObject else { return false }
        let workspace = obj.perform(Selector(("defaultWorkspace")))?.takeUnretainedValue() as? NSObject
        if let workspace = workspace {
            let success = workspace.perform(Selector(("openApplicationWithBundleID:")), with: "com.apple.PosterBoard")
            return success != nil
        }
        return false
    }

    func cleanDatabases() {
        let fm = FileManager.default
        var targets: [String] = []
        for base in getAllBaseDataStorePaths() {
            let parentDir = URL(fileURLWithPath: base).deletingLastPathComponent().path
            targets.append("\(parentDir)/PosterBoard.db")
            targets.append("\(parentDir)/PosterBoard.db-shm")
            targets.append("\(parentDir)/PosterBoard.db-wal")
        }
        targets.append("/var/mobile/Library/Application Support/PosterBoard/PosterBoard.db")
        targets.append("/var/mobile/Library/Application Support/PosterBoard/PosterBoard.db-shm")
        targets.append("/var/mobile/Library/Application Support/PosterBoard/PosterBoard.db-wal")
        for db in targets {
            _ = db.withCString { chflags($0, 0) }
            try? fm.removeItem(atPath: db)
        }
    }

    func createDummyResetTendiesArchive() throws -> URL {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("TendiesReset_\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let contentDir = tempRoot.appendingPathComponent("directory")
        let descriptorDir = contentDir.appendingPathComponent("descriptor")
        try fm.createDirectory(at: descriptorDir, withIntermediateDirectories: true)
        let identifier = String(Int.random(in: 10000...99999))
        try identifier.data(using: .utf8)?.write(to: descriptorDir.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"))
        let userInfoPlist: [String: Any] = ["wallpaperRepresentingIdentifier": Int(identifier) ?? 12345, "descriptorType": "collections"]
        let userInfoData = try PropertyListSerialization.data(fromPropertyList: userInfoPlist, format: .xml, options: 0)
        try userInfoData.write(to: descriptorDir.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo"))
        let wallpaperPlist: [String: Any] = ["identifier": Int(identifier) ?? 12345, "version": 1]
        let wallpaperData = try PropertyListSerialization.data(fromPropertyList: wallpaperPlist, format: .xml, options: 0)
        try wallpaperData.write(to: descriptorDir.appendingPathComponent("Wallpaper.plist"))
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 400))
        for i in 1...2 {
            let img = renderer.image { ctx in
                UIColor.systemGray.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 400))
            }
            if let jpgData = img.jpegData(compressionQuality: 0.5) {
                try jpgData.write(to: descriptorDir.appendingPathComponent("wallpaper_\(i).jpg"))
            }
        }
        try Data(count: 20 * 1024 * 1024).write(to: descriptorDir.appendingPathComponent("asset_buffer.bin"))
        let zipURL = tempRoot.appendingPathComponent("DummyReset.tendies")
        try fm.zipItem(at: contentDir, to: zipURL, shouldKeepParent: true)
        try? fm.removeItem(at: contentDir)
        return zipURL
    }

    nonisolated func unzipFile(at url: URL) throws -> URL {
        let fileManager = FileManager.default
        let destinationDirectory = fileManager.temporaryDirectory.appendingPathComponent("UnzipItems", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        try TendiesExporter.extractSafely(archiveURL: url, to: destinationDirectory)
        let unzippedFolderURL = destinationDirectory.appendingPathComponent("directory")
        if fileManager.fileExists(atPath: unzippedFolderURL.path) { return unzippedFolderURL }
        return destinationDirectory
    }

    nonisolated func randomizeWallpaperId(url: URL) throws {
        let randomizedID = Int.random(in: 10000...99999)
        var files = [URL]()
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let fileURL as URL in enumerator {
                if let attrs = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]), attrs.isRegularFile == true { files.append(fileURL) }
            }
        }
        func updatePlist(file: String, key: String, value: Any) {
            guard let plistData = FileManager.default.contents(atPath: file),
                  var plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else { return }
            plist[key] = value
            guard let updatedData = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else { return }
            try? updatedData.write(to: URL(fileURLWithPath: file))
        }
        for file in files {
            switch file.lastPathComponent {
            case "com.apple.posterkit.provider.descriptor.identifier":
                try String(randomizedID).data(using: .utf8)?.write(to: file)
            case "com.apple.posterkit.provider.contents.userInfo":
                updatePlist(file: file.path, key: "wallpaperRepresentingIdentifier", value: randomizedID)
            case "Wallpaper.plist":
                updatePlist(file: file.path, key: "identifier", value: randomizedID)
            default:
                continue
            }
        }
    }

    func updateStatus(_ msg: String) {
        DispatchQueue.main.async { self.statusMessage = L(msg) }
    }
}
