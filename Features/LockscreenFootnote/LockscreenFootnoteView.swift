import Darwin
import SwiftUI
import UIKit



private enum FootnoteJailbreakHelper {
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

    static func ensureDirectory(at path: String) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) {
            try? fm.createDirectory(atPath: path, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: path) {
                _ = runBinary(named: "mkdir", args: ["-p", path])
            }
        }
    }

    static func writeFile(data: Data, to path: String) -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        let parentDir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        ensureDirectory(at: parentDir)

        do {
            try SystemFileAccess.verifiedWrite(data: data, targetPath: path, createIfMissing: true)
            chown(path, 501, 501)
            chmod(path, 0o644)
            return true
        } catch {
            globallogger.log("[Подпись/Jailbreak] Прямая запись не удалась: \(Logger.russianDescription(of: error)).")
        }

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("jb_footnote_\(UUID().uuidString).plist")
        do {
            try data.write(to: tempURL, options: [.atomic])
        } catch {
            globallogger.log("[Подпись/Jailbreak] Не удалось создать временный plist: \(Logger.russianDescription(of: error)).")
            return false
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let cpRC = runBinary(named: "cp", args: ["-f", tempURL.path, path])
        globallogger.log("[Подпись/Jailbreak] Копирование в \(path), код завершения: \(cpRC).")
        guard cpRC == 0,
              let written = try? Data(contentsOf: URL(fileURLWithPath: path)),
              written == data else { return false }
        _ = runBinary(named: "chown", args: ["501:501", path])
        _ = runBinary(named: "chmod", args: ["0644", path])
        return true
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



private enum FootnoteBackups {
    static let directory = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support/SwissKnife/LockscreenFootnote/Originals", isDirectory: true)

    static func backupIfNeeded(targetPath: String, accessPath: String) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: accessPath) else { return }
        let backupURL = directory.appendingPathComponent(targetPath.replacingOccurrences(of: "/", with: "_"))
        if fm.fileExists(atPath: backupURL.path),
           let existing = try? Data(contentsOf: backupURL),
           !existing.isEmpty {
            return
        }

        let original = try Data(contentsOf: URL(fileURLWithPath: accessPath))
        guard !original.isEmpty else {
            throw NSError(
                domain: "SwissKnife.Footnote",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L("Файл повреждён или имеет неподдерживаемый формат.")]
            )
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporaryURL = backupURL.appendingPathExtension(UUID().uuidString)
        defer { try? fm.removeItem(at: temporaryURL) }
        try original.write(to: temporaryURL, options: [.atomic])
        if fm.fileExists(atPath: backupURL.path) {
            try fm.removeItem(at: backupURL)
        }
        try fm.moveItem(at: temporaryURL, to: backupURL)
    }
}



struct LockscreenFootnoteView: View {
    @ObservedObject var mgr: SwissKnifeManager

    @AppStorage("selectedExploitEngine") private var selectedExploitRaw: String = ExploitEngine.darkSword.rawValue
    @AppStorage("lockscreenFootnoteCustomText") private var footnoteText: String = ""

    @State private var isApplying: Bool = false
    @State private var isSuccess: Bool = false
    @State private var errorMessage: String? = nil
    @State private var statusMessage: String = ""

    private var selectedExploit: ExploitEngine {
        ExploitEngine(rawValue: selectedExploitRaw) ?? .darkSword
    }

    private var isJailbreakMode: Bool {
        FootnoteJailbreakHelper.isJailbreakMode(selectedExploit: selectedExploit)
    }

    private let sharedConfigPlist = "/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles/SharedDeviceConfiguration.plist"

    private let targetPlistPath = "/var/mobile/Library/Preferences/com.apple.springboard.plist"

    var body: some View {





        Form {
            if !selectedExploit.supports(.lockscreenFootnote, sandboxReady: mgr.sbxready) {
                Section {
                    ActionRowLabel(
                        title: "Подпись недоступна для этого движка",
                        subtitle: L("Движок %@ не имеет подтверждённой записи в настройки SpringBoard.", selectedExploit.rawValue),
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .orange
                    )
                }
            }

            previewSection

            inputSection

            if isApplying || isSuccess || errorMessage != nil {
                progressSection
            }

            actionsSection
        }
        .navigationTitle("Нижняя подпись")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            readCurrentFootnote()
        }
    }



    private var previewSection: some View {
        Section {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(.secondarySystemBackground))
                        .frame(height: 140)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                        )

                    VStack {
                        Spacer()

                        Text(footnoteText.isEmpty ? L("Ваш текст на экране") : footnoteText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(footnoteText.isEmpty ? .secondary.opacity(0.5) : .primary)
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 6)

                        Capsule()
                            .fill(Color.primary.opacity(0.6))
                            .frame(width: 80, height: 4)
                            .padding(.bottom, 8)
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .padding(.vertical, 8)
        }
    }

    private var inputSection: some View {
        Section {
            HStack {
                Image(systemName: "character.cursor.ibeam")
                    .foregroundColor(.blue)
                TextField("Например: iosfreedom", text: $footnoteText)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        } header: {
            Text("Настройка надписи")
        } footer: {
            Text("Инструкция: введите произвольный текст. Он будет отображаться в самом низу экрана блокировки над индикатором полосы Home Bar.")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    private var progressSection: some View {
        Section {
            RunningProgressBar(
                isSuccess: isSuccess,
                isError: errorMessage != nil,
                errorMessage: errorMessage,
                customStatus: (errorMessage == nil && !statusMessage.isEmpty) ? statusMessage : nil,
                isActive: isApplying
            )
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        }
    }

    private var actionsSection: some View {
        Section {
            Button {
                applyFootnote(clear: false)
            } label: {
                ActionRowLabel(
                    title: "Применить и респринг",
                    systemImage: "checkmark.circle.fill",
                    isEmphasized: true,
                    isBusy: isApplying
                )
            }
            .disabled(isApplying || !selectedExploit.supports(.lockscreenFootnote, sandboxReady: mgr.sbxready) || footnoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button(role: .destructive) {
                applyFootnote(clear: true)
            } label: {
                ActionRowLabel(
                    title: "Удалить сноску и респринг",
                    systemImage: "arrow.counterclockwise",
                    tint: .red,
                    titleColor: .red
                )
            }
            .disabled(isApplying || !selectedExploit.supports(.lockscreenFootnote, sandboxReady: mgr.sbxready))
        } header: {
            Text("Действия")
        }
    }



    private func readCurrentFootnote() {
        let engine = selectedExploit
        guard engine.supports(.lockscreenFootnote, sandboxReady: mgr.sbxready) else { return }
        let initialText = footnoteText
        DispatchQueue.global(qos: .userInitiated).async {
            var currentText: String?
            let requests: [(path: String, keys: [String])] = [
                (self.sharedConfigPlist, ["LockScreenFootnote"]),
                (self.targetPlistPath, ["SBCustomLockScreenFootnote", "LockScreenFootnote", "SBFootnoteText"])
            ]

            for request in requests {
                if (engine == .hotd0g || engine == .kfd) && request.path == self.sharedConfigPlist { continue }
                do {
                    currentText = try SystemFileAccess.withAccess(engine: engine, targetPath: request.path, requireWritable: false) { accessPath in
                        guard let dict = try self.readPlist(at: accessPath) else { return nil }
                        return request.keys.lazy.compactMap { dict[$0] as? String }.first
                    }
                    if currentText != nil { break }
                } catch {
                    globallogger.log("[Подпись] Не удалось прочитать \(request.path): \(Logger.russianDescription(of: error)).")
                }
            }

            DispatchQueue.main.async {
                guard let currentText, self.footnoteText == initialText else { return }
                self.footnoteText = currentText
            }
        }
    }

    private func applyFootnote(clear: Bool) {
        let currentExploit = selectedExploit
        guard currentExploit.supports(.lockscreenFootnote, sandboxReady: mgr.sbxready) else {
            errorMessage = L("Движок %@ не поддерживает изменение подписи. Системные файлы не изменены.", currentExploit.rawValue)
            statusMessage = L("Операция отменена")
            return
        }
        if clear {
            footnoteText = ""
        }

        let useJailbreak = FootnoteJailbreakHelper.isJailbreakMode(selectedExploit: currentExploit)
        let trimmedText = clear ? "" : footnoteText.trimmingCharacters(in: .whitespacesAndNewlines)

        isApplying = true
        isSuccess = false
        errorMessage = nil
        statusMessage = useJailbreak ? L("Запись в системную конфигурацию (Jailbreak)...") : L("Запись в системную конфигурацию...")

        DispatchQueue.global(qos: .userInitiated).async {
            let springBoardOnly = currentExploit == .hotd0g || currentExploit == .kfd
            var sharedSuccess = springBoardOnly
            var springboardSuccess = false
            var firstError = ""

            if !springBoardOnly {
                do {
                    try SystemFileAccess.withAccess(engine: currentExploit, targetPath: self.sharedConfigPlist, createDir: false) { accessPath in
                        sharedSuccess = try self.writeSharedDeviceConfig(
                            text: trimmedText,
                            clear: clear,
                            useJailbreak: useJailbreak,
                            accessPath: accessPath,
                            allowCreate: currentExploit != .escape && currentExploit != .worseQuery && currentExploit != .hotd0g && currentExploit != .kfd
                        )
                    }
                } catch {
                    firstError = error.localizedDescription
                    globallogger.log("[Подпись] Не удалось изменить конфигурацию устройства: \(Logger.russianDescription(of: error)).")
                }
            }

            do {
                try SystemFileAccess.withAccess(engine: currentExploit, targetPath: self.targetPlistPath, createDir: false) { accessPath in
                    springboardSuccess = try self.writeSpringboardPlist(
                        text: trimmedText,
                        clear: clear,
                        useJailbreak: useJailbreak,
                        accessPath: accessPath,
                        allowCreate: currentExploit != .escape && currentExploit != .worseQuery && currentExploit != .hotd0g && currentExploit != .kfd
                    )
                }
            } catch {
                if firstError.isEmpty { firstError = error.localizedDescription }
                globallogger.log("[Подпись] Не удалось изменить настройки SpringBoard: \(Logger.russianDescription(of: error)).")
            }

            if sharedSuccess || springboardSuccess {
                self.killDaemon(named: "cfprefsd", useJailbreak: useJailbreak)
            }

            DispatchQueue.main.async {
                self.isApplying = false
                if sharedSuccess && springboardSuccess {
                    self.isSuccess = true
                    self.statusMessage = clear ? L("Подпись удалена! Выполняется Respring...") : L("Подпись сохранена! Выполняется Respring...")

                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        if useJailbreak {
                            if !FootnoteJailbreakHelper.triggerRespringIfPossible() {
                                self.mgr.respring()
                            }
                        } else {
                            self.mgr.respring()
                        }
                    }
                } else {
                    self.isSuccess = false
                    if sharedSuccess || springboardSuccess {
                        self.errorMessage = L("Подпись изменена частично. Повторите применение.")
                    } else {
                        self.errorMessage = firstError.isEmpty ? L("Не удалось записать конфигурацию в систему.") : L("Ошибка: %@", firstError)
                    }
                    self.statusMessage = L("Ошибка записи")
                }
            }
        }
    }

    private func readPlist(at path: String) throws -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            throw NSError(
                domain: "SwissKnife.Footnote",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: L("Property List повреждён или имеет неподдерживаемый формат.")]
            )
        }
        return dict
    }

    private func writeSharedDeviceConfig(
        text: String,
        clear: Bool,
        useJailbreak: Bool,
        accessPath: String,
        allowCreate: Bool
    ) throws -> Bool {
        let fm = FileManager.default
        if !fm.fileExists(atPath: accessPath) {
            guard allowCreate else {
                throw NSError(
                    domain: "SwissKnife.Footnote",
                    code: 3,
                    userInfo: [NSLocalizedDescriptionKey: L("Файл или каталог не найден.")]
                )
            }
            let directory = URL(fileURLWithPath: accessPath).deletingLastPathComponent().path
            if useJailbreak {
                FootnoteJailbreakHelper.ensureDirectory(at: directory)
            } else {
                try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
            }
        }

        var dict = try readPlist(at: accessPath) ?? [:]
        if fm.fileExists(atPath: accessPath) {
            try FootnoteBackups.backupIfNeeded(targetPath: sharedConfigPlist, accessPath: accessPath)
        }

        if clear {
            dict.removeValue(forKey: "LockScreenFootnote")
            dict.removeValue(forKey: "AssetTagInformation")
        } else {
            dict["LockScreenFootnote"] = text
        }

        let binaryData = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        try writeDirect(
            path: sharedConfigPlist,
            accessPath: accessPath,
            data: binaryData,
            useJailbreak: useJailbreak,
            allowLegacyFallback: allowCreate
        )

        guard let written = try readPlist(at: accessPath) else { return false }
        if clear {
            return written["LockScreenFootnote"] == nil && written["AssetTagInformation"] == nil
        }
        return written["LockScreenFootnote"] as? String == text
    }

    private func writeSpringboardPlist(
        text: String,
        clear: Bool,
        useJailbreak: Bool,
        accessPath: String,
        allowCreate: Bool
    ) throws -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: accessPath) || allowCreate else {
            throw NSError(
                domain: "SwissKnife.Footnote",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: L("Файл или каталог не найден.")]
            )
        }

        var dict = try readPlist(at: accessPath) ?? [:]
        if fm.fileExists(atPath: accessPath) {
            try FootnoteBackups.backupIfNeeded(targetPath: targetPlistPath, accessPath: accessPath)
        }

        if clear {
            dict.removeValue(forKey: "SBCustomLockScreenFootnote")
            dict.removeValue(forKey: "SBDidSetCustomLockScreenFootnote")
            dict.removeValue(forKey: "LockScreenFootnote")
            dict.removeValue(forKey: "SBFootnoteText")
        } else {
            dict["SBCustomLockScreenFootnote"] = text
            dict["SBDidSetCustomLockScreenFootnote"] = true
            dict["LockScreenFootnote"] = text
            dict["SBFootnoteText"] = text
        }

        let binaryData = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        try writeDirect(
            path: targetPlistPath,
            accessPath: accessPath,
            data: binaryData,
            useJailbreak: useJailbreak,
            allowLegacyFallback: allowCreate
        )

        guard let written = try readPlist(at: accessPath) else { return false }
        if clear {
            return written["SBCustomLockScreenFootnote"] == nil
                && written["SBDidSetCustomLockScreenFootnote"] == nil
                && written["LockScreenFootnote"] == nil
                && written["SBFootnoteText"] == nil
        }
        return written["SBCustomLockScreenFootnote"] as? String == text
            && written["SBDidSetCustomLockScreenFootnote"] as? Bool == true
            && written["LockScreenFootnote"] as? String == text
            && written["SBFootnoteText"] as? String == text
    }

    private func writeDirect(
        path: String,
        accessPath: String,
        data: Data,
        useJailbreak: Bool,
        allowLegacyFallback: Bool
    ) throws {
        if useJailbreak {
            guard FootnoteJailbreakHelper.writeFile(data: data, to: accessPath) else {
                throw NSError(
                    domain: "SwissKnife.Footnote",
                    code: 5,
                    userInfo: [NSLocalizedDescriptionKey: L("Ошибка записи")]
                )
            }
            return
        }

        do {
            try SystemFileAccess.verifiedWrite(
                data: data,
                targetPath: path,
                accessPath: accessPath,
                createIfMissing: allowLegacyFallback
            )
        } catch {
            guard allowLegacyFallback else { throw error }
            let result = SwissKnifeManager.shared.overwriteSystemFile(target: path, data: data)
            guard result.ok,
                  let written = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  written == data else {
                throw NSError(
                    domain: "SwissKnife.Footnote",
                    code: 6,
                    userInfo: [NSLocalizedDescriptionKey: L("Ошибка записи")]
                )
            }
        }
    }

    private func killDaemon(named name: String, useJailbreak: Bool = false) {
        if useJailbreak {
            _ = FootnoteJailbreakHelper.runBinary(named: "killall", args: ["-9", name])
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
}
