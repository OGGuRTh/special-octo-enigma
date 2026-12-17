import AirliftFFI
import Darwin
import SwiftUI

extension DeviceStatusHeaderView {
    var effectiveIOSVersion: String {
        if !debugMockIOSVersion.isEmpty { return debugMockIOSVersion }
        if selectedExploit == .airlift || selectedExploit == .sparseRestore || selectedExploit == .bookRestore,
           let data = try? Data(contentsOf: URL(fileURLWithPath: PairingController.pairingFilePath())),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let version = plist["ProductVersion"] as? String,
           !version.isEmpty {
            return version
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }

    var iosVersionString: String {
        "iOS \(effectiveIOSVersion)"
    }

    var exploitTitleText: String {
        switch selectedExploit {
        case .airlift: return "AirLift"
        case .bookRestore: return "BookRestore · Beta"
        case .sparseRestore: return "SparseRestore"
        case .darkSword: return "DarkSword"
        case .escape: return "Escape"
        case .macDirtyCow: return "MacDirtyCow"
        case .worseQuery: return "WorseQuery"
        case .hotd0g: return "hotd0g"
        case .kfd: return "KFD"
        case .posterRestore: return "PosterRestore · Beta"
        case .jailbreak: return "SwissCore"
        }
    }

    var exploitVersionText: String {
        switch selectedExploit {
        case .airlift: return "iOS 18.0 – 27.0.1 / 27.2 beta 1–2"
        case .bookRestore: return "iOS 17.4 – 17.7.x / 18.0 – 18.7.4 / 26.0 – 26.1 / 26.2 beta 1 · \(L("по сборке"))"
        case .sparseRestore: return "iOS 17.0 – 17.7 / 18.0 – 18.1 beta 4 · \(L("по сборке"))"
        case .darkSword: return "iOS 17.0 – 18.7.1 / 26.0 – 26.0.1 · не A19/M5"
        case .escape: return "iOS 26.0 – 27.2"
        case .macDirtyCow: return "iOS 15.0 – 16.1.2"
        case .worseQuery: return "iOS 26.0 – 26.7.3 / 27.0 – 27.3 beta 1"
        case .hotd0g: return "iOS 15.0 – 27.3 RC · \(L("заявлено автором"))"
        case .kfd: return "iOS 16.1.2 – 16.6 · \(L("точное совпадение модели, сборки и ядра"))"
        case .posterRestore: return "iOS 16.0 – 26.1 · \(L("бета, только descriptors"))"
        case .jailbreak: return "Jailbreak"
        }
    }

    var wallpaperAssetName: String? {
        guard let firstComponent = effectiveIOSVersion.split(separator: ".").first,
              let majorVersion = Int(firstComponent) else { return nil }
        switch majorVersion {
        case 18: return "iOS-18-Wallpaper"
        case 26: return "iOS-26-Wallpaper"
        case 27: return "iOS-27-wallpaper"
        default: return nil
        }
    }

    var hasDynamicIsland: Bool {
        let id = resolvedDeviceAsset ?? ""
        return id.hasPrefix("iphone14Pro") ||
               id.hasPrefix("iphone15") ||
               id.hasPrefix("iphone16") ||
               id.hasPrefix("iphone17") ||
               id.hasPrefix("iphoneAir") ||
               id.hasPrefix("iphone18") ||
               id.hasPrefix("iphoneDuo")
    }

    var hasNotch: Bool {
        let id = resolvedDeviceAsset ?? ""
        if hasDynamicIsland { return false }
        return id.hasPrefix("iphoneX") ||
               id.hasPrefix("iphoneXr") ||
               id.hasPrefix("iphone11") ||
               id.hasPrefix("iphone12") ||
               id.hasPrefix("iphone13") ||
               id.hasPrefix("iphone14")
    }

    var screenCornerRadius: CGFloat {
        let id = resolvedDeviceAsset ?? ""
        if id.hasPrefix("iphone6s") || id.hasPrefix("iphoneSe") || id.hasPrefix("iphone7") || id.hasPrefix("iphone8") {
            return 4.0
        } else if id.hasPrefix("iphoneX") || id.hasPrefix("iphoneXr") || id.hasPrefix("iphone11") {
            return 11.0
        } else if id.hasPrefix("iphone12") || id.hasPrefix("iphone13") || id.hasPrefix("iphone14") {
            return 12.5
        }
        return 14.5
    }

    var bezelLineWidth: CGFloat {
        let id = resolvedDeviceAsset ?? ""
        if id.contains("Pro") && (id.contains("15") || id.contains("16") || id.contains("17") || id.contains("18")) {
            return 2.2
        }
        return 2.8
    }
}

