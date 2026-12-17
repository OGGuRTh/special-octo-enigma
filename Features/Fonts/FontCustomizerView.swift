import Combine
import Darwin
import SwiftUI
import UniformTypeIdentifiers



private nonisolated enum FontStoragePaths {
    static let legacyRootURL = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-lara/FontThemes", isDirectory: true)

    static let rootURL: URL = {
        let modern = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-SwissKnife/FontThemes", isDirectory: true)
        if FileManager.default.fileExists(atPath: legacyRootURL.path) && !FileManager.default.fileExists(atPath: modern.path) {
            return legacyRootURL
        }
        return modern
    }()

    static var backupDirectory: URL {
        rootURL.appendingPathComponent("Originals", isDirectory: true)
    }

    static var originalSFUIURL: URL {
        backupDirectory.appendingPathComponent("SFUI.ttf")
    }

    static let sandboxBackupDirectory = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support/SwissKnife/FontThemes/Originals", isDirectory: true)

    static func protectedBackupURL(for targetPath: String) -> URL {
        sandboxBackupDirectory.appendingPathComponent(targetPath.replacingOccurrences(of: "/", with: "_"))
    }

    private static func containsData(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else { return false }
        return !data.isEmpty
    }

    static func existingProtectedBackupURL(for targetPath: String) -> URL? {
        let keyedCandidates = [
            protectedBackupURL(for: targetPath),
            backupDirectory.appendingPathComponent(targetPath.replacingOccurrences(of: "/", with: "_")),
            legacyRootURL.appendingPathComponent("Originals", isDirectory: true)
                .appendingPathComponent(targetPath.replacingOccurrences(of: "/", with: "_"))
        ]
        if let keyed = keyedCandidates.first(where: containsData) {
            return keyed
        }


        guard targetPath == "/System/Library/Fonts/CoreUI/SFUI.ttf" else { return nil }
        let legacyCandidates = [
            sandboxBackupDirectory.appendingPathComponent("SFUI.ttf"),
            rootURL.appendingPathComponent("Originals/SFUI.ttf"),
            legacyRootURL.appendingPathComponent("Originals/SFUI.ttf")
        ]
        return legacyCandidates.first(where: containsData)
    }
}



private enum FontJailbreakHelper {
    static var hasRootPrivileges: Bool { geteuid() == 0 }

    static func isJailbreakMode(selectedExploit: ExploitEngine) -> Bool {
        let raw = UserDefaults.standard.string(forKey: "selectedExploitEngine") ?? selectedExploit.rawValue
        return selectedExploit == .jailbreak
            || raw.caseInsensitiveCompare("Jailbreak") == .orderedSame
            || raw.caseInsensitiveCompare("Root") == .orderedSame
            || hasRootPrivileges
    }

    private static let binarySearchDirs = [
        "/var/jb/usr/bin",
        "/var/jb/bin",
        "/var/jb/usr/sbin",
        "/usr/bin",
        "/bin",
        "/usr/sbin"
    ]

    private static func resolveExecutable(named name: String) -> String? {
        let fm = FileManager.default
        for dir in binarySearchDirs {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    @discardableResult
    static func runBinary(named name: String, args: [String]) -> Int32 {
        #if targetEnvironment(simulator)
        return -1
        #else
        guard let bin = resolveExecutable(named: name) else { return -1 }
        var pid: pid_t = 0
        let argv = [bin] + args
        let cArgs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        defer {
            for ptr in cArgs where ptr != nil {
                free(ptr)
            }
        }
        guard posix_spawn(&pid, bin, nil, nil, cArgs, environ) == 0 else { return -1 }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 {
            if errno != EINTR { break }
        }
        if (status & 0x7f) == 0 {
            return (status >> 8) & 0xff
        }
        return -1
        #endif
    }

    private static func file(at path: String, exactlyMatches data: Data) -> Bool {
        guard let written = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return false }
        return written == data
    }



    static func writeFontTarget(data: Data, to targetPath: String, allowCreateIfMissing: Bool) -> (ok: Bool, reason: String) {
        #if targetEnvironment(simulator)
        return (false, "simulator")
        #else
        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: targetPath)
        let parentDir = targetURL.deletingLastPathComponent().path

        if !fm.fileExists(atPath: targetPath) && !allowCreateIfMissing {
            return (false, "missing(\(targetPath))")
        }

        if !fm.fileExists(atPath: parentDir) {
            try? fm.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: parentDir) {
                _ = runBinary(named: "mkdir", args: ["-p", parentDir])
            }
        }

        let payload = data
        if fm.fileExists(atPath: targetPath) {
            let fd = open(targetPath, O_WRONLY)
            if fd >= 0 {
                let totalBytes = payload.count
                let written = payload.withUnsafeBytes { rawBuffer -> Int in
                    guard let ptr = rawBuffer.baseAddress, totalBytes > 0 else { return 0 }
                    var offset = 0
                    while offset < totalBytes {
                        let n = write(fd, ptr.advanced(by: offset), totalBytes - offset)
                        if n <= 0 {
                            if errno == EINTR { continue }
                            break
                        }
                        offset += n
                    }
                    return offset
                }
                if written == totalBytes {
                    _ = ftruncate(fd, off_t(totalBytes))
                    _ = fsync(fd)
                }
                close(fd)
                if written == totalBytes && totalBytes > 0,
                   file(at: targetPath, exactlyMatches: payload) {
                    return (true, "fd_overwrite_verified")
                }
            }
        }

        do {
            try payload.write(to: targetURL, options: [.noFileProtection])
            if file(at: targetPath, exactlyMatches: payload) {
                return (true, "direct_verified")
            }
            throw CocoaError(.fileWriteUnknown)
        } catch let writeErr {
            let tempURL = fm.temporaryDirectory.appendingPathComponent("jb_font_\(UUID().uuidString).ttf")
            do {
                try payload.write(to: tempURL, options: [.atomic])
            } catch {
                return (false, "tempErr=\(error.localizedDescription)")
            }
            defer { try? fm.removeItem(at: tempURL) }

            if fm.fileExists(atPath: tempURL.path) && fm.fileExists(atPath: parentDir) {
                let cpRC = runBinary(named: "cp", args: ["-f", tempURL.path, targetPath])
                if cpRC == 0 && file(at: targetPath, exactlyMatches: payload) {
                    return (true, "cp_verified")
                }
            }

            let writeResult = SwissKnifeManager.shared.overwriteSystemFile(target: targetPath, data: payload)
            if writeResult.ok && file(at: targetPath, exactlyMatches: payload) {
                return (true, "swissknife_verified")
            }

            let errNum = errno
            let errStr = String(cString: strerror(errNum))
            return (false, "writeErr=\(writeErr.localizedDescription); swissknife=\(writeResult.ok); verification=failed; errno=\(errNum)(\(errStr))")
        }
        #endif
    }

    @discardableResult
    static func triggerRespringIfPossible() -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        if resolveExecutable(named: "sbreload") != nil {
            return runBinary(named: "sbreload", args: []) == 0
        }
        if runBinary(named: "killall", args: ["-9", "SpringBoard"]) == 0 {
            return true
        }
        return runBinary(named: "launchctl", args: ["kickstart", "-k", "system/com.apple.SpringBoard"]) == 0
        #endif
    }
}



struct FontCustomizerView: View {
    @ObservedObject var mgr: SwissKnifeManager

    @AppStorage("selectedExploitEngine") private var selectedExploitRaw: String = ExploitEngine.darkSword.rawValue

    @State private var showingFilePicker = false
    @State private var statusMessage = ""
    @State private var isProcessing = false
    @State private var isSuccess = false
    @State private var hasError = false

    private var selectedExploit: ExploitEngine {
        ExploitEngine(rawValue: selectedExploitRaw) ?? .darkSword
    }

    private var isJailbreakMode: Bool {
        FontJailbreakHelper.isJailbreakMode(selectedExploit: selectedExploit)
    }

    private let candidateFontPaths: [(path: String, createIfMissing: Bool)] = [
        ("/System/Library/Fonts/CoreUI/SFUI.ttf", false),
        ("/System/Library/Fonts/Core/SFUI.ttf", false),
        ("/var/jb/System/Library/Fonts/CoreUI/SFUI.ttf", false),
        ("/var/mobile/Library/Fonts/SFUI.ttf", true),
        ("/var/mobile/Library/Fonts/SystemFont.ttf", true)
    ]



    private var jailbreakFontPaths: [(path: String, createIfMissing: Bool)] {
        candidateFontPaths.filter {
            $0.path.hasPrefix("/System/Library/Fonts/") ||
                $0.path.hasPrefix("/var/jb/System/Library/Fonts/")
        }
    }



    var body: some View {
        Form {
            fontSelectionSection

            if isProcessing || isSuccess || hasError {
                progressSection
            }

            actionsSection
        }
        .navigationTitle("Системный шрифт")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [.font],
            allowsMultipleSelection: false
        ) { result in
            handleFileSelection(result)
        }
    }



    private var fontSelectionSection: some View {
        Section(header: Text("Выбор файла шрифта")) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Инструкция:")
                    .font(.subheadline.bold())
                Text("Выберите файл шрифта в формате .ttf или .otf.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 2)

            Button {
                showingFilePicker = true
            } label: {
                ActionRowLabel(
                    title: "Выбрать файл шрифта",
                    systemImage: "folder.badge.plus",
                    isBusy: isProcessing
                )
            }
            .disabled(isProcessing)
        }
    }

    private var progressSection: some View {
        Section {
            RunningProgressBar(
                isSuccess: isSuccess,
                isError: hasError,
                errorMessage: hasError ? statusMessage : nil,
                customStatus: (!hasError && !statusMessage.isEmpty) ? statusMessage : nil,
                isActive: isProcessing
            )
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        }
    }

    private var actionsSection: some View {
        Section(
            header: Text("Действия"),
            footer: Text("Системный шрифт вернётся на свои места.")
                .font(.footnote)
                .foregroundColor(.secondary)
        ) {
            Button(role: .destructive) {
                restoreOriginalFonts()
            } label: {
                ActionRowLabel(
                    title: "Восстановить системный шрифт",
                    systemImage: "arrow.counterclockwise",
                    tint: .red,
                    titleColor: .red
                )
            }
            .disabled(isProcessing)
        }
    }



    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            processAndApply(url: url)
        case .failure(let error):
            hasError = true
            isSuccess = false
            statusMessage = L("Ошибка выбора файла: %@", error.localizedDescription)
        }
    }

    private func processAndApply(url: URL) {
        hasError = false
        isSuccess = false
        isProcessing = true
        statusMessage = L("Патчинг и подготовка шрифта...")

        let currentExploit = selectedExploit
        guard currentExploit.supports(.fonts, sandboxReady: mgr.sbxready) else {
            isProcessing = false
            isSuccess = false
            hasError = true
            statusMessage = L("Движок %@ не поддерживает замену системных шрифтов. Файлы не изменены.", currentExploit.rawValue)
            return
        }
        let useMacDirtyCow = (currentExploit == .macDirtyCow)
        let useJailbreak = FontJailbreakHelper.isJailbreakMode(selectedExploit: currentExploit)

        DispatchQueue.global(qos: .userInitiated).async {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            do {
                let rawData = try Data(contentsOf: url)
                guard FontPatcher.canPatch(data: rawData) else {
                    throw NSError(
                        domain: "SwissKnife.Fonts",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: L("Нужен корректный шрифт TrueType или OpenType с таблицей name. WOFF/WOFF2, TTC и повреждённые файлы не применяются.")]
                    )
                }
                let patchedData = FontPatcher.patch(data: rawData)

                if useJailbreak {
                    self.applyViaJailbreak(data: patchedData)
                } else if useMacDirtyCow {
                    self.ensureMacDirtyCowDiskAccess {
                        self.applyViaMacDirtyCow(data: patchedData)
                    }
                } else if currentExploit == .kfd {
                    self.applyViaKFD(data: patchedData)
                } else if currentExploit == .escape || currentExploit == .worseQuery {
                    self.applyViaProtectedAccess(data: patchedData, engine: currentExploit)
                } else {
                    self.writeToSystem(data: patchedData)
                }
            } catch {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.hasError = true
                    self.statusMessage = L("Не удалось подготовить шрифт: %@", error.localizedDescription)
                }
            }
        }
    }

    private func ensureBackupIfNeeded() {
        let fm = FileManager.default
        try? fm.createDirectory(at: FontStoragePaths.backupDirectory, withIntermediateDirectories: true)

        if !fm.fileExists(atPath: FontStoragePaths.originalSFUIURL.path) {
            for item in jailbreakFontPaths where fm.fileExists(atPath: item.path) {
                if let originalData = try? Data(contentsOf: URL(fileURLWithPath: item.path)) {
                    try? originalData.write(to: FontStoragePaths.originalSFUIURL, options: [.atomic])
                    break
                }
            }
        }
    }

    private func ensureProtectedBackup(targetPath: String, accessPath: String) throws {
        if FontStoragePaths.existingProtectedBackupURL(for: targetPath) != nil { return }

        let sourceURL = URL(fileURLWithPath: accessPath)
        let originalData = try Data(contentsOf: sourceURL)
        guard !originalData.isEmpty else {
            throw NSError(
                domain: "SwissKnife.Fonts",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L("Файл повреждён или имеет неподдерживаемый формат.")]
            )
        }

        let backupURL = FontStoragePaths.protectedBackupURL(for: targetPath)
        try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporaryURL = backupURL.appendingPathExtension(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        try originalData.write(to: temporaryURL, options: [.atomic])
        try FileManager.default.moveItem(at: temporaryURL, to: backupURL)
    }

    private func applyViaKFD(data: Data) {
        DispatchQueue.main.async {
            self.statusMessage = L("Запись шрифта через KFD...")
        }

        var successCount = 0
        var firstError = ""
        let fm = FileManager.default
        for item in jailbreakFontPaths where item.path.hasPrefix("/System/Library/Fonts/") && fm.fileExists(atPath: item.path) {
            do {


                try ensureProtectedBackup(targetPath: item.path, accessPath: item.path)
                guard let backupURL = FontStoragePaths.existingProtectedBackupURL(for: item.path) else {
                    throw CocoaError(.fileReadUnknown)
                }
                let backupData = try Data(contentsOf: backupURL)
                try KFDEngine.overwriteFile(targetPath: item.path, data: data, backupData: backupData)
                successCount += 1
                globallogger.log("[Шрифт/KFD] Шрифт записан и проверен: \(item.path).")
            } catch {
                if firstError.isEmpty { firstError = "\(item.path): \(error.localizedDescription)" }
                globallogger.log("[Шрифт/KFD] Не удалось изменить \(item.path): \(Logger.russianDescription(of: error)).")
            }
        }

        if successCount > 0 {
            purgeCachesComplete()
            killDaemon(named: "fontservicesd")
            killDaemon(named: "cfprefsd")
        }

        DispatchQueue.main.async {
            self.isProcessing = false
            if successCount > 0 {
                self.isSuccess = true
                self.hasError = false
                self.statusMessage = L("Шрифт применён через KFD (%@). Выполняется Respring...", String(successCount))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.mgr.respring()
                }
            } else {
                self.isSuccess = false
                self.hasError = true
                self.statusMessage = firstError.isEmpty ? L("Не удалось применить шрифт.") : L("Ошибка: %@", firstError)
            }
        }
    }

    private func applyViaProtectedAccess(data: Data, engine: ExploitEngine) {
        DispatchQueue.main.async {
            self.statusMessage = L("Запись шрифта в систему...")
        }

        var successCount = 0
        var firstError = ""
        for item in jailbreakFontPaths {
            do {
                try SystemFileAccess.withAccess(engine: engine, targetPath: item.path) { accessPath in
                    try ensureProtectedBackup(targetPath: item.path, accessPath: accessPath)
                    try SystemFileAccess.verifiedWrite(data: data, targetPath: item.path, accessPath: accessPath)
                }
                successCount += 1
                globallogger.log("[Шрифт/\(engine.rawValue)] Шрифт записан и проверен: \(item.path).")
            } catch {
                if firstError.isEmpty { firstError = "\(item.path): \(error.localizedDescription)" }
                globallogger.log("[Шрифт/\(engine.rawValue)] Не удалось изменить \(item.path): \(Logger.russianDescription(of: error)).")
            }
        }

        purgeCachesComplete()
        killDaemon(named: "fontservicesd")
        killDaemon(named: "cfprefsd")

        DispatchQueue.main.async {
            self.isProcessing = false
            if successCount > 0 {
                self.isSuccess = true
                self.statusMessage = L("Шрифт применён (%@). Выполняется Respring...", String(successCount))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.mgr.respring()
                }
            } else {
                self.hasError = true
                self.isSuccess = false
                self.statusMessage = firstError.isEmpty ? L("Не удалось применить шрифт.") : L("Ошибка: %@", firstError)
            }
        }
    }

    private func applyViaJailbreak(data: Data) {
        ensureBackupIfNeeded()
        guard let backupData = try? Data(contentsOf: FontStoragePaths.originalSFUIURL), !backupData.isEmpty else {
            globallogger.log("[Шрифт/Jailbreak] Применение остановлено: не удалось создать резервную копию системного шрифта.")
            DispatchQueue.main.async {
                self.isProcessing = false
                self.hasError = true
                self.isSuccess = false
                self.statusMessage = L("Не удалось применить шрифт.")
            }
            return
        }

        DispatchQueue.main.async {
            self.statusMessage = L("Применение шрифта (Jailbreak)...")
        }

        var successCount = 0
        var lastError = ""

        for item in jailbreakFontPaths {
            let res = FontJailbreakHelper.writeFontTarget(data: data, to: item.path, allowCreateIfMissing: item.createIfMissing)
            if res.ok {
                successCount += 1
                globallogger.log("[Шрифт/Jailbreak] Проверенная запись: \(item.path) (\(res.reason)).")
            } else if res.reason != "missing(\(item.path))" && lastError.isEmpty {
                lastError = "\(item.path): \(res.reason)"
            }
        }

        purgeCachesComplete()
        killDaemon(named: "fontservicesd")
        killDaemon(named: "cfprefsd")
        usleep(300_000)

        DispatchQueue.main.async {
            self.isProcessing = false
            if successCount > 0 {
                self.isSuccess = true
                self.statusMessage = L("Шрифт применён (%@). Выполняется Respring...", String(successCount))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if !FontJailbreakHelper.triggerRespringIfPossible() {
                        self.mgr.respring()
                    }
                }
            } else {
                self.hasError = true
                self.isSuccess = false
                self.statusMessage = lastError.isEmpty ? L("Не удалось применить шрифт.") : L("Ошибка: %@", lastError)
            }
        }
    }

    private func writeToSystem(data: Data) {
        ensureBackupIfNeeded()

        DispatchQueue.main.async {
            self.statusMessage = L("Запись шрифта в систему...")
        }

        var successCount = 0
        for item in candidateFontPaths {
            if FileManager.default.fileExists(atPath: item.path) || item.createIfMissing {
                let res = SwissKnifeManager.shared.overwriteSystemFile(target: item.path, data: data)
                let written = try? Data(contentsOf: URL(fileURLWithPath: item.path))
                if (res.ok && written == data) || FontJailbreakHelper.writeFontTarget(data: data, to: item.path, allowCreateIfMissing: item.createIfMissing).ok {
                    successCount += 1
                }
            }
        }

        purgeCachesComplete()

        DispatchQueue.main.async {
            self.isProcessing = false
            if successCount > 0 {
                self.isSuccess = true
                self.statusMessage = L("Шрифт успешно применён! Выполняется Respring...")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.mgr.respring()
                }
            } else {
                self.hasError = true
                self.isSuccess = false
                self.statusMessage = L("Не удалось записать шрифт в систему.")
            }
        }
    }

    private func applyViaMacDirtyCow(data: Data) {
        DispatchQueue.main.async {
            self.statusMessage = "MacDirtyCow перезапись шрифта..."
        }

        var successCount = 0
        for item in candidateFontPaths where FileManager.default.fileExists(atPath: item.path) {
            do {
                try ensureProtectedBackup(targetPath: item.path, accessPath: item.path)
            } catch {
                globallogger.log("[Шрифт/MacDirtyCow] Резервная копия не создана, запись отменена для \(item.path): \(Logger.russianDescription(of: error)).")
                continue
            }
            if overwriteTargetViaMDC(path: item.path, sourceData: data) {
                successCount += 1
            }
        }

        purgeCachesComplete()
        killDaemon(named: "fontservicesd")
        killDaemon(named: "cfprefsd")

        DispatchQueue.main.async {
            self.isProcessing = false
            if successCount > 0 {
                self.isSuccess = true
                self.statusMessage = "Шрифт применён через MacDirtyCow. Выполняется Respring..."
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.performMacDirtyCowRespring()
                }
            } else {
                self.hasError = true
                self.isSuccess = false
                self.statusMessage = "MacDirtyCow не смог перезаписать шрифт."
            }
        }
    }

    private func restoreViaKFD() {
        var restored = 0
        var firstError = ""

        for item in jailbreakFontPaths where item.path.hasPrefix("/System/Library/Fonts/") {
            guard let backupURL = FontStoragePaths.existingProtectedBackupURL(for: item.path) else { continue }
            do {
                let originalData = try Data(contentsOf: backupURL)


                try KFDEngine.overwriteFile(targetPath: item.path, data: originalData, backupData: originalData)
                restored += 1
                globallogger.log("[Шрифт/KFD] Оригинал восстановлен и проверен: \(item.path).")
            } catch {
                if firstError.isEmpty { firstError = "\(item.path): \(error.localizedDescription)" }
                globallogger.log("[Шрифт/KFD] Не удалось восстановить \(item.path): \(Logger.russianDescription(of: error)).")
            }
        }

        if restored > 0 {
            purgeCachesComplete()
            killDaemon(named: "fontservicesd")
            killDaemon(named: "cfprefsd")
        }

        DispatchQueue.main.async {
            self.isProcessing = false
            if restored > 0 {
                self.isSuccess = true
                self.hasError = false
                self.statusMessage = L("Оригинал восстановлен через KFD (%@). Выполняется Respring...", String(restored))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.mgr.respring()
                }
            } else {
                self.isSuccess = false
                self.hasError = true
                self.statusMessage = firstError.isEmpty ? L("Резервная копия шрифта не найдена.") : L("Ошибка: %@", firstError)
            }
        }
    }

    private func restoreViaProtectedAccess(engine: ExploitEngine) {
        var restored = 0
        var firstError = ""

        for item in jailbreakFontPaths {
            guard let backupURL = FontStoragePaths.existingProtectedBackupURL(for: item.path) else { continue }
            do {
                let originalData = try Data(contentsOf: backupURL)
                try SystemFileAccess.withAccess(engine: engine, targetPath: item.path) { accessPath in
                    try SystemFileAccess.verifiedWrite(data: originalData, targetPath: item.path, accessPath: accessPath)
                }
                restored += 1
                globallogger.log("[Шрифт/\(engine.rawValue)] Оригинал восстановлен и проверен: \(item.path).")
            } catch {
                if firstError.isEmpty { firstError = "\(item.path): \(error.localizedDescription)" }
                globallogger.log("[Шрифт/\(engine.rawValue)] Не удалось восстановить \(item.path): \(Logger.russianDescription(of: error)).")
            }
        }

        purgeCachesComplete()
        killDaemon(named: "fontservicesd")
        killDaemon(named: "cfprefsd")

        DispatchQueue.main.async {
            self.isProcessing = false
            if restored > 0 {
                self.isSuccess = true
                self.statusMessage = L("Оригинал восстановлен (%@). Выполняется Respring...", String(restored))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.mgr.respring()
                }
            } else {
                self.hasError = true
                self.isSuccess = false
                self.statusMessage = firstError.isEmpty ? L("Резервная копия шрифта не найдена.") : L("Ошибка: %@", firstError)
            }
        }
    }

    private func restoreViaMacDirtyCow() {
        let fm = FileManager.default
        var restored = 0
        var firstError = ""

        for item in candidateFontPaths where fm.fileExists(atPath: item.path) {
            let legacyBackup = FontStoragePaths.originalSFUIURL
            guard let backupURL = FontStoragePaths.existingProtectedBackupURL(for: item.path)
                    ?? (fm.fileExists(atPath: legacyBackup.path) ? legacyBackup : nil) else { continue }
            do {
                let originalData = try Data(contentsOf: backupURL)
                if overwriteTargetViaMDC(path: item.path, sourceData: originalData) {
                    restored += 1
                    globallogger.log("[Шрифт/MacDirtyCow] Оригинал восстановлен и проверен: \(item.path).")
                } else if firstError.isEmpty {
                    firstError = "\(item.path): \(L("Ошибка записи"))"
                }
            } catch {
                if firstError.isEmpty { firstError = "\(item.path): \(error.localizedDescription)" }
                globallogger.log("[Шрифт/MacDirtyCow] Не удалось восстановить \(item.path): \(Logger.russianDescription(of: error)).")
            }
        }

        purgeCachesComplete()
        killDaemon(named: "fontservicesd")
        killDaemon(named: "cfprefsd")

        DispatchQueue.main.async {
            self.isProcessing = false
            if restored > 0 {
                self.isSuccess = true
                self.statusMessage = "Оригинал восстановлен через MacDirtyCow. Выполняется Respring..."
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.performMacDirtyCowRespring()
                }
            } else {
                self.hasError = true
                self.isSuccess = false
                self.statusMessage = firstError.isEmpty ? L("Резервная копия шрифта не найдена.") : L("Ошибка: %@", firstError)
            }
        }
    }

    private func restoreOriginalFonts() {
        hasError = false
        isSuccess = false
        isProcessing = true
        statusMessage = L("Восстановление оригинального шрифта...")

        let currentExploit = selectedExploit
        guard currentExploit.supports(.fonts, sandboxReady: mgr.sbxready) else {
            isProcessing = false
            isSuccess = false
            hasError = true
            statusMessage = L("Движок %@ не поддерживает замену системных шрифтов. Файлы не изменены.", currentExploit.rawValue)
            return
        }
        let useMacDirtyCow = (currentExploit == .macDirtyCow)
        let useJailbreak = FontJailbreakHelper.isJailbreakMode(selectedExploit: currentExploit)

        DispatchQueue.global(qos: .userInitiated).async {
            if currentExploit == .kfd {
                self.restoreViaKFD()
                return
            }
            if currentExploit == .escape || currentExploit == .worseQuery {
                self.restoreViaProtectedAccess(engine: currentExploit)
                return
            }
            if useMacDirtyCow {
                self.ensureMacDirtyCowDiskAccess {
                    self.restoreViaMacDirtyCow()
                }
                return
            }

            let fm = FileManager.default
            guard fm.fileExists(atPath: FontStoragePaths.originalSFUIURL.path),
                  let originalData = try? Data(contentsOf: FontStoragePaths.originalSFUIURL) else {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.hasError = true
                    self.isSuccess = false
                    self.statusMessage = L("Резервная копия шрифта не найдена.")
                }
                return
            }

            if useJailbreak {
                var restored = 0
                for item in self.jailbreakFontPaths where fm.fileExists(atPath: item.path) {
                    if FontJailbreakHelper.writeFontTarget(data: originalData, to: item.path, allowCreateIfMissing: false).ok {
                        restored += 1
                    }
                }
                self.purgeCachesComplete()
                self.killDaemon(named: "fontservicesd")
                self.killDaemon(named: "cfprefsd")
                usleep(300_000)

                DispatchQueue.main.async {
                    self.isProcessing = false
                    if restored > 0 {
                        self.isSuccess = true
                        self.statusMessage = L("Оригинал восстановлен (%@). Выполняется Respring...", String(restored))
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            if !FontJailbreakHelper.triggerRespringIfPossible() {
                                self.mgr.respring()
                            }
                        }
                    } else {
                        self.hasError = true
                        self.isSuccess = false
                        self.statusMessage = L("Не удалось восстановить оригинал.")
                    }
                }
                return
            }


            var restored = 0
            for item in self.candidateFontPaths where fm.fileExists(atPath: item.path) {
                let res = SwissKnifeManager.shared.overwriteSystemFile(target: item.path, data: originalData)
                let written = try? Data(contentsOf: URL(fileURLWithPath: item.path))
                if (res.ok && written == originalData) || FontJailbreakHelper.writeFontTarget(data: originalData, to: item.path, allowCreateIfMissing: false).ok {
                    restored += 1
                }
            }
            self.purgeCachesComplete()

            DispatchQueue.main.async {
                self.isProcessing = false
                if restored > 0 {
                    self.isSuccess = true
                    self.statusMessage = L("Оригинал восстановлен. Выполняется Respring...")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        self.mgr.respring()
                    }
                } else {
                    self.hasError = true
                    self.isSuccess = false
                    self.statusMessage = L("Ошибка восстановления оригинала.")
                }
            }
        }
    }

    private func overwriteTargetViaMDC(path: String, sourceData: Data) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path),
              let attrs = try? fm.attributesOfItem(atPath: path),
              let fileSizeNum = attrs[.size] as? NSNumber else {
            return false
        }

        let targetSize = fileSizeNum.intValue
        guard targetSize > 0 else { return false }

        var payload = sourceData
        if payload.count > targetSize {
            payload = payload.prefix(targetSize)
        } else if payload.count < targetSize {
            payload.append(Data(count: targetSize - payload.count))
        }

        do {
            try MDC.overwriteFile(at: path, with: payload, unlockDataAtEnd: true, multipleIterations: false)
            let written = try Data(contentsOf: URL(fileURLWithPath: path))
            return written == payload
        } catch {
            globallogger.log("[Шрифт/MacDirtyCow] Не удалось проверить запись \(path): \(Logger.russianDescription(of: error)).")
            return false
        }
    }

    private func ensureMacDirtyCowDiskAccess(completion: @escaping () -> Void) {
        grant_full_disk_access { _ in
            completion()
        }
    }

    private func performMacDirtyCowRespring() {
        killDaemon(named: "SpringBoard")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            self.mgr.respring()
        }
    }

    private func killDaemon(named name: String) {
        if FontJailbreakHelper.isJailbreakMode(selectedExploit: selectedExploit) {
            _ = FontJailbreakHelper.runBinary(named: "killall", args: ["-9", name])
            return
        }

        var pid: pid_t = 0
        let args: [UnsafeMutablePointer<CChar>?] = [
            strdup("killall"),
            strdup("-9"),
            strdup(name),
            nil
        ]
        defer {
            for arg in args where arg != nil { free(arg) }
        }
        _ = posix_spawnp(&pid, "/usr/bin/killall", nil, nil, args, nil)
    }

    private func purgeCachesComplete() {
        let fm = FileManager.default
        let paths = [
            "/var/mobile/Library/Caches/com.apple.keyboards",
            "/var/mobile/Library/Caches/com.apple.UIStatusBar",
            "/var/mobile/Library/Caches/com.apple.springboard",
            "/var/mobile/Library/Caches/FontCache",
            "/var/mobile/Library/Caches/com.apple.CoreText",
            "/var/mobile/Library/Caches/com.apple.fontservicesd",
            "/var/root/Library/Caches/FontCache"
        ]

        for path in paths {
            if fm.fileExists(atPath: path) {
                try? fm.removeItem(atPath: path)
            }
        }
    }
}
