import AirliftFFI
import Darwin
import SwiftUI


struct BottomRoundedShape: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let bezier = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: [.bottomLeft, .bottomRight],
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(bezier.cgPath)
    }
}


extension View {
    @ViewBuilder
    func sheetDetentsMediumLarge() -> some View {
        if #available(iOS 16.0, *) {
            self.presentationDetents([.medium, .large])
        } else {
            self
        }
    }
}

struct DeviceStatusHeaderView: View {
    @ObservedObject var mgr: SwissKnifeManager

    @AppStorage("selectedExploitEngine") var selectedExploitRaw: String = ExploitEngine.darkSword.rawValue
    @AppStorage("debugDeviceIdentifier") var debugDeviceIdentifier: String = ""
    @AppStorage("debugMockIOSVersion") var debugMockIOSVersion: String = ""
    @AppStorage("savedDeviceIndex") var savedDeviceIndex: Int = -1
    @AppStorage("isManualDeviceOverride") var isManualDeviceOverride: Bool = false
    @AppStorage("selectedPasscodeLanguage") var selectedLanguage: String = ""

    @State var showDevicePickerSheet = false
    @State var showLanguagePickerSheet = false
    @State var resolvedDeviceAsset: String? = nil
    @State var detectedCatalogIndex: Int? = nil
    @State var detectedDeviceName: String? = nil
    @State var isDetecting: Bool = false
    @Environment(\.colorScheme) var colorScheme

    var theme: AdaptivePalette {
        AdaptivePalette(isDark: colorScheme == .dark)
    }

    var cardBackgroundShape: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(theme.cardBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(theme.borderColor, lineWidth: 1)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.06), radius: 12, x: 0, y: 5)
            .padding(.vertical, 6)
    }

    var selectedExploit: ExploitEngine {
        ExploitEngine(rawValue: selectedExploitRaw) ?? .darkSword
    }

    var exploitBadgeColor: Color {
        switch selectedExploit {
        case .airlift: return .blue
        case .bookRestore: return .cyan
        case .sparseRestore: return .orange
        case .escape: return .indigo
        case .worseQuery: return .teal
        case .hotd0g: return .orange
        case .kfd: return .red
        case .posterRestore: return .mint
        case .jailbreak: return .green
        case .darkSword, .macDirtyCow: return .purple
        }
    }

    var catalog: [(name: String, asset: String)] {
        PasscodeCombinedConstants.deviceCatalog
    }
}
