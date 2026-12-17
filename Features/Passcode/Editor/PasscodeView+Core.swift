import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PasscodeView: View {
    @ObservedObject var mgr: SwissKnifeManager
    var editorMode: PasscodeEditorMode = .passcode
    @StateObject var calibration = PasscodeCalibrationModel()
    @ObservedObject var pMgr = PasscodeThemeManager.shared
    @ObservedObject var logger = globallogger
    @Environment(\.colorScheme) var colorScheme

    @AppStorage("selectedPasscodeLanguage") var selectedLanguage: String = "ru"
    @AppStorage("selectedDialerRegion") var selectedDialerRegion: String = "other"
    @AppStorage("savedCustomLanguages") var savedCustomLanguagesData: String = ""
    @AppStorage("includeBoldPasscodeFonts") var includeBoldFonts: Bool = false
    @AppStorage("debugDeviceIdentifier") var debugDeviceIdentifier: String = ""
    @AppStorage("savedDeviceIndex") var savedDeviceIndex: Int = -1
    @AppStorage("isManualDeviceOverride") var isManualDeviceOverride: Bool = false
    @AppStorage("useCustomPasscodeRes") var useCustomPasscodeRes: Bool = false
    @AppStorage("customPasscodeResWidth") var customPasscodeResWidth: Int = 1170
    @AppStorage("customPasscodeResHeight") var customPasscodeResHeight: Int = 2532

    @State var availableLanguages = [("Английский (EN)", "en"), ("Русский (RU)", "ru"), ("Китайский (ZH)", "zh-Hans"), ("Испанский (ES)", "es"), ("Хинди (HI)", "hi"), ("Арабский (AR)", "ar"), ("Французский (FR)", "fr"), ("Бенгальский (BN)", "bn"), ("Португальский (PT)", "pt-BR"), ("Урду (UR)", "ur")]
    @State var selectedKeys: [String: Data] = [:]
    @State var cachedKeyImages: [String: UIImage] = [:]
    @State var showPicker = false
    @State var showFilePicker = false
    @State var processing = false
    @State var statusMessage = ""
    @State var generatedPassthmURL: URL?
    @State var showInstr = false
    @State var showDialerResetConfirmation = false
    @State var instrTitle = L("Тема успешно применена!")
    @State var isPhotoFromGallery = false
    @State var renderingTask: Task<Void, Never>? = nil
    @State var isLayersExpanded = false
    @State var isEditExpanded = false
    @State var targetKeyForPhoto: String? = nil
    @State var showKeyPhotoPicker = false
    @State var showUnifiedPhotoPicker = false
    @State var isImportedPassthmMode = false
    @State var isSmallFormat = false
    @State var isBigFormat = false
    @State var lastImportedURL: URL? = nil
    @State var editAllLayers = false
    @State var verticalBlockSpacing: Double = 0
    @State var horizontalBlockSpacing: Double = 0
    @State var combinedBlockSpacing: Double = 0
    @State var isSyncingSpacingSliders: Bool = false

    @State var gestureStartOffset: CGPoint? = nil
    @State var gestureStartZoom: CGFloat? = nil
    @State var gestureStartRotation: CGFloat? = nil
    @State var canvasDragStartOffset: CGPoint? = nil
    @State var cornerHandleStartZoom: CGFloat? = nil
    @State var cornerHandleStartRotation: CGFloat? = nil
    @State var cornerHandleStartStretchX: CGFloat? = nil
    @State var cornerHandleStartStretchY: CGFloat? = nil
    @State var gestureLockedCenter: CGPoint? = nil
    @State var gestureLockedBaseSize: CGSize? = nil
    @State var activeHandle: ActiveTransformHandle = .none
    @State var isMovePadPressed: Bool = false
    @State var movePadLiquidDrag: CGSize = .zero
    @State var pressedCircleKeyID: String? = nil
    @State var pressedCircleDrag: CGSize = .zero
    @State var recoilDipKeyID: String? = nil
    @State var recoilDipTask: Task<Void, Never>? = nil
    @State var isElasticButtonInteracting: Bool = false
    @State var lastSnappedAngle: CGFloat? = nil
    @State var lastSnappedScale: CGFloat? = nil
    @State var lastSnappedOffsetX: CGFloat? = nil
    @State var lastSnappedOffsetY: CGFloat? = nil
    @State var undoStack: [CanvasHistorySnapshot] = []
    @State var redoStack: [CanvasHistorySnapshot] = []
    @State var isRecordingGestureHistory = false

    let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    let mediumHaptic = UIImpactFeedbackGenerator(style: .medium)
    let heavyHaptic = UIImpactFeedbackGenerator(style: .heavy)
    let selectionHaptic = UISelectionFeedbackGenerator()
    let hapticThrottler = HapticThrottler(interval: 0.10)

    let minScaleLimit: CGFloat = 0.01, maxScaleLimit: CGFloat = 100.0
    var isDialerEditor: Bool { editorMode == .dialer }
    var allCircleKeyIDs: [String] {
        isDialerEditor ? ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"] : ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    }

    func gridPosition(for keyID: String) -> (row: Int, column: Int) {
        guard let index = allCircleKeyIDs.firstIndex(of: keyID) else { return (0, 0) }
        if !isDialerEditor && keyID == "0" { return (3, 1) }
        return (index / 3, index % 3)
    }

    var theme: PasscodeAdaptivePalette { PasscodeAdaptivePalette(isDark: colorScheme == .dark) }
    var canvasTransformAnimation: Animation? { calibration.isInteracting ? nil : PasscodeFluidSpring.smooth }

    var catalog: [(name: String, asset: String)] {
        PasscodeCombinedConstants.deviceCatalog
    }

    var resolvedDeviceEntry: (name: String, asset: String) {
        if isManualDeviceOverride {
            if savedDeviceIndex >= 0 && savedDeviceIndex < catalog.count {
                return catalog[savedDeviceIndex]
            }
            if !debugDeviceIdentifier.isEmpty,
               let byAsset = catalog.first(where: { $0.asset.caseInsensitiveCompare(debugDeviceIdentifier) == .orderedSame }) {
                return byAsset
            }
        } else {
            if !debugDeviceIdentifier.isEmpty,
               let byAsset = catalog.first(where: { $0.asset.caseInsensitiveCompare(debugDeviceIdentifier) == .orderedSame }) {
                return byAsset
            }
        }
        return ("iPhone", "")
    }

    var resolvedDeviceAsset: String {
        resolvedDeviceEntry.asset
    }

    var currentFullDeviceName: String {
        let rawName = resolvedDeviceEntry.name

        let wordsToRemove = [
            "Silver", "Space Gray", "Rose Gold", "Jet Black", "Black", "Blue", "Coral", "White", "Yellow",
            "Starlight", "Green", "Purple", "Gold", "Alpine Green", "Midnight Green", "Pacific Blue", "Graphite",
            "Sierra Blue", "Midnight", "Pink", "Space Black", "Deep Purple",
            "Black Titanium", "Blue Titanium", "Natural Titanium", "White Titanium", "Desert Titanium",
            "Teal", "Ultramarine", "Cosmic Orange", "Lavender", "Red", "PRODUCT(RED)",
            "(1st Gen)", "(2nd Gen)", "(3rd Gen)"
        ]
        let cleaned = wordsToRemove
            .sorted { $0.count > $1.count }
            .reduce(rawName) { $0.replacingOccurrences(of: $1, with: "", options: .caseInsensitive) }
            .replacingOccurrences(of: "()", with: "")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return cleaned.isEmpty ? "iPhone" : cleaned
    }

    var baseDeviceResolution: CGSize {
        switch currentFullDeviceName {
        case "iPhone 6s", "iPhone 7", "iPhone 8", "iPhone SE":
            return CGSize(width: 750, height: 1334)
        case "iPhone 6s Plus", "iPhone 7 Plus", "iPhone 8 Plus":
            return CGSize(width: 1080, height: 1920)
        case "iPhone XR", "iPhone 11":
            return CGSize(width: 828, height: 1792)
        case "iPhone 12 mini", "iPhone 13 mini":
            return CGSize(width: 1080, height: 2340)
        case "iPhone X", "iPhone XS", "iPhone 11 Pro":
            return CGSize(width: 1125, height: 2436)
        case "iPhone 12", "iPhone 12 Pro", "iPhone 13", "iPhone 13 Pro", "iPhone 14":
            return CGSize(width: 1170, height: 2532)
        case "iPhone 14 Pro", "iPhone 15", "iPhone 15 Pro", "iPhone 16", "iPhone 16e":
            return CGSize(width: 1179, height: 2556)
        case "iPhone 16 Pro", "iPhone 17", "iPhone 17e", "iPhone 17 Pro", "iPhone 18 Pro":
            return CGSize(width: 1206, height: 2622)
        case "iPhone XS Max", "iPhone 11 Pro Max":
            return CGSize(width: 1242, height: 2688)
        case "iPhone Air":
            return CGSize(width: 1260, height: 2736)
        case "iPhone 12 Pro Max", "iPhone 13 Pro Max", "iPhone 14 Plus":
            return CGSize(width: 1284, height: 2778)
        case "iPhone 14 Pro Max", "iPhone 15 Plus", "iPhone 15 Pro Max", "iPhone 16 Plus", "iPhone 16 Pro Max":
            return CGSize(width: 1290, height: 2796)
        case "iPhone 17 Pro Max", "iPhone 18 Pro Max", "iPhone Duo":
            return CGSize(width: 1320, height: 2868)
        default:
            return CGSize(width: 1170, height: 2532)
        }
    }

    var computedCustomResolution: CGSize {
        let base = baseDeviceResolution
        let totalWidth = max(240, min(6000, Int((Double(base.width) + horizontalBlockSpacing * 2).rounded())))
        let totalHeight = max(480, min(8000, Int((Double(base.height) + verticalBlockSpacing * 3).rounded())))
        return CGSize(width: totalWidth, height: totalHeight)
    }

    var displayDeviceLabel: String {
        currentFullDeviceName
    }

    var activeCustomRes: CGSize {
        computedCustomResolution
    }

    func updateCombinedSliderFromComponents() {
        guard !isSyncingSpacingSliders else { return }
        isSyncingSpacingSliders = true
        let avg = ((verticalBlockSpacing + horizontalBlockSpacing) / 2.0).rounded()
        combinedBlockSpacing = max(-120, min(120, avg))
        isSyncingSpacingSliders = false
    }

    func applyCombinedSliderChange(_ newValue: Double) {
        guard !isSyncingSpacingSliders else { return }
        isSyncingSpacingSliders = true
        let clamped = max(-120, min(120, newValue.rounded()))
        let delta = clamped - combinedBlockSpacing
        verticalBlockSpacing = max(-120, min(120, (verticalBlockSpacing + delta).rounded()))
        horizontalBlockSpacing = max(-120, min(120, (horizontalBlockSpacing + delta).rounded()))
        combinedBlockSpacing = clamped
        isSyncingSpacingSliders = false
        syncComputedCustomResolution()
        refreshForDeviceChange()
    }

    func computeCanvasSize(for res: CGSize) -> CGSize {
        let safeW = max(240.0, res.width)
        let safeH = max(480.0, res.height)

        let anchors: [(res: CGSize, canvas: CGSize)] = [
            (CGSize(width: 750, height: 1334), CGSize(width: 624, height: 720)),
            (CGSize(width: 1080, height: 1920), CGSize(width: 897, height: 1036)),
            (CGSize(width: 828, height: 1792), CGSize(width: 690, height: 812)),
            (CGSize(width: 1080, height: 2340), CGSize(width: 846, height: 1060)),
            (CGSize(width: 1125, height: 2436), CGSize(width: 882, height: 1104)),
            (CGSize(width: 1170, height: 2532), CGSize(width: 915, height: 1148)),
            (CGSize(width: 1179, height: 2556), CGSize(width: 924, height: 1160)),
            (CGSize(width: 1206, height: 2622), CGSize(width: 939, height: 1192)),
            (CGSize(width: 1242, height: 2688), CGSize(width: 1008, height: 1248)),
            (CGSize(width: 1260, height: 2736), CGSize(width: 987, height: 1268)),
            (CGSize(width: 1284, height: 2778), CGSize(width: 1005, height: 1288)),
            (CGSize(width: 1290, height: 2796), CGSize(width: 1008, height: 1296)),
            (CGSize(width: 1320, height: 2868), CGSize(width: 1032, height: 1328))
        ]

        let targetAspect = safeW / safeH
        let nearest = anchors.min { a, b in
            let aspectDiffA = abs((a.res.width / a.res.height) - targetAspect)
            let aspectDiffB = abs((b.res.width / b.res.height) - targetAspect)
            if abs(aspectDiffA - aspectDiffB) > 0.015 {
                return aspectDiffA < aspectDiffB
            }
            let distA = hypot(a.res.width - safeW, a.res.height - safeH)
            let distB = hypot(b.res.width - safeW, b.res.height - safeH)
            return distA < distB
        } ?? (res: CGSize(width: 1170, height: 2532), canvas: CGSize(width: 915, height: 1148))

        let ratioW = nearest.canvas.width / nearest.res.width
        let ratioH = nearest.canvas.height / nearest.res.height
        let calcW = (safeW * ratioW).rounded()
        let calcH = (safeH * ratioH).rounded()
        return CGSize(width: max(60, calcW), height: max(80, calcH))
    }

    var deviceMetrics: (res: CGSize, canvas: CGSize) {
        if useCustomPasscodeRes {
            let res = activeCustomRes
            return (res: res, canvas: computeCanvasSize(for: res))
        }

        let base = baseDeviceResolution
        switch currentFullDeviceName {
        case "iPhone 6s", "iPhone 7", "iPhone 8", "iPhone SE":
            return (base, CGSize(width: 624, height: 720))
        case "iPhone 6s Plus", "iPhone 7 Plus", "iPhone 8 Plus":
            return (base, CGSize(width: 897, height: 1036))
        case "iPhone XR", "iPhone 11":
            return (base, CGSize(width: 690, height: 812))
        case "iPhone 12 mini", "iPhone 13 mini":
            return (base, CGSize(width: 846, height: 1060))
        case "iPhone X", "iPhone XS", "iPhone 11 Pro":
            return (base, CGSize(width: 882, height: 1104))
        case "iPhone 12", "iPhone 12 Pro", "iPhone 13", "iPhone 13 Pro", "iPhone 14":
            return (base, CGSize(width: 915, height: 1148))
        case "iPhone 14 Pro", "iPhone 15", "iPhone 15 Pro", "iPhone 16", "iPhone 16e":
            return (base, CGSize(width: 924, height: 1160))
        case "iPhone 16 Pro", "iPhone 17", "iPhone 17e", "iPhone 17 Pro", "iPhone 18 Pro":
            return (base, CGSize(width: 939, height: 1192))
        case "iPhone XS Max", "iPhone 11 Pro Max":
            return (base, CGSize(width: 1008, height: 1248))
        case "iPhone Air":
            return (base, CGSize(width: 987, height: 1268))
        case "iPhone 12 Pro Max", "iPhone 13 Pro Max", "iPhone 14 Plus":
            return (base, CGSize(width: 1005, height: 1288))
        case "iPhone 14 Pro Max", "iPhone 15 Plus", "iPhone 15 Pro Max", "iPhone 16 Plus", "iPhone 16 Pro Max":
            return (base, CGSize(width: 1008, height: 1296))
        case "iPhone 17 Pro Max", "iPhone 18 Pro Max", "iPhone Duo":
            return (base, CGSize(width: 1032, height: 1328))
        default:
            return (base, CGSize(width: 915, height: 1148))
        }
    }

    var previewCanvasSize: CGSize { CGSize(width: 915.0, height: 1148.0) }
    var dynamicCanvasSize: CGSize { deviceMetrics.canvas }
    var uiScaleFactor: CGFloat { 1.0 }
    var scaleAdjustmentFactor: CGFloat { 1.0 }

    func syncComputedCustomResolution() {
        let calc = computedCustomResolution
        customPasscodeResWidth = Int(calc.width)
        customPasscodeResHeight = Int(calc.height)
    }

    nonisolated func resolveExistingCacheDirectories(fileManager: FileManager = .default, cachesRoot: String = "/var/mobile/Library/Caches", createIfMissing: Bool = false) -> (paths: [String], anyExisted: Bool) {
        var foundPaths: [String] = []
        var anyExisted = false

        for candidate in PasscodeCombinedConstants.telephonyDirs {
            let full = "\(cachesRoot)/\(candidate)"
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue {
                foundPaths.append(full)
                anyExisted = true
            } else if createIfMissing {
                try? fileManager.createDirectory(atPath: full, withIntermediateDirectories: true, attributes: nil)
                foundPaths.append(full)
            }
        }

        if let entries = try? fileManager.contentsOfDirectory(atPath: cachesRoot) {
            for entry in entries {
                let lower = entry.lowercased()
                guard lower.hasPrefix("telephonyui") else { continue }
                var isDir: ObjCBool = false
                let candidatePath = "\(cachesRoot)/\(entry)"
                if fileManager.fileExists(atPath: candidatePath, isDirectory: &isDir), isDir.boolValue {
                    if !foundPaths.contains(candidatePath) {
                        foundPaths.append(candidatePath)
                    }
                    anyExisted = true
                }
            }
        }

        if foundPaths.isEmpty {
            if createIfMissing {
                for candidate in PasscodeCombinedConstants.telephonyDirs {
                    let full = "\(cachesRoot)/\(candidate)"
                    try? fileManager.createDirectory(atPath: full, withIntermediateDirectories: true, attributes: nil)
                    foundPaths.append(full)
                }
            } else {
                foundPaths = PasscodeCombinedConstants.telephonyDirs.map { "\(cachesRoot)/\($0)" }
            }
        }

        return (foundPaths, anyExisted)
    }

    func scanKeysFromDirectory(_ dirPath: String) -> [String: Data] {
        let fm = FileManager.default
        var found: [String: Data] = [:]
        guard let enumerator = fm.enumerator(atPath: dirPath) else { return found }
        for case let relFile as String in enumerator {
            let lower = relFile.lowercased()
            guard lower.hasSuffix(".png") else { continue }
            for i in 0...9 {
                let keyStr = "\(i)"
                if found[keyStr] != nil { continue }
                let patterns = [
                    "other-2-\(i)--dark",
                    "-\(i)-",
                    "_\(i)_",
                    "_\(i)@",
                    "en-\(i)",
                    "/\(i).png",
                    "\(i).png"
                ]
                if patterns.contains(where: { lower.contains($0) }) {
                    let fullPath = "\(dirPath)/\(relFile)"
                    if let data = try? Data(contentsOf: URL(fileURLWithPath: fullPath)), !data.isEmpty {
                        found[keyStr] = data
                    }
                }
            }
        }
        return found
    }

    func loadSystemTelephonyUIIntoPreview() {
        processing = true
        statusMessage = L("Загрузка из TelephonyUI...")
        Task {
            let resolvedCaches = resolveExistingCacheDirectories(fileManager: FileManager.default, createIfMissing: false)
            var extracted: [String: Data] = [:]
            for cachePath in resolvedCaches.paths {
                let dirKeys = scanKeysFromDirectory(cachePath)
                for (k, v) in dirKeys where extracted[k] == nil {
                    extracted[k] = v
                }
            }

            guard !extracted.isEmpty else {
                await MainActor.run {
                    self.processing = false
                    self.statusMessage = L("Кэш TelephonyUI пуст или не найден")
                }
                return
            }

            let canvas = await MainActor.run { previewCanvasSize }
            let forceWideZero = await MainActor.run { isBigFormat }
            let zeroData = extracted["0"]
            let isWideZeroTheme = forceWideZero || (zeroData != nil && hasContentInTop10Pixels(data: zeroData!))
            let zImg = (zeroData ?? extracted["0"]).flatMap { UIImage(data: $0) }
            let assembled: UIImage? = (isWideZeroTheme && (zImg != nil || forceWideZero))
                ? assembleImportedCanvas(extracted: extracted, zeroImage: zImg, canvas: canvas, forceWideZero: forceWideZero)
                : nil
            let decodedMap = Self.decodeImagesMap(from: extracted)

            await MainActor.run {
                withAnimation(PasscodeFluidSpring.smooth) {
                    self.undoStack.removeAll()
                    self.redoStack.removeAll()
                    self.isImportedPassthmMode = (assembled == nil || forceWideZero)
                    let currentZoom: CGFloat = forceWideZero ? 1.5 : 1.0
                    if let assembled {
                        let newLayer = CanvasLayer(image: assembled, uncroppedImage: assembled)
                        self.calibration.layers = [newLayer]
                        self.calibration.activeLayerId = newLayer.id
                        self.calibration.isCustomPhotoLoaded = true
                        self.calibration.isNarrowZeroMode = false
                        self.calibration.lastProcessed = assembled
                        self.calibration.makeCirclesEnabled = false
                        self.calibration.zoomScale = currentZoom
                        self.calibration.reset()
                    } else {
                        self.calibration.layers.removeAll()
                        self.calibration.activeLayerId = nil
                        self.calibration.rawOriginalImage = nil
                        self.calibration.lastProcessed = nil
                        self.calibration.isCustomPhotoLoaded = false
                        self.calibration.isNarrowZeroMode = true
                        self.calibration.makeCirclesEnabled = true
                        self.calibration.isUnifiedCirclesMode = false
                        self.calibration.zoomScale = currentZoom
                        var initialLayers: [String: CircleCanvasLayer] = [:]
                        for key in self.allCircleKeyIDs {
                            var circleLayer = CircleCanvasLayer(keyID: key)
                            if let img = decodedMap[key] {
                                circleLayer.image = img
                                circleLayer.uncroppedImage = img
                                circleLayer.zoomScale = currentZoom
                                circleLayer.stretchX = 1.0
                                circleLayer.stretchY = 1.0
                            }
                            initialLayers[key] = circleLayer
                        }
                        self.calibration.circleOrder = self.allCircleKeyIDs
                        self.calibration.circleLayers = initialLayers
                        self.calibration.activeCircleKey = self.allCircleKeyIDs.first
                        self.calibration.syncToActiveCircleLayer()
                        self.editAllLayers = true
                    }
                    self.isPhotoFromGallery = false
                    self.selectedKeys = extracted
                    self.cachedKeyImages = decodedMap
                    self.generatedPassthmURL = nil
                    self.processing = false
                    self.statusMessage = ""
                }
                if self.calibration.makeCirclesEnabled {
                    self.updateCirclePreview()
                } else if !self.calibration.layers.isEmpty {
                    self.updatePreview()
                }
            }
        }
    }

    var statusBarIsError: Bool { statusMessage.contains("Ошибка") }
    var statusBarVisible: Bool { pMgr.isApplying || processing || !statusMessage.isEmpty }
    var statusBarCustomMessage: String? {
        guard !statusBarIsError else { return nil }
        if !statusMessage.isEmpty { return statusMessage }
        if pMgr.isApplying && pMgr.progress < 1.0 && !pMgr.message.isEmpty {
            return pMgr.message
        }
        return nil
    }

    var body: some View {





        Form {
                sourcesSection
                circlesManagementSection
                layersManagementSection
                interactivePreviewSection
                if statusBarVisible {
                    Section {
                        RunningProgressBar(
                            isSuccess: (pMgr.isApplying || processing) && pMgr.progress >= 1.0,
                            isError: statusBarIsError,
                            errorMessage: statusBarIsError ? statusMessage : nil,
                            customStatus: statusBarCustomMessage,
                            fraction: pMgr.isApplying ? pMgr.progress : nil,
                            isActive: pMgr.isApplying || processing,
                            onDismiss: { withAnimation(FluidSpring.smooth) { statusMessage = "" } }
                        )
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                    }.transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
                actionsSection
            }
            .applyiOS16ScrollDisabled(calibration.isInteracting || pressedCircleKeyID != nil || isElasticButtonInteracting)
            .navigationTitle(L(isDialerEditor ? "Картинки звонилки" : "Кастомизация пароля")).navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if useCustomPasscodeRes {
                    syncComputedCustomResolution()
                }
                updateCombinedSliderFromComponents()
                lightHaptic.prepare(); mediumHaptic.prepare(); heavyHaptic.prepare(); selectionHaptic.prepare()
                loadSavedCustomLanguages(); autoDetectLanguageIfNeeded(); setupCallbacks()
            }
            .compatibleOnChange(of: debugDeviceIdentifier) { _, _ in
                if useCustomPasscodeRes { syncComputedCustomResolution() }
                refreshForDeviceChange()
            }
            .compatibleOnChange(of: savedDeviceIndex) { _, _ in
                if useCustomPasscodeRes { syncComputedCustomResolution() }
                refreshForDeviceChange()
            }
            .compatibleOnChange(of: isManualDeviceOverride) { _, _ in
                if useCustomPasscodeRes { syncComputedCustomResolution() }
                refreshForDeviceChange()
            }
            .onDisappear {
                renderingTask?.cancel(); recoilDipTask?.cancel()
                calibration.isInteracting = false; isElasticButtonInteracting = false; pressedCircleKeyID = nil
            }
            .sheet(isPresented: $showPicker) {
                PasscodePhotoPicker(calibration: calibration) { loadedImg in
                    isPhotoFromGallery = true; isImportedPassthmMode = false; generatedPassthmURL = nil; addLayer(image: loadedImg)
                }
            }
            .sheet(isPresented: $showKeyPhotoPicker) {
                PasscodePhotoPicker(calibration: calibration) { loadedImg in
                    if let keyID = targetKeyForPhoto { generatedPassthmURL = nil; processAndSaveCirclePhoto(image: loadedImg, for: keyID) }
                }
            }
            .sheet(isPresented: $showUnifiedPhotoPicker) {
                PasscodePhotoPicker(calibration: calibration) { loadedImg in generatedPassthmURL = nil; applyUnifiedPhotoToAllCircles(image: loadedImg) }
            }
            .sheet(isPresented: $showInstr) { PasscodeInstructionSheet(title: instrTitle) }
            .alert(L("Сбросить клавиши звонилки?"), isPresented: $showDialerResetConfirmation) {
                Button(L("Отмена"), role: .cancel) {}
                Button(PasscodeCombinedConstants.isAirliftMode ? L("Сбросить кэш") : L("Восстановить"), role: .destructive) { restoreTheme() }
            } message: {
                Text(PasscodeCombinedConstants.isAirliftMode
                    ? L("Airlift не сохраняет оригинальные PNG. Будет сброшен кэш известных клавиш, чтобы iOS создала его заново.")
                    : L("Будут восстановлены только те оригинальные файлы, резервные копии которых были созданы перед применением."))
            }
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [UTType(filenameExtension: isDialerEditor ? "dialthm" : "passthm") ?? .zip, .zip], allowsMultipleSelection: false) { res in
                if case .success(let urls) = res, let url = urls.first { lastImportedURL = url; importFile(url: url, forceWideZero: isBigFormat) }
            }
    }
}
