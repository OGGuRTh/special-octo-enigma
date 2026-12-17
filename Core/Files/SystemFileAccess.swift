import Foundation



enum SystemFileAccess {
    static func withAccess<T>(
        engine: ExploitEngine,
        targetPath: String,
        createDir: Bool = false,
        requireWritable: Bool = true,
        body: (String) throws -> T
    ) throws -> T {
        switch engine {
        case .escape:
            return try PasscodeThemeManager.withEscapeAccess(targetPath: targetPath, body: body)
        case .worseQuery:
            return try PosterManager.withWorseQueryAccess(path: targetPath, createDir: createDir) {
                try body(targetPath)
            }
        case .hotd0g:
            return try Hotd0gEngine.withAccess(path: targetPath, createDir: createDir, requireWritable: requireWritable, body: body)
        case .kfd:
            return try KFDEngine.withAccess(path: targetPath, createDir: createDir, requireWritable: requireWritable, body: body)
        default:
            return try body(targetPath)
        }
    }

    static func verifiedWrite(
        data: Data,
        targetPath: String,
        accessPath: String? = nil,
        createIfMissing: Bool = false
    ) throws {
        let writePath = accessPath ?? targetPath
        let fm = FileManager.default
        guard !data.isEmpty else {
            throw NSError(
                domain: "SwissKnife.SystemFileAccess",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L("Файл повреждён или имеет неподдерживаемый формат.")]
            )
        }
        guard fm.fileExists(atPath: writePath) || createIfMissing else {
            throw NSError(
                domain: "SwissKnife.SystemFileAccess",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: L("Файл или каталог не найден.")]
            )
        }

        try PasscodeThemeManager.replaceExistingFile(data: data, at: writePath)
        guard let written = try? Data(contentsOf: URL(fileURLWithPath: writePath)), written == data else {
            throw NSError(
                domain: "SwissKnife.SystemFileAccess",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: L("Ошибка записи")]
            )
        }
    }
}
