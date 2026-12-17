




import SwiftUI
import UIKit
import UniformTypeIdentifiers



let g_isunsupported: Bool = isunsupported()
var weonadebugbuild_pjbweouttahereexclamationmark: Bool = false



@main
struct SwissKnifeApp: App {
    @StateObject private var mgr = SwissKnifeManager.shared
    @Environment(\.scenePhase) private var scenePhase
    
    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @AppStorage("keepAlive") private var keepalive: Bool = false
    @AppStorage("logsdisplaymode") private var logsdisplaymode: logsdisplaymode = .toolbar
    
    init() {
        #if DEBUG
        weonadebugbuild_pjbweouttahereexclamationmark = true
        #endif

        swizzleDocumentPicker()

        if keepalive {
            toggleka()
        }

        globallogger.capture()


        AirliftLoggerBridge.shared.setup()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(mgr)
                .overlay {
                    if mgr.showrespring {
                        RespringView()
                            .brightness(-1.0)
                            .ignoresSafeArea()
                    }
                }
                .sheet(isPresented: logsSheetBinding) {
                    LogsView(logger: globallogger)
                }
                .onAppear {
                    initializeKernelSubsystems()
                }

                .onChange(of: scenePhase) { newPhase in
                    handleScenePhaseChange(newPhase)
                }
        }
    }
}



private extension SwissKnifeApp {
    var logsSheetBinding: Binding<Bool> {
        Binding(
            get: { logsdisplaymode == .toolbar && mgr.showLogs },
            set: { mgr.showLogs = $0 }
        )
    }

    func initializeKernelSubsystems() {
        guard !isunsupported() else { return }
        init_offsets()
        offsets_init()
        mgr.hasOffsets = emergencyfixfunctiontobereplacedlateronquestionmark()
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .inactive, .background:
            handleBackgroundTransition()
            globallogger.stopcapture()
        case .active:
            globallogger.capture()
        @unknown default:
            break
        }
    }

    func handleBackgroundTransition() {
        guard mgr.rcready else { return }
        let keepSpringBoardRemoteCallAlive = UserDefaults.standard.bool(forKey: "keepSpringBoardRemoteCallAliveIOS16")
        if isIOS16() && keepSpringBoardRemoteCallAlive {
            return
        }

        var bgTask: UIBackgroundTaskIdentifier = .invalid

        bgTask = UIApplication.shared.beginBackgroundTask(withName: "RemoteCallCleanup") {
            endBackgroundTask(&bgTask)
        }

        mgr.rcdestroy {
            self.endBackgroundTask(&bgTask)
        }
    }

    func endBackgroundTask(_ task: inout UIBackgroundTaskIdentifier) {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }

    func swizzleDocumentPicker() {
        guard let fixMethod = class_getInstanceMethod(
            UIDocumentPickerViewController.self,
            #selector(UIDocumentPickerViewController.fix_init(forOpeningContentTypes:asCopy:))
        ),
        let origMethod = class_getInstanceMethod(
            UIDocumentPickerViewController.self,
            #selector(UIDocumentPickerViewController.init(forOpeningContentTypes:asCopy:))
        ) else { return }

        method_exchangeImplementations(origMethod, fixMethod)
    }
}



extension UIDocumentPickerViewController {
    @objc func fix_init(forOpeningContentTypes contentTypes: [UTType], asCopy: Bool) -> UIDocumentPickerViewController {
        return fix_init(forOpeningContentTypes: contentTypes, asCopy: true)
    }
}



extension String: @retroactive Error {}
