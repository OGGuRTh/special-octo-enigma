import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension PasscodeView {
    @ViewBuilder
    func appleSidePillHandle(isHorizontalEdge: Bool, rotation: CGFloat, handleType: ActiveTransformHandle, boxSize: CGSize) -> some View {
        let isThisActive = (activeHandle == handleType)
        let edgeLength = isHorizontalEdge ? boxSize.width : boxSize.height
        let baseLength: CGFloat = min(22.0, max(12.0, edgeLength * 0.25))
        let length = isThisActive ? (baseLength + 5.0) : baseLength
        let thickness: CGFloat = isThisActive ? 6.5 : 5.0
        ZStack {
            Capsule(style: .continuous)
                .fill(isThisActive ? theme.accent : Color.white)
                .frame(width: isHorizontalEdge ? length : thickness, height: isHorizontalEdge ? thickness : length)
                .overlay(Capsule(style: .continuous).stroke(isThisActive ? Color.white : theme.accent, lineWidth: 1.5))
                .shadow(color: .black.opacity(0.22), radius: 2, x: 0, y: 1)
                .rotationEffect(.degrees(Double(rotation)))
        }
        .scaleEffect(isThisActive ? 1.10 : 1.0).animation(PasscodeFluidSpring.interactive, value: isThisActive).frame(width: 36, height: 36).contentShape(Rectangle())
    }

    @ViewBuilder
    func appleCornerActionKnob(systemImage: String, handleType: ActiveTransformHandle, boxSize: CGSize) -> some View {
        let isThisActive = (activeHandle == handleType)
        let visualDiameter: CGFloat = min(20.0, max(15.0, min(boxSize.width, boxSize.height) * 0.23))
        ZStack {
            Circle().fill(isThisActive ? theme.accent : Color.white).frame(width: visualDiameter, height: visualDiameter)
                .overlay(Circle().stroke(isThisActive ? Color.white : theme.accent, lineWidth: 1.6)).shadow(color: .black.opacity(0.24), radius: 2.5, x: 0, y: 1.2)
            Image(systemName: systemImage).font(.system(size: visualDiameter * 0.48, weight: .bold)).foregroundStyle(isThisActive ? Color.white : theme.accent)
        }
        .scaleEffect(isThisActive ? 1.15 : 1.0).animation(PasscodeFluidSpring.interactive, value: isThisActive).frame(width: 36, height: 36).contentShape(Rectangle())
    }

    func rotatedPoint(localX: CGFloat, localY: CGFloat, center: CGPoint, radians: Double) -> CGPoint {
        CGPoint(x: center.x + localX * CGFloat(cos(radians)) - localY * CGFloat(sin(radians)), y: center.y + localX * CGFloat(sin(radians)) + localY * CGFloat(cos(radians)))
    }

    func computeLayerTightScreenGeometry(for layer: CanvasLayer, isCurrentActive: Bool, previewSize: CGSize) -> (center: CGPoint, size: CGSize, unscaledSize: CGSize, rotation: CGFloat) {
        let previewWidth = previewSize.width, previewHeight = previewSize.height
        let scaleX = previewWidth / previewCanvasSize.width, scaleY = previewHeight / previewCanvasSize.height
        let lZoom = sanitizeScaleFactor(isCurrentActive ? calibration.zoomScale : layer.zoomScale, fallback: 1.0, minValue: 0.01)
        let lStretchX = sanitizeScaleFactor(isCurrentActive ? calibration.stretchX : layer.stretchX)
        let lStretchY = sanitizeScaleFactor(isCurrentActive ? calibration.stretchY : layer.stretchY)
        let lOffsetX = isCurrentActive ? calibration.offsetX : layer.offsetX
        let lOffsetY = isCurrentActive ? calibration.offsetY : layer.offsetY
        let lRotation = isCurrentActive ? calibration.rotationAngle : layer.rotationAngle
        let normRect = calibration.smartCropEnabled ? CGRect(x: 0, y: 0, width: 1, height: 1) : AlphaBoundsScanner.normalizedVisibleBounds(for: layer.image)
        let unscaledW = max(12, normRect.width * previewWidth), unscaledH = max(12, normRect.height * previewHeight)
        let sx = lZoom * lStretchX, sy = lZoom * lStretchY
        let rad = Double(lRotation) * .pi / 180.0
        let viewCenter = CGPoint(x: previewWidth / 2 + lOffsetX * scaleX, y: previewHeight / 2 + lOffsetY * scaleY)
        let tightCenter = rotatedPoint(localX: (normRect.midX - 0.5) * previewWidth * sx, localY: (normRect.midY - 0.5) * previewHeight * sy, center: viewCenter, radians: rad)
        return (tightCenter, CGSize(width: max(10, unscaledW * sx), height: max(10, unscaledH * sy)), CGSize(width: unscaledW, height: unscaledH), lRotation)
    }

    func computeTransformBox(in previewSize: CGSize) -> TransformBoxGeometry? {
        let previewWidth = previewSize.width, previewHeight = previewSize.height
        if !calibration.makeCirclesEnabled {
            guard !calibration.layers.isEmpty else { return nil }
            let currentZoom = sanitizeScaleFactor(calibration.zoomScale, fallback: 1.0, minValue: 0.01)
            let currentStretchX = sanitizeScaleFactor(calibration.stretchX)
            let currentStretchY = sanitizeScaleFactor(calibration.stretchY)
            let currentRotation = calibration.rotationAngle
            if editAllLayers && calibration.layers.count > 1 {
                let groupRad = Double(currentRotation) * .pi / 180.0, canvasCenter = CGPoint(x: previewWidth / 2, y: previewHeight / 2)
                var minProjX: CGFloat = .greatestFiniteMagnitude, maxProjX: CGFloat = -.greatestFiniteMagnitude
                var minProjY: CGFloat = .greatestFiniteMagnitude, maxProjY: CGFloat = -.greatestFiniteMagnitude
                for layer in calibration.layers {
                    let geom = computeLayerTightScreenGeometry(for: layer, isCurrentActive: layer.id == calibration.activeLayerId, previewSize: previewSize)
                    let lRad = Double(geom.rotation) * .pi / 180.0, hw = geom.size.width / 2, hh = geom.size.height / 2
                    for lc in [CGPoint(x: -hw, y: -hh), CGPoint(x: hw, y: -hh), CGPoint(x: -hw, y: hh), CGPoint(x: hw, y: hh)] {
                        let screenPt = rotatedPoint(localX: lc.x, localY: lc.y, center: geom.center, radians: lRad)
                        let dx = screenPt.x - canvasCenter.x, dy = screenPt.y - canvasCenter.y
                        let projX = dx * CGFloat(cos(-groupRad)) - dy * CGFloat(sin(-groupRad))
                        let projY = dx * CGFloat(sin(-groupRad)) + dy * CGFloat(cos(-groupRad))
                        minProjX = min(minProjX, projX); maxProjX = max(maxProjX, projX)
                        minProjY = min(minProjY, projY); maxProjY = max(maxProjY, projY)
                    }
                }
                let combinedW = max(14, maxProjX - minProjX), combinedH = max(14, maxProjY - minProjY)
                let groupCenter = rotatedPoint(localX: (minProjX + maxProjX) / 2, localY: (minProjY + maxProjY) / 2, center: canvasCenter, radians: groupRad)
                return TransformBoxGeometry(center: groupCenter, size: CGSize(width: combinedW, height: combinedH), baseUnscaledSize: CGSize(width: max(14, combinedW / max(0.01, currentZoom * currentStretchX)), height: max(14, combinedH / max(0.01, currentZoom * currentStretchY))), rotation: currentRotation)
            } else {
                guard let activeId = calibration.activeLayerId, let activeLayer = calibration.layers.first(where: { $0.id == activeId }) else { return nil }
                let geom = computeLayerTightScreenGeometry(for: activeLayer, isCurrentActive: true, previewSize: previewSize)
                return TransformBoxGeometry(center: geom.center, size: geom.size, baseUnscaledSize: geom.unscaledSize, rotation: geom.rotation)
            }
        } else {
            let keyWidth = previewWidth / 3.0, keyHeight = previewHeight / 4.0, previewCircleDiameter: CGFloat = 55.0 * uiScaleFactor
            let currentZoom = sanitizeScaleFactor(calibration.zoomScale, fallback: 1.0, minValue: 0.01)
            let currentOffsetX = calibration.offsetX, currentOffsetY = calibration.offsetY, currentRotation = calibration.rotationAngle
            if editAllLayers || calibration.isUnifiedCirclesMode {
                let populatedKeys = allCircleKeyIDs.filter { calibration.isUnifiedCirclesMode ? (calibration.unifiedCircleImage != nil) : (calibration.circleLayers[$0]?.image != nil) }
                guard !populatedKeys.isEmpty else { return nil }
                var minCX: CGFloat = .greatestFiniteMagnitude, maxCX: CGFloat = -.greatestFiniteMagnitude
                var minCY: CGFloat = .greatestFiniteMagnitude, maxCY: CGFloat = -.greatestFiniteMagnitude
                var maxBaseW: CGFloat = previewCircleDiameter, maxBaseH: CGFloat = previewCircleDiameter
                for kID in populatedKeys {
                    let cLayer = calibration.circleLayers[kID], pos = getPositionForCircleKey(id: kID, keyWidth: keyWidth, keyHeight: keyHeight)
                    let sz = (calibration.isUnifiedCirclesMode ? calibration.unifiedCircleImage : cLayer?.image)?.size ?? CGSize(width: 100, height: 100)
                    let ratio = (sz.width > 0 && sz.height > 0) ? max(previewCircleDiameter / sz.width, previewCircleDiameter / sz.height) : 1.0
                    maxBaseW = max(maxBaseW, sz.width * ratio * scaleAdjustmentFactor); maxBaseH = max(maxBaseH, sz.height * ratio * scaleAdjustmentFactor)
                    let ox = calibration.isUnifiedCirclesMode ? currentOffsetX : (cLayer?.offsetX ?? currentOffsetX)
                    let oy = calibration.isUnifiedCirclesMode ? currentOffsetY : (cLayer?.offsetY ?? currentOffsetY)
                    minCX = min(minCX, pos.x + ox * uiScaleFactor); maxCX = max(maxCX, pos.x + ox * uiScaleFactor)
                    minCY = min(minCY, pos.y + oy * uiScaleFactor); maxCY = max(maxCY, pos.y + oy * uiScaleFactor)
                }
                return TransformBoxGeometry(center: CGPoint(x: (minCX + maxCX) / 2, y: (minCY + maxCY) / 2), size: CGSize(width: max(24, (maxCX - minCX) + maxBaseW * currentZoom), height: max(24, (maxCY - minCY) + maxBaseH * currentZoom)), baseUnscaledSize: CGSize(width: max(45, maxBaseW), height: max(45, maxBaseH)), rotation: currentRotation)
            } else {
                let activeKey = calibration.activeCircleKey ?? "1"
                guard let activeLayer = calibration.circleLayers[activeKey], let img = activeLayer.image else { return nil }
                let isCropRem = activeLayer.cropRemoved, pos = getPositionForCircleKey(id: activeKey, keyWidth: keyWidth, keyHeight: keyHeight)
                let maskSize = isCropRem ? CGSize(width: keyWidth, height: keyHeight) : CGSize(width: previewCircleDiameter, height: previewCircleDiameter)
                let sz = img.size, ratio = (sz.width > 0 && sz.height > 0) ? max(previewCircleDiameter / sz.width, previewCircleDiameter / sz.height) : 1.0
                let baseW = max(20, sz.width * ratio * scaleAdjustmentFactor), baseH = max(20, sz.height * ratio * scaleAdjustmentFactor)
                return TransformBoxGeometry(center: CGPoint(x: pos.x + currentOffsetX * uiScaleFactor, y: pos.y + currentOffsetY * uiScaleFactor), size: CGSize(width: max(14, baseW * currentZoom), height: max(14, baseH * currentZoom)), baseUnscaledSize: CGSize(width: baseW, height: baseH), rotation: currentRotation, slotMaskCenter: pos, slotMaskSize: maskSize, slotMaskIsCircle: !isCropRem)
            }
        }
    }

    @ViewBuilder
    func appleNativeBoundingBoxGraphic(box: TransformBoxGeometry) -> some View {
        let isActivelyTransforming = (activeHandle != .none || calibration.isInteracting)
        let cornerBracketLen: CGFloat = min(12.0, max(6.0, min(box.size.width, box.size.height) * 0.16))
        ZStack {
            if let maskCenter = box.slotMaskCenter, let maskSize = box.slotMaskSize {
                RoundedRectangle(cornerRadius: box.slotMaskIsCircle ? (maskSize.width / 2) : 6, style: .continuous)
                    .stroke(theme.accent.opacity(0.65), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3])).frame(width: maskSize.width, height: maskSize.height).position(maskCenter)
            }
            ZStack {
                if isActivelyTransforming && box.size.width > 36 && box.size.height > 36 { RuleOfThirdsGridShape().stroke(Color.white.opacity(0.45), lineWidth: 0.75).transition(.opacity) }
                Rectangle().stroke(Color.white.opacity(0.90), lineWidth: 2.2)
                Rectangle().stroke(theme.accent, lineWidth: 1.4)
                LeftCornerBracketsShape(bracketLength: cornerBracketLen).stroke(theme.accent, style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round))
            }.frame(width: box.size.width, height: box.size.height).rotationEffect(.degrees(Double(box.rotation))).position(box.center)
        }.animation(PasscodeFluidSpring.snappy, value: isActivelyTransforming).allowsHitTesting(false)
    }

    @ViewBuilder
    var appleNativeTransformOverlay: some View {
        GeometryReader { proxy in
            let previewWidth = proxy.size.width, previewHeight = proxy.size.height
            let scaleX = previewWidth / previewCanvasSize.width
            let scaleY = previewHeight / previewCanvasSize.height

            ZStack {
                Color.clear.contentShape(Rectangle())
                    .compatibleSpatialTapGesture { location in
                        if calibration.makeCirclesEnabled { selectCircleAtPoint(location, in: proxy.size) } else { selectLayerAtPoint(location, in: proxy.size) }
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 3, coordinateSpace: .named("PreviewCanvasSpace")).onChanged { value in
                            recordGestureSnapshotIfNeeded(); activeHandle = .canvasMove; calibration.isInteracting = true
                            let start = canvasDragStartOffset ?? CGPoint(x: calibration.offsetX, y: calibration.offsetY)
                            if canvasDragStartOffset == nil { canvasDragStartOffset = start }
                            let rawX = calibration.makeCirclesEnabled ? start.x + (value.translation.width / max(0.1, uiScaleFactor)) : start.x + (value.translation.width / max(0.05, scaleX))
                            let rawY = calibration.makeCirclesEnabled ? start.y + (value.translation.height / max(0.1, uiScaleFactor)) : start.y + (value.translation.height / max(0.05, scaleY))
                            let snapped = snapOffsetCoordinates(rawX: rawX, rawY: rawY, isCircles: calibration.makeCirclesEnabled)
                            applyOffsetUpdate(newX: snapped.x, newY: snapped.y)
                        }.onEnded { _ in
                            canvasDragStartOffset = nil; calibration.showGuideX = false; calibration.showGuideY = false; calibration.activeHudText = nil; calibration.isInteracting = false
                            endGestureHistoryRecording(); if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() }
                        }
                    )

                if let box = computeTransformBox(in: proxy.size) {
                    let currentZoom = sanitizeScaleFactor(calibration.zoomScale, fallback: 1.0, minValue: 0.01)
                    let currentStretchX = sanitizeScaleFactor(calibration.stretchX)
                    let currentStretchY = sanitizeScaleFactor(calibration.stretchY)
                    let currentRotation = box.rotation
                    let rad = Double(currentRotation) * .pi / 180.0, halfW = box.size.width / 2, halfH = box.size.height / 2
                    let topRightPt = rotatedPoint(localX: halfW, localY: -halfH, center: box.center, radians: rad)
                    let bottomRightPt = rotatedPoint(localX: halfW, localY: halfH, center: box.center, radians: rad)

                    appleNativeBoundingBoxGraphic(box: box)

                    appleSidePillHandle(isHorizontalEdge: true, rotation: currentRotation, handleType: .topEdgeStretchY, boxSize: box.size)
                        .position(rotatedPoint(localX: 0, localY: -halfH, center: box.center, radians: rad))
                        .highPriorityGesture(makeAxisStretchGesture(axis: .vertical, box: box, currentZoom: currentZoom, currentRotation: currentRotation, invertDirection: true, handleType: .topEdgeStretchY))
                    appleSidePillHandle(isHorizontalEdge: true, rotation: currentRotation, handleType: .bottomEdgeStretchY, boxSize: box.size)
                        .position(rotatedPoint(localX: 0, localY: halfH, center: box.center, radians: rad))
                        .highPriorityGesture(makeAxisStretchGesture(axis: .vertical, box: box, currentZoom: currentZoom, currentRotation: currentRotation, invertDirection: false, handleType: .bottomEdgeStretchY))
                    appleSidePillHandle(isHorizontalEdge: false, rotation: currentRotation, handleType: .leftEdgeStretchX, boxSize: box.size)
                        .position(rotatedPoint(localX: -halfW, localY: 0, center: box.center, radians: rad))
                        .highPriorityGesture(makeAxisStretchGesture(axis: .horizontal, box: box, currentZoom: currentZoom, currentRotation: currentRotation, invertDirection: true, handleType: .leftEdgeStretchX))
                    appleSidePillHandle(isHorizontalEdge: false, rotation: currentRotation, handleType: .rightEdgeStretchX, boxSize: box.size)
                        .position(rotatedPoint(localX: halfW, localY: 0, center: box.center, radians: rad))
                        .highPriorityGesture(makeAxisStretchGesture(axis: .horizontal, box: box, currentZoom: currentZoom, currentRotation: currentRotation, invertDirection: false, handleType: .rightEdgeStretchX))

                    appleCornerActionKnob(systemImage: "arrow.triangle.2.circlepath", handleType: .topRightRotate, boxSize: box.size).position(topRightPt).highPriorityGesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("PreviewCanvasSpace")).onChanged { value in
                            if activeHandle != .topRightRotate { selectionHaptic.selectionChanged() }
                            recordGestureSnapshotIfNeeded(); activeHandle = .topRightRotate; calibration.isInteracting = true
                            let startRot = cornerHandleStartRotation ?? calibration.rotationAngle
                            if cornerHandleStartRotation == nil { cornerHandleStartRotation = startRot }
                            let pivot = gestureLockedCenter ?? box.center; if gestureLockedCenter == nil { gestureLockedCenter = pivot }
                            let startVec = atan2(value.startLocation.y - pivot.y, value.startLocation.x - pivot.x) * 180.0 / .pi
                            let currVec = atan2(value.location.y - pivot.y, value.location.x - pivot.x) * 180.0 / .pi
                            let angle = snapRotationAngle(startRot + (currVec - startVec))
                            setAllLayersRotation(angle); calibration.activeHudText = String(format: "Угол: %.0f°", angle)
                        }.onEnded { _ in
                            cornerHandleStartRotation = nil; calibration.activeHudText = nil; calibration.isInteracting = false; endGestureHistoryRecording()
                            if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() }
                        }
                    )

                    appleCornerActionKnob(systemImage: "arrow.up.left.and.arrow.down.right", handleType: .bottomRightZoom, boxSize: box.size).position(bottomRightPt).highPriorityGesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("PreviewCanvasSpace")).onChanged { value in
                            if activeHandle != .bottomRightZoom { selectionHaptic.selectionChanged() }
                            recordGestureSnapshotIfNeeded(); activeHandle = .bottomRightZoom; calibration.isInteracting = true
                            let startZoom = cornerHandleStartZoom ?? calibration.zoomScale; if cornerHandleStartZoom == nil { cornerHandleStartZoom = startZoom }
                            let lockedBase = gestureLockedBaseSize ?? box.baseUnscaledSize; if gestureLockedBaseSize == nil { gestureLockedBaseSize = lockedBase }
                            let invRad = -Double(currentRotation) * .pi / 180.0
                            let localDX = value.translation.width * CGFloat(cos(invRad)) - value.translation.height * CGFloat(sin(invRad))
                            let localDY = value.translation.width * CGFloat(sin(invRad)) + value.translation.height * CGFloat(cos(invRad))
                            let w0 = max(20, lockedBase.width * currentStretchX), h0 = max(20, lockedBase.height * currentStretchY)
                            let r0 = max(20, hypot(w0 / 2, h0 / 2)), deltaAlongDiag = (localDX * (w0 / 2) + localDY * (h0 / 2)) / r0
                            let finalZoom = snapScaleValue(startZoom * max(0.05, 1.0 + (deltaAlongDiag / max(24, r0 * 0.65))))
                            setAllLayersZoom(finalZoom); calibration.activeHudText = String(format: "Зум: %.2fx", finalZoom)
                        }.onEnded { _ in
                            cornerHandleStartZoom = nil; calibration.activeHudText = nil; calibration.isInteracting = false; endGestureHistoryRecording()
                            if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() }
                        }
                    )
                }
            }
        }
    }

    func makeAxisStretchGesture(axis: Axis, box: TransformBoxGeometry, currentZoom: CGFloat, currentRotation: CGFloat, invertDirection: Bool, handleType: ActiveTransformHandle) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("PreviewCanvasSpace")).onChanged { value in
            if activeHandle != handleType { selectionHaptic.selectionChanged() }
            recordGestureSnapshotIfNeeded(); activeHandle = handleType; calibration.isInteracting = true
            let invRad = -Double(currentRotation) * .pi / 180.0
            if axis == .horizontal {
                let startSX = sanitizeScaleFactor(cornerHandleStartStretchX ?? calibration.stretchX)
                if cornerHandleStartStretchX == nil { cornerHandleStartStretchX = startSX }
                let localDX = value.translation.width * CGFloat(cos(invRad)) - value.translation.height * CGFloat(sin(invRad))
                let signedDelta = invertDirection ? -localDX : localDX
                let denom = max(28.0, box.size.width * 0.65)
                let finalSX = snapScaleValue(startSX * max(0.05, 1.0 + (signedDelta / denom)))
                setAllLayersStretch(axis: .horizontal, value: finalSX)
                calibration.activeHudText = String(format: "Растяг. X: %.2fx", finalSX)
            } else {
                let startSY = sanitizeScaleFactor(cornerHandleStartStretchY ?? calibration.stretchY)
                if cornerHandleStartStretchY == nil { cornerHandleStartStretchY = startSY }
                let localDY = value.translation.width * CGFloat(sin(invRad)) + value.translation.height * CGFloat(cos(invRad))
                let signedDelta = invertDirection ? -localDY : localDY
                let denom = max(28.0, box.size.height * 0.65)
                let finalSY = snapScaleValue(startSY * max(0.05, 1.0 + (signedDelta / denom)))
                setAllLayersStretch(axis: .vertical, value: finalSY)
                calibration.activeHudText = String(format: "Растяг. Y: %.2fx", finalSY)
            }
        }.onEnded { _ in
            cornerHandleStartStretchX = nil; cornerHandleStartStretchY = nil; calibration.activeHudText = nil; calibration.isInteracting = false
            endGestureHistoryRecording()
            if calibration.makeCirclesEnabled { updateCirclePreview() } else { updatePreview() }
        }
    }

    func selectCircleAtPoint(_ point: CGPoint, in previewSize: CGSize) {
        let col = min(max(0, Int(point.x / (previewSize.width / 3.0))), 2), row = min(max(0, Int(point.y / (previewSize.height / 4.0))), 3)
        handleCircleSlotTap(id: (row == 3) ? "0" : "\(row * 3 + col + 1)", forcePicker: false)
    }

    func handleCircleSlotTap(id: String, forcePicker: Bool) {
        guard calibration.makeCirclesEnabled && !calibration.isUnifiedCirclesMode else { return }
        let hasImg = calibration.circleLayers[id]?.image != nil
        withAnimation(PasscodeFluidSpring.snappy) { calibration.activeCircleKey = id; calibration.syncToActiveCircleLayer() }
        selectionHaptic.selectionChanged(); if forcePicker || !hasImg { targetKeyForPhoto = id; showKeyPhotoPicker = true }
    }

    func selectLayerAtPoint(_ point: CGPoint, in previewSize: CGSize) {
        guard !calibration.layers.isEmpty else { return }
        let scaleX = previewSize.width / previewCanvasSize.width, scaleY = previewHeightFallback(previewSize.height) / previewCanvasSize.height
        var fallbackBoxMatch: UUID? = nil
        for layer in calibration.layers.reversed() {
            let isActive = (layer.id == calibration.activeLayerId), geom = computeLayerTightScreenGeometry(for: layer, isCurrentActive: isActive, previewSize: previewSize)
            let dx = point.x - geom.center.x, dy = point.y - geom.center.y, invRad = -Double(geom.rotation) * .pi / 180.0
            if abs(dx * CGFloat(cos(invRad)) - dy * CGFloat(sin(invRad))) <= geom.size.width / 2 && abs(dx * CGFloat(sin(invRad)) + dy * CGFloat(cos(invRad))) <= geom.size.height / 2 {
                if fallbackBoxMatch == nil { fallbackBoxMatch = layer.id }
                let zoom = sanitizeScaleFactor(isActive ? calibration.zoomScale : layer.zoomScale, fallback: 1.0, minValue: 0.01)
                let sx = sanitizeScaleFactor(isActive ? calibration.stretchX : layer.stretchX)
                let sy = sanitizeScaleFactor(isActive ? calibration.stretchY : layer.stretchY)
                let ox = isActive ? calibration.offsetX : layer.offsetX, oy = isActive ? calibration.offsetY : layer.offsetY, rot = isActive ? calibration.rotationAngle : layer.rotationAngle
                let viewCenterX = previewSize.width / 2 + ox * scaleX, viewCenterY = previewSize.height / 2 + oy * scaleY
                let vDX = point.x - viewCenterX, vDY = point.y - viewCenterY, vInvRad = -Double(rot) * .pi / 180.0
                let normX = ((vDX * CGFloat(cos(vInvRad)) - vDY * CGFloat(sin(vInvRad))) / max(0.01, zoom * sx) + previewSize.width / 2) / previewSize.width
                let normY = ((vDX * CGFloat(sin(vInvRad)) + vDY * CGFloat(cos(vInvRad))) / max(0.01, zoom * sy) + previewSize.height / 2) / previewSize.height
                if imageHasOpaquePixel(layer.image, normalizedPoint: CGPoint(x: normX, y: normY)) {
                    if calibration.activeLayerId != layer.id { withAnimation(PasscodeFluidSpring.snappy) { calibration.activeLayerId = layer.id }; selectionHaptic.selectionChanged() }
                    return
                }
            }
        }
        if let matchedId = fallbackBoxMatch, calibration.activeLayerId != matchedId { withAnimation(PasscodeFluidSpring.snappy) { calibration.activeLayerId = matchedId }; selectionHaptic.selectionChanged() }
    }

    func previewHeightFallback(_ h: CGFloat) -> CGFloat { h > 0 ? h : 1.0 }

    func imageHasOpaquePixel(_ image: UIImage, normalizedPoint: CGPoint) -> Bool {
        guard (0...1).contains(normalizedPoint.x), (0...1).contains(normalizedPoint.y), let cgImage = image.cgImage else { return false }
        let px = min(max(0, Int(normalizedPoint.x * CGFloat(cgImage.width))), cgImage.width - 1), py = min(max(0, Int(normalizedPoint.y * CGFloat(cgImage.height))), cgImage.height - 1)
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        context.draw(cgImage, in: CGRect(x: -CGFloat(px), y: -CGFloat(py), width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
        return pixel[3] > 15
    }

    func ratioForSize(_ sz: CGSize, in canvas: CGSize) -> CGFloat {
        guard sz.width > 0, sz.height > 0 else { return 1.0 }
        return min(canvas.width / sz.width, canvas.height / sz.height) * scaleAdjustmentFactor
    }

    @ViewBuilder
    func interactiveCirclesGridView(image: UIImage, isUnified: Bool, keyID: String?, cropRemoved: Bool) -> some View {
        GeometryReader { proxy in
            let keyWidth = proxy.size.width / 3.0, keyHeight = proxy.size.height / 4.0
            let isCurrentActive = isUnified || (keyID == calibration.activeCircleKey), layer = keyID.flatMap { calibration.circleLayers[$0] }
            let currentZoom = sanitizeScaleFactor(isCurrentActive ? calibration.zoomScale : (layer?.zoomScale ?? 1.0), fallback: 1.0, minValue: 0.01)
            let currentSX = sanitizeScaleFactor(isCurrentActive ? calibration.stretchX : (layer?.stretchX ?? 1.0))
            let currentSY = sanitizeScaleFactor(isCurrentActive ? calibration.stretchY : (layer?.stretchY ?? 1.0))
            let currentOffsetX = isCurrentActive ? calibration.offsetX : (layer?.offsetX ?? 0.0)
            let currentOffsetY = isCurrentActive ? calibration.offsetY : (layer?.offsetY ?? 0.0)
            let currentRotation = isCurrentActive ? calibration.rotationAngle : (layer?.rotationAngle ?? 0.0)
            let currentOpacity = isCurrentActive ? calibration.opacity : (layer?.opacity ?? 1.0)
            let keysList = isUnified ? allCircleKeyIDs : [keyID ?? "1"]
            let previewCircleDiameter: CGFloat = 55.0 * uiScaleFactor

            ForEach(keysList, id: \.self) { k in
                let pos = getPositionForCircleKey(id: k, keyWidth: keyWidth, keyHeight: keyHeight), press = circlePressPhysics(for: k)
                let sz = image.size, ratio = (sz.width > 0 && sz.height > 0) ? max(previewCircleDiameter / sz.width, previewCircleDiameter / max(1, sz.height)) : 1.0
                let drawW = sz.width * ratio * currentZoom * scaleAdjustmentFactor, drawH = sz.height * ratio * currentZoom * scaleAdjustmentFactor
                let maskW = cropRemoved ? keyWidth : previewCircleDiameter, maskH = cropRemoved ? keyHeight : previewCircleDiameter
                let maskCornerRadius = cropRemoved ? (press.isPressed ? 8.0 : 0.0) : (previewCircleDiameter / 2.0)

                ZStack {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill).opacity(currentOpacity).frame(width: drawW, height: drawH)
                        .scaleEffect(x: currentSX, y: currentSY)
                        .rotationEffect(.degrees(Double(currentRotation)))
                        .position(x: keyWidth / 2 + currentOffsetX * uiScaleFactor, y: keyHeight / 2 + currentOffsetY * uiScaleFactor)
                        .animation(canvasTransformAnimation, value: [currentOffsetX, currentOffsetY, currentZoom, currentSX, currentSY, currentRotation, currentOpacity])
                    pressGlowOverlay(cornerRadius: maskCornerRadius, isPressed: press.isPressed).frame(width: maskW, height: maskH)
                }
                .frame(width: keyWidth, height: keyHeight).mask(RoundedRectangle(cornerRadius: maskCornerRadius, style: .continuous).frame(width: maskW, height: maskH)).clipped()
                .opacity(press.opacity).scaleEffect(x: press.scaleX, y: press.scaleY, anchor: press.anchor).offset(press.offset)
                .animation(press.isPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: pressedCircleDrag)
                .animation(press.isPressed ? PasscodeFluidSpring.pressExpand : PasscodeFluidSpring.liquid, value: press.isPressed)
                .animation(press.isPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: press.opacity)
                .position(pos).zIndex(press.isPressed ? 10 : 0)
            }
        }.allowsHitTesting(false)
    }

    func getPositionForCircleKey(id: String, keyWidth: CGFloat, keyHeight: CGFloat) -> CGPoint {
        let position = gridPosition(for: id)
        return CGPoint(
            x: CGFloat(position.column) * keyWidth + keyWidth / 2,
            y: CGFloat(position.row) * keyHeight + keyHeight / 2
        )
    }
}
