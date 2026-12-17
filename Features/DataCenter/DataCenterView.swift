import SwiftUI
import UIKit



private struct DataCenterShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private enum DataCenterTab: Int {
    case files
    case backups
}



struct DataCenterView: View {
    @StateObject private var model = DataCenterModel()
    @State private var selectedTab: DataCenterTab = .files
    @State private var searchText = ""
    @State private var shareItem: DataCenterItem?
    @State private var itemToDelete: DataCenterItem?
    @State private var showDeleteConfirmation = false
    @State private var showCacheConfirmation = false

    private var selectedItems: [DataCenterItem] {
        let items = selectedTab == .files ? model.files : model.backups
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.displayName.localizedCaseInsensitiveContains(query)
                || $0.kind.title.localizedCaseInsensitiveContains(query)
                || $0.url.lastPathComponent.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List {
            overviewSection
            statusSection
            contentSection
            storageSection
        }
        .listStyle(.insetGrouped)
        .scrollBackgroundHiddenCompat()
        .navigationTitle(L("Мои данные"))
        .navigationBarTitleDisplayMode(.large)
        .searchableCompat(text: $searchText, prompt: L("Поиск файлов и копий"))
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    model.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.isBusy || model.isLoading)
                .accessibilityLabel(L("Обновить список"))
            }
        }
        .onAppear { model.reload() }
        .sheet(item: $shareItem) { item in
            DataCenterShareSheet(url: item.url)
        }
        .destructiveConfirmationCompat(
            title: L(itemToDelete?.kind.isBackup == true ? "Удалить резервную копию?" : "Удалить файл?"),
            message: deleteMessage,
            isPresented: $showDeleteConfirmation,
            destructiveTitle: L("Удалить"),
            cancelTitle: L("Отмена"),
            onConfirm: deleteSelectedItem
        )
        .destructiveConfirmationCompat(
            title: L("Очистить кэш превью?"),
            message: L("Будут удалены только временные изображения каталогов. Скачанные темы, обои и резервные копии сохранятся."),
            isPresented: $showCacheConfirmation,
            destructiveTitle: L("Очистить"),
            cancelTitle: L("Отмена"),
            onConfirm: model.clearPreviewCache
        )
    }



    private var overviewSection: some View {
        Section {
            HStack(spacing: 0) {
                DataCenterMetric(
                    value: "\(model.files.count)",
                    title: L("Файлы"),
                    systemImage: "tray.full.fill",
                    tint: .blue
                )
                DataCenterMetric(
                    value: "\(model.backups.count)",
                    title: L("Копии"),
                    systemImage: "externaldrive.fill",
                    tint: .green
                )
                DataCenterMetric(
                    value: formattedBytes(model.cacheBytes),
                    title: L("Кэш"),
                    systemImage: "photo.stack.fill",
                    tint: .purple
                )
            }
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        if let notice = model.notice {
            Section {
                Button {
                    model.notice = nil
                } label: {
                    HStack {
                        ActionRowLabel(
                            title: notice,
                            systemImage: "checkmark.circle.fill",
                            tint: .green
                        )
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(FluidPressButtonStyle())
            }
        } else if let error = model.errorMessage {
            Section {
                Button {
                    model.errorMessage = nil
                } label: {
                    HStack {
                        ActionRowLabel(
                            title: error,
                            systemImage: "exclamationmark.triangle.fill",
                            tint: .orange
                        )
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(FluidPressButtonStyle())
            }
        }
    }



    private var contentSection: some View {
        Section(header: CustomSectionHeader(title: "Библиотека", icon: "square.grid.2x2")) {
            Picker(L("Раздел"), selection: $selectedTab) {
                Text(L("Мои файлы")).tag(DataCenterTab.files)
                Text(L("Резервные копии")).tag(DataCenterTab.backups)
            }
            .pickerStyle(.segmented)
            .padding(.vertical, 4)

            if model.isLoading && selectedItems.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 18)
            } else if selectedItems.isEmpty {
                ActionRowLabel(
                    title: searchText.isEmpty ? emptyTitle : L("Ничего не найдено"),
                    subtitle: searchText.isEmpty ? emptySubtitle : L("Попробуйте изменить поисковый запрос."),
                    systemImage: searchText.isEmpty ? "tray" : "magnifyingglass",
                    tint: .secondary
                )
                .padding(.vertical, 8)
            } else {
                ForEach(selectedItems) { item in
                    itemRow(item)
                }
            }
        }
    }

    private var emptyTitle: String {
        selectedTab == .files ? L("Пока нет скачанных файлов") : L("Резервных копий пока нет")
    }

    private var emptySubtitle: String {
        selectedTab == .files
            ? L("Загрузите тему или обои из каталога — они появятся здесь.")
            : L("Оригиналы появятся после первого применения поддерживаемой функции.")
    }

    private func itemRow(_ item: DataCenterItem) -> some View {
        Button {
            shareItem = item
        } label: {
            HStack(spacing: 8) {
                ActionRowLabel(
                    title: item.displayName,
                    subtitle: itemSubtitle(item),
                    systemImage: item.kind.systemImage,
                    tint: item.kind.tint
                )
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 30)
            }
        }
        .buttonStyle(FluidPressButtonStyle())
        .disabled(model.isBusy)
        .accessibilityHint(L("Открыть меню «Поделиться»"))
        .swipeActionsCompat {
            Button(role: .destructive) {
                requestDelete(item)
            } label: {
                Label(L("Удалить"), systemImage: "trash")
            }
        }
        .contextMenu {
            Button {
                shareItem = item
            } label: {
                Label(L("Поделиться"), systemImage: "square.and.arrow.up")
            }
            Button {
                UIPasteboard.general.string = item.url.path
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.notice = L("Путь скопирован.")
            } label: {
                Label(L("Скопировать путь"), systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                requestDelete(item)
            } label: {
                Label(L("Удалить"), systemImage: "trash")
            }
        }
    }

    private func itemSubtitle(_ item: DataCenterItem) -> String {
        var components = [item.kind.title, item.formattedSize]
        if let date = item.formattedDate { components.append(date) }
        return components.joined(separator: " · ")
    }



    private var storageSection: some View {
        Section(
            header: CustomSectionHeader(title: "Хранилище", icon: "internaldrive"),
            footer: Text(L("При следующем открытии каталога превью загрузятся повторно."))
        ) {
            Button {
                showCacheConfirmation = true
            } label: {
                ActionRowLabel(
                    title: model.isBusy ? L("Очистка...") : L("Очистить кэш превью"),
                    subtitle: L("Сейчас занято: %@", formattedBytes(model.cacheBytes)),
                    systemImage: "photo.stack.fill",
                    tint: .orange,
                    isBusy: model.isBusy
                )
            }
            .buttonStyle(FluidPressButtonStyle())
            .disabled(model.isBusy || model.cacheBytes == 0)
        }
    }



    private var deleteMessage: String {
        guard let item = itemToDelete else { return "" }
        if item.kind.isBackup {
            return L("«%@» будет удалена. Восстановление соответствующего оригинала может стать недоступным.", item.displayName)
        }
        return L("«%@» будет удалён без возможности восстановления.", item.displayName)
    }

    private func requestDelete(_ item: DataCenterItem) {
        itemToDelete = item
        showDeleteConfirmation = true
    }

    private func deleteSelectedItem() {
        guard let item = itemToDelete else { return }
        itemToDelete = nil
        model.delete(item)
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}



private struct DataCenterMetric: View {
    let value: String
    let title: String
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(spacing: 5) {
            IconTile(tint: tint, size: 28) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
            }
            Text(value)
                .font(.headline.weight(.semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
