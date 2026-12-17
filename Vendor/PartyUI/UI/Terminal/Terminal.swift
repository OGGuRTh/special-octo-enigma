// MARK: - Terminal.swift
// Swiss Knife — объединено из: TerminalHeader.swift, TerminalPlatter.swift

import SwiftUI

// MARK: - TerminalHeader

public struct TerminalHeader: View {
    var text: String
    var icon: String
    var color: Color
    var context: String
    
    public init(text: String, icon: String, color: Color = Color(.label), context: String = "") {
        self.text = text
        self.icon = icon
        self.color = color
        self.context = context
    }
    
    public var body: some View {
        VStack(alignment: .leading) {
            HStack {
                if icon != "showMeProgressPlease" {
                    Image(systemName: icon)
                        .foregroundStyle(color)
                        .frame(width: 22, height: 22, alignment: .center)
                } else {
                    ProgressView()
                        .frame(width: 22, height: 22, alignment: .center)
                        .offset(y: 0.5)
                }
                Text(L(text))
                    .fontWeight(.medium)
                    .lineLimit(1)
            }
            if !context.isEmpty {
                Text(L(context))
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - TerminalPlatter

public struct TerminalPlatter: ViewModifier {
    public var isStandaloneView: Bool

    public init(isStandaloneView: Bool = false) {
        self.isStandaloneView = isStandaloneView
    }

    public func body(content: Content) -> some View {
        content
            .scrollIndicatorsHiddenCompat()
            .frame(height: 250)
            .padding(.horizontal)
            .background(
                Color(.quaternarySystemFill),
                in: RoundedRectangle(cornerRadius: 22)
            )
    }
}

public extension View {
    @ViewBuilder
    func scrollIndicatorsHiddenCompat() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollIndicators(.hidden)
        } else {
            self
        }
    }
}
