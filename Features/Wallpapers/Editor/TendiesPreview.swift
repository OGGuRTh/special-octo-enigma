import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct TendiesPreview: View {
    let image: UIImage?
    let layer: TendiesLayer
    let background: TendiesRGBColor
    let screen: TendiesScreen
    let isInteractionDisabled: Bool
    let onGestureStart: () -> Void
    let onGestureEnd: () -> Void
    let onMove: (Double, Double) -> Void
    let onScale: (Double) -> Void
    let onReset: () -> Void

    @State private var dragOrigin: CGPoint?
    @State private var magnificationOrigin: Double?

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Color(background.uiColor)
                if let image {
                    imageView(image: image, in: size)
                } else {
                    placeholder
                }
                if image != nil {
                    if screen == .lock { lockOverlay } else { homeOverlay }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .gesture(moveGesture(in: size))
            .simultaneousGesture(scaleGesture)
            .onTapGesture(count: 2) { if !isInteractionDisabled { onReset() } }
        }
        .aspectRatio(390 / 844, contentMode: .fit)
        .frame(maxWidth: 238)
        .accessibilityLabel(L("Превью обоев. Двигайте изображение, меняйте масштаб щипком, два касания сбрасывают кадрирование."))
    }

    private func imageView(image: UIImage, in size: CGSize) -> some View {
        let widthRatio = size.width / image.size.width
        let heightRatio = size.height / image.size.height
        let base = layer.mode == .fill ? max(widthRatio, heightRatio) : min(widthRatio, heightRatio)
        let scale = base * layer.scale
        return Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: image.size.width * scale, height: image.size.height * scale)
            .brightness(layer.brightness * 0.35)
            .blur(radius: layer.blur * size.width / 390)
            .rotationEffect(.degrees(layer.rotation))
            .position(
                x: size.width / 2 + layer.offsetX * size.width,
                y: size.height / 2 + layer.offsetY * size.height
            )
            .allowsHitTesting(false)
    }

    private var placeholder: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(.secondary)
            Text(L("Выберите изображение ниже"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
    }

    private var lockOverlay: some View {
        VStack(spacing: 2) {
            Image(systemName: "lock.fill")
                .font(.caption)
            Text(Date.now, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.caption2.weight(.medium))
            Text("09:41")
                .font(.system(size: 48, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        .padding(.top, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    private var homeOverlay: some View {
        VStack {
            Spacer()
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .frame(height: 54)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .overlay {
                    HStack(spacing: 18) {
                        ForEach(["app.fill", "safari", "message.fill", "music.note"], id: \.self) { icon in
                            Image(systemName: icon)
                                .font(.title3)
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.bottom, 12)
                }
        }
        .allowsHitTesting(false)
    }

    private func moveGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                guard !isInteractionDisabled, size.width > 0, size.height > 0 else { return }
                if dragOrigin == nil {
                    onGestureStart()
                    dragOrigin = CGPoint(x: layer.offsetX, y: layer.offsetY)
                }
                guard let origin = dragOrigin else { return }
                onMove(
                    origin.x + value.translation.width / size.width,
                    origin.y + value.translation.height / size.height
                )
            }
            .onEnded { _ in
                dragOrigin = nil
                onGestureEnd()
            }
    }

    private var scaleGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                guard !isInteractionDisabled else { return }
                if magnificationOrigin == nil {
                    onGestureStart()
                    magnificationOrigin = layer.scale
                }
                onScale((magnificationOrigin ?? 1) * value)
            }
            .onEnded { _ in
                magnificationOrigin = nil
                onGestureEnd()
            }
    }
}

struct TendiesPhotoPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onImage: (Data) -> Void
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: TendiesPhotoPicker
        init(_ parent: TendiesPhotoPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            guard let provider = results.first?.itemProvider else { return }
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
                guard let url, let data = try? Data(contentsOf: url), !data.isEmpty else {
                    Task { @MainActor in
                        globallogger.log("[Обои] Не удалось выбрать фото: \(error?.localizedDescription ?? L("Файл изображения недоступен"))")
                        self.parent.onError(L("Не удалось загрузить изображение. Попробуйте выбрать другое фото."))
                    }
                    return
                }
                Task { @MainActor in self.parent.onImage(data) }
            }
        }
    }
}

struct TendiesShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
