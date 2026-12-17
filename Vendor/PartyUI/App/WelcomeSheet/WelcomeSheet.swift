// MARK: - WelcomeSheet.swift
// Swiss Knife — объединено из: WelcomeSheetView.swift, WelcomeSheetRow.swift

import SwiftUI

// MARK: - WelcomeSheetView

public struct WelcomeSheetView<Context: View, Buttons: View>: View {
    var appName: String
    @ViewBuilder var context: Context
    @ViewBuilder var buttons: Buttons
    
    public init(appName: String = AppInfo.appName, @ViewBuilder context: () -> Context, @ViewBuilder buttons: () -> Buttons) {
        self.appName = appName
        self.context = context()
        self.buttons = buttons()
    }
    
    public var body: some View {
        VStack {
            VStack {
                Text("Welcome to")
                    .font(.title2)
                Text(appName)
                    .font(Font.largeTitle.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.bottom, 75)
            VStack(spacing: 20) {
                context
            }
            Spacer()
        }
        .padding(.top, 75)
        .padding(.horizontal, 20)
        .bottomInsetCompat {
            VStack {
                buttons
                    .padding(.horizontal, 30)
            }
        }
        .modifier(WelcomeSheetBackground())
    }
}

// background for the welcome sheet
public struct WelcomeSheetBackground: ViewModifier {
    @Environment(\.colorScheme) var colorScheme
    public init() {}
    
    public func body(content: Content) -> some View {
        content
            .background(colorScheme == .light ? Color.white : Color.black)
    }
}

// MARK: - WelcomeSheetRow

public struct WelcomeSheetRow: View {
    var title: String
    var icon: String
    var text: String
    
    public init(title: String, icon: String = "", text: String) {
        self.title = title
        self.icon = icon
        self.text = text
    }
    
    public var body: some View {
        HStack(spacing: 20) {
            Image(systemName: icon)
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 25, alignment: .center)
            VStack(alignment: .leading) {
                Text(L(title))
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(L(text))
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
