// MARK: - Indicators.swift
// Swiss Knife — объединено из: CompactAlert.swift, PlainAlert.swift, InfoBadge.swift, TinyInfoPlatter.swift

import SwiftUI

// MARK: - CompactAlert

public struct CompactAlert: View {
    var title: String
    var icon: String
    var text: String
    var color: Color
    
    public init(title: String = "", icon: String = "", text: String, color: Color = Color.accentColor) {
        self.title = title
        self.icon = icon
        self.text = text
        self.color = color
    }
    
    public var body: some View {
        HStack(spacing: 10) {
            if !icon.isEmpty {
                Image(systemName: icon)
                    .imageScale(.large)
            }
            VStack(alignment: .leading) {
                if !title.isEmpty {
                    Text(L(title))
                        .fontWeight(.medium)
                }
                Text(L(text))
                    .font(!title.isEmpty ? .subheadline : .body)
            }
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(color.opacity(0.2), in: .rect(cornerRadius: cornerRad.platter))
    }
}

// MARK: - PlainAlert

public struct PlainAlert: View {
    var title: String
    var icon: String
    var text: String
    var color: Color
    
    public init(title: String = "", icon: String = "", text: String, color: Color = Color.accentColor) {
        self.title = title
        self.icon = icon
        self.text = text
        self.color = color
    }
    
    public var body: some View {
        HStack(spacing: 14) {
            if !icon.isEmpty {
                Image(systemName: icon)
                    .foregroundStyle(color)
                    .imageScale(.large)
            }
            VStack(alignment: .leading) {
                if !title.isEmpty {
                    Text(L(title))
                        .fontWeight(.medium)
                }
                Text(L(text))
                    .font(!title.isEmpty ? .subheadline : .body)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - InfoBadge

public struct InfoBadge: View {
    var text: String
    var icon: String
    var color: Color
    
    public init(text: String, icon: String, color: Color) {
        self.text = text
        self.icon = icon
        self.color = color
    }
    
    public var body: some View {
        HStack {
            Image(systemName: icon)
                .frame(width: 24)
            Text(L(text))
        }
        .foregroundStyle(color)
        .padding(10)
        .background(color.opacity(0.2), in: .capsule)
    }
}

// MARK: - TinyInfoPlatter

public struct TinyInfoPlatter: ViewModifier {
    public init() {}
    
    public func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .padding(10)
            .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: cornerRad.sPlatter))
    }
}
