import AirliftFFI
import Compression
import SwiftUI
import UIKit

extension PosterManager {
    func killPosterProcessesSynchronously() {
        if PosterJailbreakHelper.isJailbreakMode {
            PosterJailbreakHelper.killPosterDaemons()
            return
        }

        let processNames = ["PosterBoard", "posterboardd", "mediaanalysisd"]
        let killPath = "/usr/bin/killall"

        for proc in processNames {
            var pid: pid_t = 0
            _ = killPath.withCString { kPath in
                "-9".withCString { sig in
                    proc.withCString { pName in
                        let argv = [
                            UnsafeMutablePointer(mutating: kPath),
                            UnsafeMutablePointer(mutating: sig),
                            UnsafeMutablePointer(mutating: pName),
                            nil
                        ]
                        return argv.withUnsafeBufferPointer { ptr in
                            posix_spawn(&pid, kPath, nil, nil, UnsafeMutablePointer(mutating: ptr.baseAddress), nil)
                        }
                    }
                }
            }
            if pid > 0 {
                var status: Int32 = 0
                waitpid(pid, &status, 0)
            }
        }
        usleep(20_000)
    }

    func wipeDirectoryContents(at path: String) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return }
        if let items = try? fm.contentsOfDirectory(atPath: path) {
            for item in items {
                let fullPath = (path as NSString).appendingPathComponent(item)
                _ = fullPath.withCString { chflags($0, 0) }
                try? fm.removeItem(atPath: fullPath)
            }
        }
    }

    func resetCollectionsOnly() {
        let fm = FileManager.default
        for root in getAllExtensionRoots() {
            let collectionsDir = "\(root)/\(collectionsBundleID)/descriptors"
            wipeDirectoryContents(at: collectionsDir)
            if !fm.fileExists(atPath: collectionsDir) {
                try? fm.createDirectory(atPath: collectionsDir, withIntermediateDirectories: true, attributes: nil)
            }
        }
        cleanDatabases()
    }

    func executeTotalWallpaperPurge() {
        let fm = FileManager.default
        for basePath in getAllBaseDataStorePaths() {
            if let subdirs = try? fm.contentsOfDirectory(atPath: basePath) {
                for sub in subdirs {
                    let subPath = "\(basePath)/\(sub)"
                    wipeDirectoryContents(at: subPath)
                }
            }
            wipeDirectoryContents(at: basePath)
        }

        let allWallpaperPaths = [
            "/var/mobile/Library/Wallpaper",
            "/var/mobile/Library/SpringBoard/PosterBoard",
            "/var/mobile/Library/Caches/com.apple.springboard.posterthumbnails",
            "/var/mobile/Library/Caches/com.apple.PosterBoard",
            "/var/mobile/Library/Caches/com.apple.wallpaper",
            "/var/mobile/Library/Caches/com.apple.WallpaperKit.CollectionsPoster",
            "/var/mobile/Library/Caches/com.apple.WallpaperKit.WallpaperPosterExtension",
            "/var/mobile/Library/Caches/com.apple.PhotosUIPrivate.PhotosPosterProvider",
            "/var/mobile/Library/Caches/com.apple.KaleidoscopePoster",
            "/var/mobile/Library/Kaleidoscope",
            "/var/mobile/Library/MediaAnalysis",
            "/var/mobile/Library/Caches/com.apple.mediaanalysisd",
            "/var/mobile/Library/Application Support/com.apple.mediaanalysisd"
        ]

        for path in allWallpaperPaths {
            wipeDirectoryContents(at: path)
            try? fm.removeItem(atPath: path)
        }
        cleanDatabases()
    }
}
