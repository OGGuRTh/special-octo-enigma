import AirliftFFI
import Compression
import SwiftUI
import UIKit

extension PosterManager {
    func fetchAppHash(completion: (() -> Void)? = nil) {
        appHashLock.lock()
        if !appHash.isEmpty {
            appHashLock.unlock()
            if let completion {
                DispatchQueue.main.async(execute: completion)
            }
            return
        }
        if let completion {
            appHashCompletions.append(completion)
        }
        guard !appHashSearchInProgress else {
            appHashLock.unlock()
            return
        }
        appHashSearchInProgress = true
        appHashLock.unlock()

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let containersRoot = "/var/mobile/Containers/Data/Application"
            var detectedHash = ""

            if let apps = try? fm.contentsOfDirectory(atPath: containersRoot) {
                for app in apps.sorted() where UUID(uuidString: app) != nil {
                    let storePath = "\(containersRoot)/\(app)/Library/Application Support/PRBPosterExtensionDataStore"
                    if fm.fileExists(atPath: storePath) {
                        detectedHash = app.uppercased()
                        break
                    }
                }
            }

            DispatchQueue.main.async {
                self.appHashLock.lock()
                self.appHash = detectedHash
                self.appHashSearchInProgress = false
                let completions = self.appHashCompletions
                self.appHashCompletions.removeAll()
                self.appHashLock.unlock()
                completions.forEach { $0() }
            }
        }
    }

    func getAllBaseDataStorePaths() -> [String] {
        var paths = ["/var/mobile/Library/Application Support/PosterBoard/PRBPosterExtensionDataStore"]
        if !appHash.isEmpty {
            let containerPath = "/var/mobile/Containers/Data/Application/\(appHash)/Library/Application Support/PRBPosterExtensionDataStore"
            paths.append(containerPath)
        }
        return paths
    }

    func getBaseDataStorePath() -> String {
        let fm = FileManager.default
        if !appHash.isEmpty {
            let path = "/var/mobile/Containers/Data/Application/\(appHash)/Library/Application Support/PRBPosterExtensionDataStore"
            if fm.fileExists(atPath: path) { return path }
        }
        return "/var/mobile/Library/Application Support/PosterBoard/PRBPosterExtensionDataStore"
    }

    private func getVersionedPaths(for basePath: String) -> [String] {
        let fm = FileManager.default
        var result: [String] = []
        if let subdirs = try? fm.contentsOfDirectory(atPath: basePath) {
            for sub in subdirs where Int(sub) != nil {
                result.append("\(basePath)/\(sub)/Extensions")
            }
        }
        if result.isEmpty {
            let fallbackVer = currentStructVersion()
            result.append("\(basePath)/\(fallbackVer)/Extensions")
        }
        return result
    }

    func getAllExtensionRoots() -> [String] {
        var roots: [String] = []
        for basePath in getAllBaseDataStorePaths() {
            roots.append(contentsOf: getVersionedPaths(for: basePath))
        }
        return Array(Set(roots))
    }
}
