import Foundation
import Combine
import SwiftUI



nonisolated enum DataCenterItemKind {
    case passcode
    case dialer
    case wallpaper
    case passcodeBackup
    case fontBackup
    case footnoteBackup

    var isBackup: Bool {
        switch self {
        case .passcodeBackup, .fontBackup, .footnoteBackup: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .passcode: return L("Тема код-пароля")
        case .dialer: return L("Тема звонилки")
        case .wallpaper: return L("Обои")
        case .passcodeBackup: return L("Оригиналы код-пароля и звонилки")
        case .fontBackup: return L("Оригиналы шрифтов")
        case .footnoteBackup: return L("Оригиналы нижней подписи")
        }
    }

    var systemImage: String {
        switch self {
        case .passcode: return "circle.grid.3x3.fill"
        case .dialer: return "phone.circle.fill"
        case .wallpaper: return "photo.on.rectangle.angled"
        case .passcodeBackup: return "lock.shield.fill"
        case .fontBackup: return "textformat.size"
        case .footnoteBackup: return "character.cursor.ibeam"
        }
    }

    var tint: Color {
        switch self {
        case .passcode: return .blue
        case .dialer: return .teal
        case .wallpaper: return .purple
        case .passcodeBackup: return .green
        case .fontBackup: return .orange
        case .footnoteBackup: return .indigo
        }
    }
}

nonisolated struct DataCenterItem: Identifiable, Equatable {
    let url: URL
    let kind: DataCenterItemKind
    let size: Int64
    let modificationDate: Date?

    var id: String { url.path }

    var displayName: String {
        let withoutExtension = url.deletingPathExtension().lastPathComponent
        if kind == .wallpaper,
           withoutExtension.count > 37,
           UUID(uuidString: String(withoutExtension.prefix(36))) != nil {
            let separator = withoutExtension.index(withoutExtension.startIndex, offsetBy: 36)
            if withoutExtension[separator] == "-" {
                return String(withoutExtension[withoutExtension.index(after: separator)...])
            }
        }
        if kind.isBackup, let separator = url.lastPathComponent.split(separator: "_").last {
            return String(separator)
        }
        return withoutExtension
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var formattedDate: String? {
        guard let modificationDate else { return nil }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: modificationDate)
    }
}

private struct DataCenterSnapshot {
    let files: [DataCenterItem]
    let backups: [DataCenterItem]
    let cacheBytes: Int64
}



final class DataCenterModel: ObservableObject {
    @Published private(set) var files: [DataCenterItem] = []
    @Published private(set) var backups: [DataCenterItem] = []
    @Published private(set) var cacheBytes: Int64 = 0
    @Published private(set) var isLoading = false
    @Published private(set) var isBusy = false
    @Published var notice: String?
    @Published var errorMessage: String?

    private var reloadGeneration = 0

    var downloadedBytes: Int64 { files.reduce(0) { $0 + $1.size } }
    var backupBytes: Int64 { backups.reduce(0) { $0 + $1.size } }

    func reload() {
        reloadGeneration += 1
        let generation = reloadGeneration
        isLoading = true

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Self.scan() }
            DispatchQueue.main.async {
                guard generation == self.reloadGeneration else { return }
                self.isLoading = false
                switch result {
                case .success(let snapshot):
                    self.files = snapshot.files
                    self.backups = snapshot.backups
                    self.cacheBytes = snapshot.cacheBytes
                case .failure(let error):
                    self.errorMessage = L("Не удалось прочитать данные: %@", error.localizedDescription)
                }
            }
        }
    }

    func delete(_ item: DataCenterItem) {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        errorMessage = nil

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try FileManager.default.removeItem(at: item.url)
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.notice = item.kind.isBackup ? L("Резервная копия удалена.") : L("Файл удалён.")
                    globallogger.log("[Данные] Удалён элемент: \(item.url.lastPathComponent)")
                    self.reload()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.errorMessage = L("Не удалось удалить файл: %@", error.localizedDescription)
                }
            }
        }
    }

    func clearPreviewCache() {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        errorMessage = nil
        let directory = Self.previewCacheDirectory

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let fm = FileManager.default
                var freedBytes: Int64 = 0
                if fm.fileExists(atPath: directory.path) {
                    for url in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey]) {
                        freedBytes += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                        try fm.removeItem(at: url)
                    }
                }
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.cacheBytes = 0
                    self.notice = freedBytes > 0
                        ? L("Кэш превью очищен. Освобождено %@", ByteCountFormatter.string(fromByteCount: freedBytes, countStyle: .file))
                        : L("Кэш превью уже пуст.")
                    globallogger.log("[Данные] Кэш превью очищен, освобождено \(freedBytes) байт.")
                    self.reload()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.errorMessage = L("Не удалось очистить кэш: %@", error.localizedDescription)
                    self.reload()
                }
            }
        }
    }



    private static var applicationSupport: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/SwissKnife", isDirectory: true)
    }

    private static var previewCacheDirectory: URL {
        (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("CatalogPreviewArchive", isDirectory: true)
    }

    private static func scan() throws -> DataCenterSnapshot {
        let fm = FileManager.default
        let documents = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var files: [DataCenterItem] = []
        try enumerateFiles(in: documents, fileManager: fm) { url in
            let kind: DataCenterItemKind?
            switch url.pathExtension.lowercased() {
            case "passthm": kind = .passcode
            case "dialthm": kind = .dialer
            case "tendies": kind = .wallpaper
            default: kind = nil
            }
            if let kind, let item = makeItem(at: url, kind: kind) {
                files.append(item)
            }
        }

        let sandboxPasscode = applicationSupport.appendingPathComponent("PasscodeThemes/Originals", isDirectory: true)
        let privilegedPasscode = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-SwissKnife/PasscodeThemes/Originals", isDirectory: true)
        let legacyPasscode = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-lara/PasscodeThemes/Originals", isDirectory: true)
        let sandboxFonts = applicationSupport.appendingPathComponent("FontThemes/Originals", isDirectory: true)
        let privilegedFonts = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-SwissKnife/FontThemes/Originals", isDirectory: true)
        let legacyFonts = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-lara/FontThemes/Originals", isDirectory: true)
        let footnotes = applicationSupport.appendingPathComponent("LockscreenFootnote/Originals", isDirectory: true)

        var backups: [DataCenterItem] = []
        var visited = Set<String>()
        let backupRoots: [(URL, DataCenterItemKind)] = [
            (sandboxPasscode, .passcodeBackup),
            (privilegedPasscode, .passcodeBackup),
            (legacyPasscode, .passcodeBackup),
            (sandboxFonts, .fontBackup),
            (privilegedFonts, .fontBackup),
            (legacyFonts, .fontBackup),
            (footnotes, .footnoteBackup),
        ]
        for (root, kind) in backupRoots {
            try enumerateFiles(in: root, fileManager: fm) { url in
                let path = url.standardizedFileURL.path
                guard !visited.contains(path), let item = makeItem(at: url, kind: kind) else { return }
                visited.insert(path)
                backups.append(item)
            }
        }

        let cacheBytes = directorySize(at: previewCacheDirectory, fileManager: fm)
        return DataCenterSnapshot(
            files: files.sorted(by: newestFirst),
            backups: backups.sorted(by: newestFirst),
            cacheBytes: cacheBytes
        )
    }

    nonisolated private static func newestFirst(_ lhs: DataCenterItem, _ rhs: DataCenterItem) -> Bool {
        switch (lhs.modificationDate, rhs.modificationDate) {
        case let (left?, right?) where left != right: return left > right
        case (_?, nil): return true
        case (nil, _?): return false
        default: return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private static func makeItem(at url: URL, kind: DataCenterItemKind) -> DataCenterItem? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize else { return nil }
        return DataCenterItem(
            url: url,
            kind: kind,
            size: Int64(size),
            modificationDate: values.contentModificationDate
        )
    }

    private static func enumerateFiles(
        in root: URL,
        fileManager: FileManager,
        action: (URL) -> Void
    ) throws {
        guard fileManager.fileExists(atPath: root.path) else { return }
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw CocoaError(.fileReadNoPermission)
        }
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            if values?.isRegularFile == true { action(url) }
        }
    }

    private static func directorySize(at root: URL, fileManager: FileManager) -> Int64 {
        guard fileManager.fileExists(atPath: root.path),
              let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
              ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}
