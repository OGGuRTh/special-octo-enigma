import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CustomLanguageInputRow: View {
    @Binding var selectedLanguage: String
    @Binding var availableLanguages: [(String, String)]
    var onSave: (String) -> Void
    @State var customCode: String = ""
    var onCommit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            TextField("Код (например, en,ru,be)", text: $customCode).textInputAutocapitalization(.never).autocorrectionDisabled(true)
            Button {
                let sanitized = customCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !sanitized.isEmpty else { return }
                let formattedName = "Свой (\(sanitized.uppercased()))"
                if !availableLanguages.contains(where: { $1 == sanitized }) { availableLanguages.append((formattedName, sanitized)) }
                selectedLanguage = sanitized; onSave(sanitized); customCode = ""; onCommit()
            } label: { HStack(spacing: 4) { Image(systemName: "checkmark.circle.fill").font(.system(size: 18)); Text("Сохранить").font(.subheadline.weight(.medium)) } }
            .disabled(customCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).buttonStyle(.borderedProminent)
        }.padding(.vertical, 2)
    }
}

nonisolated enum KeypadLayout {
    static let subtexts: [String: String] = ["0": "+", "1": "", "2": "A B C", "3": "D E F", "4": "G H I", "5": "J K L", "6": "M N O", "7": "P Q R S", "8": "T U V", "9": "W X Y Z"]
}

struct LegacyShareSheetPresenter: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct LegacyShareButton<LabelContent: View>: View {
    let url: URL
    @ViewBuilder let label: () -> LabelContent
    @State var isPresenting = false

    var body: some View {
        Button {
            isPresenting = true
        } label: {
            label()
        }
        .sheet(isPresented: $isPresenting) {
            LegacyShareSheetPresenter(items: [url])
        }
    }
}

public extension View {
    @ViewBuilder
    func compatibleNavigationStack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 16.0, *) {
            NavigationStack {
                content()
            }
        } else {
            NavigationView {
                content()
            }
            .navigationViewStyle(.stack)
        }
    }

    @ViewBuilder
    func compatibleTintBackground(_ tint: Color) -> some View {
        if #available(iOS 16.0, *) {
            self.background(tint.gradient)
        } else {
            self.background(
                LinearGradient(
                    gradient: Gradient(colors: [tint.opacity(0.85), tint]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }

    @ViewBuilder
    func applyiOS16ScrollDisabled(_ disabled: Bool) -> some View {
        if #available(iOS 16.0, *) {
            self.scrollDisabled(disabled)
        } else {
            self
        }
    }

    @ViewBuilder
    func applyiOS16NumericTextTransition() -> some View {
        if #available(iOS 16.0, *) {
            self.contentTransition(.numericText())
        } else {
            self
        }
    }

    @ViewBuilder
    func applyiOS16InstructionSheetModifiers() -> some View {
        if #available(iOS 16.0, *) {
            self
                .presentationDetents([.medium, .fraction(0.65)])
                .presentationDragIndicator(.hidden)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatibleSpatialTapGesture(perform action: @escaping (CGPoint) -> Void) -> some View {
        if #available(iOS 16.0, *) {
            self.gesture(SpatialTapGesture().onEnded { event in
                action(event.location)
            })
        } else {
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        action(CGPoint(x: geo.size.width / 2.0, y: geo.size.height / 2.0))
                    }
            }
        }
    }

    @ViewBuilder
    func compatibleShareButton<LabelContent: View>(url: URL, @ViewBuilder label: @escaping () -> LabelContent) -> some View {
        if #available(iOS 16.0, *) {
            ShareLink(item: url) {
                label()
            }
        } else {
            LegacyShareButton(url: url, label: label)
        }
    }

    @ViewBuilder
    func compatibleOnChange<V: Equatable>(of value: V, perform action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View {
        if #available(iOS 17.0, *) { self.onChange(of: value, initial: false) { old, new in action(old, new) } }
        else { self.onChange(of: value) { newValue in action(newValue, newValue) } }
    }
}
