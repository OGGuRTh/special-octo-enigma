import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension PasscodeView {
    func hasContentInTop10Pixels(data: Data) -> Bool {
        guard let uiImg = UIImage(data: data), let cg = uiImg.cgImage else { return false }
        let width = cg.width, height = cg.height, centerX = width / 2
        let scaled250 = Int(250.0 * (Double(width) / dynamicCanvasSize.width))
        let leftBoundary = max(0, centerX - scaled250), rightBoundary = min(width, centerX + scaled250), edgeH = min(10, height)
        let rects = [CGRect(x: 0, y: 0, width: leftBoundary, height: edgeH), CGRect(x: rightBoundary, y: 0, width: width - rightBoundary, height: edgeH), CGRect(x: 0, y: height - edgeH, width: leftBoundary, height: edgeH), CGRect(x: rightBoundary, y: height - edgeH, width: width - rightBoundary, height: edgeH)]
        return rects.contains { cgImageHasVisiblePixels(cg, rect: $0) }
    }

    func cgImageHasVisiblePixels(_ cgImage: CGImage, rect: CGRect) -> Bool {
        let intRect = rect.integral, colorSpace = cgImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard intRect.width > 0, intRect.height > 0, let context = CGContext(data: nil, width: Int(intRect.width), height: Int(intRect.height), bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.setBlendMode(.copy); context.draw(cgImage, in: CGRect(x: -intRect.minX, y: -intRect.minY, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
        guard let data = context.data else { return false }
        let ptr = data.bindMemory(to: UInt8.self, capacity: Int(intRect.width * intRect.height * 4))
        return (0..<Int(intRect.width * intRect.height)).contains { ptr[$0 * 4 + 3] > 10 }
    }

    func resolveActiveKeysForApply() async -> [String: Data] {
        renderingTask?.cancel()
        let state = await MainActor.run {
            (
                isCircles: calibration.makeCirclesEnabled,
                hasCircleContent: calibration.isUnifiedCirclesMode
                    ? calibration.unifiedCircleImage != nil
                    : calibration.circleLayers.values.contains { $0.image != nil },
                layers: calibration.layers,
                activeId: calibration.activeLayerId,
                zoom: calibration.zoomScale,
                sx: calibration.stretchX,
                sy: calibration.stretchY,
                ox: calibration.offsetX,
                oy: calibration.offsetY,
                rot: calibration.rotationAngle,
                opac: calibration.opacity,
                isCustom: calibration.isCustomPhotoLoaded && !calibration.isNarrowZeroMode,
                canvas: dynamicCanvasSize,
                prevCanvas: previewCanvasSize,
                existingKeys: selectedKeys
            )
        }

        if state.isCircles {
            let renderedCircleKeys = await renderCurrentCirclesSnapshot()
            if !renderedCircleKeys.isEmpty {
                let decoded = Self.decodeImagesMap(from: renderedCircleKeys)
                await MainActor.run {
                    self.selectedKeys = renderedCircleKeys
                    self.cachedKeyImages = decoded
                }
                return renderedCircleKeys
            }
            return state.hasCircleContent ? [:] : state.existingKeys
        }

        if !state.layers.isEmpty {
            let rendered = Self.renderCompositeImage(
                layersToRender: state.layers,
                activeId: state.activeId,
                activeZoom: state.zoom,
                activeSX: state.sx,
                activeSY: state.sy,
                activeOX: state.ox,
                activeOY: state.oy,
                activeRot: state.rot,
                activeOpac: state.opac,
                canvas: state.canvas,
                prevCanvas: state.prevCanvas,
                checkCancellation: false
            )
            let sliced = self.sliceKeys(from: rendered, isCustom: state.isCustom)
            if !sliced.isEmpty {
                let decoded = Self.decodeImagesMap(from: sliced)
                await MainActor.run {
                    self.calibration.rawOriginalImage = rendered; self.calibration.lastProcessed = rendered
                    self.selectedKeys = sliced; self.cachedKeyImages = decoded
                }
                return sliced
            }
        }

        return state.layers.isEmpty ? state.existingKeys : [:]
    }

    @discardableResult
    func buildDialerThemeFile() async throws -> URL {
        await MainActor.run { self.generatedPassthmURL = nil }
        let fileManager = FileManager.default
        let operationID = UUID().uuidString
        let workspaceURL = fileManager.temporaryDirectory.appendingPathComponent("CustomDialerTheme-\(operationID)", isDirectory: true)
        let telephonyURL = workspaceURL.appendingPathComponent("Theme/TelephonyUI-10", isDirectory: true)
        let archiveURL = fileManager.temporaryDirectory.appendingPathComponent("CustomDialerTheme-\(operationID).dialthm")
        defer { try? fileManager.removeItem(at: workspaceURL) }
        try fileManager.createDirectory(at: telephonyURL, withIntermediateDirectories: true)

        let exportKeys = await resolveActiveKeysForApply()
        let regionCode = await MainActor.run { self.selectedDialerRegion }
        let missing = DialerKey.allCases.filter { exportKeys[$0.label]?.isEmpty != false }.map(\.label)
        guard missing.isEmpty else {
            throw NSError(domain: "DialerThemeError", code: 400, userInfo: [NSLocalizedDescriptionKey: L("Нет изображений клавиш: %@.", missing.joined(separator: ", "))])
        }

        for key in DialerKey.allCases {
            guard let data = exportKeys[key.label] else { continue }
            for fileName in key.generatedFileNames(regionCode: regionCode) {
                try data.write(to: telephonyURL.appendingPathComponent(fileName), options: [.atomic, .completeFileProtectionUnlessOpen])
            }
        }

        guard ZipArchiveHelper.createZipFile(at: archiveURL, fromDirectory: workspaceURL.appendingPathComponent("Theme")),
              let archiveData = try? Data(contentsOf: archiveURL), !archiveData.isEmpty else {
            throw NSError(domain: "DialerThemeError", code: 500, userInfo: [NSLocalizedDescriptionKey: L("Не удалось упаковать архив темы звонилки (.dialthm).")])
        }
        await MainActor.run { self.generatedPassthmURL = archiveURL; self.statusMessage = "" }
        return archiveURL
    }

    @discardableResult
    func buildPassthmFile() async throws -> URL {
        await MainActor.run { self.generatedPassthmURL = nil }
        let fileManager = FileManager.default
        let operationID = UUID().uuidString
        let workspaceURL = fileManager.temporaryDirectory.appendingPathComponent("CustomPasscodeTheme-\(operationID)", isDirectory: true)
        let bundleURL = workspaceURL.appendingPathComponent("Theme", isDirectory: true)
        let archiveURL = fileManager.temporaryDirectory.appendingPathComponent("CustomPasscodeTheme-\(operationID).passthm")
        defer { try? fileManager.removeItem(at: workspaceURL) }
        try fileManager.createDirectory(at: bundleURL, withIntermediateDirectories: true)

        let exportKeys = await resolveActiveKeysForApply()
        guard !exportKeys.isEmpty else {
            throw NSError(domain: "PasscodeThemeError", code: 400, userInfo: [NSLocalizedDescriptionKey: L("Нет обработанного изображения для экспорта. Настройте превью.")])
        }

        let lang = selectedLanguage, boldSuffixes = includeBoldFonts ? ["-bold"] : [""]
        let items = exportKeys.sorted { (Int($0.key) ?? 99) < (Int($1.key) ?? 99) }
        let telDirs = PasscodeCombinedConstants.isAirliftMode ? ["TelephonyUI-10"] : PasscodeCombinedConstants.telephonyDirs

        for telDir in telDirs {
            let telephonyURL = bundleURL.appendingPathComponent(telDir, isDirectory: true)
            try fileManager.createDirectory(at: telephonyURL, withIntermediateDirectories: true)
            for (keyID, data) in items {
                guard !data.isEmpty else {
                    throw NSError(domain: "PasscodeThemeError", code: 401, userInfo: [NSLocalizedDescriptionKey: L("Изображение клавиши %@ пусто.", keyID)])
                }
                let stdSubtext = KeypadLayout.subtexts[keyID] ?? ""
                for bld in boldSuffixes {
                    let fileNames: [String]
                    if keyID == "0" {
                        fileNames = ["\(lang)-0---white\(bld).png", "\(lang)-0-+--white\(bld).png"]
                    } else if keyID == "1" {
                        fileNames = ["\(lang)-1---white\(bld).png"]
                    } else {
                        fileNames = ["\(lang)-\(keyID)-\(stdSubtext)--white\(bld).png"]
                    }
                    for fileName in fileNames {
                        try data.write(to: telephonyURL.appendingPathComponent(fileName), options: [.atomic, .completeFileProtectionUnlessOpen])
                    }
                }
            }
            try Data().write(to: telephonyURL.appendingPathComponent("_big"), options: .atomic)
        }

        guard ZipArchiveHelper.createZipFile(at: archiveURL, fromDirectory: bundleURL),
              let archiveData = try? Data(contentsOf: archiveURL), !archiveData.isEmpty else {
            throw NSError(domain: "PasscodeThemeError", code: 500, userInfo: [NSLocalizedDescriptionKey: L("Не удалось упаковать архив темы (.passthm).")])
        }
        await MainActor.run { self.generatedPassthmURL = archiveURL; self.statusMessage = "" }
        return archiveURL
    }

    func assembleImportedCanvas(extracted: [String: Data], zeroImage: UIImage?, canvas: CGSize, forceWideZero: Bool) -> UIImage {
        let w = canvas.width / 3.0, h = canvas.height / 4.0, zeroSplitY = h * 3.0
        let format = UIGraphicsImageRendererFormat(); format.scale = zeroImage?.scale ?? 1.0; format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { rendererCtx in
            rendererCtx.cgContext.clip(to: CGRect(origin: .zero, size: canvas)); UIColor.clear.setFill(); ctxFill(rendererCtx.cgContext, size: canvas)
            for idx in 0..<9 {
                let k = "\(idx + 1)", r = idx / 3, c = idx % 3, cellRect = CGRect(x: CGFloat(c) * w, y: CGFloat(r) * h, width: w, height: h)
                if let d = extracted[k], let img = UIImage(data: d) { img.draw(in: cellRect) }
                else if let zImg = zeroImage, let zCut = cgImageForStandardKey(from: zImg, index: idx, keyWidth: w, keyHeight: h) { zCut.draw(in: cellRect) }
            }
            if let zImg = zeroImage {
                let zSize = zImg.size, isActuallyWide = forceWideZero || (zSize.width > zSize.height * 1.5) || (zSize.width >= canvas.width * 0.8)
                let zeroRect = isActuallyWide ? CGRect(x: 0, y: zeroSplitY, width: canvas.width, height: canvas.height - zeroSplitY) : CGRect(x: w, y: zeroSplitY, width: w, height: h)
                zImg.draw(in: zeroRect)
            }
        }
    }

    func ctxFill(_ cg: CGContext, size: CGSize) {
        cg.fill(CGRect(origin: .zero, size: size))
    }

    func importFile(url: URL, forceWideZero: Bool = false) {
        processing = true; statusMessage = L("Импорт темы...")
        Task {
            let accessing = url.startAccessingSecurityScopedResource(); defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let archive = try ZipArchive(data: try Data(contentsOf: url))
                var extracted: [String: Data] = [:], zeroData: Data? = nil
                for entry in archive.entries where !entry.isDirectory {
                    let pathLower = entry.path.lowercased(), ext = URL(fileURLWithPath: entry.path).pathExtension.lowercased()
                    guard ["png", "jpg", "jpeg"].contains(ext) else { continue }
                    if isDialerEditor {
                        if let key = DialerKey.key(forFileName: entry.path), extracted[key.label] == nil,
                           let data = try? archive.extract(entry) {
                            extracted[key.label] = data
                        }
                    } else {
                        for i in 0...9 {
                            let patterns = ["-\(i)-", "_\(i)_", "en-\(i)", "/\(i).png", "\(i).png"]
                            if patterns.contains(where: { pathLower.contains($0) }), let d = try? archive.extract(entry) {
                                extracted["\(i)"] = d; if i == 0 { zeroData = d }
                            }
                        }
                    }
                }
                if isDialerEditor { zeroData = extracted["0"] }
                guard !extracted.isEmpty else {
                    throw NSError(domain: "PasscodeThemeError", code: 402, userInfo: [NSLocalizedDescriptionKey: L(isDialerEditor ? "В архиве нет поддерживаемых изображений клавиш звонилки." : "В архиве нет поддерживаемых изображений клавиш код-пароля.")])
                }
                let canvas = await MainActor.run { previewCanvasSize }
                let isWideZeroTheme = !isDialerEditor && (forceWideZero || (zeroData != nil && self.hasContentInTop10Pixels(data: zeroData!)))
                let zImg = (zeroData ?? extracted["0"]).flatMap { UIImage(data: $0) }
                let assembled: UIImage? = (isWideZeroTheme && (zImg != nil || forceWideZero)) ? self.assembleImportedCanvas(extracted: extracted, zeroImage: zImg, canvas: canvas, forceWideZero: forceWideZero) : nil
                let decodedMap = Self.decodeImagesMap(from: extracted)
                guard !decodedMap.isEmpty else {
                    throw NSError(domain: "PasscodeThemeError", code: 403, userInfo: [NSLocalizedDescriptionKey: L(isDialerEditor ? "В архиве нет поддерживаемых изображений клавиш звонилки." : "В архиве нет поддерживаемых изображений клавиш код-пароля.")])
                }

                await MainActor.run {
                    withAnimation(PasscodeFluidSpring.smooth) {
                        self.undoStack.removeAll(); self.redoStack.removeAll(); self.isImportedPassthmMode = (assembled == nil || forceWideZero)
                        let currentZoom: CGFloat = forceWideZero ? 1.5 : 1.0
                        if let assembled {
                            let newLayer = CanvasLayer(image: assembled, uncroppedImage: assembled)
                            self.calibration.layers = [newLayer]; self.calibration.activeLayerId = newLayer.id
                            self.calibration.isCustomPhotoLoaded = true; self.calibration.isNarrowZeroMode = false
                            self.calibration.lastProcessed = assembled; self.calibration.makeCirclesEnabled = false
                            self.calibration.zoomScale = currentZoom; self.calibration.reset()
                        } else {
                            self.calibration.layers.removeAll(); self.calibration.activeLayerId = nil
                            self.calibration.rawOriginalImage = nil; self.calibration.lastProcessed = nil
                            self.calibration.isCustomPhotoLoaded = false; self.calibration.isNarrowZeroMode = true
                            self.calibration.makeCirclesEnabled = true; self.calibration.isUnifiedCirclesMode = false
                            self.calibration.zoomScale = currentZoom
                            var initialLayers: [String: CircleCanvasLayer] = [:]
                            for key in self.allCircleKeyIDs {
                                var circleLayer = CircleCanvasLayer(keyID: key)
                                if let img = decodedMap[key] { circleLayer.image = img; circleLayer.uncroppedImage = img; circleLayer.zoomScale = currentZoom; circleLayer.stretchX = 1.0; circleLayer.stretchY = 1.0 }
                                initialLayers[key] = circleLayer
                            }
                            self.calibration.circleOrder = self.allCircleKeyIDs; self.calibration.circleLayers = initialLayers
                            self.calibration.activeCircleKey = self.allCircleKeyIDs.first; self.calibration.syncToActiveCircleLayer()
                            self.editAllLayers = true
                        }
                        self.isPhotoFromGallery = false; self.selectedKeys = extracted; self.cachedKeyImages = decodedMap
                        self.generatedPassthmURL = nil; self.processing = false; self.statusMessage = ""
                    }
                    if self.calibration.makeCirclesEnabled { self.updateCirclePreview() } else if !self.calibration.layers.isEmpty { self.updatePreview() }
                }
            } catch { await MainActor.run { self.processing = false; self.statusMessage = L("Ошибка импорта: %@", error.localizedDescription) } }
        }
    }

    func cgImageForStandardKey(from image: UIImage, index: Int, keyWidth: CGFloat, keyHeight: CGFloat) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let cellRect = CGRect(x: CGFloat(index % 3) * keyWidth, y: CGFloat(index / 3) * keyHeight, width: keyWidth, height: keyHeight).integral
        return cg.cropping(to: cellRect).map { UIImage(cgImage: $0, scale: 1.0, orientation: image.imageOrientation) }
    }

    func renderCombinedImageFromCircles() -> UIImage {
        let canvas = dynamicCanvasSize, w = canvas.width / 3.0, h = canvas.height / 4.0
        let renderedKeys = Self.renderCircleKeys(
            canvas: canvas,
            prevCanvas: previewCanvasSize,
            scaleAdj: scaleAdjustmentFactor,
            isUnified: calibration.isUnifiedCirclesMode,
            unifiedImg: calibration.unifiedCircleImage,
            unifiedCropRem: calibration.unifiedCropRemoved,
            circleLayers: calibration.circleLayers,
            activeKey: calibration.activeCircleKey,
            activeZoom: calibration.zoomScale,
            activeStretchX: calibration.stretchX,
            activeStretchY: calibration.stretchY,
            activeOffsetX: calibration.offsetX,
            activeOffsetY: calibration.offsetY,
            activeRotation: calibration.rotationAngle,
            activeOpacity: calibration.opacity,
            checkCancellation: false
        )
        let renderedImages = Self.decodeImagesMap(from: renderedKeys)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1.0; format.opaque = false

        return UIGraphicsImageRenderer(size: canvas, format: format).image { rendererCtx in
            let cg = rendererCtx.cgContext; cg.clear(CGRect(origin: .zero, size: canvas))
            for keyID in allCircleKeyIDs {
                guard let cellImage = renderedImages[keyID] else { continue }
                let position = gridPosition(for: keyID)
                let cellRect = CGRect(x: CGFloat(position.column) * w, y: CGFloat(position.row) * h, width: w, height: h)
                cellImage.draw(in: cellRect)
            }
        }
    }

    func finishAirliftApply() async {

        await MainActor.run {
            self.finishApply(successTitle: L("Тема успешно применена!"), written: 1, failed: 0, firstError: nil)
        }
    }

    nonisolated func collectTargetPaths(in baseDir: String, lang: String, boldSuffixes: [String]) -> [String: [String]] {
        let fm = FileManager.default
        var targets: [String: [String]] = [:]

        if let enumerator = fm.enumerator(atPath: baseDir) {
            for case let file as String in enumerator {
                let lower = file.lowercased()
                if lower.hasSuffix(".png") {
                    for i in 0...9 where lower.contains("other-2-\(i)--dark") || lower.contains("-\(i)-") || lower.contains("_\(i)_") || lower.contains("_\(i)@") {
                        let existingFilePath = "\(baseDir)/\(file)"
                        if !(targets["\(i)"] ?? []).contains(existingFilePath) {
                            targets["\(i)", default: []].append(existingFilePath)
                        }
                    }
                }
            }
        }

        for i in 0...9 {
            let keyStr = "\(i)"
            let stdSubtext = KeypadLayout.subtexts[keyStr] ?? ""
            for bld in boldSuffixes {
                let relNames: [String] = (keyStr == "0")
                    ? ["\(lang)-0---white\(bld).png", "\(lang)-0-+--white\(bld).png"]
                    : ((keyStr == "1") ? ["\(lang)-1---white\(bld).png"] : ["\(lang)-\(keyStr)-\(stdSubtext)--white\(bld).png"])
                for name in relNames {
                    let fullTarget = "\(baseDir)/\(name)"
                    if !(targets[keyStr] ?? []).contains(fullTarget) {
                        targets[keyStr, default: []].append(fullTarget)
                    }
                }
            }
        }
        return targets
    }

    func finishApply(successTitle: String, written: Int, failed: Int, firstError: String?) {
        processing = false
        pMgr.isApplying = false
        pMgr.progress = 0.0

        guard written > 0, failed == 0 else {
            let detail = firstError ?? L("Не удалось записать конфигурацию в систему.")
            statusMessage = L("Ошибка: %@", detail)
            return
        }

        statusMessage = ""
        instrTitle = successTitle
        showInstr = true
    }

    func finishRestore(error: Error? = nil, successTitle: String? = nil) {
        processing = false
        pMgr.isApplying = false
        pMgr.progress = 0.0
        pMgr.message = ""
        if let error {
            statusMessage = L("Ошибка сброса: %@", error.localizedDescription)
            return
        }
        performResetSelection()
        statusMessage = ""
        instrTitle = successTitle ?? L("Оригиналы восстановлены!")
        showInstr = true
    }

    func restoreUsingBackups() async {
        let result = await Task.detached { () -> Result<Int, Error> in
            let fm = FileManager.default
            let canonicalRoot = "/var/mobile/Library/Caches"

            func isMissingBackups(_ error: Error) -> Bool {
                let nsError = error as NSError
                return nsError.domain == "PasscodeThemeError" && nsError.code == 413
            }

            let perform: (String, String, Bool) throws -> Int = { canonicalRoot, accessibleRoot, usesOpenedAccess in
                let resolved = self.resolveExistingCacheDirectories(fileManager: fm, cachesRoot: accessibleRoot, createIfMissing: false)
                guard resolved.anyExisted else {
                    throw NSError(domain: "PasscodeThemeError", code: 414, userInfo: [NSLocalizedDescriptionKey: L("Кэш TelephonyUI пуст или не найден")])
                }

                var restoredCount = 0
                var firstError: Error?
                for accessibleCachePath in resolved.paths {
                    let cacheName = URL(fileURLWithPath: accessibleCachePath).lastPathComponent
                    let canonicalCachePath = "\(canonicalRoot)/\(cacheName)"
                    do {
                        restoredCount += try PasscodeThemeManager.restoreAll(
                            basePath: canonicalCachePath,
                            accessPath: usesOpenedAccess ? accessibleCachePath : nil
                        )
                    } catch {


                        if isMissingBackups(error) { continue }
                        if firstError == nil { firstError = error }
                        let message = error.localizedDescription
                        DispatchQueue.main.async {
                            globallogger.log("[Код-пароль: ошибка восстановления] \(canonicalCachePath): \(message)")
                        }
                    }
                }
                if let firstError { throw firstError }
                guard restoredCount > 0 else {
                    throw NSError(domain: "PasscodeThemeError", code: 413, userInfo: [NSLocalizedDescriptionKey: L("Резервные копии оригиналов не найдены.")])
                }
                return restoredCount
            }

            do {
                let restored: Int
                if PasscodeCombinedConstants.isEscapeMode {
                    restored = try PasscodeThemeManager.withEscapeAccess(targetPath: canonicalRoot) { accessibleRoot in
                        try perform(canonicalRoot, accessibleRoot, true)
                    }
                } else if PasscodeCombinedConstants.isWorseQueryMode {
                    restored = try PosterManager.withWorseQueryAccess(path: canonicalRoot, createDir: false) {
                        try perform(canonicalRoot, canonicalRoot, true)
                    }
                } else if PasscodeCombinedConstants.isHotd0gMode {
                    restored = try Hotd0gEngine.withAccess(path: canonicalRoot, requireWritable: true) { accessibleRoot in
                        try perform(canonicalRoot, accessibleRoot, true)
                    }
                } else if PasscodeCombinedConstants.isKFDMode {
                    restored = try KFDEngine.withAccess(path: canonicalRoot, requireWritable: true) { accessibleRoot in
                        try perform(canonicalRoot, accessibleRoot, true)
                    }
                } else {
                    restored = try perform(canonicalRoot, canonicalRoot, false)
                }
                return .success(restored)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let restored):
            await MainActor.run {
                globallogger.log("[Код-пароль] Восстановлено оригинальных файлов: \(restored).")
                self.finishRestore()
            }
        case .failure(let error):
            await MainActor.run { self.finishRestore(error: error) }
        }
    }

    func compilePassthm() {
        guard !processing, !pMgr.isApplying else { return }
        processing = true
        statusMessage = ""
        _Concurrency.Task {
            do {
                if isDialerEditor {
                    _ = try await buildDialerThemeFile()
                } else {
                    _ = try await buildPassthmFile()
                }
            } catch {
                await MainActor.run { self.statusMessage = L("Ошибка компиляции: %@", error.localizedDescription) }
            }
            await MainActor.run { self.processing = false }
        }
    }

    func applyDialerTheme() async {
        await MainActor.run {
            self.processing = true
            self.statusMessage = L("Подготовка клавиш звонилки...")
            pMgr.isApplying = true
            pMgr.progress = 0.0
            pMgr.message = ""
        }

        let activeKeys = await resolveActiveKeysForApply()
        let missing = DialerKey.allCases.filter { activeKeys[$0.label]?.isEmpty != false }.map(\.label)
        guard missing.isEmpty else {
            await MainActor.run {
                self.finishApply(successTitle: "", written: 0, failed: 1, firstError: L("Нет изображений клавиш: %@.", missing.joined(separator: ", ")))
            }
            return
        }
        let regionCode = await MainActor.run { self.selectedDialerRegion }

        do {
            try await DialerEngine.apply(renderedKeys: activeKeys, regionCode: regionCode) { completed, total in
                DispatchQueue.main.async {
                    let fraction = Double(completed) / Double(max(1, total))
                    pMgr.progress = 0.05 + 0.90 * fraction
                    self.statusMessage = PasscodeCombinedConstants.isBookRestoreMode
                        ? "BookRestore · \(Int((pMgr.progress * 100).rounded()))%"
                        : (PasscodeCombinedConstants.isSparseRestoreMode
                            ? "SparseRestore: \(Int((pMgr.progress * 100).rounded()))%"
                            : "\(PasscodeCombinedConstants.currentEngine): \(completed)/\(total)")
                }
            }
            await MainActor.run {
                let title = PasscodeCombinedConstants.isBookRestoreMode
                    ? L("BookRestore подтвердил запись клавиш. Выполните Respring и проверьте результат.")
                    : (PasscodeCombinedConstants.isSparseRestoreMode
                        ? L("Файлы переданы через SparseRestore. Выполните Respring и проверьте результат.")
                        : L("Клавиши звонилки применены!"))
                self.finishApply(successTitle: title, written: 1, failed: 0, firstError: nil)
            }
        } catch {
            await MainActor.run {
                self.finishApply(successTitle: "", written: 0, failed: 1, firstError: error.localizedDescription)
                globallogger.log("[Звонилка] Ошибка применения: \(Logger.russianDescription(of: error))")
            }
        }
    }

    private func makeSparseRestoreProgressReporter() async -> SparseRestoreProgressReporter {
        await MainActor.run {
            SparseRestoreProgressReporter { value, percent in
                pMgr.progress = value
                self.statusMessage = "SparseRestore: \(percent)%"
                globallogger.log("[SparseRestore] Передача: \(percent)%")
            }
        }
    }

    func applySparseRestore() async {
        await MainActor.run {
            self.processing = true
            self.statusMessage = L("Подготовка файлов для SparseRestore...")
            pMgr.isApplying = true
            pMgr.progress = 0.02
            pMgr.message = ""
        }

        let activeKeys = await resolveActiveKeysForApply()
        let missing = (0...9).map(String.init).filter { activeKeys[$0]?.isEmpty != false }
        guard missing.isEmpty else {
            await MainActor.run {
                self.finishApply(successTitle: "", written: 0, failed: 1, firstError: L("Нет изображений клавиш: %@.", missing.joined(separator: ", ")))
            }
            return
        }
        let language = await MainActor.run { self.selectedLanguage }
        let includeBold = await MainActor.run { self.includeBoldFonts }
        let files = SparseRestorePasscode.files(renderedKeys: activeKeys, language: language, includeBold: includeBold)
        guard !files.isEmpty else {
            await MainActor.run {
                self.finishApply(successTitle: "", written: 0, failed: 1, firstError: L("Нет данных для применения"))
            }
            return
        }

        await MainActor.run { pMgr.progress = 0.10 }
        let reporter = await makeSparseRestoreProgressReporter()
        do {
            try await SparseRestoreEngine.restore(files: files, allowedTargetPaths: Set(files.map(\.targetPath))) { fraction in
                DispatchQueue.main.async { reporter.update(transportFraction: fraction) }
            }
            await MainActor.run {
                reporter.update(transportFraction: 1.0)
                self.finishApply(
                    successTitle: L("Файлы переданы через SparseRestore. Выполните Respring и проверьте результат."),
                    written: files.count,
                    failed: 0,
                    firstError: nil
                )
            }
        } catch {
            await MainActor.run {
                self.finishApply(successTitle: "", written: 0, failed: 1, firstError: error.localizedDescription)
                globallogger.log("[SparseRestore: ошибка] \(Logger.russianDescription(of: error))")
            }
        }
    }

    func restoreSparseRestorePasscode() async {
        let language = await MainActor.run { self.selectedLanguage }
        let files = SparseRestorePasscode.savedOriginalFiles(language: language)
        guard !files.isEmpty else {
            await MainActor.run { self.finishRestore(error: SparseRestorePasscode.missingOriginalsError()) }
            return
        }
        let reporter = await makeSparseRestoreProgressReporter()
        do {
            try await SparseRestoreEngine.restore(files: files, allowedTargetPaths: Set(files.map(\.targetPath))) { fraction in
                DispatchQueue.main.async { reporter.update(transportFraction: fraction) }
            }
            await MainActor.run {
                reporter.update(transportFraction: 1.0)
                globallogger.log("[SparseRestore] Отправлено сохранённых оригиналов: \(files.count).")
                self.finishRestore(successTitle: L("Сохранённые оригиналы отправлены. Выполните Respring и проверьте результат."))
            }
        } catch {
            await MainActor.run { self.finishRestore(error: error) }
        }
    }

    func applyTheme() {
        guard !processing, !pMgr.isApplying else { return }
        let engine = ExploitEngine.selected
        let feature: ExploitFeature = isDialerEditor ? .dialer : .passcode
        guard engine.supports(feature, sandboxReady: mgr.sbxready) else {
            processing = false
            pMgr.isApplying = false
            statusMessage = L("Движок %@ не поддерживает эту модификацию. Системные файлы не изменены.", engine.rawValue)
            return
        }
        if isDialerEditor {
            processing = true
            statusMessage = L("Подготовка клавиш звонилки...")
            pMgr.isApplying = true
            pMgr.progress = 0.0
            pMgr.message = ""
            _Concurrency.Task { await self.applyDialerTheme() }
            return
        }
        if PasscodeCombinedConstants.isBookRestoreMode {
            _Concurrency.Task { await self.applyBookRestore() }
            return
        }
        if PasscodeCombinedConstants.isSparseRestoreMode {
            _Concurrency.Task { await self.applySparseRestore() }
            return
        }
        if PasscodeCombinedConstants.isAirliftMode {
            processing = true; statusMessage = ""
            _Concurrency.Task {
                await MainActor.run { pMgr.isApplying = true; pMgr.progress = 0.0; pMgr.message = "" }
                do {
                    let archiveURL = try await self.buildPassthmFile()
                    await MainActor.run { pMgr.progress = 0.3 }
                    try await PasscodeThemeManager.shared.applyViaAirlift(passthmURL: archiveURL)
                    await self.finishAirliftApply()
                } catch {
                    await MainActor.run { self.processing = false; pMgr.isApplying = false; pMgr.progress = 0.0; self.statusMessage = "Ошибка Airlift: \(error.localizedDescription)" }
                }
            }
            return
        }

        if PasscodeCombinedConstants.isEscapeMode || PasscodeCombinedConstants.isWorseQueryMode || PasscodeCombinedConstants.isHotd0gMode || PasscodeCombinedConstants.isKFDMode {
            processing = true; statusMessage = ""
            _Concurrency.Task {
                await self.applySandboxExploit()
            }
            return
        }

        if PasscodeCombinedConstants.isMDCMode {
            processing = true; statusMessage = ""
            _Concurrency.Task {
                await self.applyMDCExploit()
            }
            return
        }

        if PasscodeCombinedConstants.isJailbreakOrRootMode {
            processing = true; statusMessage = ""
            _Concurrency.Task {
                await self.applyJailbreakRootMode()
            }
            return
        }

        guard mgr.sbxready else { statusMessage = "Ошибка: Среда недоступна"; return }
        processing = true
        _Concurrency.Task {
            let fileManager = FileManager.default
            let resolvedCaches = self.resolveExistingCacheDirectories(fileManager: fileManager, createIfMissing: false)
            guard resolvedCaches.anyExisted else {
                await MainActor.run { self.processing = false; self.statusMessage = "Ошибка: Кэш не найден" }; return
            }
            let lang = await MainActor.run { self.selectedLanguage }
            let boldSuffixes = await MainActor.run { self.includeBoldFonts ? ["-bold"] : [""] }
            let activeKeys = await self.resolveActiveKeysForApply()

            guard !activeKeys.isEmpty else {
                await MainActor.run {
                    self.processing = false
                    pMgr.isApplying = false
                    pMgr.progress = 0.0
                    self.statusMessage = "Ошибка: Нет данных для применения"
                }
                return
            }

            let totalItems = activeKeys.sorted { (Int($0.key) ?? 99) < (Int($1.key) ?? 99) }
            let totalDirs = max(1, resolvedCaches.paths.count)
            var writtenFilesCount = 0
            var failedFilesCount = 0
            var firstWriteError: String?
            await MainActor.run { pMgr.isApplying = true; pMgr.progress = 0.0 }

            for (dirIdx, cachePath) in resolvedCaches.paths.enumerated() {
                let targets = self.collectTargetPaths(in: cachePath, lang: lang, boldSuffixes: boldSuffixes)
                for (idx, item) in totalItems.enumerated() {
                    let (k, data) = item
                    for targetPath in (targets[k] ?? []) {
                        do {
                            try PasscodeThemeManager.applyImage(data: data, to: targetPath)
                            writtenFilesCount += 1
                        } catch {
                            failedFilesCount += 1
                            if firstWriteError == nil { firstWriteError = error.localizedDescription }
                            globallogger.log("[Код-пароль: ошибка применения] \(targetPath): \(Logger.russianDescription(of: error))")
                        }
                    }
                    let overall = (Double(dirIdx) + (Double(idx + 1) / Double(max(1, totalItems.count)))) / Double(totalDirs)
                    await MainActor.run { pMgr.progress = overall * 0.95 }
                }
            }

            await MainActor.run {
                self.finishApply(successTitle: L("Тема успешно применена!"), written: writtenFilesCount, failed: failedFilesCount, firstError: firstWriteError)
            }
        }
    }

    func applyMDCExploit() async {
        await MainActor.run {
            self.processing = true
            self.statusMessage = "Применение через MacDirtyCow (MDC)..."
            pMgr.isApplying = true
            pMgr.progress = 0.15
            globallogger.log("[MDC] Старт применения темы через MacDirtyCow для всех TelephonyUI (8, 9, 10)...")
        }

        let fileManager = FileManager.default
        let resolvedCaches = self.resolveExistingCacheDirectories(fileManager: fileManager, createIfMissing: false)
        globallogger.log("[MDC] Кэш-директории: \(resolvedCaches.paths.joined(separator: ", ")) (существовали ранее: \(resolvedCaches.anyExisted))")
        guard resolvedCaches.anyExisted else {
            await MainActor.run {
                self.finishApply(
                    successTitle: "",
                    written: 0,
                    failed: 1,
                    firstError: L("Кэш TelephonyUI не найден. MacDirtyCow не создаёт новые файлы: сначала откройте экран код-пароля на iPhone.")
                )
            }
            return
        }

        let lang = await MainActor.run { self.selectedLanguage }
        let boldSuffixes = await MainActor.run { self.includeBoldFonts ? ["-bold"] : [""] }
        let activeKeys = await self.resolveActiveKeysForApply()

        guard !activeKeys.isEmpty else {
            await MainActor.run {
                self.processing = false
                pMgr.isApplying = false
                pMgr.progress = 0.0
                self.statusMessage = "Ошибка MDC: Нет изображений для применения"
                globallogger.log("[MDC: ошибка] Пустой набор ключей для записи")
            }
            return
        }

        await MainActor.run { pMgr.progress = 0.45 }

        var writtenFilesCount = 0
        var failedFilesCount = 0
        var lastWriteError: String? = nil

        for cachePath in resolvedCaches.paths {
            let targets = self.collectTargetPaths(in: cachePath, lang: lang, boldSuffixes: boldSuffixes)
            for (k, data) in activeKeys {

                for targetPath in (targets[k] ?? []).filter({ fileManager.fileExists(atPath: $0) }) {
                    do {
                        try PasscodeThemeManager.applyImage(data: data, to: targetPath)
                        writtenFilesCount += 1
                    } catch {
                        failedFilesCount += 1
                        if lastWriteError == nil { lastWriteError = error.localizedDescription }
                        globallogger.log("[MDC: ошибка] \(targetPath): \(Logger.russianDescription(of: error))")
                    }
                }
            }
        }

        await MainActor.run {
            self.finishApply(successTitle: "Тема успешно применена (MDC)!", written: writtenFilesCount, failed: failedFilesCount, firstError: lastWriteError)
            globallogger.log("[MDC] Записано/заменено файлов: \(writtenFilesCount), ошибок: \(failedFilesCount)")
        }
    }

    func applyJailbreakRootMode() async {
        await MainActor.run {
            self.processing = true
            self.statusMessage = "Применение темы (Jailbreak / Root)..."
            pMgr.isApplying = true
            pMgr.progress = 0.2
            globallogger.log("[Jailbreak/Root] Старт прямой замены файлов в TelephonyUI-8, 9, 10...")
        }

        let fileManager = FileManager.default
        let resolvedCaches = self.resolveExistingCacheDirectories(fileManager: fileManager, createIfMissing: true)
        globallogger.log("[Jailbreak/Root] Кэш-директории: \(resolvedCaches.paths.joined(separator: ", ")) (существовали ранее: \(resolvedCaches.anyExisted))")

        let lang = await MainActor.run { self.selectedLanguage }
        let boldSuffixes = await MainActor.run { self.includeBoldFonts ? ["-bold"] : [""] }
        let activeKeys = await self.resolveActiveKeysForApply()

        guard !activeKeys.isEmpty else {
            await MainActor.run {
                self.processing = false
                pMgr.isApplying = false
                pMgr.progress = 0.0
                self.statusMessage = "Ошибка Root: Нет изображений для применения"
                globallogger.log("[Jailbreak/Root: ошибка] Пустой набор ключей")
            }
            return
        }

        await MainActor.run { pMgr.progress = 0.55 }

        var writtenFilesCount = 0
        var failedFilesCount = 0
        var lastError: String? = nil

        for cachePath in resolvedCaches.paths {
            let targets = self.collectTargetPaths(in: cachePath, lang: lang, boldSuffixes: boldSuffixes)
            for (keyID, data) in activeKeys {
                let pathsForKey = targets[keyID] ?? []
                for fullTarget in pathsForKey {
                    do {
                        try PasscodeThemeManager.applyImage(data: data, to: fullTarget)
                        writtenFilesCount += 1
                    } catch {
                        failedFilesCount += 1
                        if lastError == nil { lastError = error.localizedDescription }
                        globallogger.log("[Jailbreak/Root: ошибка] \(fullTarget): \(Logger.russianDescription(of: error))")
                    }
                }
            }
        }

        await MainActor.run {
            self.finishApply(successTitle: "Тема успешно применена (Root)!", written: writtenFilesCount, failed: failedFilesCount, firstError: lastError)
            globallogger.log("[Jailbreak/Root] Записано/заменено файлов: \(writtenFilesCount), ошибок: \(failedFilesCount)")
        }
    }

    func applySandboxExploit() async {
        let engine = PasscodeCombinedConstants.isHotd0gMode
            ? "hotd0g"
            : (PasscodeCombinedConstants.isKFDMode ? "KFD" : (PasscodeCombinedConstants.isWorseQueryMode ? "WorseQuery" : "Escape"))
        await MainActor.run {
            self.processing = true
            self.statusMessage = L("Применение через %@...", engine)
            pMgr.isApplying = true
            pMgr.progress = 0.05
            pMgr.message = ""
            globallogger.log("[\(engine)] Старт применения темы код-пароля")
        }

        let lang = await MainActor.run { self.selectedLanguage }
        let boldSuffixes = await MainActor.run { self.includeBoldFonts ? ["-bold"] : [""] }
        let activeKeys = await self.resolveActiveKeysForApply()
        guard !activeKeys.isEmpty else {
            await MainActor.run {
                self.finishApply(successTitle: "", written: 0, failed: 1, firstError: L("Нет данных для применения"))
            }
            return
        }

        let result = await Task.detached { () -> (written: Int, failed: Int, firstError: String?) in
            let fm = FileManager.default
            let canonicalRoot = "/var/mobile/Library/Caches"
            let sortedKeys = activeKeys.sorted { (Int($0.key) ?? 99) < (Int($1.key) ?? 99) }

            let perform: (String, String) throws -> (written: Int, failed: Int, firstError: String?) = { canonicalRoot, accessibleRoot in
                let resolvedCaches = self.resolveExistingCacheDirectories(fileManager: fm, cachesRoot: accessibleRoot, createIfMissing: false)
                guard resolvedCaches.anyExisted else {
                    throw NSError(domain: "PasscodeThemeError", code: 414, userInfo: [NSLocalizedDescriptionKey: L("Кэш TelephonyUI пуст или не найден")])
                }

                var writeItems: [(key: String, canonicalPath: String, accessiblePath: String, data: Data)] = []
                for accessibleCachePath in resolvedCaches.paths {
                    let cacheName = URL(fileURLWithPath: accessibleCachePath).lastPathComponent
                    let canonicalCachePath = "\(canonicalRoot)/\(cacheName)"
                    let targets = self.collectTargetPaths(in: accessibleCachePath, lang: lang, boldSuffixes: boldSuffixes)
                    for (key, data) in sortedKeys {
                        for accessibleTargetPath in targets[key] ?? [] {
                            let relativePath = String(accessibleTargetPath.dropFirst(accessibleCachePath.count))
                                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            let canonicalTargetPath = "\(canonicalCachePath)/\(relativePath)"
                            writeItems.append((key, canonicalTargetPath, accessibleTargetPath, data))
                        }
                    }
                }

                guard !writeItems.isEmpty else {
                    throw NSError(domain: "PasscodeThemeError", code: 426, userInfo: [NSLocalizedDescriptionKey: L("В TelephonyUI не найдено файлов для замены.")])
                }

                var written = 0
                var failed = 0
                var firstError: String?
                for (index, item) in writeItems.enumerated() {
                    do {
                        try PasscodeThemeManager.applyImage(data: item.data, to: item.canonicalPath, accessPath: item.accessiblePath)
                        written += 1
                    } catch {
                        failed += 1
                        let message = error.localizedDescription
                        if firstError == nil { firstError = message }
                        let logLine = "[\(engine)] Не удалось записать \(item.canonicalPath): \(message)"
                        DispatchQueue.main.async { globallogger.log(logLine) }
                    }

                    let completed = index + 1
                    let total = writeItems.count
                    DispatchQueue.main.async {
                        pMgr.progress = 0.05 + 0.90 * Double(completed) / Double(total)
                        self.statusMessage = "\(engine): \(completed)/\(total)"
                    }
                }
                return (written, failed, firstError)
            }

            do {
                if PasscodeCombinedConstants.isEscapeMode {
                    return try PasscodeThemeManager.withEscapeAccess(targetPath: canonicalRoot) { accessibleRoot in
                        try perform(canonicalRoot, accessibleRoot)
                    }
                }
                if PasscodeCombinedConstants.isHotd0gMode {
                    return try Hotd0gEngine.withAccess(path: canonicalRoot, requireWritable: true) { accessibleRoot in
                        try perform(canonicalRoot, accessibleRoot)
                    }
                }
                if PasscodeCombinedConstants.isKFDMode {
                    return try KFDEngine.withAccess(path: canonicalRoot, requireWritable: true) { accessibleRoot in
                        try perform(canonicalRoot, accessibleRoot)
                    }
                }
                return try PosterManager.withWorseQueryAccess(path: canonicalRoot, createDir: false) {
                    try perform(canonicalRoot, canonicalRoot)
                }
            } catch {
                return (0, 1, error.localizedDescription)
            }
        }.value

        await MainActor.run {
            self.finishApply(successTitle: L("Тема успешно применена (%@)!", engine), written: result.written, failed: result.failed, firstError: result.firstError)
            globallogger.log("[\(engine)] Записано файлов: \(result.written), ошибок: \(result.failed)")
        }
    }

    func restoreDialerTheme() async {
        await MainActor.run {
            pMgr.isApplying = true
            pMgr.progress = 0.0
            pMgr.message = ""
        }
        let regionCode = await MainActor.run { self.selectedDialerRegion }
        do {
            try await DialerEngine.restore(regionCode: regionCode) { completed, total in
                DispatchQueue.main.async {
                    let fraction = Double(completed) / Double(max(1, total))
                    pMgr.progress = 0.05 + 0.90 * fraction
                    self.statusMessage = PasscodeCombinedConstants.isBookRestoreMode
                        ? "BookRestore · \(Int((pMgr.progress * 100).rounded()))%"
                        : (PasscodeCombinedConstants.isSparseRestoreMode
                            ? "SparseRestore: \(Int((pMgr.progress * 100).rounded()))%"
                            : "\(PasscodeCombinedConstants.currentEngine): \(completed)/\(total)")
                }
            }
            await MainActor.run {
                let title: String
                if PasscodeCombinedConstants.isBookRestoreMode {
                    title = L("BookRestore подтвердил запись сохранённых оригиналов. Выполните Respring.")
                } else if PasscodeCombinedConstants.isAirliftMode {
                    title = L("Кэш звонилки сброшен!")
                } else if PasscodeCombinedConstants.isSparseRestoreMode {
                    title = L("Сохранённые оригиналы отправлены. Выполните Respring и проверьте результат.")
                } else {
                    title = L("Оригинальные клавиши восстановлены!")
                }
                self.finishRestore(successTitle: title)
            }
        } catch {
            await MainActor.run {
                self.finishRestore(error: error)
                globallogger.log("[Звонилка] Ошибка восстановления: \(Logger.russianDescription(of: error))")
            }
        }
    }

    func restoreTheme() {
        guard !processing, !pMgr.isApplying else { return }
        let engine = ExploitEngine.selected
        let feature: ExploitFeature = isDialerEditor ? .dialer : .passcode
        guard engine.supports(feature, sandboxReady: mgr.sbxready) else {
            processing = false
            pMgr.isApplying = false
            statusMessage = L("Движок %@ не поддерживает восстановление этой модификации.", engine.rawValue)
            return
        }
        processing = true
        statusMessage = isDialerEditor
            ? (PasscodeCombinedConstants.isAirliftMode ? L("Сброс кэша звонилки...") : L("Восстановление оригиналов..."))
            : ""
        if isDialerEditor {
            pMgr.isApplying = true
            pMgr.progress = 0.0
            pMgr.message = ""
            _Concurrency.Task { await self.restoreDialerTheme() }
            return
        }
        pMgr.isApplying = true
        pMgr.progress = 0.0
        pMgr.message = ""

        if PasscodeCombinedConstants.isBookRestoreMode {
            _Concurrency.Task { await self.restoreBookRestorePasscode() }
            return
        }
        if PasscodeCombinedConstants.isSparseRestoreMode {
            _Concurrency.Task { await self.restoreSparseRestorePasscode() }
            return
        }

        if PasscodeCombinedConstants.isAirliftMode {
            _Concurrency.Task {
                do {
                    let pairingPath = PairingController.pairingFilePath(), fileManager = FileManager.default
                    guard let pairingData = try? Data(contentsOf: URL(fileURLWithPath: pairingPath)), !pairingData.isEmpty else {
                        throw NSError(domain: "AirliftError", code: 404, userInfo: [NSLocalizedDescriptionKey: L("Файл сопряжения не найден.")])
                    }
                    let operationID = UUID().uuidString
                    let stageDir = fileManager.temporaryDirectory.appendingPathComponent("restore_corrupt_\(operationID)")
                    let archiveURL = fileManager.temporaryDirectory.appendingPathComponent("CorruptReset-\(operationID).passthm")
                    defer {
                        try? fileManager.removeItem(at: stageDir)
                        try? fileManager.removeItem(at: archiveURL)
                    }
                    let corruptData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x64, 0x00, 0x00, 0x00, 0x64, 0x08, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x00, 0x00, 0x00])

                    for telDir in ["TelephonyUI-10"] {
                        let targetSubDir = stageDir.appendingPathComponent(telDir, isDirectory: true)
                        try fileManager.createDirectory(at: targetSubDir, withIntermediateDirectories: true)
                        for lang in Array(Set([selectedLanguage, "ru", "en"])).sorted() {
                            for bld in ["", "-bold"] {
                                for keyID in 1...9 {
                                    let subtext = KeypadLayout.subtexts["\(keyID)"] ?? ""
                                    let fileName = subtext.isEmpty ? "\(lang)-\(keyID)---white\(bld).png" : "\(lang)-\(keyID)-\(subtext)--white\(bld).png"
                                    try corruptData.write(to: targetSubDir.appendingPathComponent(fileName), options: .atomic)
                                }
                                try corruptData.write(to: targetSubDir.appendingPathComponent("\(lang)-0---white\(bld).png"), options: .atomic)
                                try corruptData.write(to: targetSubDir.appendingPathComponent("\(lang)-0-+--white\(bld).png"), options: .atomic)
                            }
                        }
                        try Data().write(to: targetSubDir.appendingPathComponent("_big"), options: .atomic)
                    }

                    guard ZipArchiveHelper.createZipFile(at: archiveURL, fromDirectory: stageDir),
                          let archiveData = try? Data(contentsOf: archiveURL), !archiveData.isEmpty else {
                        throw NSError(domain: "AirliftError", code: 500, userInfo: [NSLocalizedDescriptionKey: L("Не удалось упаковать архив сброса.")])
                    }
                    await MainActor.run { pMgr.progress = 0.3 }
                    try await PasscodeThemeManager.shared.applyViaAirlift(passthmURL: archiveURL)
                    await MainActor.run { pMgr.progress = 1.0 }
                    try? await _Concurrency.Task.sleep(nanoseconds: 400_000_000)
                    await MainActor.run { self.finishRestore(successTitle: L("Кэш код-пароля сброшен!")) }
                } catch {
                    await MainActor.run { self.finishRestore(error: error) }
                }
            }
            return
        }

        if PasscodeCombinedConstants.isEscapeMode || PasscodeCombinedConstants.isWorseQueryMode || PasscodeCombinedConstants.isHotd0gMode || PasscodeCombinedConstants.isKFDMode || PasscodeCombinedConstants.isMDCMode || PasscodeCombinedConstants.isJailbreakOrRootMode {
            _Concurrency.Task { await self.restoreUsingBackups() }
            return
        }

        guard mgr.sbxready else {
            finishRestore(error: NSError(domain: "PasscodeThemeError", code: 415, userInfo: [NSLocalizedDescriptionKey: L("Ошибка: Среда недоступна")]))
            return
        }
        _Concurrency.Task { await self.restoreUsingBackups() }
    }

    func performResetSelection() {
        selectedKeys.removeAll(); cachedKeyImages.removeAll(); calibration.resetAllImages(keepingMode: true)
        undoStack.removeAll(); redoStack.removeAll(); isPhotoFromGallery = false; isImportedPassthmMode = false
        isSmallFormat = false; isBigFormat = false; isEditExpanded = false; editAllLayers = false
        pressedCircleKeyID = nil; pressedCircleDrag = .zero; recoilDipTask?.cancel(); recoilDipKeyID = nil
        isElasticButtonInteracting = false; lastImportedURL = nil; generatedPassthmURL = nil
    }

    func convertToCirclesMode() {
        guard let renderedImg = calibration.rawOriginalImage ?? calibration.lastProcessed else { return }
        undoStack.removeAll(); redoStack.removeAll()
        var initialLayers: [String: CircleCanvasLayer] = [:], canvas = dynamicCanvasSize
        let w = round(canvas.width / 3.0), h = round(canvas.height / 4.0), format = UIGraphicsImageRendererFormat(); format.scale = 1.0; format.opaque = false

        for keyID in allCircleKeyIDs {
            var circleLayer = CircleCanvasLayer(keyID: keyID)
            let position = gridPosition(for: keyID)
            let cellRect = CGRect(x: CGFloat(position.column) * w, y: CGFloat(position.row) * h, width: w, height: h)
            let cellImage = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { rendererCtx in
                let cg = rendererCtx.cgContext; cg.clear(CGRect(origin: .zero, size: CGSize(width: w, height: h)))
                cg.saveGState(); cg.clip(to: CGRect(origin: .zero, size: CGSize(width: w, height: h))); cg.translateBy(x: -cellRect.minX, y: -cellRect.minY)
                if renderedImg.size.width > 0, renderedImg.size.height > 0 { renderedImg.draw(in: CGRect(origin: .zero, size: canvas), blendMode: .normal, alpha: 1.0) }
                cg.restoreGState()
            }
            circleLayer.image = cellImage; circleLayer.uncroppedImage = cellImage; initialLayers[keyID] = circleLayer
        }
        calibration.layers.removeAll(); calibration.activeLayerId = nil; calibration.makeCirclesEnabled = true
        calibration.isUnifiedCirclesMode = false; calibration.circleOrder = allCircleKeyIDs; calibration.circleLayers = initialLayers
        calibration.activeCircleKey = allCircleKeyIDs.first; calibration.reset(); updateCirclePreview()
    }

    func convertToImageModeFromCircles() {
        undoStack.removeAll(); redoStack.removeAll(); editAllLayers = false
        let combinedImg = renderCombinedImageFromCircles()
        let newLayer = CanvasLayer(image: combinedImg, uncroppedImage: combinedImg)
        calibration.layers = [newLayer]; calibration.activeLayerId = newLayer.id; calibration.isCustomPhotoLoaded = true
        calibration.isNarrowZeroMode = false; calibration.makeCirclesEnabled = false
        calibration.rawOriginalImage = combinedImg; calibration.lastProcessed = combinedImg
        calibration.reset(); updatePreview()
    }
}
