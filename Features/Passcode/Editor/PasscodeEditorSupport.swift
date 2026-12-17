import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PasscodePhotoPicker: UIViewControllerRepresentable {
    @ObservedObject var calibration: PasscodeCalibrationModel
    var onImageLoaded: (UIImage) -> Void
    @Environment(\.dismiss) var dismiss

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(); config.filter = .images; config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config); picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PasscodePhotoPicker; init(_ parent: PasscodePhotoPicker) { self.parent = parent }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            guard let result = results.first else { return }
            result.itemProvider.loadObject(ofClass: UIImage.self) { obj, _ in
                guard let img = obj as? UIImage else { return }
                Task { @MainActor in self.parent.onImageLoaded(img) }
            }
        }
    }
}

struct ZipArchiveHelper {
    static func createZipFile(at destinationURL: URL, fromDirectory sourceDirectory: URL) -> Bool {
        let coordinator = NSFileCoordinator(); var coordinationError: NSError?; var success = false
        coordinator.coordinate(readingItemAt: sourceDirectory, options: [.forUploading], error: &coordinationError) { zipSourceURL in
            do {
                if FileManager.default.fileExists(atPath: destinationURL.path) { try FileManager.default.removeItem(at: destinationURL) }
                try FileManager.default.copyItem(at: zipSourceURL, to: destinationURL); success = true
            } catch { print("Ошибка ZIP-архива: \(Logger.russianDescription(of: error))") }
        }
        return success
    }
}

struct PasscodeAdaptivePalette {
    let isDark: Bool
    var accent: Color { .accentColor }
    var snapGuide: Color { isDark ? Color(red: 1.0, green: 0.84, blue: 0.04) : Color(red: 0.96, green: 0.68, blue: 0.0) }
    var canvasBackground: Color { Color(.systemGroupedBackground) }
    var canvasBorder: Color { Color(.separator) }
    var cardBackground: Color { Color(.secondarySystemGroupedBackground) }
    var keypadCircleFill: Color { isDark ? Color(UIColor(red: 58/255, green: 60/255, blue: 62/255, alpha: 1)) : Color.white.opacity(0.88) }
    var keypadCirclePressedFill: Color { isDark ? Color(UIColor(red: 72/255, green: 74/255, blue: 78/255, alpha: 1)) : Color.white.opacity(0.98) }
    var keypadCircleShadow: Color { Color.black.opacity(isDark ? 0.25 : 0.12) }
    var keypadCircleRim: [Color] { [Color.white.opacity(isDark ? 0.25 : 0.45), Color.clear, Color.white.opacity(isDark ? 0.25 : 0.45)] }
    var trackpadSurface: Color { isDark ? Color(red: 0.14, green: 0.15, blue: 0.17) : Color.black.opacity(0.045) }
    var trackpadActiveSurface: Color { isDark ? Color(red: 0.18, green: 0.19, blue: 0.22) : Color.black.opacity(0.075) }
    var trackpadBorder: Color { isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.09) }
    var pillBackground: Color { isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.055) }
    var pillBorder: Color { isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06) }
    var hudText: Color { isDark ? .white : Color(red: 0.10, green: 0.10, blue: 0.12) }
    var hudBorder: Color { isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.10) }
}

struct PasscodeFrostedElasticCapsuleButton<LabelContent: View>: View {
    let isDark: Bool
    var tintColor: Color? = nil
    var isDisabled: Bool = false
    var baseScaleX: CGFloat = 1.012
    var baseScaleY: CGFloat = 1.065
    var stretchX: CGFloat = 0.026
    var stretchY: CGFloat = 0.280
    @Binding var isParentScrollLocked: Bool
    let onTap: () -> Void
    @ViewBuilder let label: () -> LabelContent

    @State var isPressed: Bool = false
    @State var dragOffset: CGSize = .zero
    final class SelectionHapticHolder {
        let generator = UISelectionFeedbackGenerator()
    }
    @State var selectionHapticHolder = SelectionHapticHolder()

    var physics: (scaleX: CGFloat, scaleY: CGFloat, anchor: UnitPoint, offset: CGSize) {
        guard isPressed && !isDisabled else {
            return (1.0, 1.0, .center, .zero)
        }
        let rawX = Double(dragOffset.width) / 165.0
        let rawY = Double(dragOffset.height) / 85.0
        let signX: CGFloat = rawX >= 0 ? 1.0 : -1.0
        let signY: CGFloat = rawY >= 0 ? 1.0 : -1.0

        let pullX = CGFloat(pow(tanh(abs(rawX)), 1.25))
        let pullY = CGFloat(pow(tanh(abs(rawY)), 1.18))

        let sX = baseScaleX + pullX * stretchX - pullY * 0.022
        let sY = baseScaleY + pullY * stretchY - pullX * 0.045

        let anchor = UnitPoint(
            x: 0.5 - Double(signX * pullX) * 0.12,
            y: 0.5 - Double(signY * pullY) * 0.24
        )
        let offset = CGSize(
            width: signX * pullX * 1.5,
            height: signY * pullY * 3.4
        )
        return (sX, sY, anchor, offset)
    }

    var body: some View {
        let p = physics
        let borderColors: [Color] = [
            Color.white.opacity(isDark ? 0.25 : 0.45),
            Color.clear,
            Color.white.opacity(isDark ? 0.25 : 0.45)
        ]

        ZStack {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)

            if let tintColor {
                Capsule(style: .continuous)
                    .fill(tintColor.opacity(isDark ? 0.14 : 0.10))
            }

            label()
                .opacity(isDisabled ? 0.32 : 1.0)

            Capsule(style: .continuous)
                .fill(Color.white.opacity((isPressed && !isDisabled) ? (isDark ? 0.18 : 0.28) : 0.0))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: borderColors, startPoint: .top, endPoint: .bottom),
                            lineWidth: (isPressed && !isDisabled) ? 1.1 : 0.0
                        )
                )
                .allowsHitTesting(false)
        }
        .overlay(
            Capsule(style: .continuous)
                .stroke(
                    isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.10),
                    lineWidth: 0.8
                )
        )
        .shadow(
            color: .black.opacity(isDark ? 0.26 : 0.08),
            radius: isPressed ? 7 : 5,
            x: 0,
            y: isPressed ? 3 : 2
        )
        .scaleEffect(x: p.scaleX, y: p.scaleY, anchor: p.anchor)
        .offset(p.offset)
        .animation(isPressed ? PasscodeFluidSpring.interactive : PasscodeFluidSpring.liquid, value: dragOffset)
        .animation(isPressed ? PasscodeFluidSpring.pressExpand : PasscodeFluidSpring.liquid, value: isPressed)
        .zIndex(isPressed ? 10 : 0)
        .contentShape(Capsule(style: .continuous))
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !isDisabled else { return }
                    if !isPressed {
                        isPressed = true
                        isParentScrollLocked = true
                        selectionHapticHolder.generator.selectionChanged()
                    }
                    dragOffset = value.translation
                }
                .onEnded { value in
                    guard !isDisabled else { return }
                    let dist = hypot(value.translation.width, value.translation.height)
                    isPressed = false
                    dragOffset = .zero
                    isParentScrollLocked = false
                    if dist < 70 {
                        onTap()
                    }
                }
        )
    }
}

struct RuleOfThirdsGridShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 1...2 {
            let frac = CGFloat(i) / 3.0, x = rect.minX + rect.width * frac, y = rect.minY + rect.height * frac
            path.move(to: CGPoint(x: x, y: rect.minY)); path.addLine(to: CGPoint(x: x, y: rect.maxY))
            path.move(to: CGPoint(x: rect.minX, y: y)); path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}

struct LeftCornerBracketsShape: Shape {
    var bracketLength: CGFloat
    var animatableData: CGFloat { get { bracketLength } set { bracketLength = newValue } }
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let len = min(bracketLength, min(rect.width, rect.height) * 0.4)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + len)); path.addLine(to: CGPoint(x: rect.minX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - len)); path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.minX + len, y: rect.maxY))
        return path
    }
}

struct CanvasHistorySnapshot {
    var layers: [CanvasLayer], activeLayerId: UUID?, circleLayers: [String: CircleCanvasLayer], circleOrder: [String], activeCircleKey: String?
    var zoomScale: CGFloat, offsetX: CGFloat, offsetY: CGFloat, rotationAngle: CGFloat, opacity: CGFloat, stretchX: CGFloat, stretchY: CGFloat
    var smartCropEnabled: Bool, unifiedCropRemoved: Bool
}

enum ActiveTransformHandle: Equatable {
    case none, canvasMove, topRightRotate, bottomRightZoom, topEdgeStretchY, bottomEdgeStretchY, leftEdgeStretchX, rightEdgeStretchX
}

enum AlphaBoundsScanner {
    static var cache: [Int: CGRect] = [:]; static let lock = NSLock()
    static func normalizedVisibleBounds(for image: UIImage) -> CGRect {
        guard let cg = image.cgImage else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        var hasher = Hasher(); hasher.combine(ObjectIdentifier(cg)); hasher.combine(cg.width); hasher.combine(cg.height)
        let key = hasher.finalize()
        lock.lock(); if let cached = cache[key] { lock.unlock(); return cached }; lock.unlock()
        let computed = computeNormalizedAlphaRect(for: cg)
        lock.lock(); if cache.count > 60 { cache.removeAll() }; cache[key] = computed; lock.unlock()
        return computed
    }
    static func computeNormalizedAlphaRect(for cg: CGImage) -> CGRect {
        let sampleW = min(cg.width, 160), sampleH = min(cg.height, 200)
        guard sampleW > 2, sampleH > 2 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        var rawData = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
        guard let ctx = CGContext(data: &rawData, width: sampleW, height: sampleH, bitsPerComponent: 8, bytesPerRow: sampleW * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
        var minX = sampleW, maxX = -1, minY = sampleH, maxY = -1
        for y in 0..<sampleH {
            let rowOffset = y * sampleW * 4
            for x in 0..<sampleW where rawData[rowOffset + x * 4 + 3] > 12 {
                if x < minX { minX = x }; if x > maxX { maxX = x }; if y < minY { minY = y }; if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return CGRect(x: max(0, CGFloat(minX) / CGFloat(sampleW)), y: max(0, CGFloat(minY) / CGFloat(sampleH)), width: min(1.0, max(0.05, CGFloat(maxX - minX + 1) / CGFloat(sampleW))), height: min(1.0, max(0.05, CGFloat(maxY - minY + 1) / CGFloat(sampleH))))
    }
}
