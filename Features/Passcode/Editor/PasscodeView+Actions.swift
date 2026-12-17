import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension PasscodeView {
    @ViewBuilder
    var actionsSection: some View {
        Section(header: Text("Действия")) {
            if PasscodeCombinedConstants.isAirliftOrEscapeMode && !isDialerEditor {
                HStack {
                    Label("Язык код-пароля", systemImage: "globe")
                    Spacer()
                    Picker("Язык код-пароля", selection: $selectedLanguage) {
                        ForEach(availableLanguages, id: \.1) { name, code in Text(name).tag(code) }
                        Text("Свой код...").tag("custom")
                    }.labelsHidden().compatibleOnChange(of: selectedLanguage) { _, newValue in
                        hapticThrottler.impact(lightHaptic)
                        if newValue != "custom" { if !calibration.makeCirclesEnabled { updatePreview() } else { updateCirclePreview() } }
                    }
                }
                if selectedLanguage == "custom" {
                    CustomLanguageInputRow(selectedLanguage: $selectedLanguage, availableLanguages: $availableLanguages, onSave: saveCustomLanguage) {
                        hapticThrottler.impact(lightHaptic)
                        if !calibration.makeCirclesEnabled { updatePreview() } else { updateCirclePreview() }
                    }
                }
            }

            if isDialerEditor && (PasscodeCombinedConstants.isAirliftMode || PasscodeCombinedConstants.isSparseRestoreMode || PasscodeCombinedConstants.isBookRestoreMode) {
                HStack {
                    Label("Префикс файлов", systemImage: "character.textbox")
                    Spacer()
                    TextField("other", text: $selectedDialerRegion)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .frame(maxWidth: 130)
                }
            }

            if !isDialerEditor {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Жирный шрифт", isOn: $includeBoldFonts).font(.subheadline).tintCompat(theme.accent)
                    Text("Включите этот параметр, если в системных настройках iOS включен жирный шрифт.").font(.caption2).foregroundStyle(.secondary)
                }.padding(.vertical, 2).compatibleOnChange(of: includeBoldFonts) { _, _ in hapticThrottler.impact(lightHaptic) }
            }

            Button { applyTheme() } label: {
                badgeRowLabel(isDialerEditor ? "Применить к звонилке" : "Применить код-пароль", icon: "paintpalette.fill", tint: theme.accent, isSemibold: true)
            }

            if let url = generatedPassthmURL {
                compatibleShareButton(url: url) {
                    badgeRowLabel(isDialerEditor ? "Поделиться пакетом (.dialthm)" : "Поделиться пакетом (.passthm)", icon: "square.and.arrow.up.fill", tint: .green)
                }
            } else {
                Button {
                    compilePassthm()
                } label: {
                    badgeRowLabel(isDialerEditor ? "Скомпилировать .dialthm" : "Скомпилировать .passthm", icon: "cube.box.fill", tint: .purple)
                }
            }

            Button {
                if isDialerEditor { showDialerResetConfirmation = true } else { restoreTheme() }
            } label: {
                badgeRowLabel(isDialerEditor && PasscodeCombinedConstants.isAirliftMode ? "Сбросить кэш звонилки" : "Восстановить оригинал системы", icon: "arrow.counterclockwise", tint: .orange, textColor: .orange)
            }
        }
        .disabled(processing || pMgr.isApplying)
    }

    func setupCallbacks() {
        calibration.onChange = { guard !calibration.isInteracting else { return }; if calibration.makeCirclesEnabled { scheduleDelayedCirclePreviewUpdate() } else { scheduleDelayedPreviewUpdate() } }
        calibration.onScaleToFitChanged = { hapticThrottler.impact(lightHaptic); updatePreview() }
        calibration.onSmartCropChanged = { hapticThrottler.impact(lightHaptic); handleSmartCropToggleChange() }
    }

    @ViewBuilder
    func sliderControl(title: String, value: Binding<CGFloat>, in range: ClosedRange<CGFloat>, step: CGFloat, onEditingChanged: @escaping (Bool) -> Void = { _ in }, formatter: @escaping (CGFloat) -> String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(L(title)).font(.subheadline); Spacer(); Text(formatter(value.wrappedValue)).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).monospacedDigit() }
            Slider(value: value, in: range, step: step, onEditingChanged: onEditingChanged).tintCompat(theme.accent)
        }
    }

    func addLayer(image: UIImage) {
        saveUndoSnapshot()
        let processedImg = processImageFit(image: image, smartCrop: calibration.smartCropEnabled, targetCanvas: previewCanvasSize)
        let newLayer = CanvasLayer(image: processedImg, uncroppedImage: image)
        withAnimation(PasscodeFluidSpring.snappy) {
            calibration.layers.append(newLayer); calibration.activeLayerId = newLayer.id; calibration.isCustomPhotoLoaded = true; calibration.isNarrowZeroMode = false
        }
        updatePreview()
    }

    func deleteLayer(id: UUID) {
        saveUndoSnapshot()
        withAnimation(PasscodeFluidSpring.snappy) {
            calibration.layers.removeAll { $0.id == id }
            if calibration.activeLayerId == id { calibration.activeLayerId = calibration.layers.last?.id }
            if calibration.layers.isEmpty { selectedKeys.removeAll(); cachedKeyImages.removeAll(); calibration.resetAllImages(); isEditExpanded = false; undoStack.removeAll(); redoStack.removeAll() }
        }
        if !calibration.layers.isEmpty { updatePreview() }
        hapticThrottler.impact(mediumHaptic)
    }

    func reprocessLayersForCurrentDevice() {
        guard !calibration.isNarrowZeroMode, !calibration.layers.isEmpty else { return }
        for idx in calibration.layers.indices {
            let uncropped = calibration.layers[idx].uncroppedImage
            calibration.layers[idx].image = processImageFit(image: uncropped, smartCrop: calibration.smartCropEnabled, targetCanvas: previewCanvasSize)
        }
    }

    func handleSmartCropToggleChange() {
        guard !calibration.isNarrowZeroMode, let activeId = calibration.activeLayerId, let idx = calibration.layers.firstIndex(where: { $0.id == activeId }) else { return }
        let uncropped = calibration.layers[idx].uncroppedImage
        calibration.layers[idx].image = processImageFit(image: uncropped, smartCrop: calibration.smartCropEnabled, targetCanvas: previewCanvasSize)
        updatePreview()
    }

    func processImageFit(image: UIImage, smartCrop: Bool, targetCanvas: CGSize? = nil) -> UIImage {
        let canvas = targetCanvas ?? previewCanvasSize
        return smartCrop ? performSmartCropAndFit(on: image, in: canvas) : applyStandardFit(on: image, in: canvas)
    }

    func applyStandardFit(on img: UIImage, in canvas: CGSize) -> UIImage {
        let sz = img.size, r = ratioForSize(sz, in: canvas)
        let targetW = sz.width * r, targetH = sz.height * r, format = UIGraphicsImageRendererFormat(); format.scale = 1.0; format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { ctx in
            ctx.cgContext.clip(to: CGRect(origin: .zero, size: canvas)); UIColor.clear.setFill(); ctx.fill(CGRect(origin: .zero, size: canvas))
            img.draw(in: CGRect(x: (canvas.width - targetW) / 2, y: (canvas.height - targetH) / 2, width: targetW, height: targetH))
        }
    }

    func performSmartCropAndFit(on currentImg: UIImage, in canvas: CGSize) -> UIImage {
        guard let cg = currentImg.cgImage else { return applyStandardFit(on: currentImg, in: canvas) }
        let width = cg.width, height = cg.height, colorSpace = cg.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return applyStandardFit(on: currentImg, in: canvas) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        guard let data = ctx.data else { return applyStandardFit(on: currentImg, in: canvas) }
        let ptr = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        func isRowVisible(_ y: Int) -> Bool { (0..<width).contains { ptr[(y * width + $0) * 4 + 3] > 10 } }
        func isColVisible(_ x: Int) -> Bool { (0..<height).contains { ptr[($0 * width + x) * 4 + 3] > 10 } }
        var minY = 0; while minY < height && !isRowVisible(minY) { minY += 1 }
        var maxY = height - 1; while maxY > minY && !isRowVisible(maxY) { maxY -= 1 }
        var minX = 0; while minX < width && !isColVisible(minX) { minX += 1 }
        var maxX = width - 1; while maxX > minX && !isColVisible(maxX) { maxX -= 1 }
        guard minY <= maxY && minX <= maxX, let croppedCG = cg.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) else { return applyStandardFit(on: currentImg, in: canvas) }
        let croppedImg = UIImage(cgImage: croppedCG, scale: currentImg.scale, orientation: currentImg.imageOrientation)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1.0; format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { rendererCtx in
            rendererCtx.cgContext.clip(to: CGRect(origin: .zero, size: canvas)); UIColor.clear.setFill(); rendererCtx.fill(CGRect(origin: .zero, size: canvas))
            croppedImg.draw(in: CGRect(origin: .zero, size: canvas))
        }
    }

    func processAndSaveCirclePhoto(image: UIImage, for keyID: String) {
        saveUndoSnapshot()
        withAnimation(PasscodeFluidSpring.snappy) {
            calibration.isUnifiedCirclesMode = false; calibration.unifiedCircleImage = nil; calibration.unifiedCropRemoved = false
            var circleLayer = calibration.circleLayers[keyID] ?? CircleCanvasLayer(keyID: keyID)
            circleLayer.image = image; circleLayer.uncroppedImage = image; circleLayer.cropRemoved = false; circleLayer.stretchX = 1.0; circleLayer.stretchY = 1.0
            calibration.circleLayers[keyID] = circleLayer
            if !calibration.circleOrder.contains(keyID) { calibration.circleOrder.append(keyID) }
            calibration.activeCircleKey = keyID; calibration.syncToActiveCircleLayer()
        }
        updateCirclePreview(); hapticThrottler.impact(lightHaptic)
    }

    func applyUnifiedPhotoToAllCircles(image: UIImage) {
        saveUndoSnapshot()
        var initialLayers: [String: CircleCanvasLayer] = [:]
        for key in allCircleKeyIDs {
            var circleLayer = CircleCanvasLayer(keyID: key)
            circleLayer.image = image; circleLayer.uncroppedImage = image; circleLayer.cropRemoved = false; circleLayer.stretchX = 1.0; circleLayer.stretchY = 1.0
            initialLayers[key] = circleLayer
        }
        withAnimation(PasscodeFluidSpring.snappy) {
            calibration.isUnifiedCirclesMode = false; calibration.unifiedCircleImage = nil; calibration.unifiedCropRemoved = false
            calibration.circleOrder = allCircleKeyIDs; calibration.circleLayers = initialLayers; calibration.activeCircleKey = allCircleKeyIDs.first
            calibration.reset(); editAllLayers = true
        }
        updateCirclePreview(); hapticThrottler.impact(lightHaptic)
    }

    func scheduleDelayedCirclePreviewUpdate() {
        guard calibration.makeCirclesEnabled, !calibration.isInteracting else { return }
        renderingTask?.cancel()
        renderingTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            if !Task.isCancelled { await MainActor.run { if !self.calibration.isInteracting { self.updateCirclePreview() } } }
        }
    }

    nonisolated static func renderSingleCircleCell(img: UIImage, cellSize: CGSize, circleRect: CGRect, scaleFactorX: CGFloat, scaleFactorY: CGFloat, scaleAdj: CGFloat, zoom: CGFloat, stretchX: CGFloat = 1.0, stretchY: CGFloat = 1.0, offsetX: CGFloat, offsetY: CGFloat, rotation: CGFloat, opacity: CGFloat, cropRemoved: Bool) -> Data? {
        let imgSize = img.size; guard imgSize.width > 0 && imgSize.height > 0 else { return nil }
        let safeZoom = sanitizeScaleFactor(zoom, fallback: 1.0, minValue: 0.01)
        let safeSX = sanitizeScaleFactor(stretchX)
        let safeSY = sanitizeScaleFactor(stretchY)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1.0; format.opaque = false
        let cellRect = CGRect(origin: .zero, size: cellSize)
        let renderedImage = UIGraphicsImageRenderer(size: cellSize, format: format).image { rendererCtx in
            let cg = rendererCtx.cgContext; cg.clear(cellRect)
            let ratio = max(circleRect.width / imgSize.width, circleRect.height / imgSize.height)
            let drawW = imgSize.width * ratio * safeZoom * safeSX * scaleAdj
            let drawH = imgSize.height * ratio * safeZoom * safeSY * scaleAdj
            let centerX = cellRect.midX + offsetX * scaleFactorX, centerY = cellRect.midY + offsetY * scaleFactorY
            cg.saveGState()
            if cropRemoved { cg.addRect(cellRect) } else { cg.addEllipse(in: circleRect) }
            cg.clip()
            cg.translateBy(x: centerX, y: centerY); cg.rotate(by: rotation * .pi / 180.0); cg.translateBy(x: -centerX, y: -centerY)
            img.draw(in: CGRect(x: centerX - drawW / 2, y: centerY - drawH / 2, width: drawW, height: drawH), blendMode: .normal, alpha: opacity)
            cg.restoreGState()
        }
        return renderedImage.pngData()
    }

    nonisolated static func renderCircleKeys(canvas: CGSize, prevCanvas: CGSize, scaleAdj: CGFloat, isUnified: Bool, unifiedImg: UIImage?, unifiedCropRem: Bool, circleLayers: [String: CircleCanvasLayer], activeKey: String?, activeZoom: CGFloat, activeStretchX: CGFloat = 1.0, activeStretchY: CGFloat = 1.0, activeOffsetX: CGFloat, activeOffsetY: CGFloat, activeRotation: CGFloat, activeOpacity: CGFloat, checkCancellation: Bool = true) -> [String: Data] {
        var newKeys: [String: Data] = [:]
        let w = round(canvas.width / 3.0), h = round(canvas.height / 4.0), cellSize = CGSize(width: w, height: h)
        let previewKeyW: CGFloat = 220.0 / 3.0, previewKeyH: CGFloat = (220.0 * (prevCanvas.height / prevCanvas.width)) / 4.0
        let scaleFactorX = w / previewKeyW, scaleFactorY = h / previewKeyH
        let circleDiameter = 55.0 * scaleFactorX, circleRect = CGRect(x: (w - circleDiameter) / 2, y: (h - circleDiameter) / 2, width: circleDiameter, height: circleDiameter)

        if isUnified, let unifiedImg = unifiedImg {
            if let masterData = renderSingleCircleCell(img: unifiedImg, cellSize: cellSize, circleRect: circleRect, scaleFactorX: scaleFactorX, scaleFactorY: scaleFactorY, scaleAdj: scaleAdj, zoom: activeZoom, stretchX: activeStretchX, stretchY: activeStretchY, offsetX: activeOffsetX, offsetY: activeOffsetY, rotation: activeRotation, opacity: activeOpacity, cropRemoved: unifiedCropRem) {
                for key in circleLayers.keys {
                    if checkCancellation && Task.isCancelled { break }
                    newKeys[key] = masterData
                }
            }
        } else {
            for (keyID, layer) in circleLayers {
                if checkCancellation && Task.isCancelled { break }
                guard let img = layer.uncroppedImage ?? layer.image else { continue }
                let isActive = (activeKey == keyID)
                if let pngData = renderSingleCircleCell(
                    img: img,
                    cellSize: cellSize,
                    circleRect: circleRect,
                    scaleFactorX: scaleFactorX,
                    scaleFactorY: scaleFactorY,
                    scaleAdj: scaleAdj,
                    zoom: isActive ? activeZoom : layer.zoomScale,
                    stretchX: isActive ? activeStretchX : layer.stretchX,
                    stretchY: isActive ? activeStretchY : layer.stretchY,
                    offsetX: isActive ? activeOffsetX : layer.offsetX,
                    offsetY: isActive ? activeOffsetY : layer.offsetY,
                    rotation: isActive ? activeRotation : layer.rotationAngle,
                    opacity: isActive ? activeOpacity : layer.opacity,
                    cropRemoved: layer.cropRemoved
                ) {
                    newKeys[keyID] = pngData
                }
            }
        }
        return newKeys
    }

    func renderCurrentCirclesSnapshot() async -> [String: Data] {
        let p = await MainActor.run {
            (
                canvas: dynamicCanvasSize,
                prevCanvas: previewCanvasSize,
                scaleAdj: scaleAdjustmentFactor,
                isUnified: calibration.isUnifiedCirclesMode,
                unifiedImg: calibration.unifiedCircleImage,
                unifiedCropRem: calibration.unifiedCropRemoved,
                circleLayers: calibration.circleLayers,
                activeKey: calibration.activeCircleKey,
                activeZoom: calibration.zoomScale,
                activeSX: calibration.stretchX,
                activeSY: calibration.stretchY,
                activeOffsetX: calibration.offsetX,
                activeOffsetY: calibration.offsetY,
                activeRotation: calibration.rotationAngle,
                activeOpacity: calibration.opacity
            )
        }
        return Self.renderCircleKeys(
            canvas: p.canvas,
            prevCanvas: p.prevCanvas,
            scaleAdj: p.scaleAdj,
            isUnified: p.isUnified,
            unifiedImg: p.unifiedImg,
            unifiedCropRem: p.unifiedCropRem,
            circleLayers: p.circleLayers,
            activeKey: p.activeKey,
            activeZoom: p.activeZoom,
            activeStretchX: p.activeSX,
            activeStretchY: p.activeSY,
            activeOffsetX: p.activeOffsetX,
            activeOffsetY: p.activeOffsetY,
            activeRotation: p.activeRotation,
            activeOpacity: p.activeOpacity,
            checkCancellation: false
        )
    }

    func updateCirclePreview() {
        guard calibration.makeCirclesEnabled else { return }
        renderingTask?.cancel()
        let p = (
            canvas: dynamicCanvasSize,
            prevCanvas: previewCanvasSize,
            scaleAdj: scaleAdjustmentFactor,
            isUnified: calibration.isUnifiedCirclesMode,
            unifiedImg: calibration.unifiedCircleImage,
            unifiedCropRem: calibration.unifiedCropRemoved,
            circleLayers: calibration.circleLayers,
            activeKey: calibration.activeCircleKey,
            activeZoom: calibration.zoomScale,
            activeSX: calibration.stretchX,
            activeSY: calibration.stretchY,
            activeOffsetX: calibration.offsetX,
            activeOffsetY: calibration.offsetY,
            activeRotation: calibration.rotationAngle,
            activeOpacity: calibration.opacity
        )
        renderingTask = Task {
            let newKeys = Self.renderCircleKeys(
                canvas: p.canvas,
                prevCanvas: p.prevCanvas,
                scaleAdj: p.scaleAdj,
                isUnified: p.isUnified,
                unifiedImg: p.unifiedImg,
                unifiedCropRem: p.unifiedCropRem,
                circleLayers: p.circleLayers,
                activeKey: p.activeKey,
                activeZoom: p.activeZoom,
                activeStretchX: p.activeSX,
                activeStretchY: p.activeSY,
                activeOffsetX: p.activeOffsetX,
                activeOffsetY: p.activeOffsetY,
                activeRotation: p.activeRotation,
                activeOpacity: p.activeOpacity,
                checkCancellation: true
            )
            guard !Task.isCancelled else { return }
            let decodedMap = Self.decodeImagesMap(from: newKeys)
            guard !Task.isCancelled else { return }
            await MainActor.run { self.selectedKeys = newKeys; self.cachedKeyImages = decodedMap; self.generatedPassthmURL = nil }
        }
    }

    func scheduleDelayedPreviewUpdate() {
        guard !calibration.makeCirclesEnabled, !calibration.isNarrowZeroMode, !calibration.isInteracting else { return }
        renderingTask?.cancel()
        renderingTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            if !Task.isCancelled { await MainActor.run { if !self.calibration.isInteracting { self.updatePreview() } } }
        }
    }

    nonisolated static func renderCompositeImage(
        layersToRender: [CanvasLayer],
        activeId: UUID?,
        activeZoom: CGFloat,
        activeSX: CGFloat,
        activeSY: CGFloat,
        activeOX: CGFloat,
        activeOY: CGFloat,
        activeRot: CGFloat,
        activeOpac: CGFloat,
        canvas: CGSize,
        prevCanvas: CGSize,
        checkCancellation: Bool = true
    ) -> UIImage {
        let offsetScaleX = canvas.width / prevCanvas.width, offsetScaleY = canvas.height / prevCanvas.height
        let format = UIGraphicsImageRendererFormat(); format.scale = 1.0; format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { rendererCtx in
            let cg = rendererCtx.cgContext; cg.interpolationQuality = .high
            for layer in layersToRender {
                if checkCancellation && Task.isCancelled { break }
                guard layer.image.size.width > 0, layer.image.size.height > 0 else { continue }
                cg.saveGState()
                let isActive = (layer.id == activeId)
                let zoom = sanitizeScaleFactor(isActive ? activeZoom : layer.zoomScale, fallback: 1.0, minValue: 0.01)
                let sx = sanitizeScaleFactor(isActive ? activeSX : layer.stretchX)
                let sy = sanitizeScaleFactor(isActive ? activeSY : layer.stretchY)
                let ox = (isActive ? activeOX : layer.offsetX) * offsetScaleX
                let oy = (isActive ? activeOY : layer.offsetY) * offsetScaleY
                let rot = isActive ? activeRot : layer.rotationAngle
                let opac = isActive ? activeOpac : layer.opacity
                cg.translateBy(x: canvas.width / 2 + ox, y: canvas.height / 2 + oy)
                cg.rotate(by: rot * .pi / 180.0)
                cg.scaleBy(x: zoom * sx, y: zoom * sy)
                cg.translateBy(x: -canvas.width / 2, y: -canvas.height / 2)
                layer.image.draw(in: CGRect(origin: .zero, size: canvas), blendMode: .normal, alpha: opac)
                cg.restoreGState()
            }
        }
    }

    func updatePreview() {
        guard !calibration.makeCirclesEnabled, !calibration.isNarrowZeroMode else { return }
        renderingTask?.cancel()
        let layersToRender = calibration.layers, activeId = calibration.activeLayerId
        let activeZoom = calibration.zoomScale, activeSX = calibration.stretchX, activeSY = calibration.stretchY
        let activeOX = calibration.offsetX, activeOY = calibration.offsetY, activeRot = calibration.rotationAngle, activeOpac = calibration.opacity
        let isCustom = calibration.isCustomPhotoLoaded, canvas = dynamicCanvasSize, prevCanvas = previewCanvasSize

        renderingTask = Task {
            let rendered = Self.renderCompositeImage(
                layersToRender: layersToRender,
                activeId: activeId,
                activeZoom: activeZoom,
                activeSX: activeSX,
                activeSY: activeSY,
                activeOX: activeOX,
                activeOY: activeOY,
                activeRot: activeRot,
                activeOpac: activeOpac,
                canvas: canvas,
                prevCanvas: prevCanvas,
                checkCancellation: true
            )
            guard !Task.isCancelled else { return }
            let newKeys = self.sliceKeys(from: rendered, isCustom: isCustom)
            guard !Task.isCancelled else { return }
            let decodedMap = Self.decodeImagesMap(from: newKeys)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.calibration.rawOriginalImage = rendered; self.calibration.lastProcessed = rendered
                self.selectedKeys = newKeys; self.cachedKeyImages = decodedMap; self.generatedPassthmURL = nil
            }
        }
    }

    func sliceKeys(from rendered: UIImage, isCustom: Bool) -> [String: Data] {
        guard let cg = rendered.cgImage else { return [:] }
        var newKeys: [String: Data] = [:]; let canvas = dynamicCanvasSize
        let w = round(canvas.width / 3.0), h = round(canvas.height / 4.0)
        for idx in 0..<9 {
            let cellRect = CGRect(x: CGFloat(idx % 3) * w, y: CGFloat(idx / 3) * h, width: w, height: h).integral
            if let cropped = cg.cropping(to: cellRect), let png = UIImage(cgImage: cropped, scale: 1.0, orientation: rendered.imageOrientation).pngData() {
                newKeys["\(idx + 1)"] = png
            }
        }
        if isDialerEditor {
            for (column, keyID) in ["*", "0", "#"].enumerated() {
                let rect = CGRect(x: CGFloat(column) * w, y: h * 3.0, width: w, height: h).integral
                if let cropped = cg.cropping(to: rect), let png = UIImage(cgImage: cropped, scale: 1.0, orientation: rendered.imageOrientation).pngData() {
                    newKeys[keyID] = png
                }
            }
        } else {
            let zeroRect = CGRect(x: 0, y: h * 3.0, width: w * 3.0, height: h).integral
            if let croppedZero = cg.cropping(to: zeroRect), let zeroPng = UIImage(cgImage: croppedZero, scale: 1.0, orientation: rendered.imageOrientation).pngData() {
                newKeys["0"] = zeroPng
            }
        }
        return newKeys
    }

    @ViewBuilder
    func overlayCircleKey(id: String) -> some View {
        let hasImage = calibration.circleLayers[id]?.image != nil || (calibration.isUnifiedCirclesMode && calibration.unifiedCircleImage != nil)
        let canvas = previewCanvasSize, press = circlePressPhysics(for: id)
        ZStack {
            Circle().fill(press.isPressed ? theme.keypadCirclePressedFill : theme.keypadCircleFill).frame(width: 55 * uiScaleFactor, height: 55 * uiScaleFactor)
                .shadow(color: theme.keypadCircleShadow, radius: 2.5 * uiScaleFactor, x: 0, y: 2 * uiScaleFactor)
                .overlay(Circle().stroke(LinearGradient(colors: theme.keypadCircleRim, startPoint: .top, endPoint: .bottom), lineWidth: 0.8 * uiScaleFactor))
                .overlay { if calibration.makeCirclesEnabled && !calibration.isUnifiedCirclesMode && !hasImage { Image(systemName: "plus").font(.system(size: 20 * uiScaleFactor, weight: .semibold)).foregroundStyle(.primary.opacity(0.65)) } }
                .opacity(press.opacity).scaleEffect(x: press.scaleX, y: press.scaleY, anchor: press.anchor).offset(press.offset)
                .animation(press.isPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: pressedCircleDrag)
                .animation(press.isPressed ? PasscodeFluidSpring.pressExpand : PasscodeFluidSpring.liquid, value: press.isPressed)
                .animation(press.isPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: press.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).aspectRatio((canvas.width / 3.0) / (canvas.height / 4.0), contentMode: .fit).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            guard !isEditExpanded, calibration.makeCirclesEnabled else { return }
            if pressedCircleKeyID != id { recoilDipTask?.cancel(); recoilDipKeyID = nil; pressedCircleKeyID = id; selectionHaptic.selectionChanged() }
            pressedCircleDrag = value.translation
        }.onEnded { value in guard calibration.makeCirclesEnabled else { return }; handleCirclePressEnded(for: id, translation: value.translation, triggerSlotTapOnShortPress: true) })
    }
}
