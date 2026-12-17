import SwiftUI
import UIKit
import Foundation
import PhotosUI
import Combine
import UniformTypeIdentifiers
import Compression
import AirliftFFI




import SwiftUI
import UIKit
import Foundation
import PhotosUI
import Combine
import UniformTypeIdentifiers
import Compression
import AirliftFFI

final class HapticThrottler {
    var lastTriggerTime: Date = .distantPast
    let interval: TimeInterval
    init(interval: TimeInterval = 0.5) { self.interval = interval }
    func impact(_ generator: UIImpactFeedbackGenerator) {
        let now = Date()
        guard now.timeIntervalSince(lastTriggerTime) >= interval else { return }
        lastTriggerTime = now
        generator.impactOccurred()
    }
}

nonisolated enum PasscodeCombinedConstants {
    static let privilegedRootURL = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-SwissKnife/PasscodeThemes")
    static let legacyRootURL = URL(fileURLWithPath: "/var/mobile/.DO-NOT-DELETE-lara/PasscodeThemes")
    static let sandboxRootURL = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support/SwissKnife/PasscodeThemes")
    static let rootURL: URL = {
        let fm = FileManager.default
        return fm.fileExists(atPath: legacyRootURL.path) && !fm.fileExists(atPath: privilegedRootURL.path) ? legacyRootURL : privilegedRootURL
    }()
    static var backupDir: URL {
        usesSandboxBackupStorage ? sandboxRootURL.appendingPathComponent("Originals") : rootURL.appendingPathComponent("Originals")
    }
    static var backupLookupDirs: [URL] {
        var seen = Set<String>()
        return [
            backupDir,
            sandboxRootURL.appendingPathComponent("Originals"),
            privilegedRootURL.appendingPathComponent("Originals"),
            legacyRootURL.appendingPathComponent("Originals")
        ].filter { seen.insert($0.path).inserted }
    }
    static let canvasSize = CGSize(width: 915, height: 1148)
    static let telephonyDirs: [String] = ["TelephonyUI-8", "TelephonyUI-9", "TelephonyUI-10"]
    static var currentEngine: String {
        UserDefaults.standard.string(forKey: "selectedExploitEngine") ?? "DarkSword"
    }
    static var isAirliftMode: Bool { currentEngine == "Airlift" }
    static var isSparseRestoreMode: Bool { currentEngine == "SparseRestore" }
    static var isBookRestoreMode: Bool { currentEngine == "BookRestore" }
    static var isEscapeMode: Bool { currentEngine == "Escape" }
    static var isWorseQueryMode: Bool { currentEngine == "WorseQuery" }
    static var isHotd0gMode: Bool { currentEngine == "hotd0g" }
    static var isKFDMode: Bool { currentEngine == "KFD" }
    static var isMDCMode: Bool {
        currentEngine == "MDC" || currentEngine == "MacDirtyCow" || currentEngine == "macDirtyCow"
    }
    static var isJailbreakOrRootMode: Bool {
        currentEngine == "Jailbreak" || currentEngine == "Root" || currentEngine == "jailbreak" || currentEngine == "root"
    }
    static var usesSandboxBackupStorage: Bool {
        isAirliftMode || isSparseRestoreMode || isBookRestoreMode || isEscapeMode || isWorseQueryMode || isHotd0gMode || isKFDMode || isMDCMode
    }
    static var isAirliftOrEscapeMode: Bool {
        isAirliftMode || isSparseRestoreMode || isBookRestoreMode || isEscapeMode || isWorseQueryMode || isHotd0gMode || isKFDMode || isMDCMode || isJailbreakOrRootMode
    }

    static let deviceCatalog: [(name: String, asset: String)] = [

        ("iPhone 6s Silver", "iphone6sSilver"),
        ("iPhone 6s Space Gray", "iphone6sSpaceGray"),
        ("iPhone 6s Gold", "iphone6sGold"),
        ("iPhone 6s Rose Gold", "iphone6sRoseGold"),
        ("iPhone 6s Plus Silver", "iphone6sPlusSilver"),
        ("iPhone 6s Plus Space Gray", "iphone6sPlusSpaceGray"),
        ("iPhone 6s Plus Gold", "iphone6sPlusGold"),
        ("iPhone 6s Plus Rose Gold", "iphone6sPlusRoseGold"),


        ("iPhone SE Silver", "iphoneSeSilver"),
        ("iPhone SE Space Gray", "iphoneSeSpaceGray"),
        ("iPhone SE Gold", "iphoneSeGold"),
        ("iPhone SE Rose Gold", "iphoneSeRoseGold"),
        ("iPhone SE (2nd Gen) Black", "iphoneBlack"),
        ("iPhone SE (2nd Gen) White", "iphoneWhite"),
        ("iPhone SE (2nd Gen) PRODUCT(RED)", "iphoneRed"),
        ("iPhone SE (3rd Gen) Midnight", "iphoneBlack"),
        ("iPhone SE (3rd Gen) Starlight", "iphoneStarLight"),
        ("iPhone SE (3rd Gen) PRODUCT(RED)", "iphoneRed"),


        ("iPhone 7 Black", "iphone7Black"),
        ("iPhone 7 Jet Black", "iphone7JetBlack"),
        ("iPhone 7 Silver", "iphone7Silver"),
        ("iPhone 7 Gold", "iphone7Gold"),
        ("iPhone 7 Rose Gold", "iphone7RoseGold"),
        ("iPhone 7 PRODUCT(RED)", "iphone7Red"),
        ("iPhone 7 Plus Black", "iphone7PlusBlack"),
        ("iPhone 7 Plus Jet Black", "iphone7PlusJetBlack"),
        ("iPhone 7 Plus Silver", "iphone7PlusSilver"),
        ("iPhone 7 Plus Gold", "iphone7PlusGold"),
        ("iPhone 7 Plus Rose Gold", "iphone7PlusRoseGold"),
        ("iPhone 7 Plus PRODUCT(RED)", "iphone7PlusRed"),


        ("iPhone 8 Space Gray", "iphone8SpaceGray"),
        ("iPhone 8 Silver", "iphone8Silver"),
        ("iPhone 8 Gold", "iphone8Gold"),
        ("iPhone 8 PRODUCT(RED)", "iphone8Red"),
        ("iPhone 8 Plus Space Gray", "iphone8PlusSpaceGray"),
        ("iPhone 8 Plus Silver", "iphone8PlusSilver"),
        ("iPhone 8 Plus Gold", "iphone8PlusGold"),
        ("iPhone 8 Plus PRODUCT(RED)", "iphone8PlusRed"),


        ("iPhone X Silver", "iphoneXsilver"),
        ("iPhone X Space Gray", "iphoneXspaceGray"),
        ("iPhone XS Silver", "iphoneXsilver"),
        ("iPhone XS Space Gray", "iphoneXspaceGray"),
        ("iPhone XS Gold", "iphoneXsGold"),
        ("iPhone XS Max Silver", "iphoneXsMaxSilver"),
        ("iPhone XS Max Space Gray", "iphoneXsMaxSpaceGray"),
        ("iPhone XS Max Gold", "iphoneXsMaxGold"),
        ("iPhone XR Black", "iphoneXrBlack"),
        ("iPhone XR Blue", "iphoneXrBlue"),
        ("iPhone XR Coral", "iphoneXrCoral"),
        ("iPhone XR PRODUCT(RED)", "iphoneXrRED"),
        ("iPhone XR White", "iphoneXrWhite"),
        ("iPhone XR Yellow", "iphoneXrYellow"),


        ("iPhone 11 Black", "iphone11Black"),
        ("iPhone 11 Green", "iphone11Green"),
        ("iPhone 11 Purple", "iphone11Purple"),
        ("iPhone 11 PRODUCT(RED)", "iphone11Red"),
        ("iPhone 11 White", "iphone11White"),
        ("iPhone 11 Yellow", "iphone11yellow"),
        ("iPhone 11 Pro Gold", "iphone11ProGold"),
        ("iPhone 11 Pro Alpine Green", "iphone11ProGreen"),
        ("iPhone 11 Pro Silver", "iphone11ProSilver"),
        ("iPhone 11 Pro Space Gray", "iphone11ProSpaceGray"),
        ("iPhone 11 Pro Max Gold", "iphone11ProGold"),
        ("iPhone 11 Pro Max Alpine Green", "iphone11ProGreen"),
        ("iPhone 11 Pro Max Silver", "iphone11ProSilver"),
        ("iPhone 11 Pro Max Space Gray", "iphone11ProSpaceGray"),


        ("iPhone 12 mini Black", "iphone12MiniBlack"),
        ("iPhone 12 mini Blue", "iphone12MiniBlue"),
        ("iPhone 12 mini Green", "iphone12MiniGreen"),
        ("iPhone 12 mini Purple", "iphone12MiniPurple"),
        ("iPhone 12 mini PRODUCT(RED)", "iphone12MiniRED"),
        ("iPhone 12 mini White", "iphone12MiniWhite"),
        ("iPhone 12 Blue", "iphone12Blue"),
        ("iPhone 12 Green", "iphone12green"),
        ("iPhone 12 Purple", "iphone12Purple"),
        ("iPhone 12 PRODUCT(RED)", "iphone12RED"),
        ("iPhone 12 White", "iphone12White"),
        ("iPhone 12 Black", "iphone12Black"),
        ("iPhone 12 Pro Pacific Blue", "iphone12ProBlue"),
        ("iPhone 12 Pro Gold", "iphone12ProGold"),
        ("iPhone 12 Pro Graphite", "iphone12ProGraphite"),
        ("iPhone 12 Pro Silver", "iphone12proSilver"),
        ("iPhone 12 Pro Max Pacific Blue", "iphone12ProBlue"),
        ("iPhone 12 Pro Max Gold", "iphone12ProGold"),
        ("iPhone 12 Pro Max Graphite", "iphone12ProGraphite"),
        ("iPhone 12 Pro Max Silver", "iphone12proSilver"),


        ("iPhone 13 mini Blue", "iphone13MiniBlue"),
        ("iPhone 13 mini Green", "iphone13MiniGreen"),
        ("iPhone 13 mini Midnight", "iphone13MiniMidnight"),
        ("iPhone 13 mini Pink", "iphone13MiniPink"),
        ("iPhone 13 mini PRODUCT(RED)", "iphone13MiniRED"),
        ("iPhone 13 mini Starlight", "iphone13MiniStarLight"),
        ("iPhone 13 Blue", "iphone13Blue"),
        ("iPhone 13 Green", "iphone13Green"),
        ("iPhone 13 Midnight", "iphone13Midnight"),
        ("iPhone 13 Pink", "iphone13pink"),
        ("iPhone 13 PRODUCT(RED)", "iphone13RED"),
        ("iPhone 13 Starlight", "iphone13StarLight"),
        ("iPhone 13 Pro Sierra Blue", "iphone13ProBlue"),
        ("iPhone 13 Pro Gold", "iphone13ProGold"),
        ("iPhone 13 Pro Graphite", "iphone13ProGraphite"),
        ("iPhone 13 Pro Alpine Green", "iphone13ProGreen"),
        ("iPhone 13 Pro Silver", "iphone13ProSilver"),
        ("iPhone 13 Pro Max Sierra Blue", "iphone13ProBlue"),
        ("iPhone 13 Pro Max Gold", "iphone13ProGold"),
        ("iPhone 13 Pro Max Graphite", "iphone13ProGraphite"),
        ("iPhone 13 Pro Max Alpine Green", "iphone13ProGreen"),
        ("iPhone 13 Pro Max Silver", "iphone13ProSilver"),


        ("iPhone 14 Blue", "iphone14Blue"),
        ("iPhone 14 Midnight", "iphone14Midnight"),
        ("iPhone 14 Purple", "iphone14Purple"),
        ("iPhone 14 PRODUCT(RED)", "iphone14RED"),
        ("iPhone 14 Yellow", "iphone14Yellow"),
        ("iPhone 14 Starlight", "iphone14Starlight"),
        ("iPhone 14 Plus Blue", "iphone14PlusBlue"),
        ("iPhone 14 Plus Midnight", "iphone14PlusMidnight"),
        ("iPhone 14 Plus Purple", "iphone14PlusPurple"),
        ("iPhone 14 Plus PRODUCT(RED)", "iphone14PlusRED"),
        ("iPhone 14 Plus Yellow", "iphone14PlusYellow"),
        ("iPhone 14 Plus Starlight", "iphone14PlusStarlight"),
        ("iPhone 14 Pro Space Black", "iphone14ProBlack"),
        ("iPhone 14 Pro Gold", "iphone14ProGold"),
        ("iPhone 14 Pro Deep Purple", "iphone14ProMaxDeepPurple"),
        ("iPhone 14 Pro Silver", "iphone14ProSilver"),
        ("iPhone 14 Pro Max Space Black", "iphone14ProBlack"),
        ("iPhone 14 Pro Max Gold", "iphone14ProMaxGold"),
        ("iPhone 14 Pro Max Deep Purple", "iphone14ProMaxDeepPurple"),
        ("iPhone 14 Pro Max Silver", "iphone14ProSilver"),


        ("iPhone 15 Blue", "iphone15Blue"),
        ("iPhone 15 Black", "iphone15Graphite"),
        ("iPhone 15 Green", "iphone15Green"),
        ("iPhone 15 Pink", "iphone15Pink"),
        ("iPhone 15 Yellow", "iphone15Yellow"),
        ("iPhone 15 Plus Blue", "iphone15PlusBlue"),
        ("iPhone 15 Plus Black", "iphone15PlusBlack"),
        ("iPhone 15 Plus Green", "iphone15PlusGreen"),
        ("iPhone 15 Plus Pink", "iphone15PlusPink"),
        ("iPhone 15 Plus Yellow", "iphone15PlusYellow"),
        ("iPhone 15 Pro Black Titanium", "iphone15ProBlack"),
        ("iPhone 15 Pro Blue Titanium", "iphone15ProBlue"),
        ("iPhone 15 Pro Natural Titanium", "iphone15ProNatural"),
        ("iPhone 15 Pro White Titanium", "iphone15ProWhite"),
        ("iPhone 15 Pro Max Black Titanium", "iphone15ProBlack"),
        ("iPhone 15 Pro Max Blue Titanium", "iphone15ProBlue"),
        ("iPhone 15 Pro Max Natural Titanium", "iphone15ProNatural"),
        ("iPhone 15 Pro Max White Titanium", "iphone15ProWhite"),


        ("iPhone 16 Black", "iphone16Black"),
        ("iPhone 16 Pink", "iphone16Pink"),
        ("iPhone 16 Teal", "iphone16Teal"),
        ("iPhone 16 Ultramarine", "iphone16Ultramarine"),
        ("iPhone 16 White", "iphone16White"),
        ("iPhone 16 Plus Black", "iphone16PlusBlack"),
        ("iPhone 16 Plus Pink", "iphone16PlusPink"),
        ("iPhone 16 Plus Teal", "iphone16PlusTeal"),
        ("iPhone 16 Plus Ultramarine", "iphone16PlusUltramarine"),
        ("iPhone 16 Plus White", "iphone16PlusWhite"),
        ("iPhone 16e Black", "iphone16eBlack"),
        ("iPhone 16e White", "iphone16eWhite"),
        ("iPhone 16 Pro Black Titanium", "iphone16proBlack"),
        ("iPhone 16 Pro Desert Titanium", "iphone16ProDisert"),
        ("iPhone 16 Pro Natural Titanium", "iphone16proNatural"),
        ("iPhone 16 Pro White Titanium", "iphone16ProWhite"),
        ("iPhone 16 Pro Max Black Titanium", "iphone16proBlack"),
        ("iPhone 16 Pro Max Desert Titanium", "iphone16ProDisert"),
        ("iPhone 16 Pro Max Natural Titanium", "iphone16proNatural"),
        ("iPhone 16 Pro Max White Titanium", "iphone16proWhite"),


        ("iPhone 17 Black", "iphone17Black"),
        ("iPhone 17 Blue", "iphone17blue"),
        ("iPhone 17 Cosmic Orange", "iphone17CosmicOrange"),
        ("iPhone 17 Green", "iphone17Green"),
        ("iPhone 17 Lavender", "iphone17Lavender"),
        ("iPhone 17 White", "iphone17White"),
        ("iPhone 17e Black", "iphone17eBlack"),
        ("iPhone 17e White", "iphone17eWhite"),
        ("iPhone 17 Pro Blue", "iphone17ProBlue"),
        ("iPhone 17 Pro Cosmic Orange", "iphone17ProOrange"),
        ("iPhone 17 Pro Silver", "iphone17ProSilver"),
        ("iPhone 17 Pro Max Blue", "iphone17ProBlue"),
        ("iPhone 17 Pro Max Cosmic Orange", "iphone17ProOrange"),
        ("iPhone 17 Pro Max Silver", "iphone17ProSilver"),
        ("iPhone Air Black", "iphoneAirBlack"),
        ("iPhone Air Blue", "iphoneAIRblue"),
        ("iPhone Air Gold", "iphoneAirGold"),
        ("iPhone Air White", "iphoneAirWhite"),


        ("iPhone 18 Pro Black", "iphone18ProBlack"),
        ("iPhone 18 Pro Silver", "iphone18ProSilver"),
        ("iPhone 18 Pro Blue", "iphone18ProBlue"),
        ("iPhone 18 Pro Max Black", "iphone18ProBlack"),
        ("iPhone 18 Pro Max Silver", "iphone18ProSilver"),
        ("iPhone 18 Pro Max Blue", "iphone18ProBlue"),
        ("iPhone Duo Black", "iphoneDuoBlack"),
        ("iPhone Duo Silver", "iphoneDuoSilver")
    ]
}

nonisolated func sanitizeScaleFactor(_ value: CGFloat, fallback: CGFloat = 1.0, minValue: CGFloat = 0.05) -> CGFloat {
    guard !value.isNaN, !value.isInfinite else { return fallback }
    return max(minValue, value)
}

struct CanvasLayer: Identifiable, Equatable {
    let id: UUID
    var image: UIImage
    var uncroppedImage: UIImage
    var zoomScale: CGFloat
    var stretchX: CGFloat
    var stretchY: CGFloat
    var offsetX: CGFloat
    var offsetY: CGFloat
    var rotationAngle: CGFloat
    var opacity: CGFloat
    var scaleToFitCanvas: Bool
    var smartCropEnabled: Bool

    init(id: UUID = UUID(), image: UIImage, uncroppedImage: UIImage? = nil, zoomScale: CGFloat = 1.0, stretchX: CGFloat = 1.0, stretchY: CGFloat = 1.0, offsetX: CGFloat = 0.0, offsetY: CGFloat = 0.0, rotationAngle: CGFloat = 0.0, opacity: CGFloat = 1.0, scaleToFitCanvas: Bool = false, smartCropEnabled: Bool = false) {
        self.id = id; self.image = image; self.uncroppedImage = uncroppedImage ?? image
        self.zoomScale = zoomScale; self.stretchX = stretchX; self.stretchY = stretchY
        self.offsetX = offsetX; self.offsetY = offsetY; self.rotationAngle = rotationAngle
        self.opacity = opacity; self.scaleToFitCanvas = scaleToFitCanvas; self.smartCropEnabled = smartCropEnabled
    }

    static func == (lhs: CanvasLayer, rhs: CanvasLayer) -> Bool {
        lhs.id == rhs.id && lhs.zoomScale == rhs.zoomScale && lhs.stretchX == rhs.stretchX && lhs.stretchY == rhs.stretchY && lhs.offsetX == rhs.offsetX && lhs.offsetY == rhs.offsetY && lhs.rotationAngle == rhs.rotationAngle && lhs.opacity == rhs.opacity && lhs.scaleToFitCanvas == rhs.scaleToFitCanvas && lhs.smartCropEnabled == rhs.smartCropEnabled
    }
}

struct CircleCanvasLayer: Identifiable, Equatable {
    let id = UUID()
    var keyID: String
    var image: UIImage?
    var uncroppedImage: UIImage?
    var zoomScale: CGFloat = 1.0
    var stretchX: CGFloat = 1.0
    var stretchY: CGFloat = 1.0
    var offsetX: CGFloat = 0.0
    var offsetY: CGFloat = 0.0
    var rotationAngle: CGFloat = 0.0
    var opacity: CGFloat = 1.0
    var cropRemoved: Bool = false
}

struct TransformBoxGeometry {
    var center: CGPoint
    var size: CGSize
    var baseUnscaledSize: CGSize
    var rotation: CGFloat
    var slotMaskCenter: CGPoint? = nil
    var slotMaskSize: CGSize? = nil
    var slotMaskIsCircle: Bool = true
}

@MainActor
final class PasscodeCalibrationModel: ObservableObject {
    @Published var layers: [CanvasLayer] = [] { didSet { if !isSyncing { onChange?() } } }
    @Published var activeLayerId: UUID? { didSet { if !isSyncing { syncToActiveLayer() } } }
    @Published var zoomScale: CGFloat = 1.0 { didSet { updateActiveProps { $0.zoomScale = sanitizeScaleFactor(zoomScale, fallback: 1.0, minValue: 0.01) } } }
    @Published var stretchX: CGFloat = 1.0 { didSet { updateActiveProps { $0.stretchX = sanitizeScaleFactor(stretchX) } } }
    @Published var stretchY: CGFloat = 1.0 { didSet { updateActiveProps { $0.stretchY = sanitizeScaleFactor(stretchY) } } }
    @Published var offsetX: CGFloat = 0.0 { didSet { updateActiveProps { $0.offsetX = offsetX.isNaN ? 0.0 : offsetX } } }
    @Published var offsetY: CGFloat = 0.0 { didSet { updateActiveProps { $0.offsetY = offsetY.isNaN ? 0.0 : offsetY } } }
    @Published var rotationAngle: CGFloat = 0.0 { didSet { updateActiveProps { $0.rotationAngle = rotationAngle.isNaN ? 0.0 : rotationAngle } } }
    @Published var opacity: CGFloat = 1.0 { didSet { updateActiveProps { $0.opacity = max(0.0, min(1.0, opacity.isNaN ? 1.0 : opacity)) } } }
    @Published var scaleToFitCanvas: Bool = false { didSet { updateActiveLayer { $0.scaleToFitCanvas = scaleToFitCanvas }; onScaleToFitChanged?() } }
    @Published var smartCropEnabled: Bool = false { didSet { updateActiveLayer { $0.smartCropEnabled = smartCropEnabled }; onSmartCropChanged?() } }
    @Published var makeCirclesEnabled: Bool = false { didSet { if makeCirclesEnabled && circleOrder.isEmpty { setupInitialCircles() } } }
    @Published var isUnifiedCirclesMode: Bool = false
    @Published var unifiedCircleImage: UIImage? = nil
    @Published var unifiedCropRemoved: Bool = false
    @Published var circleOrder: [String] = [] { didSet { if !isSyncing { onChange?() } } }
    @Published var circleLayers: [String: CircleCanvasLayer] = [:] { didSet { if !isSyncing { onChange?() } } }
    @Published var activeCircleKey: String? = nil { didSet { if !isSyncing { syncToActiveCircleLayer() } } }

    var onScaleToFitChanged: (() -> Void)?
    var onSmartCropChanged: (() -> Void)?
    var onChange: (() -> Void)?

    @Published var rawOriginalImage: UIImage?
    @Published var lastProcessed: UIImage?
    @Published var isCustomPhotoLoaded: Bool = false
    @Published var isNarrowZeroMode: Bool = false
    @Published var showGuideX: Bool = false
    @Published var showGuideY: Bool = false
    @Published var activeHudText: String? = nil
    @Published var isInteracting: Bool = false

    var isSyncing = false

    func setupInitialCircles(keyIDs: [String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]) {
        circleOrder = keyIDs
        circleLayers = Dictionary(uniqueKeysWithValues: keyIDs.map { ($0, CircleCanvasLayer(keyID: $0)) })
        activeCircleKey = keyIDs.first
    }

    func syncToActiveLayer() {
        guard !isSyncing, !makeCirclesEnabled, let id = activeLayerId, let layer = layers.first(where: { $0.id == id }) else { return }
        isSyncing = true
        zoomScale = sanitizeScaleFactor(layer.zoomScale, fallback: 1.0, minValue: 0.01)
        stretchX = sanitizeScaleFactor(layer.stretchX)
        stretchY = sanitizeScaleFactor(layer.stretchY)
        offsetX = layer.offsetX; offsetY = layer.offsetY; rotationAngle = layer.rotationAngle
        opacity = layer.opacity; scaleToFitCanvas = layer.scaleToFitCanvas; smartCropEnabled = layer.smartCropEnabled
        isSyncing = false
    }

    func syncToActiveCircleLayer() {
        guard !isSyncing, makeCirclesEnabled, !isUnifiedCirclesMode, let key = activeCircleKey, let layer = circleLayers[key] else { return }
        isSyncing = true
        zoomScale = sanitizeScaleFactor(layer.zoomScale, fallback: 1.0, minValue: 0.01)
        stretchX = sanitizeScaleFactor(layer.stretchX)
        stretchY = sanitizeScaleFactor(layer.stretchY)
        offsetX = layer.offsetX; offsetY = layer.offsetY; rotationAngle = layer.rotationAngle; opacity = layer.opacity
        isSyncing = false
    }

    func updateActiveLayer(mutation: (inout CanvasLayer) -> Void) {
        guard !isSyncing, !makeCirclesEnabled, let id = activeLayerId, let idx = layers.firstIndex(where: { $0.id == id }) else { return }
        isSyncing = true; mutation(&layers[idx]); isSyncing = false; onChange?()
    }

    func updateActiveProps(mutation: (inout CanvasLayer) -> Void) {
        if makeCirclesEnabled {
            guard !isSyncing else { return }
            if !isUnifiedCirclesMode, let key = activeCircleKey, var circle = circleLayers[key] {
                isSyncing = true
                circle.zoomScale = sanitizeScaleFactor(zoomScale, fallback: 1.0, minValue: 0.01)
                circle.stretchX = sanitizeScaleFactor(stretchX)
                circle.stretchY = sanitizeScaleFactor(stretchY)
                circle.offsetX = offsetX; circle.offsetY = offsetY; circle.rotationAngle = rotationAngle; circle.opacity = opacity
                circleLayers[key] = circle; isSyncing = false; onChange?()
            }
        } else {
            updateActiveLayer(mutation: mutation)
        }
    }

    func reset() {
        isSyncing = true
        zoomScale = 1.0; stretchX = 1.0; stretchY = 1.0; offsetX = 0.0; offsetY = 0.0; rotationAngle = 0.0; opacity = 1.0; scaleToFitCanvas = false
        isSyncing = false
    }

    func resetAllImages(keepingMode: Bool = false) {
        isSyncing = true
        layers.removeAll(); activeLayerId = nil; circleLayers.removeAll(); circleOrder.removeAll()
        activeCircleKey = nil; isUnifiedCirclesMode = false; unifiedCircleImage = nil; unifiedCropRemoved = false
        rawOriginalImage = nil; lastProcessed = nil; isCustomPhotoLoaded = false; isNarrowZeroMode = false; smartCropEnabled = false
        if !keepingMode { makeCirclesEnabled = false }
        reset(); isSyncing = false
    }
}

@MainActor
final class PasscodeThemeManager: ObservableObject {
    static let shared = PasscodeThemeManager()
    @Published var isApplying: Bool = false
    @Published var progress: Double = 0.0
    @Published var message: String = ""
    let fm = FileManager.default

    private struct AirliftBatchUpdate {
        let current: Int
        let total: Int
    }

    private var airliftBatchQueue: [AirliftBatchUpdate] = []
    private var airliftBatchDisplayTask: _Concurrency.Task<Void, Never>?
    private var airliftBatchGeneration = 0
    private var airliftDirectoryIndex = 0
    private var airliftDirectoryCount = 1

    nonisolated static func withEscapeAccess<T>(targetPath: String, body: (String) throws -> T) throws -> T {
        guard BQCoreInit() else {
            throw NSError(
                domain: "PasscodeThemeError",
                code: 420,
                userInfo: [NSLocalizedDescriptionKey: L("Escape не запущен. Проверьте App Group, entitlements и подпись приложения.")]
            )
        }

        var linkPtr: NSString?
        let handle = BQEscape(targetPath, &linkPtr)
        guard handle >= 0, let link = linkPtr as String?, !link.isEmpty else {
            if handle >= 0 { BQEndEscape(handle) }
            throw NSError(
                domain: "PasscodeThemeError",
                code: 421,
                userInfo: [NSLocalizedDescriptionKey: L("Escape не смог открыть доступ к %@. Этот путь не поддерживается движком на текущей версии iOS; системные файлы не изменены.", targetPath)]
            )
        }
        defer { BQEndEscape(handle) }
        return try body(link)
    }

    nonisolated private static func backupURL(for targetPath: String, in directory: URL) -> URL {
        directory.appendingPathComponent(targetPath.replacingOccurrences(of: "/", with: "_"))
    }

    nonisolated private static func existingBackupURL(for targetPath: String) -> URL? {
        let fm = FileManager.default
        return PasscodeCombinedConstants.backupLookupDirs
            .map { backupURL(for: targetPath, in: $0) }
            .first(where: { fm.fileExists(atPath: $0.path) })
    }

    nonisolated static func savedOriginalData(for targetPath: String) -> Data? {
        guard let url = existingBackupURL(for: targetPath) else { return nil }
        return try? Data(contentsOf: url)
    }

    nonisolated static func backupIfNeeded(targetPath: String, accessPath: String? = nil) throws {
        let fm = FileManager.default
        let sourcePath = accessPath ?? targetPath
        guard fm.fileExists(atPath: sourcePath), existingBackupURL(for: targetPath) == nil else { return }

        let directory = PasscodeCombinedConstants.backupDir
        let backupURL = backupURL(for: targetPath, in: directory)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporaryBackupURL = backupURL.appendingPathExtension(UUID().uuidString)
        defer { try? fm.removeItem(at: temporaryBackupURL) }
        try fm.copyItem(at: URL(fileURLWithPath: sourcePath), to: temporaryBackupURL)
        try fm.moveItem(at: temporaryBackupURL, to: backupURL)
    }

    nonisolated static func replaceExistingFile(data: Data, at targetPath: String) throws {
        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: targetPath)
        let parentDir = targetURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parentDir.path) {
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }
        guard fm.fileExists(atPath: targetPath) else {
            try data.write(to: targetURL, options: [.atomic])
            return
        }


        let handle = try FileHandle(forWritingTo: targetURL)
        do {
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
    }

    @discardableResult
    nonisolated static func restoreAll(
        basePath: String,
        accessPath: String? = nil,
        keyMatcher: @escaping (String) -> Bool = { file in
            let lower = file.lowercased()
            return (0...9).contains { lower.contains("-\($0)-") || lower.contains("_\($0)_") || lower.contains("/\($0).png") }
        },
        progress: ((Int, Int) -> Void)? = nil
    ) throws -> Int {
        if let accessPath {
            return try restoreAllAccessible(basePath: basePath, accessibleBasePath: accessPath, keyMatcher: keyMatcher, progress: progress)
        }
        if PasscodeCombinedConstants.isEscapeMode {
            return try withEscapeAccess(targetPath: basePath) { link in
                try restoreAllAccessible(basePath: basePath, accessibleBasePath: link, keyMatcher: keyMatcher, progress: progress)
            }
        }
        if PasscodeCombinedConstants.isWorseQueryMode {
            return try PosterManager.withWorseQueryAccess(path: basePath, createDir: false) {
                try restoreAllAccessible(basePath: basePath, accessibleBasePath: basePath, keyMatcher: keyMatcher, progress: progress)
            }
        }
        if PasscodeCombinedConstants.isHotd0gMode {
            return try Hotd0gEngine.withAccess(path: basePath, requireWritable: true) { accessibleBasePath in
                try restoreAllAccessible(basePath: basePath, accessibleBasePath: accessibleBasePath, keyMatcher: keyMatcher, progress: progress)
            }
        }
        if PasscodeCombinedConstants.isKFDMode {
            return try KFDEngine.withAccess(path: basePath, requireWritable: true) { accessibleBasePath in
                try restoreAllAccessible(basePath: basePath, accessibleBasePath: accessibleBasePath, keyMatcher: keyMatcher, progress: progress)
            }
        }
        return try restoreAllAccessible(basePath: basePath, accessibleBasePath: basePath, keyMatcher: keyMatcher, progress: progress)
    }

    nonisolated private static func restoreAllAccessible(
        basePath: String,
        accessibleBasePath: String,
        keyMatcher: @escaping (String) -> Bool,
        progress: ((Int, Int) -> Void)? = nil
    ) throws -> Int {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: accessibleBasePath) else {
            throw NSError(domain: "PasscodeThemeError", code: 410, userInfo: [NSLocalizedDescriptionKey: L("Кэш TelephonyUI пуст или не найден")])
        }

        var candidates: [(targetPath: String, accessiblePath: String, backupURL: URL)] = []
        for case let file as String in enumerator {
            let lower = file.lowercased()
            guard lower.hasSuffix(".png"), keyMatcher(file) else { continue }
            let targetPath = "\(basePath)/\(file)"
            guard let backupURL = existingBackupURL(for: targetPath) else { continue }
            candidates.append((targetPath, "\(accessibleBasePath)/\(file)", backupURL))
        }

        var restoredCount = 0
        var firstError: Error?
        for (index, candidate) in candidates.enumerated() {
            do {
                let data = try Data(contentsOf: candidate.backupURL)
                let usesOpenedAccess = PasscodeCombinedConstants.isEscapeMode || PasscodeCombinedConstants.isWorseQueryMode || PasscodeCombinedConstants.isHotd0gMode || PasscodeCombinedConstants.isKFDMode
                try writeImage(data: data, to: candidate.targetPath, accessPath: usesOpenedAccess ? candidate.accessiblePath : nil)
                restoredCount += 1
            } catch {
                if firstError == nil { firstError = error }
            }
            progress?(index + 1, candidates.count)
        }

        if let firstError { throw firstError }
        guard restoredCount > 0 else {
            throw NSError(domain: "PasscodeThemeError", code: 413, userInfo: [NSLocalizedDescriptionKey: L("Резервные копии оригиналов не найдены.")])
        }
        return restoredCount
    }

    nonisolated private static func writeImage(data: Data, to targetPath: String, accessPath: String? = nil) throws {
        let writePath = accessPath ?? targetPath
        if accessPath != nil || PasscodeCombinedConstants.isJailbreakOrRootMode {
            try replaceExistingFile(data: data, at: writePath)
            if PasscodeCombinedConstants.isEscapeMode || PasscodeCombinedConstants.isWorseQueryMode || PasscodeCombinedConstants.isHotd0gMode || PasscodeCombinedConstants.isKFDMode {
                guard let written = try? Data(contentsOf: URL(fileURLWithPath: writePath)), written == data else {
                    throw NSError(domain: "PasscodeThemeError", code: 427, userInfo: [NSLocalizedDescriptionKey: L("Ошибка записи")])
                }
            }
            return
        }
        if PasscodeCombinedConstants.isMDCMode {
            let fm = FileManager.default
            guard fm.fileExists(atPath: writePath) else {
                throw NSError(domain: "PasscodeThemeError", code: 422, userInfo: [NSLocalizedDescriptionKey: L("MacDirtyCow может заменить только существующий файл. Откройте экран код-пароля, чтобы iOS создала кэш TelephonyUI: %@", writePath)])
            }
            let attributes = try fm.attributesOfItem(atPath: writePath)
            let originalSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            guard Int64(data.count) <= originalSize else {
                throw NSError(domain: "PasscodeThemeError", code: 423, userInfo: [NSLocalizedDescriptionKey: L("Изображение больше оригинала (%lld байт вместо %lld). MacDirtyCow не может увеличить файл; уменьшите PNG.", Int64(data.count), originalSize)])
            }
            do {
                try MainActor.assumeIsolated {
                    try MDC.overwriteFile(at: writePath, with: data, unlockDataAtEnd: true, multipleIterations: false)
                }
            } catch {
                throw NSError(domain: "PasscodeThemeError", code: 424, userInfo: [NSLocalizedDescriptionKey: L("MacDirtyCow не смог заменить файл: %@", error.localizedDescription)])
            }
            return
        }
        if PasscodeCombinedConstants.isEscapeMode || PasscodeCombinedConstants.isWorseQueryMode || PasscodeCombinedConstants.isHotd0gMode || PasscodeCombinedConstants.isKFDMode {
            throw NSError(domain: "PasscodeThemeError", code: 425, userInfo: [NSLocalizedDescriptionKey: L("Доступ к TelephonyUI не открыт. Повторите применение темы.")])
        }

        let result = MainActor.assumeIsolated {
            SwissKnifeManager.shared.overwriteSystemFile(target: writePath, data: data)
        }
        guard result.ok else {
            throw NSError(domain: "PasscodeThemeError", code: 412, userInfo: [NSLocalizedDescriptionKey: result.message])
        }
    }

    nonisolated static func applyImage(data: Data, to targetPath: String, accessPath: String? = nil) throws {
        if accessPath == nil && PasscodeCombinedConstants.isEscapeMode {
            return try withEscapeAccess(targetPath: targetPath) { link in
                try backupIfNeeded(targetPath: targetPath, accessPath: link)
                try writeImage(data: data, to: targetPath, accessPath: link)
            }
        }
        if accessPath == nil && PasscodeCombinedConstants.isWorseQueryMode {
            return try PosterManager.withWorseQueryAccess(path: targetPath, createDir: true) {
                try backupIfNeeded(targetPath: targetPath, accessPath: targetPath)
                try writeImage(data: data, to: targetPath, accessPath: targetPath)
            }
        }
        if accessPath == nil && PasscodeCombinedConstants.isHotd0gMode {
            return try Hotd0gEngine.withAccess(path: targetPath, createDir: true) { accessiblePath in
                try backupIfNeeded(targetPath: targetPath, accessPath: accessiblePath)
                try writeImage(data: data, to: targetPath, accessPath: accessiblePath)
                guard let written = try? Data(contentsOf: URL(fileURLWithPath: accessiblePath)), written == data else {
                    throw NSError(domain: "PasscodeThemeError", code: 427, userInfo: [NSLocalizedDescriptionKey: L("Ошибка записи")])
                }
            }
        }
        if accessPath == nil && PasscodeCombinedConstants.isKFDMode {
            return try KFDEngine.withAccess(path: targetPath, createDir: true) { accessiblePath in
                try backupIfNeeded(targetPath: targetPath, accessPath: accessiblePath)
                try writeImage(data: data, to: targetPath, accessPath: accessiblePath)
                guard let written = try? Data(contentsOf: URL(fileURLWithPath: accessiblePath)), written == data else {
                    throw NSError(domain: "PasscodeThemeError", code: 427, userInfo: [NSLocalizedDescriptionKey: L("Ошибка записи")])
                }
            }
        }

        try backupIfNeeded(targetPath: targetPath, accessPath: accessPath)
        try writeImage(data: data, to: targetPath, accessPath: accessPath)
    }

    private func resetAirliftBatchPresentation(totalDirs: Int) {
        airliftBatchGeneration &+= 1
        airliftBatchDisplayTask?.cancel()
        airliftBatchDisplayTask = nil
        airliftBatchQueue.removeAll()
        airliftDirectoryIndex = 0
        airliftDirectoryCount = max(1, totalDirs)
    }

    private func cancelAirliftBatchPresentation() {
        airliftBatchGeneration &+= 1
        airliftBatchDisplayTask?.cancel()
        airliftBatchDisplayTask = nil
        airliftBatchQueue.removeAll()
    }

    private func enqueueAirliftBatchLog(_ line: String) {
        guard let range = line.range(of: #"\[batch\s+(\d+)/(\d+)\]"#, options: .regularExpression) else { return }
        let numbers = line[range].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count == 2, numbers[0] >= 0, numbers[1] > 0 else { return }

        let update = AirliftBatchUpdate(current: min(numbers[0], numbers[1]), total: numbers[1])
        airliftBatchQueue.append(update)
        guard airliftBatchDisplayTask == nil else { return }

        let generation = airliftBatchGeneration
        airliftBatchDisplayTask = _Concurrency.Task { @MainActor [weak self] in
            guard let self = self else { return }
            while generation == self.airliftBatchGeneration,
                  !_Concurrency.Task.isCancelled,
                  !self.airliftBatchQueue.isEmpty {
                let batch = self.airliftBatchQueue.removeFirst()
                let directoryIndex = min(self.airliftDirectoryIndex, self.airliftDirectoryCount - 1)
                let directoryStart = 0.45 + (Double(directoryIndex) / Double(self.airliftDirectoryCount)) * 0.50
                let directoryShare = 0.50 / Double(self.airliftDirectoryCount)
                let ratio = Double(batch.current) / Double(batch.total)
                let target = min(0.95, directoryStart + directoryShare * ratio)

                self.progress = max(self.progress, target)
                self.message = "Airlift: \(batch.current)/\(batch.total)"
                try? await _Concurrency.Task.sleep(nanoseconds: 100_000_000)
            }
            if generation == self.airliftBatchGeneration {
                self.airliftBatchDisplayTask = nil
            }
        }
    }

    private func waitForAirliftBatchPresentation() async {

        try? await _Concurrency.Task.sleep(nanoseconds: 20_000_000)
        while airliftBatchDisplayTask != nil || !airliftBatchQueue.isEmpty {
            try? await _Concurrency.Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func applyViaAirlift(passthmURL: URL) async throws {
        resetAirliftBatchPresentation(totalDirs: 1)
        await MainActor.run { self.isApplying = true; self.progress = 0.35; self.message = "Мгновенная инъекция памяти..." }
        let pairingPath = PairingController.pairingFilePath()
        guard fm.fileExists(atPath: pairingPath), let pairingData = try? Data(contentsOf: URL(fileURLWithPath: pairingPath)), !pairingData.isEmpty else {
            await MainActor.run { self.isApplying = false }
            throw NSError(domain: "AirliftError", code: 404, userInfo: [NSLocalizedDescriptionKey: L("Файл сопряжения не найден.")])
        }
        guard let archiveData = try? Data(contentsOf: passthmURL), !archiveData.isEmpty else {
            await MainActor.run { self.isApplying = false }
            throw NSError(domain: "AirliftError", code: 400, userInfo: [NSLocalizedDescriptionKey: L("Архив темы .passthm пуст.")])
        }
        let stageThemeDir = fm.temporaryDirectory.appendingPathComponent("airlift_fast_apply_\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: stageThemeDir, withIntermediateDirectories: true)
        } catch {
            await MainActor.run { self.isApplying = false }
            throw error
        }
        defer { try? FileManager.default.removeItem(at: stageThemeDir) }

        let extractRc = await Task {
            passthmURL.path.withCString { arcC in stageThemeDir.path.withCString { dstC in al_passthm_extract(arcC, dstC) } }
        }.value
        guard extractRc == 0 else {
            await MainActor.run { self.isApplying = false }
            throw NSError(domain: "AirliftError", code: 500, userInfo: [NSLocalizedDescriptionKey: L("Ошибка распаковки .passthm")])
        }

        let targetDirs = ["/var/mobile/Library/Caches/TelephonyUI-10"]
        resetAirliftBatchPresentation(totalDirs: targetDirs.count)
        let presentationGeneration = airliftBatchGeneration

        for (index, targetDir) in targetDirs.enumerated() {
            await MainActor.run {
                self.airliftDirectoryIndex = index
                self.progress = max(self.progress, 0.45 + (Double(index) / Double(targetDirs.count)) * 0.50)
                self.message = L("Запись в %@...", URL(fileURLWithPath: targetDir).lastPathComponent)
            }
            let writtenSuccessfully = await AirliftFastEngine.shared.executeSingleWriteDir(
                pairingPath: pairingPath,
                sourceDir: stageThemeDir.path,
                targetDir: targetDir,
                onBatchProgress: { line in
                    DispatchQueue.main.async {
                        guard self.airliftBatchGeneration == presentationGeneration else { return }
                        self.enqueueAirliftBatchLog(line)
                    }
                }
            )
            guard writtenSuccessfully else {
                cancelAirliftBatchPresentation()
                await MainActor.run { self.isApplying = false }
                throw NSError(domain: "AirliftError", code: 502, userInfo: [NSLocalizedDescriptionKey: L("Ошибка записи кэшей через Airlift в %@", targetDir)])
            }
        }

        await waitForAirliftBatchPresentation()
        await MainActor.run { self.progress = 1.0; self.isApplying = false }
    }
}
