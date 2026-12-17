// MARK: - Inputs.swift
// Swiss Knife — объединено из: PlatterToggle.swift, PlainToggle.swift, TextFieldBackground.swift, TextFieldButton.swift

import SwiftUI

// MARK: - PlatterToggle

public enum ToggleInfoType: Codable {
    case none, info, warning
}

public struct PlatterToggle: View {
    var text: String
    var icon: String
    var color: Color
    var infoType: ToggleInfoType
    var infoTitle: String
    var infoMessage: String
    var minSupportedVersion: Double
    var maxSupportedVersion: Double
    @Binding var isOn: Bool
    
    public init(text: String, icon: String = "", color: Color = Color.accentColor, infoType: ToggleInfoType = .none, infoTitle: String = "Information", infoMessage: String = "", minSupportedVersion: Double = 0.0, maxSupportedVersion: Double = 100.0, isOn: Binding<Bool>) {
        self.text = text
        self.icon = icon
        self.color = color
        self.infoType = infoType
        self.infoTitle = infoTitle
        self.infoMessage = infoMessage
        self._isOn = isOn
        self.minSupportedVersion = minSupportedVersion
        self.maxSupportedVersion = maxSupportedVersion
    }
    
    public var body: some View {
        if doubleSystemVersion() >= minSupportedVersion && doubleSystemVersion() <= maxSupportedVersion {
            Button(action: { isOn.toggle() }) {
                HStack(spacing: 14) {
                    if !icon.isEmpty {
                        Image(systemName: icon)
                            .frame(width: 20, alignment: .center)
                    }
                    Text(L(text))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 12) {
                        if infoType == .info || infoType == .warning {
                            Button(action: {
                                Alertinator.shared.alert(title: L(infoTitle), body: L(infoMessage))
                            }) {
                                Image(systemName: infoType == .info ? "info.circle" : "exclamationmark.triangle")
                            }
                        }
                        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            .animation(.iconUpdate, value: isOn)
                    }
                }
            }
            .buttonStyle(TranslucentButtonStyle())
        }
    }
}

// MARK: - PlainToggle

public struct PlainToggle: View {
    var text: String
    var icon: String
    var infoType: ToggleInfoType
    var infoTitle: String
    var infoMessage: String
    var minSupportedVersion: Double
    var maxSupportedVersion: Double
    @Binding var isOn: Bool
    
    public init(text: String, icon: String = "", infoType: ToggleInfoType = .none, infoTitle: String = "Information", infoMessage: String = "", minSupportedVersion: Double = 0.0, maxSupportedVersion: Double = 100.0, isOn: Binding<Bool>) {
        self.text = text
        self.icon = icon
        self.infoType = infoType
        self.infoTitle = infoTitle
        self.infoMessage = infoMessage
        self._isOn = isOn
        self.minSupportedVersion = minSupportedVersion
        self.maxSupportedVersion = maxSupportedVersion
    }
    
    public var body: some View {
        if doubleSystemVersion() >= minSupportedVersion && doubleSystemVersion() <= maxSupportedVersion {
            Toggle(isOn: $isOn) {
                HStack(spacing: 12) {
                    if !icon.isEmpty {
                        Image(systemName: icon)
                            .frame(width: 20, alignment: .center)
                    }
                    Text(L(text))
                    Spacer()
                    if infoType == .info || infoType == .warning {
                        Button(action: {
                            Alertinator.shared.alert(title: L(infoTitle), body: L(infoMessage))
                        }) {
                            Image(systemName: infoType == .info ? "info.circle" : "exclamationmark.triangle")
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 6)
                    }
                }
            }
        }
    }
}

// MARK: - TextFieldBackground

public struct TextFieldBackground: ViewModifier {
    var shape: AnyShapeCompat
    var useFullWidth: Bool
    @Environment(\.isEnabled) private var isEnabled

    // Форма по умолчанию
    public init(foregroundStyle: Color = .accentColor, useFullWidth: Bool = true) {
        self.shape = AnyShapeCompat(RoundedRectangle(cornerRadius: cornerRad.component))
        self.useFullWidth = useFullWidth
    }

    // Своя форма
    public init<S: Shape>(foregroundStyle: Color = .accentColor, shape: S, useFullWidth: Bool = true) {
        self.shape = AnyShapeCompat(shape)
        self.useFullWidth = useFullWidth
    }

    public func body(content: Content) -> some View {
        content
            .frame(maxWidth: useFullWidth ? .infinity : nil)
            .padding()
            .background(
                isEnabled ? Color(.quaternarySystemFill) : Color(.systemGray).opacity(0.2),
                in: shape
            )
    }
}

public struct AnyShapeCompat: Shape {
    private let pathBuilder: (CGRect) -> Path

    public init<S: Shape>(_ shape: S) {
        pathBuilder = { shape.path(in: $0) }
    }

    public func path(in rect: CGRect) -> Path {
        pathBuilder(rect)
    }
}

// MARK: - TextFieldButton

public struct TextFieldButton<TextField : View, Button : View>: View {
    var textFieldBackground: TextFieldBackground
    @ViewBuilder var textField: TextField
    @ViewBuilder var button: Button
    @Environment(\.isEnabled) var isEnabled
    
    public init(textFieldBackground: TextFieldBackground = TextFieldBackground(), @ViewBuilder textField: () -> TextField, @ViewBuilder button: () -> Button) {
        self.textFieldBackground = textFieldBackground
        self.textField = textField()
        self.button = button()
    }
    
    public var body: some View {
        HStack {
            textField
                .frame(maxWidth: .infinity)
            button
                .buttonStyle(.plain)
                .animation(.iconUpdate, value: isEnabled)
                .environment(\.isEnabled, true)
        }
        .modifier(textFieldBackground)
        .animation(.default, value: isEnabled)
    }
}
