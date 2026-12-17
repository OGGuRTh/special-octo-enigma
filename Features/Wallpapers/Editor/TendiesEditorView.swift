import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct TendiesEditorMessage: Identifiable {
    let id = UUID()
    let text: String
}

private enum TendiesEditorSheet: Identifiable {
    case photo
    case share

    var id: Int {
        switch self { case .photo: return 0; case .share: return 1 }
    }
}

struct TendiesEditorView: View {
    @StateObject private var model = TendiesEditorModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let canInstall: Bool
    let onInstall: (URL) -> Void

    @State private var showPackageImporter = false
    @State private var showNewConfirmation = false
    @State private var activeSheet: TendiesEditorSheet?
    @State private var message: TendiesEditorMessage?

    init(canInstall: Bool, onInstall: @escaping (URL) -> Void) {
        self.canInstall = canInstall
        self.onInstall = onInstall
    }

    var body: some View {
        Form {
            projectSection
            previewSection
            if model.currentSource != nil {
                cropSection
                appearanceSection
            }
            exportSection
        }
        .navigationTitle(L("Редактор обоев"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .task { await model.restoreDraft() }
        .onDisappear { model.saveDraftNow() }
        .compatibleOnChange(of: scenePhase) { _, phase in
            if phase != .active { model.saveDraftNow() }
        }
        .compatibleOnChange(of: model.errorMessage) { _, value in
            guard let value else { return }
            message = TendiesEditorMessage(text: value)
            model.errorMessage = nil
        }
        .compatibleOnChange(of: model.notice) { _, value in
            guard let value else { return }
            message = TendiesEditorMessage(text: value)
            model.notice = nil
        }
        .fileImporter(
            isPresented: $showPackageImporter,
            allowedContentTypes: [UTType(filenameExtension: "tendies") ?? .zip, .zip],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await model.openPackage(at: url) }
            case .failure(let error):
                model.errorMessage = error.localizedDescription
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .photo:
                TendiesPhotoPicker(
                    onImage: { data in
                        Task { await model.selectImage(data, for: model.selectedScreen) }
                    },
                    onError: { model.errorMessage = $0 }
                )
            case .share:
                if let url = model.generatedURL { TendiesShareSheet(url: url) }
            }
        }
        .alert(L("Новый проект?"), isPresented: $showNewConfirmation) {
            Button(L("Отмена"), role: .cancel) {}
            Button(L("Создать"), role: .destructive) { model.newDocument() }
        } message: {
            Text(L("Текущий проект останется доступен через кнопку отмены."))
        }
        .alert(item: $message) { item in
            Alert(title: Text(L("Редактор обоев")), message: Text(item.text), dismissButton: .default(Text(L("Понятно"))))
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Button { model.undo() } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!model.canUndo || model.isExporting)
            .accessibilityLabel(L("Отменить"))

            Button { model.redo() } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .disabled(!model.canRedo || model.isExporting)
            .accessibilityLabel(L("Повторить"))
        }
    }

    private var projectSection: some View {
        Section {
            TextField(L("Название обоев"), text: Binding(
                get: { model.document.name },
                set: { model.document.name = String($0.prefix(80)); model.generatedURL = nil }
            ))
            .textInputAutocapitalization(.words)

            Picker(L("Разрешение"), selection: Binding(
                get: { model.document.resolution },
                set: { value in model.performChange { $0.resolution = value } }
            )) {
                ForEach(TendiesResolution.allCases) { resolution in
                    Text(resolution.title).tag(resolution)
                }
            }

            Button { showPackageImporter = true } label: {
                Label(L("Открыть статический .tendies"), systemImage: "doc.zipper")
            }
            .disabled(model.isExporting || model.isImporting)

            Button { showNewConfirmation = true } label: {
                Label(L("Новый проект"), systemImage: "plus.square")
            }
            .disabled(model.isExporting || model.isImporting)
        } header: {
            Text(L("Проект"))
        } footer: {
            Text(L("Проект автоматически сохраняется как черновик. Создание не требует подключения к iPhone; оно нужно только для установки."))
        }
        .disabled(model.isExporting || model.isImporting)
    }

    private var previewSection: some View {
        Section {
            Picker(L("Экран"), selection: $model.selectedScreen) {
                ForEach(TendiesScreen.allCases) { screen in
                    Text(screen.title).tag(screen)
                }
            }
            .pickerStyle(.segmented)

            TendiesPreview(
                image: model.currentSource?.preview,
                layer: model.currentLayer,
                background: model.document.background,
                screen: model.selectedScreen,
                isInteractionDisabled: model.isImporting || model.isExporting,
                onGestureStart: { model.beginGesture() },
                onGestureEnd: { model.endGesture() },
                onMove: { x, y in
                    model.updateCurrentLayer { $0.offsetX = x; $0.offsetY = y }
                },
                onScale: { scale in model.updateCurrentLayer { $0.scale = scale } },
                onReset: { model.resetCurrentLayer() }
            )
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))

            Button { activeSheet = .photo } label: {
                Label(
                    model.currentSource == nil ? L("Выбрать изображение") : L("Заменить изображение"),
                    systemImage: "photo.on.rectangle.angled"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isImporting || model.isExporting)

            if model.currentSource != nil {
                Toggle(L("Одинаковые изображения на обоих экранах"), isOn: Binding(
                    get: { model.document.linksScreens },
                    set: { linked in
                        model.performChange { document in
                            document.linksScreens = linked
                            if linked { document.home = document.lock }
                        }
                    }
                ))
                .disabled(model.isExporting)

                Button(role: .destructive) { model.removeImage(for: model.selectedScreen) } label: {
                    Label(L("Убрать изображение с этого экрана"), systemImage: "trash")
                }
                .disabled(model.isExporting)
            }

            if model.selectedScreen == .home, !model.document.linksScreens {
                Button { model.copyLockToHome() } label: {
                    Label(L("Скопировать настройки экрана блокировки"), systemImage: "doc.on.doc")
                }
                .disabled(model.document.lock.sourceID == nil || model.isExporting)
            }
        } header: {
            Text(L("Холст"))
        } footer: {
            if let source = model.currentSource {
                Text(L("Исходник: %@ × %@ пикс. Превью уменьшено, экспорт использует оригинал.", number(source.pixelSize.width), number(source.pixelSize.height)))
            } else {
                Text(L("Двигайте фотографию пальцем, меняйте масштаб щипком. Два касания сбрасывают кадрирование."))
            }
        }
        .disabled(model.isExporting || model.isImporting)
    }

    private var cropSection: some View {
        Section {
            Picker(L("Размещение"), selection: Binding(
                get: { model.currentLayer.mode },
                set: { mode in model.performChange { document in
                    var layer = document.layer(for: model.selectedScreen)
                    layer.mode = mode
                    document.setLayer(layer, for: model.selectedScreen)
                } }
            )) {
                ForEach(TendiesContentMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            sliderRow(
                title: L("Масштаб"),
                valueText: "\(Int((model.currentLayer.scale * 100).rounded()))%",
                value: model.currentLayer.scale,
                range: 0.25...4
            ) { value in model.updateCurrentLayer { $0.scale = value } }

            sliderRow(
                title: L("Поворот"),
                valueText: "\(Int(model.currentLayer.rotation.rounded()))°",
                value: model.currentLayer.rotation,
                range: -180...180
            ) { value in model.updateCurrentLayer { $0.rotation = value } }

            HStack {
                Label(L("По горизонтали"), systemImage: "arrow.left.and.right")
                Spacer()
                Text("\(Int((model.currentLayer.offsetX * 100).rounded()))%")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            offsetSlider(axis: .horizontal)

            HStack {
                Label(L("По вертикали"), systemImage: "arrow.up.and.down")
                Spacer()
                Text("\(Int((model.currentLayer.offsetY * 100).rounded()))%")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            offsetSlider(axis: .vertical)

            Button { model.resetCurrentLayer() } label: {
                Label(L("Сбросить кадрирование"), systemImage: "arrow.counterclockwise")
            }
            .disabled(model.isExporting)
        } header: {
            Text(L("Кадрирование"))
        }
        .disabled(model.isExporting || model.isImporting)
    }

    private var appearanceSection: some View {
        Section {
            ColorPicker(L("Цвет фона"), selection: Binding(
                get: { Color(model.document.background.uiColor) },
                set: { color in
                    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                    guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
                    model.document.background = TendiesRGBColor(red: Double(red), green: Double(green), blue: Double(blue))
                    model.generatedURL = nil
                }
            ), supportsOpacity: false)

            sliderRow(
                title: L("Яркость"),
                valueText: "\(Int((model.currentLayer.brightness * 100).rounded()))%",
                value: model.currentLayer.brightness,
                range: -1...1
            ) { value in model.updateCurrentLayer { $0.brightness = value } }

            sliderRow(
                title: L("Размытие"),
                valueText: "\(Int(model.currentLayer.blur.rounded()))",
                value: model.currentLayer.blur,
                range: 0...40
            ) { value in model.updateCurrentLayer { $0.blur = value } }
        } header: {
            Text(L("Внешний вид"))
        } footer: {
            Text(L("Фон виден в режиме «По размеру» и при повороте. Яркость и размытие применяются к каждому экрану отдельно."))
        }
        .disabled(model.isExporting || model.isImporting)
    }

    private var exportSection: some View {
        Section {
            if model.isImporting {
                HStack {
                    ProgressView()
                    Text(L("Чтение изображения…"))
                }
            }

            if model.isExporting {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(model.exportStatus)
                            .font(.subheadline)
                        Spacer()
                        Text("\(Int((model.exportProgress * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: model.exportProgress)
                    Button(L("Отменить экспорт"), role: .cancel) { model.cancelExport() }
                }
            }

            Button { model.export() } label: {
                Label(L("Создать .tendies"), systemImage: "square.and.arrow.down.on.square")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canExport)

            if let url = model.generatedURL, !model.isExporting {
                Button { activeSheet = .share } label: {
                    Label(L("Поделиться файлом"), systemImage: "square.and.arrow.up")
                }

                Button {
                    dismiss()
                    onInstall(url)
                } label: {
                    Label(L("Установить через текущий движок"), systemImage: "iphone.and.arrow.forward")
                }
                .disabled(!canInstall)
            }
        } header: {
            Text(L("Готовый файл"))
        } footer: {
            if let url = model.generatedURL {
                Text(L("Сохранено: %@. Файл также доступен в «Мои данные».", url.lastPathComponent))
            } else if !canInstall {
                Text(L("Экспорт доступен всегда. Для установки выберите поддерживаемый движок и подготовьте подключение."))
            } else {
                Text(L("Создаются статические обои. Анимация, видео и эффект глубины в этом редакторе не генерируются."))
            }
        }
    }

    private enum OffsetAxis { case horizontal, vertical }

    private func offsetSlider(axis: OffsetAxis) -> some View {
        Slider(value: Binding(
            get: { axis == .horizontal ? model.currentLayer.offsetX : model.currentLayer.offsetY },
            set: { value in
                model.updateCurrentLayer {
                    if axis == .horizontal { $0.offsetX = value } else { $0.offsetY = value }
                }
            }
        ), in: -1...1, onEditingChanged: sliderEditingChanged)
        .disabled(model.isExporting)
    }

    private func sliderRow(title: String, valueText: String, value: Double, range: ClosedRange<Double>, update: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: Binding(get: { value }, set: update), in: range, onEditingChanged: sliderEditingChanged)
                .disabled(model.isExporting)
        }
    }

    private func sliderEditingChanged(_ editing: Bool) {
        if editing { model.beginGesture() } else { model.endGesture() }
    }

    private func number(_ value: CGFloat) -> String {
        String(Int(value.rounded()))
    }
}
