import Foundation

extension DialerEngine {
    private static let bookRestoreCacheRelativePath = "Library/Caches/TelephonyUI-10"

    private static func bookRestoreCachePath() async throws -> String {
        let pairingPath = PairingController.pairingFilePath()
        guard FileManager.default.fileExists(atPath: pairingPath) else {
            throw DialerOperationError.pairingMissing
        }
        let container = try await AirliftFastEngine.shared.findAppContainer(
            pairingPath: pairingPath,
            bundleID: "com.apple.mobilephone"
        )
        return (container as NSString).appendingPathComponent(bookRestoreCacheRelativePath)
    }

    private static func makeBookRestoreReporter(progress: ProgressHandler?) async -> SparseRestoreProgressReporter {
        await MainActor.run {
            SparseRestoreProgressReporter(start: 0.05, end: 0.98) { value, percent in
                progress?(Int((value * 1000).rounded()), 1000)
                globallogger.log("[Звонилка/BookRestore] Выполнено: \(percent)%")
            }
        }
    }

    static func applyBookRestore(
        renderedKeys: [String: Data],
        regionCode: String,
        progress: ProgressHandler?
    ) async throws {
        let cachePath = try await bookRestoreCachePath()
        var files: [SparseRestoreFile] = []
        for key in DialerKey.allCases {
            guard let keyData = renderedKeys[key.label],
                  let png = DialerImageRenderer.resizeRenderedKey(
                    from: keyData,
                    pixelSize: CGSize(width: 512, height: 512)
                  ) else {
                throw DialerOperationError.invalidImage
            }
            for name in key.generatedFileNames(regionCode: regionCode) {
                files.append(SparseRestoreFile(
                    targetPath: (cachePath as NSString).appendingPathComponent(name),
                    contents: png
                ))
            }
        }
        progress?(0, 1000)
        let reporter = await makeBookRestoreReporter(progress: progress)
        try await BookRestoreEngine.restore(
            files: files,
            allowedTargetPaths: Set(files.map(\.targetPath)),
            extractionBasePath: (cachePath as NSString).deletingLastPathComponent
        ) { fraction, status in
            DispatchQueue.main.async {
                reporter.update(transportFraction: fraction)
                globallogger.log("[Звонилка/BookRestore] \(status)")
            }
        }
        await MainActor.run { reporter.update(transportFraction: 1.0) }
        progress?(1000, 1000)
    }

    static func restoreBookRestore(regionCode: String, progress: ProgressHandler?) async throws {
        let cachePath = try await bookRestoreCachePath()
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
            throw DialerOperationError.writeFailed(L("Нет сохранённых оригиналов клавиш. BookRestore не читает текущие системные файлы, поэтому восстановление не выполнено."))
        }
        progress?(0, 1000)
        let reporter = await makeBookRestoreReporter(progress: progress)
        try await BookRestoreEngine.restore(
            files: files,
            allowedTargetPaths: Set(files.map(\.targetPath)),
            extractionBasePath: (cachePath as NSString).deletingLastPathComponent
        ) { fraction, status in
            DispatchQueue.main.async {
                reporter.update(transportFraction: fraction)
                globallogger.log("[Звонилка/BookRestore] \(status)")
            }
        }
        await MainActor.run { reporter.update(transportFraction: 1.0) }
        progress?(1000, 1000)
    }
}
