import Foundation

extension PosterManager {
    func applyTendiesPosterRestore(
        fileURL: URL,
        containerUUID: String,
        completion: @escaping (Bool, String) -> Void
    ) {
        let engine = ExploitEngine.selected
        guard engine == .posterRestore,
              engine.supports(.wallpapers, sandboxReady: SwissKnifeManager.shared.sbxready) else {
            completion(false, L("Выбранный движок не поддерживает этот способ установки обоев."))
            return
        }
        guard !isInstalling else { return }

        isInstalling = true
        errorMessage = nil
        oldVal = 0
        progress = 0
        currentTargetProgress = 0
        statusMessage = L("Подготовка PosterRestore…")

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let count = try PosterRestoreEngine.apply(
                    fileURL: fileURL,
                    containerUUID: containerUUID,
                    progress: { fraction, text in
                        self.reportProgress(fraction, text: text)
                    }
                )
                DispatchQueue.main.async {
                    let message = L("Добавлено descriptors: %lld", count)
                    self.currentTargetProgress = 1
                    self.oldVal = 1
                    self.progress = 1
                    self.statusMessage = message
                    self.isInstalling = false
                    completion(true, message)
                }
            } catch {
                let fallback = L("Не удалось применить пакет через PosterRestore. Проверьте UUID, формат архива и совместимость обоев.")
                let message: String
                switch error {
                case let restoreError as PosterRestoreError:
                    message = restoreError.errorDescription ?? fallback
                case let editorError as TendiesEditorError:
                    message = editorError.errorDescription ?? fallback
                default:
                    message = fallback
                }
                DispatchQueue.main.async {
                    self.errorMessage = message
                    self.statusMessage = message
                    self.isInstalling = false
                    completion(false, message)
                }
            }
        }
    }
}
