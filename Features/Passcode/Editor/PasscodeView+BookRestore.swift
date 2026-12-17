import Foundation

extension PasscodeView {
    func applyBookRestore() async {
        await MainActor.run {
            processing = true
            statusMessage = L("Подготовка файлов для BookRestore...")
            pMgr.isApplying = true
            pMgr.progress = 0.02
            pMgr.message = ""
        }
        let activeKeys = await resolveActiveKeysForApply()
        let missing = (0...9).map(String.init).filter { activeKeys[$0]?.isEmpty != false }
        guard missing.isEmpty else {
            await MainActor.run {
                finishApply(successTitle: "", written: 0, failed: 1, firstError: L("Нет изображений клавиш: %@.", missing.joined(separator: ", ")))
            }
            return
        }
        let language = await MainActor.run { selectedLanguage }
        let includeBold = await MainActor.run { includeBoldFonts }
        let files = SparseRestorePasscode.files(renderedKeys: activeKeys, language: language, includeBold: includeBold)
        guard !files.isEmpty else {
            await MainActor.run {
                finishApply(successTitle: "", written: 0, failed: 1, firstError: L("Нет данных для применения"))
            }
            return
        }
        do {
            try await BookRestoreEngine.restore(
                files: files,
                allowedTargetPaths: Set(files.map(\.targetPath)),
                extractionBasePath: "/var/mobile/Library/Caches"
            ) { fraction, status in
                DispatchQueue.main.async {
                    pMgr.progress = fraction
                    statusMessage = "BookRestore · \(Int((fraction * 100).rounded()))% · \(status)"
                }
            }
            await MainActor.run {
                finishApply(
                    successTitle: L("BookRestore подтвердил запись файлов. Выполните Respring и проверьте результат."),
                    written: files.count,
                    failed: 0,
                    firstError: nil
                )
            }
        } catch {
            await MainActor.run {
                finishApply(successTitle: "", written: 0, failed: 1, firstError: error.localizedDescription)
                globallogger.log("[BookRestore: ошибка] \(Logger.russianDescription(of: error))")
            }
        }
    }

    func restoreBookRestorePasscode() async {
        let language = await MainActor.run { selectedLanguage }
        let files = SparseRestorePasscode.savedOriginalFiles(language: language)
        guard !files.isEmpty else {
            let error = NSError(
                domain: "PasscodeThemeError",
                code: 413,
                userInfo: [NSLocalizedDescriptionKey: L("Резервные копии оригиналов не найдены. BookRestore не читает текущие системные файлы, поэтому сброс не выполнен.")]
            )
            await MainActor.run { finishRestore(error: error) }
            return
        }
        do {
            try await BookRestoreEngine.restore(
                files: files,
                allowedTargetPaths: Set(files.map(\.targetPath)),
                extractionBasePath: "/var/mobile/Library/Caches"
            ) { fraction, status in
                DispatchQueue.main.async {
                    pMgr.progress = fraction
                    statusMessage = "BookRestore · \(Int((fraction * 100).rounded()))% · \(status)"
                }
            }
            await MainActor.run {
                finishRestore(successTitle: L("BookRestore подтвердил запись сохранённых оригиналов. Выполните Respring."))
            }
        } catch {
            await MainActor.run { finishRestore(error: error) }
        }
    }
}
