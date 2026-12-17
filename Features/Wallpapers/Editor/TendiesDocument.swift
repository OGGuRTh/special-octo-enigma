import Combine
import CoreGraphics
import Foundation
import ImageIO
import UIKit

nonisolated enum TendiesScreen: String, Codable, CaseIterable, Identifiable {
    case lock
    case home

    var id: String { rawValue }
    var title: String { L(self == .lock ? "Экран блокировки" : "Домашний экран") }
}

nonisolated enum TendiesContentMode: String, Codable, CaseIterable {
    case fill
    case fit

    var title: String { L(self == .fill ? "Заполнить" : "По размеру") }
}

nonisolated enum TendiesResolution: String, Codable, CaseIterable, Identifiable {
    case device
    case compact = "1080x2340"
    case standard = "1170x2532"
    case dynamicIsland = "1179x2556"
    case pro = "1206x2622"
    case plus = "1290x2796"
    case proMax = "1320x2868"

    var id: String { rawValue }

    var title: String {
        self == .device ? L("Экран этого устройства") : rawValue
    }

    @MainActor
    func pixelSize() -> CGSize {
        if self != .device {
            let parts = rawValue.split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { return CGSize(width: parts[0], height: parts[1]) }
        }
        let bounds = UIScreen.main.nativeBounds
        if bounds.width > 0, bounds.height > 0 { return bounds.size }
        return CGSize(width: 1170, height: 2532)
    }
}

nonisolated struct TendiesRGBColor: Codable, Equatable {
    var red: Double = 0.02
    var green: Double = 0.02
    var blue: Double = 0.03

    var uiColor: UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: 1)
    }
}

nonisolated struct TendiesLayer: Codable, Equatable {
    var sourceID: UUID?
    var mode: TendiesContentMode = .fill
    var scale: Double = 1
    var offsetX: Double = 0
    var offsetY: Double = 0
    var rotation: Double = 0
    var brightness: Double = 0
    var blur: Double = 0

    static let empty = TendiesLayer()

    mutating func resetTransform() {
        mode = .fill
        scale = 1
        offsetX = 0
        offsetY = 0
        rotation = 0
        brightness = 0
        blur = 0
    }
}

nonisolated struct TendiesDocument: Codable, Equatable {
    var name = L("Мои обои")
    var identifier = Int.random(in: 8000...9999)
    var resolution = TendiesResolution.device
    var background = TendiesRGBColor()
    var linksScreens = true
    var lock = TendiesLayer.empty
    var home = TendiesLayer.empty

    func layer(for screen: TendiesScreen) -> TendiesLayer {
        screen == .lock ? lock : home
    }

    mutating func setLayer(_ layer: TendiesLayer, for screen: TendiesScreen) {
        if screen == .lock { lock = layer } else { home = layer }
        if linksScreens {
            if screen == .lock { home = layer } else { lock = layer }
        }
    }
}

struct TendiesImageSource: Identifiable {
    let id: UUID
    let originalData: Data
    let preview: UIImage
    let pixelSize: CGSize
}

nonisolated enum TendiesEditorError: LocalizedError {
    case emptyImage
    case unsupportedImage
    case imageTooLarge
    case missingLockImage
    case invalidArchive
    case unsafeArchive
    case archiveTooLarge
    case unsupportedWallpaper
    case exportFailed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .emptyImage: return L("Выбранное изображение пусто.")
        case .unsupportedImage: return L("Не удалось прочитать изображение. Выберите JPEG, PNG или HEIC.")
        case .imageTooLarge: return L("Изображение слишком большое. Максимум — 120 МБ и 80 мегапикселей.")
        case .missingLockImage: return L("Добавьте изображение для экрана блокировки.")
        case .invalidArchive: return L("Файл не является корректным архивом .tendies.")
        case .unsafeArchive: return L("Архив содержит небезопасные пути и не был открыт.")
        case .archiveTooLarge: return L("Пакет слишком большой. Максимальный распакованный размер — 768 МБ.")
        case .unsupportedWallpaper: return L("Редактор открывает статические обои. Анимированный пакет можно установить через обычный импорт.")
        case .exportFailed: return L("Не удалось создать пакет обоев.")
        case .cancelled: return L("Операция отменена.")
        }
    }
}

@MainActor
final class TendiesEditorModel: ObservableObject {
    @Published var document = TendiesDocument() {
        didSet { scheduleDraftSave() }
    }
    @Published var selectedScreen: TendiesScreen = .lock
    @Published private(set) var sources: [UUID: TendiesImageSource] = [:]
    @Published private(set) var undoStack: [TendiesDocument] = []
    @Published private(set) var redoStack: [TendiesDocument] = []
    @Published var isImporting = false
    @Published var isExporting = false
    @Published var exportProgress: Double = 0
    @Published var exportStatus = ""
    @Published var generatedURL: URL?
    @Published var errorMessage: String?
    @Published var notice: String?

    private let historyLimit = 40
    private var gestureSnapshot: TendiesDocument?
    private var draftSaveTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private let draftStore = TendiesDraftStore()
    private var draftGeneration: UInt64 = 0

    var currentLayer: TendiesLayer { document.layer(for: selectedScreen) }
    var currentSource: TendiesImageSource? {
        guard let id = currentLayer.sourceID else { return nil }
        return sources[id]
    }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canExport: Bool {
        guard let id = document.lock.sourceID else { return false }
        return sources[id] != nil && !isExporting && !isImporting
    }

    deinit {
        draftSaveTask?.cancel()
        exportTask?.cancel()
    }

    func preview(for screen: TendiesScreen) -> UIImage? {
        guard let id = document.layer(for: screen).sourceID else { return nil }
        return sources[id]?.preview
    }

    func sourceData(for layer: TendiesLayer) -> Data? {
        guard let id = layer.sourceID else { return nil }
        return sources[id]?.originalData
    }

    func selectImage(_ data: Data, for screen: TendiesScreen) async {
        isImporting = true
        defer { isImporting = false }
        do {
            let source = try await Task.detached(priority: .userInitiated) {
                try Self.makeImageSource(data: data)
            }.value
            recordHistory()
            sources[source.id] = source
            var layer = document.layer(for: screen)
            layer.sourceID = source.id
            layer.resetTransform()
            document.setLayer(layer, for: screen)
            generatedURL = nil
            notice = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeImage(for screen: TendiesScreen) {
        guard document.layer(for: screen).sourceID != nil else { return }
        recordHistory()
        var layer = document.layer(for: screen)
        layer.sourceID = nil
        layer.resetTransform()
        document.setLayer(layer, for: screen)
        generatedURL = nil
    }

    func openPackage(at url: URL) async {
        guard !isImporting, !isExporting else { return }
        isImporting = true
        defer { isImporting = false }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let imported = try await TendiesExporter.importPackage(at: url)
            async let lockSource = Task.detached { try Self.makeImageSource(data: imported.lockData) }.value
            async let homeSource = Task.detached { () -> TendiesImageSource? in
                guard let data = imported.homeData else { return nil }
                return try Self.makeImageSource(data: data)
            }.value
            let lock = try await lockSource
            let home = try await homeSource
            recordHistory()
            sources[lock.id] = lock
            if let home { sources[home.id] = home }
            var next = TendiesDocument()
            next.name = imported.name
            next.identifier = imported.identifier
            if let resolution = imported.resolution { next.resolution = resolution }
            next.linksScreens = home == nil
            next.lock.sourceID = lock.id
            next.home.sourceID = home?.id ?? lock.id
            document = next
            selectedScreen = .lock
            generatedURL = nil
            notice = L("Пакет открыт как статический проект.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateCurrentLayer(_ mutation: (inout TendiesLayer) -> Void) {
        var layer = currentLayer
        mutation(&layer)
        layer.scale = min(8, max(0.25, layer.scale))
        layer.offsetX = min(3, max(-3, layer.offsetX))
        layer.offsetY = min(3, max(-3, layer.offsetY))
        layer.rotation = min(180, max(-180, layer.rotation))
        layer.brightness = min(1, max(-1, layer.brightness))
        layer.blur = min(40, max(0, layer.blur))
        document.setLayer(layer, for: selectedScreen)
        generatedURL = nil
    }

    func beginGesture() {
        if gestureSnapshot == nil { gestureSnapshot = document }
    }

    func endGesture() {
        guard let snapshot = gestureSnapshot else { return }
        gestureSnapshot = nil
        guard snapshot != document else { return }
        undoStack.append(snapshot)
        if undoStack.count > historyLimit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func performChange(_ mutation: (inout TendiesDocument) -> Void) {
        recordHistory()
        mutation(&document)
        generatedURL = nil
    }

    func resetCurrentLayer() {
        performChange { document in
            var layer = document.layer(for: selectedScreen)
            layer.resetTransform()
            document.setLayer(layer, for: selectedScreen)
        }
    }

    func copyLockToHome() {
        performChange { document in
            document.linksScreens = false
            document.home = document.lock
        }
        selectedScreen = .home
        notice = L("Изображение и настройки скопированы на домашний экран.")
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(document)
        document = previous
        generatedURL = nil
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(document)
        document = next
        generatedURL = nil
    }

    func newDocument() {
        recordHistory()
        document = TendiesDocument()
        generatedURL = nil
        notice = L("Создан новый проект. Предыдущий доступен через кнопку отмены.")
    }

    private func recordHistory() {
        undoStack.append(document)
        if undoStack.count > historyLimit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func export() {
        guard !isExporting, !isImporting else { return }
        guard let lockData = sourceData(for: document.lock) else {
            errorMessage = TendiesEditorError.missingLockImage.localizedDescription
            return
        }
        let originalHomeData = sourceData(for: document.home)
        let homeData = originalHomeData ?? lockData
        var snapshot = document
        if originalHomeData == nil { snapshot.home = document.lock }
        isExporting = true
        exportProgress = 0.01
        exportStatus = L("Подготовка изображений…")
        errorMessage = nil
        notice = nil
        generatedURL = nil

        exportTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let url = try await TendiesExporter.export(
                    document: snapshot,
                    lockData: lockData,
                    homeData: homeData
                ) { progress, status in
                    Task { @MainActor [weak self] in
                        guard let self, self.isExporting else { return }
                        self.exportProgress = progress
                        self.exportStatus = status
                    }
                }
                await self?.finishExport(url)
            } catch {
                await self?.failExport(error)
            }
        }
    }

    private func finishExport(_ url: URL) {
        exportTask = nil
        isExporting = false
        generatedURL = url
        exportProgress = 1
        exportStatus = L("Готово")
        notice = L("Файл сохранён в разделе «Мои данные».")
        globallogger.log("[Обои] Создан пакет: \(url.lastPathComponent)")
    }

    private func failExport(_ error: Error) {
        exportTask = nil
        isExporting = false
        guard !Task.isCancelled else {
            exportProgress = 0
            exportStatus = ""
            return
        }
        errorMessage = error.localizedDescription
        exportStatus = L("Ошибка экспорта")
        globallogger.log("[Обои: ошибка экспорта] \(Logger.russianDescription(of: error))")
    }

    func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        isExporting = false
        exportProgress = 0
        exportStatus = ""
        notice = L("Экспорт отменён.")
    }



    private func nextDraftGeneration() -> UInt64 {
        draftGeneration &+= 1
        return draftGeneration
    }

    private func scheduleDraftSave() {
        draftSaveTask?.cancel()
        let generation = nextDraftGeneration()
        let snapshot = document
        let lockData = sourceData(for: snapshot.lock)
        let homeData = sourceData(for: snapshot.home)
        let store = draftStore
        draftSaveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            await store.save(
                snapshot: snapshot,
                lockData: lockData,
                homeData: homeData,
                generation: generation
            )
        }
    }

    func restoreDraft() async {
        guard let result = await draftStore.load() else { return }
        guard document.lock.sourceID == nil, document.home.sourceID == nil,
              sources.isEmpty, undoStack.isEmpty else { return }
        sources = result.1
        document = result.0
    }

    func saveDraftNow() {
        draftSaveTask?.cancel()
        draftSaveTask = nil
        let generation = nextDraftGeneration()
        let snapshot = document
        let lockData = sourceData(for: snapshot.lock)
        let homeData = sourceData(for: snapshot.home)
        let store = draftStore
        Task.detached(priority: .utility) {
            await store.save(
                snapshot: snapshot,
                lockData: lockData,
                homeData: homeData,
                generation: generation
            )
        }
    }

    fileprivate nonisolated static func makeImageSource(data: Data) throws -> TendiesImageSource {
        guard !data.isEmpty else { throw TendiesEditorError.emptyImage }
        guard data.count <= 120 * 1024 * 1024 else { throw TendiesEditorError.imageTooLarge }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue > 0, height.intValue > 0 else {
            throw TendiesEditorError.unsupportedImage
        }
        guard width.doubleValue * height.doubleValue <= 80_000_000 else {
            throw TendiesEditorError.imageTooLarge
        }
        let maxDimension = max(width.doubleValue, height.doubleValue)
        let previewMax = min(1400.0, maxDimension)
        let previewOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(previewMax)
        ]
        guard let previewCG = CGImageSourceCreateThumbnailAtIndex(source, 0, previewOptions as CFDictionary) else {
            throw TendiesEditorError.unsupportedImage
        }
        return TendiesImageSource(
            id: UUID(),
            originalData: data,
            preview: UIImage(cgImage: previewCG),
            pixelSize: CGSize(width: width.doubleValue, height: height.doubleValue)
        )
    }
}

private actor TendiesDraftStore {
    private var newestGeneration: UInt64 = 0

    private var directory: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/SwissKnife/TendiesEditor/Draft", isDirectory: true)
    }

    func save(snapshot: TendiesDocument, lockData: Data?, homeData: Data?, generation: UInt64) {
        guard generation > newestGeneration else { return }
        newestGeneration = generation
        let fm = FileManager.default
        let directory = self.directory
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            var validNames = Set(["project.json"])
            for (layer, data) in [(snapshot.lock, lockData), (snapshot.home, homeData)] {
                guard let id = layer.sourceID, let data else { continue }
                let name = "\(id.uuidString).image"
                validNames.insert(name)
                let url = directory.appendingPathComponent(name)
                if !fm.fileExists(atPath: url.path) { try data.write(to: url, options: .atomic) }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(snapshot).write(
                to: directory.appendingPathComponent("project.json"),
                options: .atomic
            )
            for url in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                if !validNames.contains(url.lastPathComponent) { try? fm.removeItem(at: url) }
            }
        } catch {
            DispatchQueue.main.async {
                globallogger.log("[Обои] Не удалось сохранить черновик: \(Logger.russianDescription(of: error))")
            }
        }
    }

    func load() -> (TendiesDocument, [UUID: TendiesImageSource])? {
        let directory = self.directory
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("project.json")),
              let document = try? JSONDecoder().decode(TendiesDocument.self, from: data) else { return nil }
        var sources: [UUID: TendiesImageSource] = [:]
        for layer in [document.lock, document.home] {
            guard let id = layer.sourceID, sources[id] == nil,
                  let imageData = try? Data(contentsOf: directory.appendingPathComponent("\(id.uuidString).image")),
                  let source = try? TendiesEditorModel.makeImageSource(data: imageData) else { continue }
            sources[id] = source
        }
        return (document, sources)
    }
}
