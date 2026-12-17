import SwiftUI

struct DialerView: View {
    @ObservedObject var mgr: SwissKnifeManager

    var body: some View {
        PasscodeView(mgr: mgr, editorMode: .dialer)
    }
}
