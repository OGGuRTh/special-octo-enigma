// MARK: - Effects.swift
// Swiss Knife — объединено из: FadeAnimation.swift, OverlayBackground.swift

import SwiftUI

// MARK: - FadeAnimation

public struct FadeAnimation: ViewModifier {
    @State private var shouldAnimate: Bool = false
    public init() {}
    
    public func body(content: Content) -> some View {
        content
            .opacity(shouldAnimate ? 0.8 : 1.0)
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: shouldAnimate)
            .simultaneousGesture(
                TapGesture()
                    .onEnded {
                        withAnimation {
                            shouldAnimate = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                withAnimation {
                                    shouldAnimate = false
                                }
                            }
                        }
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        shouldAnimate = true
                    }
                    .onEnded { _ in
                        withAnimation {
                            shouldAnimate = false
                        }
                    }
            )
    }
}

// MARK: - OverlayBackground

public struct OverlayBackground: ViewModifier {
    var stickBottomPadding: Bool
    @State private var keyboardShown: Bool = false
    
    public init(stickBottomPadding: Bool = false) {
        self.stickBottomPadding = stickBottomPadding
    }
    
    public func body(content: Content) -> some View {
        content
            .padding(.horizontal, 20)
            .padding(.top, 25)
            .padding(.bottom, keyboardShown || stickBottomPadding ? 20 : 0)
            .background(VariableBlurView(maxBlurRadius: 10, direction: .blurredBottomClearTop).ignoresSafeArea())
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardShown = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardShown = false
            }
    }
}
