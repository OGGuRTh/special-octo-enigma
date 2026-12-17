import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension PasscodeView {
    @ViewBuilder
    func badgeRowLabel(_ title: String, icon: String, tint: Color, textColor: Color = .primary, isSemibold: Bool = false) -> some View {
        ActionRowLabel(title: title, systemImage: icon, tint: tint, titleColor: textColor, isEmphasized: isSemibold)
    }

    @ViewBuilder
    func frostedCapsuleBadge(text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .applyiOS16NumericTextTransition()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .minimumScaleFactor(0.80)
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(.ultraThinMaterial, in: Capsule())
            .foregroundStyle(theme.hudText)
            .overlay(Capsule().stroke(theme.hudBorder, lineWidth: 0.8))
            .shadow(color: .black.opacity(theme.isDark ? 0.26 : 0.08), radius: 5, x: 0, y: 2)
            .textCase(nil)
    }

    @ViewBuilder
    var customResolutionSection: some View {
        let base = baseDeviceResolution
        let result = computedCustomResolution

        VStack(alignment: .leading, spacing: 12) {
            Toggle("Кастомное разрешение (res)", isOn: $useCustomPasscodeRes.animation(PasscodeFluidSpring.snappy))
                .font(.subheadline.weight(.medium))
                .tintCompat(theme.accent)
                .compatibleOnChange(of: useCustomPasscodeRes) { _, enabled in
                    if enabled {
                        syncComputedCustomResolution()
                    }
                    hapticThrottler.impact(lightHaptic)
                    refreshForDeviceChange()
                }

            if useCustomPasscodeRes {
                HStack(spacing: 8) {
                    PixelStepperControl(
                        title: "Высота",
                        value: Int(verticalBlockSpacing),
                        range: -120...120,
                        pillBackground: theme.pillBackground,
                        accentColor: theme.accent,
                        onChange: { newInt in
                            verticalBlockSpacing = Double(newInt)
                            updateCombinedSliderFromComponents()
                            syncComputedCustomResolution()
                            refreshForDeviceChange()
                        },
                        onTapStep: { selectionHaptic.selectionChanged() }
                    )

                    PixelStepperControl(
                        title: "Ширина",
                        value: Int(horizontalBlockSpacing),
                        range: -120...120,
                        pillBackground: theme.pillBackground,
                        accentColor: theme.accent,
                        onChange: { newInt in
                            horizontalBlockSpacing = Double(newInt)
                            updateCombinedSliderFromComponents()
                            syncComputedCustomResolution()
                            refreshForDeviceChange()
                        },
                        onTapStep: { selectionHaptic.selectionChanged() }
                    )

                    PixelStepperControl(
                        title: "Оба",
                        titleColor: theme.accent,
                        value: Int(combinedBlockSpacing),
                        range: -120...120,
                        pillBackground: theme.pillBackground,
                        accentColor: theme.accent,
                        onChange: { newInt in
                            applyCombinedSliderChange(Double(newInt))
                        },
                        onTapStep: { selectionHaptic.selectionChanged() }
                    )
                }

                HStack {
                    Text("База: \(Int(base.width))×\(Int(base.height))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Text("Итого: \(Int(result.width)) × \(Int(result.height))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                        .monospacedDigit()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(theme.pillBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    var sourcesSection: some View {
        Section(header: Text(isDialerEditor ? "Ресурсы" : "Каталог и ресурсы")) {
            if !isDialerEditor {
                ZStack(alignment: .leading) {
                    NavigationLink(destination: PasscodeExploreView(mgr: mgr) { url in
                        Task { @MainActor in self.lastImportedURL = url; self.importFile(url: url, forceWideZero: self.isBigFormat) }
                    }) { EmptyView() }.opacity(0)
                    HStack(spacing: 12) {
                        badgeRowLabel("Каталог тем пароля", icon: "square.grid.2x2.fill", tint: .blue)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                }.listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
            }

            Button {
                hapticThrottler.impact(lightHaptic); showFilePicker = true
            } label: {
                badgeRowLabel(isDialerEditor ? "Импорт темы .dialthm" : "Импорт темы .passthm", icon: "square.and.arrow.down.fill", tint: .indigo)
            }

            if !isDialerEditor {
                Button {
                    hapticThrottler.impact(lightHaptic); loadSystemTelephonyUIIntoPreview()
                } label: {
                    badgeRowLabel("Загрузить текущие из TelephonyUI", icon: "iphone.and.arrow.forward", tint: .green)
                }
            }

            if !calibration.makeCirclesEnabled {
                Button {
                    hapticThrottler.impact(lightHaptic); showPicker = true
                } label: {
                    badgeRowLabel("Добавить изображение", icon: "photo.badge.plus", tint: .teal)
                }
            } else {
                Button {
                    showUnifiedPhotoPicker = true; hapticThrottler.impact(lightHaptic)
                } label: {
                    badgeRowLabel(isDialerEditor ? "Заполнить 12 кружков" : "Заполнить 10 кружков", icon: "photo.stack.fill", tint: .blue)
                }
            }

            Button {
                hapticThrottler.impact(lightHaptic); let targetMode = !calibration.makeCirclesEnabled
                withAnimation(PasscodeFluidSpring.smooth) { performResetSelection(); calibration.makeCirclesEnabled = targetMode; if targetMode { calibration.setupInitialCircles(keyIDs: allCircleKeyIDs) } }
                if targetMode { updateCirclePreview() } else { updatePreview() }
            } label: {
                badgeRowLabel(calibration.makeCirclesEnabled ? "Перейти в режим изображения" : "Перейти в режим кружков", icon: calibration.makeCirclesEnabled ? "rectangle.portrait.fill" : "circle.grid.3x3.fill", tint: .cyan)
            }
        }
    }

    @ViewBuilder
    var circlesManagementSection: some View {
        let hasImagesInCircles = calibration.makeCirclesEnabled && (calibration.unifiedCircleImage != nil || calibration.circleLayers.contains(where: { $1.image != nil }))
        if hasImagesInCircles && !calibration.circleOrder.isEmpty {
            let filledCount = calibration.circleLayers.values.filter { $0.image != nil }.count
            Section(header: Text("УПРАВЛЕНИЕ СЛОЯМИ")) {
                DisclosureGroup(isExpanded: $isLayersExpanded.animation(PasscodeFluidSpring.smooth)) {
                    ForEach(calibration.circleOrder, id: \.self) { keyID in
                        if let layer = calibration.circleLayers[keyID] {
                            let isSelected = editAllLayers ? (layer.image != nil) : (calibration.activeCircleKey == keyID)
                            HStack(spacing: 12) {
                                Image(systemName: "line.3.horizontal").foregroundStyle(theme.accent).font(.system(size: 16, weight: .medium)).frame(width: 28, height: 28)
                                if let img = layer.image {
                                    Image(uiImage: img).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(Circle()).overlay(Circle().stroke(isSelected ? theme.accent : theme.canvasBorder, lineWidth: isSelected ? 2.2 : 1))
                                } else {
                                    ZStack { Circle().fill(theme.pillBackground).frame(width: 44, height: 44); Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).foregroundStyle(.secondary) }
                                    .overlay(Circle().stroke(isSelected ? theme.accent : Color.clear, lineWidth: 2)).contentShape(Circle()).onTapGesture { handleCircleSlotTap(id: keyID, forcePicker: true) }
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Кружок \(keyID)").font(.subheadline.weight(.semibold)).foregroundStyle(isSelected ? theme.accent : Color.primary)
                                    Text(layer.image != nil ? String(format: "Масштаб: %.2fx · Прозрачность: %.0f%%", layer.zoomScale, layer.opacity * 100) : "Пустой слот").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                                }
                                Spacer()
                                if layer.image != nil {
                                    Button(role: .destructive) {
                                        saveUndoSnapshot(); var mutableLayer = layer; mutableLayer.image = nil; mutableLayer.uncroppedImage = nil; mutableLayer.cropRemoved = false
                                        calibration.circleLayers[keyID] = mutableLayer; updateCirclePreview(); hapticThrottler.impact(mediumHaptic)
                                    } label: { Image(systemName: "trash").font(.system(size: 16, weight: .medium)).foregroundStyle(.red).frame(width: 32, height: 32).contentShape(Rectangle()) }.buttonStyle(PasscodeFluidPressButtonStyle(scaleAmount: 0.90))
                                }
                            }.padding(.vertical, 3).contentShape(Rectangle()).onTapGesture { withAnimation(PasscodeFluidSpring.snappy) { calibration.activeCircleKey = keyID; calibration.syncToActiveCircleLayer() }; selectionHaptic.selectionChanged() }
                        }
                    }.onMove { sourceIndices, destinationIndex in
                        saveUndoSnapshot(); var oldOrder = calibration.circleOrder; oldOrder.move(fromOffsets: sourceIndices, toOffset: destinationIndex)
                        var newLayers: [String: CircleCanvasLayer] = [:], newOrder: [String] = []
                        for (index, oldKeyID) in oldOrder.enumerated() {
                            let newKeyID = isDialerEditor ? allCircleKeyIDs[index] : String(index == 9 ? 0 : index + 1)
                            newOrder.append(newKeyID)
                            if var layer = calibration.circleLayers[oldKeyID] { layer.keyID = newKeyID; newLayers[newKeyID] = layer }
                        }
                        calibration.circleOrder = newOrder; calibration.circleLayers = newLayers
                        if let activeKey = calibration.activeCircleKey, let idx = oldOrder.firstIndex(of: activeKey) {
                            calibration.activeCircleKey = isDialerEditor ? allCircleKeyIDs[idx] : String(idx == 9 ? 0 : idx + 1); calibration.syncToActiveCircleLayer()
                        }
                        hapticThrottler.impact(mediumHaptic); updateCirclePreview()
                    }
                } label: { HStack(spacing: 10) { badgeRowLabel("Слои", icon: "square.3.layers.3d.down.right", tint: .blue); Spacer(); frostedCapsuleBadge(text: "\(filledCount)/\(allCircleKeyIDs.count)") } }
            }
        }
    }

    @ViewBuilder
    var layersManagementSection: some View {
        if !calibration.layers.isEmpty && !calibration.isNarrowZeroMode && !calibration.makeCirclesEnabled {
            Section(header: Text("УПРАВЛЕНИЕ СЛОЯМИ")) {
                DisclosureGroup(isExpanded: $isLayersExpanded.animation(PasscodeFluidSpring.smooth)) {
                    ForEach(Array(calibration.layers.enumerated()), id: \.element.id) { index, layer in
                        let isSelected = editAllLayers || (calibration.activeLayerId == layer.id)
                        HStack(spacing: 12) {
                            Image(systemName: "line.3.horizontal").foregroundStyle(theme.accent).font(.system(size: 16, weight: .medium)).frame(width: 28, height: 28)
                            Image(uiImage: layer.image).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(isSelected ? theme.accent : theme.canvasBorder, lineWidth: isSelected ? 2.2 : 1))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Слой \(index + 1)").font(.subheadline.weight(.semibold)).foregroundStyle(isSelected ? theme.accent : Color.primary)
                                Text(String(format: "Масштаб: %.2fx · Прозрачность: %.0f%%", layer.zoomScale, layer.opacity * 100)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer()
                            Button(role: .destructive) { deleteLayer(id: layer.id) } label: { Image(systemName: "minus.circle.fill").font(.system(size: 20)).foregroundStyle(.red).frame(width: 32, height: 32).contentShape(Rectangle()) }.buttonStyle(PasscodeFluidPressButtonStyle(scaleAmount: 0.90))
                        }.padding(.vertical, 3).contentShape(Rectangle()).onTapGesture { withAnimation(PasscodeFluidSpring.snappy) { calibration.activeLayerId = layer.id }; selectionHaptic.selectionChanged() }
                    }.onMove { sourceIndices, destinationIndex in saveUndoSnapshot(); calibration.layers.move(fromOffsets: sourceIndices, toOffset: destinationIndex); hapticThrottler.impact(mediumHaptic); updatePreview() }
                } label: { HStack(spacing: 10) { badgeRowLabel("Слои", icon: "square.3.layers.3d.down.right", tint: .blue); Spacer(); frostedCapsuleBadge(text: "\(calibration.layers.count)") } }
            }
        }
    }

    @ViewBuilder
    var interactivePreviewSection: some View {
        let hasImageForCircles = calibration.isUnifiedCirclesMode ? (calibration.unifiedCircleImage != nil) : calibration.circleLayers.values.contains(where: { $0.image != nil })
        let hasEditableContent = (!calibration.layers.isEmpty && calibration.activeLayerId != nil && !calibration.makeCirclesEnabled) || (calibration.makeCirclesEnabled && hasImageForCircles)

        Section(header: HStack { Text("Интерактивное превью"); Spacer(); frostedCapsuleBadge(text: displayDeviceLabel) }) {
            customResolutionSection

            if calibration.isCustomPhotoLoaded && !calibration.isNarrowZeroMode && !calibration.makeCirclesEnabled {
                VStack(spacing: 12) {
                    Toggle("Растянуть", isOn: $calibration.smartCropEnabled).font(.subheadline).tintCompat(theme.accent).padding(.vertical, 2)
                    Button {
                        hapticThrottler.impact(mediumHaptic); withAnimation(PasscodeFluidSpring.smooth) { editAllLayers = true; convertToCirclesMode() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "circle.grid.3x3.fill")
                            Text("Нарезать на кружочки")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .compatibleTintBackground(theme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(PasscodeFluidPressButtonStyle())
                }
            }
            if calibration.makeCirclesEnabled && hasImageForCircles {
                let cropRemovedBinding = Binding<Bool>(
                    get: { calibration.isUnifiedCirclesMode ? calibration.unifiedCropRemoved : (calibration.activeCircleKey.flatMap { calibration.circleLayers[$0]?.cropRemoved } ?? false) },
                    set: { newValue in
                        saveUndoSnapshot()
                        withAnimation(PasscodeFluidSpring.snappy) {
                            if editAllLayers || calibration.isUnifiedCirclesMode {
                                calibration.unifiedCropRemoved = newValue; var updated = calibration.circleLayers; for k in updated.keys { updated[k]?.cropRemoved = newValue }; calibration.circleLayers = updated
                            } else if let keyID = calibration.activeCircleKey { calibration.circleLayers[keyID]?.cropRemoved = newValue }
                        }
                        updateCirclePreview(); hapticThrottler.impact(mediumHaptic)
                    }
                )
                Toggle("Выключить обрезку", isOn: cropRemovedBinding).font(.subheadline).tintCompat(theme.accent).padding(.vertical, 2)
            }
            if calibration.makeCirclesEnabled && isImportedPassthmMode {
                Toggle("Формат small", isOn: $isSmallFormat).font(.subheadline).tintCompat(theme.accent).padding(.vertical, 2)
                    .compatibleOnChange(of: isSmallFormat) { _, newValue in
                        saveUndoSnapshot(); hapticThrottler.impact(lightHaptic); let targetZoom: CGFloat = newValue ? 0.65 : 1.0
                        withAnimation(PasscodeFluidSpring.smooth) {
                            calibration.zoomScale = targetZoom
                            if !calibration.isUnifiedCirclesMode { var updated = calibration.circleLayers; for k in updated.keys { updated[k]?.zoomScale = targetZoom }; calibration.circleLayers = updated }
                        }
                        updateCirclePreview()
                    }
            }
            if calibration.makeCirclesEnabled && hasImageForCircles {
                Button {
                    hapticThrottler.impact(mediumHaptic); withAnimation(PasscodeFluidSpring.smooth) { editAllLayers = false; convertToImageModeFromCircles() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.fill")
                        Text("Превратить в изображение")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .compatibleTintBackground(theme.accent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(PasscodeFluidPressButtonStyle())
                .padding(.vertical, 4)
            }

            ZStack {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { row in HStack(spacing: 0) { ForEach(0..<3, id: \.self) { col in overlayCircleKey(id: "\(row * 3 + col + 1)") } } }
                    if isDialerEditor {
                        HStack(spacing: 0) {
                            ForEach(["*", "0", "#"], id: \.self) { overlayCircleKey(id: $0) }
                        }
                    } else {
                        HStack(spacing: 0) { Spacer(minLength: 0); overlayCircleKey(id: "0"); Spacer(minLength: 0) }
                    }
                }.background(theme.canvasBackground).opacity(calibration.makeCirclesEnabled ? 1.0 : 0.0).allowsHitTesting(calibration.makeCirclesEnabled && !isEditExpanded)

                if !calibration.makeCirclesEnabled { imageModeInteractiveTilesGridView.background(theme.canvasBackground) }

                ZStack {
                    let cropRem = calibration.isUnifiedCirclesMode ? calibration.unifiedCropRemoved : (calibration.activeCircleKey.flatMap { calibration.circleLayers[$0]?.cropRemoved } ?? false)
                    if calibration.isUnifiedCirclesMode, let unifiedImg = calibration.unifiedCircleImage {
                        interactiveCirclesGridView(image: unifiedImg, isUnified: true, keyID: nil, cropRemoved: cropRem)
                    } else {
                        ForEach(allCircleKeyIDs, id: \.self) { keyID in
                            if let layer = calibration.circleLayers[keyID], let img = layer.image { interactiveCirclesGridView(image: img, isUnified: false, keyID: keyID, cropRemoved: layer.cropRemoved) }
                        }
                    }
                }.clipped().opacity(calibration.makeCirclesEnabled ? 1.0 : 0.0).allowsHitTesting(false)

                if !calibration.isNarrowZeroMode && calibration.isInteracting {
                    ZStack {
                        if calibration.showGuideX { Rectangle().fill(theme.snapGuide).frame(width: 1.2).ignoresSafeArea().transition(.opacity) }
                        if calibration.showGuideY { Rectangle().fill(theme.snapGuide).frame(height: 1.2).ignoresSafeArea().transition(.opacity) }
                    }.animation(PasscodeFluidSpring.interactive, value: calibration.showGuideX).animation(PasscodeFluidSpring.interactive, value: calibration.showGuideY).allowsHitTesting(false)
                }

                if isEditExpanded {
                    appleNativeTransformOverlay.clipped().animation(canvasTransformAnimation, value: [calibration.offsetX, calibration.offsetY, calibration.zoomScale, calibration.stretchX, calibration.stretchY, calibration.rotationAngle]).transition(.opacity)
                }
            }
            .coordinateSpace(name: "PreviewCanvasSpace").aspectRatio(previewCanvasSize.width / previewCanvasSize.height, contentMode: .fit)
            .frame(maxWidth: 220 * uiScaleFactor).clipped().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(isEditExpanded ? theme.accent.opacity(0.35) : theme.canvasBorder, lineWidth: 1))
            .shadow(color: .black.opacity(theme.isDark ? 0.24 : 0.07), radius: 10, x: 0, y: 4)
            .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 12)

            if hasEditableContent {
                DisclosureGroup("Редактировать", isExpanded: $isEditExpanded.animation(PasscodeFluidSpring.smooth)) {
                    VStack(alignment: .leading, spacing: 16) {
                        MovePad(); undoRedoBarView; Divider()
                        let totalLayersCount = calibration.makeCirclesEnabled ? (calibration.isUnifiedCirclesMode ? (calibration.unifiedCircleImage != nil ? 1 : 0) : calibration.circleLayers.values.filter { $0.image != nil }.count) : calibration.layers.count
                        if totalLayersCount >= 2 {
                            Toggle("Редактировать все слои", isOn: $editAllLayers.animation(PasscodeFluidSpring.snappy)).font(.subheadline).tintCompat(theme.accent).padding(.bottom, 4)
                        }

                        let opacityBinding = Binding<CGFloat>(
                            get: { calibration.opacity },
                            set: { newVal in
                                setAllLayersOpacity(newVal)
                                if calibration.makeCirclesEnabled { scheduleDelayedCirclePreviewUpdate() } else { scheduleDelayedPreviewUpdate() }
                            }
                        )

                        sliderControl(title: "Прозрачность", value: opacityBinding, in: 0.0...1.0, step: 0.01, onEditingChanged: { editing in
                            if editing { recordGestureSnapshotIfNeeded() } else { calibration.isInteracting = false; endGestureHistoryRecording(); if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() } }
                        }, formatter: { String(format: "%.0f%%", $0 * 100) })

                        VStack(spacing: 10) {
                            Button {
                                saveUndoSnapshot()
                                calibration.isInteracting = false
                                withAnimation(PasscodeFluidSpring.smooth) { resetCalibrationParameters() }
                                hapticThrottler.impact(mediumHaptic)
                                if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.counterclockwise")
                                    Text("Сбросить калибровку")
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.orange)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(Color.orange.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(PasscodeFluidPressButtonStyle())

                            Button {
                                hapticThrottler.impact(mediumHaptic)
                                withAnimation(PasscodeFluidSpring.smooth) { performResetSelection() }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "trash")
                                    Text("Удалить всё")
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(Color.red.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(PasscodeFluidPressButtonStyle())
                        }.padding(.top, 4)
                    }.padding(.vertical, 8)
                }
            }
        }
    }

    @ViewBuilder
    var imageModeInteractiveTilesGridView: some View {
        GeometryReader { proxy in
            let previewWidth = proxy.size.width, previewHeight = proxy.size.height
            let keyWidth = previewWidth / 3.0, keyHeight = previewHeight / 4.0
            let scaleX = previewWidth / previewCanvasSize.width, scaleY = previewHeight / previewCanvasSize.height
            let isOverlayKeysHidden = (calibration.isInteracting || (calibration.isCustomPhotoLoaded && !calibration.isNarrowZeroMode))
            let circleDiameter: CGFloat = 55.0 * uiScaleFactor

            ZStack {
                ForEach(allCircleKeyIDs, id: \.self) { id in
                    let position = gridPosition(for: id)
                    let isWideZero = !isDialerEditor && id == "0"
                    let tileWidth = isWideZero ? previewWidth : keyWidth, tileHeight = keyHeight
                    let tileCenterX = isWideZero ? (previewWidth / 2.0) : ((CGFloat(position.column) + 0.5) * keyWidth)
                    let tileCenterY = (CGFloat(position.row) + 0.5) * keyHeight
                    let press = circlePressPhysics(for: id)

                    ZStack {
                        Circle().fill(press.isPressed ? theme.keypadCirclePressedFill : theme.keypadCircleFill).frame(width: circleDiameter, height: circleDiameter).shadow(color: theme.keypadCircleShadow, radius: 2.5 * uiScaleFactor, x: 0, y: 2 * uiScaleFactor).overlay(Circle().stroke(LinearGradient(colors: theme.keypadCircleRim, startPoint: .top, endPoint: .bottom), lineWidth: 0.8 * uiScaleFactor))
                        ZStack {
                            ForEach(calibration.layers) { layer in
                                let isActive = (layer.id == calibration.activeLayerId)
                                let zoom = sanitizeScaleFactor(isActive ? calibration.zoomScale : layer.zoomScale, fallback: 1.0, minValue: 0.01)
                                let sx = sanitizeScaleFactor(isActive ? calibration.stretchX : layer.stretchX)
                                let sy = sanitizeScaleFactor(isActive ? calibration.stretchY : layer.stretchY)
                                let ox = isActive ? calibration.offsetX : layer.offsetX, oy = isActive ? calibration.offsetY : layer.offsetY
                                let rot = isActive ? calibration.rotationAngle : layer.rotationAngle, opac = isActive ? calibration.opacity : layer.opacity

                                Image(uiImage: layer.image).resizable().opacity(opac).frame(width: previewWidth, height: previewHeight)
                                    .scaleEffect(x: zoom * sx, y: zoom * sy).rotationEffect(.degrees(Double(rot)))
                                    .position(x: tileWidth / 2.0 + (previewWidth / 2.0 - tileCenterX) + ox * scaleX, y: tileHeight / 2.0 + (previewHeight / 2.0 - tileCenterY) + oy * scaleY)
                                    .animation(canvasTransformAnimation, value: [ox, oy, zoom, sx, sy, rot, opac])
                            }
                            if !isOverlayKeysHidden, let slotImg = cachedKeyImages[id] {
                                Image(uiImage: slotImg).resizable().scaledToFit().scaleEffect(0.85).frame(width: tileWidth, height: tileHeight)
                            }
                        }.frame(width: tileWidth + 0.4, height: tileHeight + 0.4).clipped()
                        pressGlowOverlay(cornerRadius: circleDiameter / 2.0, isPressed: press.isPressed).frame(width: circleDiameter, height: circleDiameter)
                    }
                    .frame(width: tileWidth, height: tileHeight).opacity(press.opacity).scaleEffect(x: press.scaleX, y: press.scaleY, anchor: press.anchor).offset(press.offset)
                    .animation(press.isPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: pressedCircleDrag)
                    .animation(press.isPressed ? PasscodeFluidSpring.pressExpand : PasscodeFluidSpring.liquid, value: press.isPressed)
                    .animation(press.isPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: press.opacity)
                    .position(x: tileCenterX, y: tileCenterY).zIndex(press.isPressed ? 10 : 0).allowsHitTesting(false)
                }

                if !isEditExpanded {
                    VStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { row in HStack(spacing: 0) { ForEach(0..<3, id: \.self) { col in
                            let keyID = "\(row * 3 + col + 1)"
                            Color.clear.frame(width: keyWidth, height: keyHeight).contentShape(Rectangle()).gesture(makeImageTilePressGesture(for: keyID))
                        } } }
                        if isDialerEditor {
                            HStack(spacing: 0) {
                                ForEach(["*", "0", "#"], id: \.self) { keyID in
                                    Color.clear.frame(width: keyWidth, height: keyHeight).contentShape(Rectangle()).gesture(makeImageTilePressGesture(for: keyID))
                                }
                            }
                        } else {
                            Color.clear.frame(width: previewWidth, height: keyHeight).contentShape(Rectangle()).gesture(makeImageTilePressGesture(for: "0"))
                        }
                    }
                }
            }
        }.allowsHitTesting(!isEditExpanded)
    }

    func makeImageTilePressGesture(for id: String) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { value in
            guard !isEditExpanded else { return }
            if pressedCircleKeyID != id { recoilDipTask?.cancel(); recoilDipKeyID = nil; pressedCircleKeyID = id; selectionHaptic.selectionChanged() }
            pressedCircleDrag = value.translation
        }.onEnded { value in handleCirclePressEnded(for: id, translation: value.translation, triggerSlotTapOnShortPress: false) }
    }

    @ViewBuilder
    var undoRedoBarView: some View {
        HStack(spacing: 12) {
            PasscodeFrostedElasticCapsuleButton(
                isDark: theme.isDark,
                isDisabled: undoStack.isEmpty,
                baseScaleX: 1.022,
                baseScaleY: 1.075,
                stretchX: 0.045,
                stretchY: 0.290,
                isParentScrollLocked: $isElasticButtonInteracting,
                onTap: { performUndo() }
            ) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.hudText)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }

            PasscodeFrostedElasticCapsuleButton(
                isDark: theme.isDark,
                isDisabled: redoStack.isEmpty,
                baseScaleX: 1.022,
                baseScaleY: 1.075,
                stretchX: 0.045,
                stretchY: 0.290,
                isParentScrollLocked: $isElasticButtonInteracting,
                onTap: { performRedo() }
            ) {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.hudText)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
        }
    }

    @ViewBuilder
    func MovePad() -> some View {
        let normX = CGFloat(tanh(Double(movePadLiquidDrag.width / 80.0))), normY = CGFloat(tanh(Double(movePadLiquidDrag.height / 60.0)))
        let dragMagnitude = min(1.0, hypot(normX, normY))
        let basePressScale: CGFloat = isMovePadPressed ? (1.018 + dragMagnitude * 0.024) : 1.0
        let stretchX: CGFloat = isMovePadPressed ? (basePressScale + abs(normX) * 0.042) : 1.0
        let stretchY: CGFloat = isMovePadPressed ? (basePressScale + abs(normY) * 0.052) : 1.0

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Панель управления").font(.subheadline).foregroundStyle(.secondary).lineLimit(1).layoutPriority(0)
                Spacer(minLength: 4)
                frostedCapsuleBadge(text: "X: \(Int(round(calibration.offsetX))) Y: \(Int(round(calibration.offsetY))) · \(String(format: "%.2fx", calibration.zoomScale)) · \(Int(round(calibration.rotationAngle)))°").layoutPriority(1)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isMovePadPressed ? theme.trackpadActiveSurface : theme.trackpadSurface)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(isMovePadPressed ? theme.accent.opacity(0.65) : theme.trackpadBorder, lineWidth: isMovePadPressed ? 1.4 : 1.0))
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .scaleEffect(x: stretchX, y: stretchY, anchor: UnitPoint(x: 0.5 - Double(normX) * 0.24, y: 0.5 - Double(normY) * 0.24))
                    .offset(x: normX * 5.0, y: normY * 4.5)
                    .animation(isMovePadPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: movePadLiquidDrag)
                    .animation(isMovePadPressed ? PasscodeFluidSpring.pressExpand : PasscodeFluidSpring.liquid, value: isMovePadPressed)
            }
            .frame(height: 132).frame(maxWidth: .infinity).contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    if !isMovePadPressed { selectionHaptic.selectionChanged() }
                    recordGestureSnapshotIfNeeded(); isMovePadPressed = true; calibration.isInteracting = true; movePadLiquidDrag = value.translation
                    let start = gestureStartOffset ?? CGPoint(x: calibration.offsetX, y: calibration.offsetY)
                    if gestureStartOffset == nil { gestureStartOffset = start }
                    let scaleFactor: CGFloat = calibration.makeCirclesEnabled ? 0.3 : 2.5
                    let rawX = start.x + (value.translation.width * scaleFactor), rawY = start.y + (value.translation.height * scaleFactor)
                    let snapped = snapOffsetCoordinates(rawX: rawX, rawY: rawY, isCircles: calibration.makeCirclesEnabled)
                    applyOffsetUpdate(newX: snapped.x, newY: snapped.y)
                }.onEnded { _ in finishTrackpadGesture() }
            )
            .simultaneousGesture(
                MagnificationGesture().onChanged { value in
                    recordGestureSnapshotIfNeeded(); isMovePadPressed = true; calibration.isInteracting = true
                    let startZoom = gestureStartZoom ?? calibration.zoomScale
                    if gestureStartZoom == nil { gestureStartZoom = startZoom }
                    let finalZoom = snapScaleValue(startZoom * value)
                    setAllLayersZoom(finalZoom); calibration.activeHudText = String(format: "Зум: %.2fx", calibration.zoomScale)
                }.onEnded { _ in finishTrackpadGesture() }
            )
            .simultaneousGesture(
                RotationGesture().onChanged { value in
                    recordGestureSnapshotIfNeeded(); isMovePadPressed = true; calibration.isInteracting = true
                    let startRot = gestureStartRotation ?? calibration.rotationAngle
                    if gestureStartRotation == nil { gestureStartRotation = startRot }
                    let angle = snapRotationAngle(startRot + value.degrees)
                    setAllLayersRotation(angle); calibration.activeHudText = String(format: "Угол: %.0f°", angle)
                }.onEnded { _ in finishTrackpadGesture() }
            )
        }
    }

    func finishTrackpadGesture() {
        gestureStartOffset = nil; gestureStartZoom = nil; gestureStartRotation = nil
        isMovePadPressed = false; movePadLiquidDrag = .zero
        calibration.showGuideX = false; calibration.showGuideY = false; calibration.activeHudText = nil; calibration.isInteracting = false
        endGestureHistoryRecording()
        if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() }
    }
}
