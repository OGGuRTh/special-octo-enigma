// MARK: - Buttons.swift
// Swiss Knife — объединено из: ButtonLabel.swift, NavigationLabel.swift, FancyButtonStyle.swift, PrimaryButtonStyle.swift, TranslucentButtonStyle.swift, TinyButtonStyle.swift

import SwiftUI

// MARK: - ButtonLabel

public struct ButtonLabel: View {
    var text: String
    var icon: String
    var useImage: Bool
    
    public init(text: String, icon: String, useImage: Bool = false) {
        self.text = text
        self.icon = icon
        self.useImage = useImage
    }
    
    public var body: some View {
        HStack {
            if useImage {
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
            } else {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
            }
            Text(L(text))
                .fontWeight(.medium)
        }
    }
}

// MARK: - NavigationLabel

public struct NavigationLabel: View {
    var text: String
    var icon: String
    
    public init(text: String, icon: String = "") {
        self.text = text
        self.icon = icon
    }
    
    public var body: some View {
        HStack {
            if !icon.isEmpty {
                Image(systemName: icon)
            }
            Text(L(text))
            Spacer()
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .foregroundStyle(.tertiary)
                .imageScale(.small)
        }
    }
}

// MARK: - FancyButtonStyle

public struct FancyButtonStyle: PrimitiveButtonStyle {
    var color: Color = .accentColor
    var shape: AnyShapeCompat
    var useFullWidth: Bool
    @Environment(\.isEnabled) private var isEnabled
    
    // Форма по умолчанию
    public init(color: Color = .accentColor, foregroundStyle: Color = .accentColor, useFullWidth: Bool = true) {
        self.color = color
        self.shape = AnyShapeCompat(RoundedRectangle(cornerRadius: cornerRad.component))
        self.useFullWidth = useFullWidth
    }
    
    // Своя форма
    public init<S: Shape>(color: Color = .accentColor, foregroundStyle: Color = .accentColor, shape: S, useFullWidth: Bool = true) {
        self.color = color
        self.shape = AnyShapeCompat(shape)
        self.useFullWidth = useFullWidth
    }
    
    public func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26.0, *) {
            configuration.label
                .buttonStyle(.plain)
                .foregroundStyle(isEnabled ? color : Color.gray)
                .frame(maxWidth: useFullWidth ? .infinity : nil)
                .padding()
                .glassEffect(.regular.interactive().tint(isEnabled ? color.opacity(0.2) : Color(.systemGray).opacity(0.2)), in: shape)
                .onTapGesture(perform: configuration.trigger)
        } else {
            configuration.label
                .buttonStyle(.plain)
                .foregroundStyle(isEnabled ? color : Color.gray)
                .frame(maxWidth: useFullWidth ? .infinity : nil)
                .padding()
                .background(isEnabled ? color.opacity(0.2) : Color(.systemGray).opacity(0.2), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .brightness(0.1)
                .onTapGesture(perform: configuration.trigger)
                .modifier(FadeAnimation())
        }
    }
}

// MARK: - PrimaryButtonStyle

public struct PrimaryButtonStyle: PrimitiveButtonStyle {
    var color: Color = .accentColor
    var shape: AnyShapeCompat
    var useFullWidth: Bool
    @Environment(\.isEnabled) private var isEnabled
    
    // Форма по умолчанию
    public init(color: Color = .accentColor, foregroundStyle: Color = .accentColor, useFullWidth: Bool = true) {
        self.color = color
        self.shape = AnyShapeCompat(RoundedRectangle(cornerRadius: cornerRad.component))
        self.useFullWidth = useFullWidth
    }
    
    // Своя форма
    public init<S: Shape>(color: Color = .accentColor, foregroundStyle: Color = .accentColor, shape: S, useFullWidth: Bool = true) {
        self.color = color
        self.shape = AnyShapeCompat(shape)
        self.useFullWidth = useFullWidth
    }
    
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .buttonStyle(.plain)
            .foregroundStyle(isEnabled ? Color(.label) : Color.gray)
            .frame(maxWidth: useFullWidth ? .infinity : nil)
            .padding()
            .background(isEnabled ? color : Color(.systemGray).opacity(0.2), in: shape)
            .onTapGesture(perform: configuration.trigger)
            .modifier(FadeAnimation())
    }
}

// MARK: - TranslucentButtonStyle

public struct TranslucentButtonStyle: PrimitiveButtonStyle {
    var color: Color = .accentColor
    var shape: AnyShapeCompat
    var useFullWidth: Bool
    @Environment(\.isEnabled) private var isEnabled
    
    // Форма по умолчанию
    public init(color: Color = .accentColor, foregroundStyle: Color = .accentColor, useFullWidth: Bool = true) {
        self.color = color
        self.shape = AnyShapeCompat(RoundedRectangle(cornerRadius: cornerRad.component))
        self.useFullWidth = useFullWidth
    }
    
    // Своя форма
    public init<S: Shape>(color: Color = .accentColor, foregroundStyle: Color = .accentColor, shape: S, useFullWidth: Bool = true) {
        self.color = color
        self.shape = AnyShapeCompat(shape)
        self.useFullWidth = useFullWidth
    }
    
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .buttonStyle(.plain)
            .foregroundStyle(isEnabled ? color : Color.gray)
            .frame(maxWidth: useFullWidth ? .infinity : nil)
            .padding()
            .background(isEnabled ? color.opacity(0.2) : Color(.systemGray).opacity(0.2), in: shape)
            .onTapGesture(perform: configuration.trigger)
            .modifier(FadeAnimation())
    }
}

// MARK: - TinyButtonStyle

public struct TinyButtonStyle: PrimitiveButtonStyle {
    public var color: Color
    
    public init(color: Color = .accentColor) {
        self.color = color
    }
    
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline)
            .foregroundStyle(color)
            .opacity(0.8)
            .padding(.top, 4)
            .modifier(FadeAnimation())
            .simultaneousGesture(TapGesture().onEnded{
                configuration.trigger()
            })
    }
}
