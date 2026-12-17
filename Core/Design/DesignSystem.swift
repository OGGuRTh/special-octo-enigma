






import SwiftUI







enum AppMotion {

    static let press = Animation.easeOut(duration: 0.15)

    static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.82, blendDuration: 0)

    static let smooth = Animation.spring(response: 0.32, dampingFraction: 0.85, blendDuration: 0)
}



enum AppSpacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 16
    static let l: CGFloat = 24
}

enum AppRadius {
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 18
}





struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(AppMotion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}



extension View {

    @ViewBuilder
    func scrollBackgroundHiddenCompat() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self.onAppear {
                UITableView.appearance().backgroundColor = .clear
            }
        }
    }




    @ViewBuilder
    func searchableCompat(text: Binding<String>, prompt: String) -> some View {
        if #available(iOS 15.0, *) {
            self.searchable(text: text, prompt: prompt)
        } else {
            self
        }
    }



    @ViewBuilder
    func confirmationDialogCompat(
        _ title: String,
        isPresented: Binding<Bool>,
        destructiveTitle: String,
        cancelTitle: String,
        onConfirm: @escaping () -> Void
    ) -> some View {
        if #available(iOS 15.0, *) {
            self.confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
                Button(destructiveTitle, role: .destructive, action: onConfirm)
                Button(cancelTitle, role: .cancel) {}
            }
        } else {
            self.actionSheet(isPresented: isPresented) {
                ActionSheet(title: Text(L(title)), buttons: [
                    .destructive(Text(L(destructiveTitle)), action: onConfirm),
                    .cancel(Text(L(cancelTitle)))
                ])
            }
        }
    }




    @ViewBuilder
    func taskCompat(_ action: @escaping @MainActor () async -> Void) -> some View {
        if #available(iOS 15.0, *) {
            self.task {
                await action()
            }
        } else {
            self.onAppear {
                Task { @MainActor in
                    await action()
                }
            }
        }
    }




    @ViewBuilder
    func bottomInsetCompat<V: View>(@ViewBuilder content: @escaping () -> V) -> some View {
        if #available(iOS 15.0, *) {
            self.safeAreaInset(edge: .bottom, content: content)
        } else {


            self.overlay(content(), alignment: .bottom)
        }
    }




    @ViewBuilder
    func swipeActionsCompat<T: View>(@ViewBuilder content: () -> T) -> some View {
        if #available(iOS 15.0, *) {
            self.swipeActions(edge: .trailing, content: content)
        } else {
            self
        }
    }




    @ViewBuilder
    func onSubmitCompat(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 15.0, *) {
            self.onSubmit(action)
        } else {
            self
        }
    }




    @ViewBuilder
    func tintCompat(_ color: Color) -> some View {
        if #available(iOS 15.0, *) {
            self.tint(color)
        } else {
            self.accentColor(color)
        }
    }




    @ViewBuilder
    func hideRowSeparatorCompat() -> some View {
        if #available(iOS 15.0, *) {
            self.listRowSeparator(.hidden)
        } else {
            self
        }
    }




    @ViewBuilder
    func destructiveConfirmationCompat(
        title: String,
        message: String,
        isPresented: Binding<Bool>,
        destructiveTitle: String,
        cancelTitle: String,
        onConfirm: @escaping () -> Void
    ) -> some View {
        if #available(iOS 15.0, *) {
            self.confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
                Button(destructiveTitle, role: .destructive, action: onConfirm)
                Button(cancelTitle, role: .cancel) {}
            } message: {
                Text(L(message))
            }
        } else {
            self.actionSheet(isPresented: isPresented) {
                ActionSheet(title: Text(L(title)), message: Text(L(message)), buttons: [
                    .destructive(Text(L(destructiveTitle)), action: onConfirm),
                    .cancel(Text(L(cancelTitle)))
                ])
            }
        }
    }
}





enum CompatAsyncImagePhase {
    case empty
    case success(Image)
    case failure(Error)
}

struct CompatAsyncImage<ImgContent: View>: View {
    let url: URL?
    @ViewBuilder var content: (CompatAsyncImagePhase) -> ImgContent

    @State private var phase: CompatAsyncImagePhase = .empty

    init(url: URL?, @ViewBuilder content: @escaping (CompatAsyncImagePhase) -> ImgContent) {
        self.url = url
        self.content = content
    }


    init<I: View, P: View>(
        url: URL?,
        @ViewBuilder content imageContent: @escaping (Image) -> I,
        @ViewBuilder placeholder: @escaping () -> P
    ) where ImgContent == _ConditionalContent<I, P> {
        self.url = url
        self.content = { phase in
            if case .success(let image) = phase {
                return ViewBuilder.buildEither(first: imageContent(image))
            } else {
                return ViewBuilder.buildEither(second: placeholder())
            }
        }
    }

    var body: some View {
        content(phase)
            .onAppear { load() }
            .onChange(of: url) { _ in load() }
    }

    private func load() {
        guard let url else { phase = .empty; return }
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                if let data, let uiImage = UIImage(data: data) {
                    self.phase = .success(Image(uiImage: uiImage))
                } else {
                    self.phase = .failure(error ?? URLError(.badServerResponse))
                }
            }
        }.resume()
    }
}




struct PurgeConfirmationModifier: ViewModifier {
    @Binding var isPresented: Bool
    let onConfirm: () -> Void

    func body(content: Content) -> some View {
        content.destructiveConfirmationCompat(
            title: L("Удалить все обои?"),
            message: L("Все пользовательские обои удалятся и восстановятся стандартные обои системы."),
            isPresented: $isPresented,
            destructiveTitle: L("Удалить все обои"),
            cancelTitle: L("Отмена"),
            onConfirm: onConfirm
        )
    }
}
