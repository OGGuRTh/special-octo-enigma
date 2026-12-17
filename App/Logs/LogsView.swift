import SwiftUI
import UIKit


private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct LogsView: View {
    @ObservedObject var logger: Logger

    @State private var selectedCategory: LogCategory? = nil
    @State private var selectedLevel: LogLevel? = nil
    @State private var showShareSheet = false
    @State private var showClearConfirm = false
    @State private var copiedEntryID: Int? = nil

    private var logsURL: URL {
        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let modernURL = documentsDirectory.appendingPathComponent("swissknife.log")
        let legacyURL = documentsDirectory.appendingPathComponent("lara.log")

        if !FileManager.default.fileExists(atPath: modernURL.path) && FileManager.default.fileExists(atPath: legacyURL.path) {
            return legacyURL
        }
        return modernURL
    }

    private var filteredEntries: [LogEntry] {
        logger.entries.filter { entry in
            (selectedCategory == nil || entry.category == selectedCategory)
            && (selectedLevel == nil || entry.level == selectedLevel)
        }
    }

    var body: some View {



        Group {
            if filteredEntries.isEmpty {
                emptyStateView
            } else {
                List {
                    Section {
                        ForEach(filteredEntries) { entry in
                            logRow(entry)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(L("Системный журнал"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarLeading) {
                filterMenu
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showShareSheet = true
                    } label: {
                        Label(L("Поделиться файлом лога"), systemImage: "square.and.arrow.up")
                    }
                    Button {
                        copyToClipboard(filteredEntries.map(\.message).joined(separator: "\n"))
                    } label: {
                        Label(L("Скопировать все логи"), systemImage: "doc.on.doc")
                    }
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Label(L("Очистить журнал"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialogCompat(
            L("Очистить журнал"),
            isPresented: $showClearConfirm,
            destructiveTitle: L("Удалить всё"),
            cancelTitle: L("Отмена")
        ) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            globallogger.clear()
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: [logsURL])
        }
    }



    private var filterMenu: some View {
        Menu {
            Section(L("Уровень")) {
                Button {
                    selectedLevel = nil
                } label: {
                    if selectedLevel == nil { Label(L("Все"), systemImage: "checkmark") } else { Text(L("Все")) }
                }
                ForEach(LogLevel.allCases, id: \.self) { level in
                    Button {
                        selectedLevel = level
                    } label: {
                        if selectedLevel == level {
                            Label(level.label, systemImage: "checkmark")
                        } else {
                            Text(level.label)
                        }
                    }
                }
            }
            Section(L("Категория")) {
                Button {
                    selectedCategory = nil
                } label: {
                    if selectedCategory == nil { Label(L("Все"), systemImage: "checkmark") } else { Text(L("Все")) }
                }
                ForEach(LogCategory.allCases) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        if selectedCategory == category {
                            Label(category.label, systemImage: "checkmark")
                        } else {
                            Text(category.label)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: (selectedCategory != nil || selectedLevel != nil) ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(.secondary)

            Text(L("Ничего не найдено"))
                .font(.headline)

            Text(L("В данном разделе пока нет записей под выбранный фильтр."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }



    private func logRow(_ entry: LogEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: entry.level.iconName)
                .font(.system(size: 17))
                .foregroundStyle(entry.level.tint)
                .frame(width: 22)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.message)
                    .font(.system(.body, design: .default))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    Label(entry.category.label, systemImage: entry.category.iconName)
                        .labelStyle(.titleOnly)
                    Text("·")
                    Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                    if entry.repeatCount > 1 {
                        Text("·")
                        Text("×\(entry.repeatCount)")
                            .fontWeight(.semibold)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if copiedEntryID == entry.id {
                Spacer()
                Image(systemName: "checkmark")
                    .foregroundStyle(.green)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            copyToClipboard(entry.message, entryID: entry.id)
        }
        .swipeActionsCompat {
            Button {
                copyToClipboard(entry.message, entryID: entry.id)
            } label: {
                Label(L("Скопировать строку"), systemImage: "doc.on.doc")
            }
            .tintCompat(.blue)
        }
        .contextMenu {
            Button {
                copyToClipboard(entry.message, entryID: entry.id)
            } label: {
                Label(L("Скопировать строку"), systemImage: "doc.on.doc")
            }
        }
    }

    private func copyToClipboard(_ text: String, entryID: Int? = nil) {
        UIPasteboard.general.string = text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        withAnimation(.easeOut(duration: 0.15)) {
            copiedEntryID = entryID
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.easeOut(duration: 0.15)) {
                if copiedEntryID == entryID {
                    copiedEntryID = nil
                }
            }
        }
    }
}
