import AirliftFFI
import Combine
import Darwin
import ObjectiveC
import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation



public enum PasscodeConstants {
    public static var isAirliftMode: Bool {
        #if canImport(AirliftFFI)
        return true
        #else
        return false
        #endif
    }
}



enum PosterJailbreakHelper {
    static var hasRootPrivileges: Bool { geteuid() == 0 }

    static var isJailbreakMode: Bool {
        let engine = UserDefaults.standard.string(forKey: "selectedExploitEngine") ?? "DarkSword"
        return engine == "Jailbreak" || engine == "Root" || hasRootPrivileges
    }

    private static let binarySearchDirs = [
        "/var/jb/usr/bin",
        "/var/jb/bin",
        "/var/jb/usr/sbin",
        "/usr/bin",
        "/bin",
        "/usr/sbin"
    ]

    private static func resolveExecutable(named name: String) -> String? {
        let fm = FileManager.default
        for dir in binarySearchDirs {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    @discardableResult
    static func runBinary(named name: String, args: [String]) -> Int32 {
        #if targetEnvironment(simulator)
        return -1
        #else
        guard let bin = resolveExecutable(named: name) else { return -1 }
        var pid: pid_t = 0
        let argv = [bin] + args
        let cArgs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        defer {
            for ptr in cArgs where ptr != nil {
                free(ptr)
            }
        }
        guard posix_spawn(&pid, bin, nil, nil, cArgs, environ) == 0 else { return -1 }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 {
            if errno != EINTR { break }
        }
        if (status & 0x7f) == 0 {
            return (status >> 8) & 0xff
        }
        return -1
        #endif
    }

    static func killPosterDaemons() {
        for proc in ["PosterBoard", "posterboardd", "mediaanalysisd"] {
            _ = runBinary(named: "killall", args: ["-9", proc])
        }
        usleep(20_000)
    }

    @discardableResult
    static func triggerRespringIfPossible() -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        if resolveExecutable(named: "sbreload") != nil {
            return runBinary(named: "sbreload", args: []) == 0
        }
        if runBinary(named: "killall", args: ["-9", "SpringBoard"]) == 0 {
            return true
        }
        return runBinary(named: "launchctl", args: ["kickstart", "-k", "system/com.apple.SpringBoard"]) == 0
        #endif
    }
}



nonisolated enum TendiesDepthFix {
    static let familyName = "Clownfish"
    static let prefix = "Clownfish_"
    static let renderingFileName = "com.apple.posterkit.provider.instance.renderingConfiguration.plist"

    private static let renderingBase64 = "YnBsaXN0MDDUAQIDBAUGBwpZJGFyY2hpdmVyWCR2ZXJzaW9uVCR0b3BYJG9iamVjdHNfEA9OU0tleWVkQXJjaGl2ZXISAAGGoNEICVRyb290gAGjCwwSVSRudWxs0w0ODxAREVYkY2xhc3NfEBNkZXB0aEVmZmVjdERpc2FibGVkXxAPcGFyYWxsYXhFbmFibGVkgAII0hMUFRZYJGNsYXNzZXNaJGNsYXNzbmFtZaIWF18QHlBSUG9zdGVyUmVuZGVyaW5nQ29uZmlndXJhdGlvblhOU09iamVjdAgRGyQpMkRJTFFTV11ka4GTlZabpK+y0wAAAAAAAAEBAAAAAAAAABgAAAAAAAAAAAAAAAAAAADc"

    enum FixError: Error {
        case invalidPlist(URL)
        case invalidLayerName(String)
        case missingLayer(String)
        case destinationExists(String)
    }

    @discardableResult
    static func apply(to root: URL) throws -> Int {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return 0 }
        var plists: [URL] = []
        for case let url as URL in walker {
            if url.pathComponents.contains("__MACOSX") {
                walker.skipDescendants()
                continue
            }
            if url.lastPathComponent == "Wallpaper.plist" {
                plists.append(url)
            }
        }
        var total = 0
        for plist in plists {
            total += try fixWallpaper(plist)
        }
        return total
    }

    @discardableResult
    static func apply(toWallpaper plist: URL) throws -> Int {
        try fixWallpaper(plist)
    }

    private static func fixWallpaper(_ plistURL: URL) throws -> Int {
        let fm = FileManager.default
        let data = try Data(contentsOf: plistURL)
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format) as? NSMutableDictionary else {
            throw FixError.invalidPlist(plistURL)
        }
        let bundle = plistURL.deletingLastPathComponent()
        var moves: [(URL, URL)] = []
        let count = try walk(root["assets"], bundle: bundle, moves: &moves)
        guard count > 0 else { return 0 }

        for (src, dst) in moves where src != dst {
            if fm.fileExists(atPath: dst.path) {
                throw FixError.destinationExists(dst.lastPathComponent)
            }
        }
        for (src, dst) in moves where src != dst {
            try fm.moveItem(at: src, to: dst)
        }

        root["family"] = familyName
        let out = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
        try out.write(to: plistURL, options: .atomic)

        let contents = bundle.deletingLastPathComponent()
        if contents.lastPathComponent == "contents" {
            try ensureRenderingConfiguration(at: contents.deletingLastPathComponent().appendingPathComponent(renderingFileName))
        }
        return count
    }

    private static func walk(_ node: Any?, bundle: URL, moves: inout [(URL, URL)]) throws -> Int {
        var count = 0
        if let dict = node as? NSMutableDictionary {
            if (dict["type"] as? String) == "LayeredAnimation", let old = dict["floatingAnimationFileNameKey"] as? String, old.hasSuffix(".ca") {
                if old != (old as NSString).lastPathComponent || old == "." || old == ".." || old.contains("\\") {
                    throw FixError.invalidLayerName(old)
                }
                let new = old.hasPrefix(familyName) ? old : prefix + old
                let src = bundle.appendingPathComponent(old)
                let dst = bundle.appendingPathComponent(new)
                var isDir: ObjCBool = false
                if !(FileManager.default.fileExists(atPath: src.path, isDirectory: &isDir) && isDir.boolValue) {
                    throw FixError.missingLayer(old)
                }
                if old != new {
                    moves.append((src, dst))
                }
                dict["floatingAnimationFileNameKey"] = new
                count += 1
            }
            for value in dict.allValues {
                count += try walk(value, bundle: bundle, moves: &moves)
            }
        } else if let array = node as? NSArray {
            for value in array {
                count += try walk(value, bundle: bundle, moves: &moves)
            }
        }
        return count
    }

    private static func ensureRenderingConfiguration(at url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            guard let data = Data(base64Encoded: renderingBase64) else { return }
            try data.write(to: url, options: .atomic)
            return
        }
        let data = try Data(contentsOf: url)
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try PropertyListSerialization.propertyList(from: data, options: [.mutableContainersAndLeaves], format: &format) as? NSMutableDictionary,
              let objects = root["$objects"] as? NSMutableArray else { return }
        var changed = false
        for case let obj as NSMutableDictionary in objects {
            if let disabled = obj["depthEffectDisabled"] as? Bool, disabled {
                obj["depthEffectDisabled"] = false
                changed = true
            }
        }
        if changed {
            let out = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
            try out.write(to: url, options: .atomic)
        }
    }
}



struct PosterAdaptivePalette {
    let isDark: Bool

    var accent: Color { .accentColor }
    var canvasBackground: Color { Color(.systemGroupedBackground) }
    var canvasBorder: Color { Color(.separator) }
    var hudText: Color {
        isDark ? .white : Color(red: 0.10, green: 0.10, blue: 0.12)
    }
    var hudBorder: Color { Color(.separator) }
}



struct PosterFrostedElasticCapsuleButton<LabelContent: View>: View {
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

    @State private var isPressed: Bool = false
    @State private var dragOffset: CGSize = .zero
    @State private var selectionHaptic = UISelectionFeedbackGenerator()

    private var physics: (scaleX: CGFloat, scaleY: CGFloat, anchor: UnitPoint, offset: CGSize) {
        guard isPressed && !isDisabled else {
            return (1.0, 1.0, .center, .zero)
        }
        let rawX = Double(dragOffset.width) / 165.0
        let rawY = Double(dragOffset.height) / 85.0
        let signX: CGFloat = rawX >= 0 ? 1.0 : -1.0
        let signY: CGFloat = rawY >= 0 ? 1.0 : -1.0

        let pullX = CGFloat(pow(tanh(abs(rawX)), 1.25))
        let pullY = CGFloat(pow(tanh(abs(rawY)), 1.18))

        let sX = baseScaleX + pullX * stretchX
        let sY = baseScaleY + pullY * stretchY

        let anchor = UnitPoint(
            x: 0.5 + CGFloat(signX * pullX) * 0.12,
            y: 0.5 + CGFloat(signY * pullY) * 0.24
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
        .animation(isPressed ? PosterFluidSpring.interactive : PosterFluidSpring.liquid, value: dragOffset)
        .animation(isPressed ? PosterFluidSpring.pressExpand : PosterFluidSpring.liquid, value: isPressed)
        .zIndex(isPressed ? 10 : 0)
        .contentShape(Capsule(style: .continuous))
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !isDisabled else { return }
                    if !isPressed {
                        isPressed = true
                        isParentScrollLocked = true
                        selectionHaptic.selectionChanged()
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



enum PosterInstructionType: Identifiable {
    case importTendies
    case fixBugReset
    case purgeAll

    var id: String {
        switch self {
        case .importTendies: return "importTendies"
        case .fixBugReset: return "fixBugReset"
        case .purgeAll: return "purgeAll"
        }
    }

    var title: String {
        switch self {
        case .importTendies:
            return L("Как применить новые обои")
        case .fixBugReset:
            return L("Завершение сброса коллекций")
        case .purgeAll:
            return L("Очистка системных разделов")
        }
    }
}



struct PosterInstructionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let type: PosterInstructionType
    let onContinue: () -> Void

    @State private var wrongStep: Int = 0
    @State private var wrongBlueScale: CGFloat = 1.0
    @State private var wrongBlueOpacity: Double = 1.0
    @State private var correctStep: Int = 0
    @State private var isElasticButtonInteracting: Bool = false

    private var theme: PosterAdaptivePalette {
        PosterAdaptivePalette(isDark: colorScheme == .dark)
    }

    var body: some View {
        VStack(spacing: 16) {
            Capsule()
                .fill(Color.secondary.opacity(0.4))
                .frame(width: 36, height: 5)
                .padding(.top, 12)

            Text(type.title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            Text("Следуйте указаниям на схеме:")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            HStack(spacing: 18) {
                VStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.red, lineWidth: 2)
                            .frame(width: 116, height: 210)
                            .background(Color(.secondarySystemBackground).clipShape(RoundedRectangle(cornerRadius: 20)))

                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.systemGray3))
                            .frame(width: 104, height: 198)
                            .offset(x: wrongStep == 0 ? 0 : -140)
                            .opacity(wrongStep == 0 ? 1.0 : (wrongStep == 1 ? 0.3 : 0.0))
                            .shadow(radius: 6)

                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color.blue)
                            .frame(width: 104, height: 198)
                            .scaleEffect(wrongBlueScale)
                            .opacity(wrongStep == 0 ? 0.0 : wrongBlueOpacity)
                            .offset(x: wrongStep == 0 ? 140 : 0)
                            .shadow(radius: 6)

                        Circle()
                            .fill(Color.red)
                            .frame(width: 34, height: 34)
                            .overlay(Image(systemName: "xmark").font(.system(size: 16, weight: .black)).foregroundColor(.white))
                            .shadow(color: Color.red.opacity(0.6), radius: 6)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    Text("Не сворачивай")
                        .font(.caption.bold())
                        .foregroundColor(.red)
                }

                VStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.green, lineWidth: 2)
                            .frame(width: 116, height: 210)
                            .background(Color(.secondarySystemBackground).clipShape(RoundedRectangle(cornerRadius: 20)))

                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.systemGray3))
                            .frame(width: 104, height: 198)
                            .offset(x: correctStep == 0 ? 0 : -140)
                            .opacity(correctStep == 0 ? 1.0 : (correctStep == 1 ? 0.3 : 0.0))
                            .shadow(radius: 6)

                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.secondary.opacity(0.35))
                            .frame(width: 72, height: 135)
                            .offset(x: correctStep >= 2 ? -42 : -130, y: -4)

                        RoundedRectangle(cornerRadius: correctStep >= 2 ? 12 : 16)
                            .fill(Color.blue)
                            .frame(width: correctStep >= 2 ? 74 : 104, height: correctStep >= 2 ? 138 : 198)
                            .shadow(radius: 6)
                            .offset(x: correctStep == 0 ? 140 : (correctStep >= 2 ? 16 : 0),
                                    y: correctStep == 3 ? -220 : (correctStep >= 2 ? -4 : 0))

                        Image(systemName: "arrow.up")
                            .font(.system(size: 18, weight: .black))
                            .foregroundColor(.green)
                            .offset(x: 16, y: -45)
                            .opacity(correctStep == 2 ? 1 : 0)

                        Circle()
                            .fill(Color.green)
                            .frame(width: 34, height: 34)
                            .overlay(Image(systemName: "checkmark").font(.system(size: 16, weight: .black)).foregroundColor(.white))
                            .shadow(color: Color.green.opacity(0.6), radius: 6)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    Text("Смахни карточку")
                        .font(.caption.bold())
                        .foregroundColor(.green)
                }
            }
            .padding(.vertical, 4)

            PosterFrostedElasticCapsuleButton(
                isDark: theme.isDark,
                tintColor: theme.accent,
                baseScaleX: 1.012,
                baseScaleY: 1.065,
                stretchX: 0.024,
                stretchY: 0.280,
                isParentScrollLocked: $isElasticButtonInteracting,
                onTap: {
                    dismiss()
                    onContinue()
                }
            ) {
                Text("Открыть PosterBoard")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .applyiOS17SheetModifiers()
        .onAppear {
            runWrongPipelineLoop()
            runCorrectPipelineLoop()
        }
    }

    private func runWrongPipelineLoop() {
        startWrongSequence()
        _ = Timer.scheduledTimer(withTimeInterval: 3.2, repeats: true) { _ in startWrongSequence() }
    }

    private func startWrongSequence() {
        wrongStep = 0; wrongBlueScale = 1.0; wrongBlueOpacity = 1.0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { withAnimation(PosterFluidSpring.smooth) { wrongStep = 1 } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) {
            wrongStep = 2
            withAnimation(PosterFluidSpring.smooth) { wrongBlueScale = 0.55; wrongBlueOpacity = 0.0 }
        }
    }

    private func runCorrectPipelineLoop() {
        startCorrectSequence()
        _ = Timer.scheduledTimer(withTimeInterval: 3.2, repeats: true) { _ in startCorrectSequence() }
    }

    private func startCorrectSequence() {
        correctStep = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { withAnimation(PosterFluidSpring.smooth) { correctStep = 1 } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { withAnimation(PosterFluidSpring.snappy) { correctStep = 2 } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { withAnimation(PosterFluidSpring.smooth) { correctStep = 3 } }
    }
}



final class PosterManager: ObservableObject {
    static let shared = PosterManager()

    @Published var isInstalling: Bool = false
    @Published var statusMessage: String = L("Готов к работе")
    @Published var errorMessage: String?
    @Published var appHash: String = ""
    @Published var isContinuousPurgeActive: Bool = false

    @Published var progress: Double = 0.0 {
        didSet {
            if progress < oldVal {
                progress = oldVal
            } else {
                oldVal = progress
            }
            if progress > 1.0 {
                progress = 1.0
            }
        }
    }
    var oldVal: Double = 0.0
    private var progressTimer: AnyCancellable?
    var currentTargetProgress: Double = 0.0

    var purgeWorkItem: DispatchWorkItem?
    let purgeQueue = DispatchQueue(label: "com.swissknife.continuouspurge", qos: .userInteractive)

    let collectionsBundleID = "com.apple.WallpaperKit.CollectionsPoster"
    let appHashLock = NSLock()
    var appHashSearchInProgress = false
    var appHashCompletions: [() -> Void] = []

    func setTargetProgress(_ target: Double, text: String) {
        let clampedTarget = min(1.0, max(0.0, target))
        let nextProgress = max(clampedTarget, self.currentTargetProgress, self.progress)
        self.currentTargetProgress = nextProgress
        self.progress = nextProgress
        if !text.isEmpty {
            self.statusMessage = text
        }
    }


    func reportProgress(_ target: Double, text: String) {
        let update = {
            self.setTargetProgress(target, text: text)
        }
        if Thread.isMainThread {
            update()
        } else {
            DispatchQueue.main.async(execute: update)
        }
    }


    func reportItemProgress(completed: Int, total: Int, start: Double, end: Double, text: String) {
        let safeTotal = max(0, total)
        let safeCompleted = min(max(0, completed), safeTotal)
        let ratio = safeTotal > 0 ? Double(safeCompleted) / Double(safeTotal) : 0.0
        let lowerBound = min(start, end)
        let upperBound = max(start, end)
        let target = lowerBound + (upperBound - lowerBound) * ratio
        let counter = safeTotal > 0 ? " \(safeCompleted)/\(safeTotal)" : ""
        reportProgress(target, text: text + counter)
    }

    func startLiveProgressEngine() {
        progressTimer?.cancel()
        progressTimer = Timer.publish(every: 0.015, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self, self.isInstalling else { return }
                if self.progress < self.currentTargetProgress {
                    let diff = self.currentTargetProgress - self.progress
                    let step = max(0.002, diff * 0.30)
                    self.progress = min(self.currentTargetProgress, self.progress + step)
                }
            }
    }

    func stopLiveProgressEngine() {
        progressTimer?.cancel()
        progressTimer = nil
    }

    nonisolated internal func currentStructVersion() -> Int {
        let majorVer = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        if majorVer <= 16 { return 59 }
        if majorVer == 17 { return 60 }
        return 61
    }
}
