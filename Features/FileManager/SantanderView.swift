import SwiftUI
import UIKit



struct SantanderView: View {
    var startPath: String

    @State private var didCopyPath = false



    var body: some View {
        NavigationView {
            List {
                systemPathSection
                instructionSection
            }
            .navigationTitle("Файловый менеджер")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        copyPathToClipboard()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Скопировать путь")
                }
            }
        }
        .navigationViewStyle(.stack)
    }



    private var systemPathSection: some View {
        Section(header: Text("Текущий каталог")) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Файловая система (Santander)")
                            .font(.headline)

                        Text(startPath)
                            .font(.caption.monospaced())
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var instructionSection: some View {
        Section(header: Text("Инструкция по применению")) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Прямой доступ к накопителю", systemImage: "internaldrive")
                    .font(.subheadline.bold())
                    .foregroundColor(.primary)

                Text("Проводник задействует дескрипторы эксплойта для прямого чтения и записи системных каталогов без ограничений стандартной песочницы приложения.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 4)
        }
    }



    private func copyPathToClipboard() {
        UIPasteboard.general.string = startPath
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

#Preview {
    SantanderView(startPath: "/var/mobile")
}
