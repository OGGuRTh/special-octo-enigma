import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension PasscodeView {
    func refreshForDeviceChange() {
        if calibration.makeCirclesEnabled { updateCirclePreview() } else { reprocessLayersForCurrentDevice(); updatePreview() }
    }

    func circlePressPhysics(for id: String) -> (scaleX: CGFloat, scaleY: CGFloat, anchor: UnitPoint, offset: CGSize, opacity: CGFloat, isPressed: Bool) {
        guard !isEditExpanded else { return (1.0, 1.0, .center, .zero, 1.0, false) }
        guard pressedCircleKeyID == id else { return (1.0, 1.0, .center, .zero, (recoilDipKeyID == id) ? 0.70 : 1.0, false) }
        let rawX = Double(pressedCircleDrag.width) / 180.0, rawY = Double(pressedCircleDrag.height) / 180.0
        let signX: CGFloat = rawX >= 0 ? 1.0 : -1.0, signY: CGFloat = rawY >= 0 ? 1.0 : -1.0
        let pullX = CGFloat(pow(tanh(abs(rawX)), 1.35)), pullY = CGFloat(pow(tanh(abs(rawY)), 1.35))
        return (1.12 + pullX * 0.34 - pullY * 0.10, 1.12 + pullY * 0.34 - pullX * 0.10, UnitPoint(x: 0.5 - Double(signX * pullX) * 0.18, y: 0.5 - Double(signY * pullY) * 0.18), CGSize(width: signX * pullX * 2.0, height: signY * pullY * 2.0), 0.70 + (0.30 * min(1.0, CGFloat(tanh(hypot(pressedCircleDrag.width, pressedCircleDrag.height) / 38.0)))), true)
    }

    func handleCirclePressEnded(for id: String, translation: CGSize, triggerSlotTapOnShortPress: Bool) {
        let dist = hypot(translation.width, translation.height); pressedCircleKeyID = nil; pressedCircleDrag = .zero
        if dist > 16 {
            recoilDipTask?.cancel(); recoilDipKeyID = id
            recoilDipTask = Task { @MainActor in try? await Task.sleep(nanoseconds: 130_000_000); if !Task.isCancelled && recoilDipKeyID == id { recoilDipKeyID = nil } }
        } else {
            recoilDipKeyID = nil; if triggerSlotTapOnShortPress && !isEditExpanded && dist < 12 { handleCircleSlotTap(id: id, forcePicker: false) }
        }
    }

    @ViewBuilder
    func pressGlowOverlay(cornerRadius: CGFloat, isPressed: Bool) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(isPressed ? (theme.isDark ? 0.22 : 0.30) : 0.0))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(LinearGradient(colors: theme.keypadCircleRim, startPoint: .top, endPoint: .bottom), lineWidth: isPressed ? 1.1 : 0.0).opacity(isPressed ? 1.0 : 0.0))
            .allowsHitTesting(false)
    }

    func mutateLayers(circleMutation: (inout CircleCanvasLayer, Bool) -> Void, imageMutation: (inout CanvasLayer, Bool) -> Void) {
        guard editAllLayers else { return }
        if calibration.makeCirclesEnabled {
            let activeKey = calibration.activeCircleKey; var updated = calibration.circleLayers
            for k in updated.keys { if var layer = updated[k] { circleMutation(&layer, k == activeKey); updated[k] = layer } }
            calibration.circleLayers = updated
        } else {
            let activeId = calibration.activeLayerId; var updated = calibration.layers
            for i in updated.indices { imageMutation(&updated[i], updated[i].id == activeId) }
            calibration.layers = updated
        }
    }

    func setAllLayersZoom(_ newZoom: CGFloat) {
        let safeZoom = sanitizeScaleFactor(newZoom, fallback: 1.0, minValue: 0.01)
        calibration.zoomScale = safeZoom
        mutateLayers(circleMutation: { layer, _ in layer.zoomScale = safeZoom }, imageMutation: { layer, _ in layer.zoomScale = safeZoom })
    }

    func setAllLayersRotation(_ newAngle: CGFloat) {
        let safeAngle = newAngle.isNaN ? 0.0 : newAngle
        let delta = safeAngle - calibration.rotationAngle; calibration.rotationAngle = safeAngle
        mutateLayers(circleMutation: { layer, isActive in layer.rotationAngle = isActive ? safeAngle : (layer.rotationAngle + delta) }, imageMutation: { layer, isActive in layer.rotationAngle = isActive ? safeAngle : (layer.rotationAngle + delta) })
    }

    func setAllLayersOpacity(_ newOpacity: CGFloat) {
        let safeOp = max(0.0, min(1.0, newOpacity.isNaN ? 1.0 : newOpacity))
        calibration.opacity = safeOp
        mutateLayers(circleMutation: { layer, _ in layer.opacity = safeOp }, imageMutation: { layer, _ in layer.opacity = safeOp })
    }

    func setAllLayersStretch(axis: Axis, value: CGFloat) {
        let safeVal = sanitizeScaleFactor(value)
        if axis == .horizontal {
            calibration.stretchX = safeVal
            mutateLayers(
                circleMutation: { layer, _ in layer.stretchX = safeVal },
                imageMutation: { layer, _ in layer.stretchX = safeVal }
            )
        } else {
            calibration.stretchY = safeVal
            mutateLayers(
                circleMutation: { layer, _ in layer.stretchY = safeVal },
                imageMutation: { layer, _ in layer.stretchY = safeVal }
            )
        }
    }

    func applyOffsetUpdate(newX: CGFloat, newY: CGFloat) {
        let safeX = newX.isNaN ? 0.0 : newX
        let safeY = newY.isNaN ? 0.0 : newY
        let dx = safeX - calibration.offsetX, dy = safeY - calibration.offsetY
        calibration.offsetX = safeX; calibration.offsetY = safeY
        mutateLayers(circleMutation: { layer, isActive in
            layer.offsetX = isActive ? safeX : (layer.offsetX + dx); layer.offsetY = isActive ? safeY : (layer.offsetY + dy)
        }, imageMutation: { layer, isActive in
            layer.offsetX = isActive ? safeX : (layer.offsetX + dx); layer.offsetY = isActive ? safeY : (layer.offsetY + dy)
        })
        calibration.activeHudText = "X: \(Int(round(safeX)))  Y: \(Int(round(safeY)))"
    }

    func resetCalibrationParameters() {
        calibration.reset()
        mutateLayers(circleMutation: { layer, _ in
            layer.offsetX = 0; layer.offsetY = 0; layer.zoomScale = 1.0; layer.rotationAngle = 0; layer.opacity = 1.0; layer.stretchX = 1.0; layer.stretchY = 1.0
        }, imageMutation: { layer, _ in
            layer.offsetX = 0; layer.offsetY = 0; layer.zoomScale = 1.0; layer.rotationAngle = 0; layer.opacity = 1.0; layer.stretchX = 1.0; layer.stretchY = 1.0
        })
    }

    func snapRotationAngle(_ rawAngle: CGFloat) -> CGFloat {
        let safe = rawAngle.isNaN ? 0.0 : rawAngle
        let nearest45 = round(safe / 45.0) * 45.0
        if abs(safe - nearest45) <= 1.4 {
            if lastSnappedAngle != nearest45 { lastSnappedAngle = nearest45; hapticThrottler.impact(mediumHaptic) }
            return nearest45
        }
        let nearest5 = round(safe / 5.0) * 5.0
        if abs(safe - nearest5) <= 0.45 {
            if lastSnappedAngle != nearest5 { lastSnappedAngle = nearest5; selectionHaptic.selectionChanged() }
            return nearest5
        }
        lastSnappedAngle = nil; return safe
    }

    func snapScaleValue(_ rawScale: CGFloat) -> CGFloat {
        let clamped = max(minScaleLimit, min(maxScaleLimit, sanitizeScaleFactor(rawScale, fallback: 1.0, minValue: minScaleLimit)))
        if clamped <= 3.0 {
            let nearestHalf = round(clamped / 0.5) * 0.5
            if abs(clamped - nearestHalf) <= 0.012 {
                if lastSnappedScale != nearestHalf { lastSnappedScale = nearestHalf; selectionHaptic.selectionChanged() }
                return nearestHalf
            }
        }
        lastSnappedScale = nil; return clamped
    }

    func snapOffsetCoordinates(rawX: CGFloat, rawY: CGFloat, isCircles: Bool) -> (x: CGFloat, y: CGFloat) {
        var finalX = rawX.isNaN ? 0.0 : rawX
        var finalY = rawY.isNaN ? 0.0 : rawY
        let threshold: CGFloat = isCircles ? 2.5 : 5.5
        if abs(finalX) <= threshold { finalX = 0; if !calibration.showGuideX { calibration.showGuideX = true }; if lastSnappedOffsetX != 0 { lastSnappedOffsetX = 0; selectionHaptic.selectionChanged() } }
        else { if calibration.showGuideX { calibration.showGuideX = false }; lastSnappedOffsetX = nil }
        if abs(finalY) <= threshold { finalY = 0; if !calibration.showGuideY { calibration.showGuideY = true }; if lastSnappedOffsetY != 0 { lastSnappedOffsetY = 0; selectionHaptic.selectionChanged() } }
        else { if calibration.showGuideY { calibration.showGuideY = false }; lastSnappedOffsetY = nil }
        return (finalX, finalY)
    }

    func currentHistorySnapshot() -> CanvasHistorySnapshot {
        CanvasHistorySnapshot(layers: calibration.layers, activeLayerId: calibration.activeLayerId, circleLayers: calibration.circleLayers, circleOrder: calibration.circleOrder, activeCircleKey: calibration.activeCircleKey, zoomScale: calibration.zoomScale, offsetX: calibration.offsetX, offsetY: calibration.offsetY, rotationAngle: calibration.rotationAngle, opacity: calibration.opacity, stretchX: calibration.stretchX, stretchY: calibration.stretchY, smartCropEnabled: calibration.smartCropEnabled, unifiedCropRemoved: calibration.unifiedCropRemoved)
    }

    func saveUndoSnapshot() {
        undoStack.append(currentHistorySnapshot()); if undoStack.count > 40 { undoStack.removeFirst() }; redoStack.removeAll()
    }

    func recordGestureSnapshotIfNeeded() {
        if !isRecordingGestureHistory { saveUndoSnapshot(); isRecordingGestureHistory = true }
    }

    func endGestureHistoryRecording() {
        isRecordingGestureHistory = false; activeHandle = .none; isMovePadPressed = false; movePadLiquidDrag = .zero
        gestureLockedCenter = nil; gestureLockedBaseSize = nil; lastSnappedAngle = nil; lastSnappedScale = nil; lastSnappedOffsetX = nil; lastSnappedOffsetY = nil
    }

    func applyHistorySnapshot(_ snapshot: CanvasHistorySnapshot) {
        calibration.isInteracting = false
        withAnimation(PasscodeFluidSpring.smooth) {
            calibration.layers = snapshot.layers; calibration.activeLayerId = snapshot.activeLayerId
            calibration.circleLayers = snapshot.circleLayers; calibration.circleOrder = snapshot.circleOrder
            calibration.activeCircleKey = snapshot.activeCircleKey; calibration.zoomScale = sanitizeScaleFactor(snapshot.zoomScale, fallback: 1.0, minValue: 0.01)
            calibration.offsetX = snapshot.offsetX; calibration.offsetY = snapshot.offsetY
            calibration.rotationAngle = snapshot.rotationAngle; calibration.opacity = snapshot.opacity
            calibration.stretchX = sanitizeScaleFactor(snapshot.stretchX); calibration.stretchY = sanitizeScaleFactor(snapshot.stretchY)
            calibration.smartCropEnabled = snapshot.smartCropEnabled; calibration.unifiedCropRemoved = snapshot.unifiedCropRemoved
        }
        if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() }
    }

    func performUndo() { guard let prev = undoStack.popLast() else { return }; redoStack.append(currentHistorySnapshot()); hapticThrottler.impact(lightHaptic); applyHistorySnapshot(prev) }
    func performRedo() { guard let next = redoStack.popLast() else { return }; undoStack.append(currentHistorySnapshot()); hapticThrottler.impact(lightHaptic); applyHistorySnapshot(next) }

    func loadSavedCustomLanguages() {
        for code in savedCustomLanguagesData.split(separator: ",").map(String.init) {
            let formattedName = "Свой (\(code.uppercased()))"
            if !availableLanguages.contains(where: { $1 == code }) { availableLanguages.append((formattedName, code)) }
        }
    }

    func autoDetectLanguageIfNeeded() {
        let validCodes = availableLanguages.map(\.1)
        if !validCodes.contains(selectedLanguage) && selectedLanguage != "custom" && !selectedLanguage.isEmpty {
            let currentLang = selectedLanguage; selectedLanguage = "custom"
            savedCustomLanguagesData = savedCustomLanguagesData.isEmpty ? currentLang : "\(savedCustomLanguagesData),\(currentLang)"
            loadSavedCustomLanguages(); selectedLanguage = currentLang
        }
    }

    func saveCustomLanguage(code: String) {
        var customCodes = savedCustomLanguagesData.split(separator: ",").map(String.init)
        if !customCodes.contains(code) { customCodes.append(code); savedCustomLanguagesData = customCodes.joined(separator: ",") }
    }

    nonisolated static func decodeImagesMap(from keysData: [String: Data]) -> [String: UIImage] {
        keysData.compactMapValues { UIImage(data: $0) }
    }
}
