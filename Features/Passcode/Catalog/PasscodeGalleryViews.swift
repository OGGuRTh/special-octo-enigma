import AirliftFFI
import Combine
import Compression
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PasscodeExploreView: View {
    @ObservedObject var mgr: SwissKnifeManager
    @ObservedObject var gallery = PasscodeGalleryManager.shared
    @State var searchTerm = ""
    @State var alertMessage: String?
    @State var showAlert = false
    @State var showRepoMgr = false
    var onImport: ((URL) -> Void)? = nil
    @Environment(\.dismiss) var dismiss

    var displayed: [PasscodeGalleryTheme] {
        guard !searchTerm.isEmpty else { return gallery.themes }
        let query = searchTerm.lowercased()
        return gallery.themes.filter {
            $0.name.lowercased().contains(query)
                || $0.description.lowercased().contains(query)
                || $0.contact.displayName.lowercased().contains(query)
        }
    }

    var body: some View {
        ZStack {
            CatalogBackground()

            if gallery.themes.isEmpty {
                if gallery.isLoading {
                    ProgressView().controlSize(.large)
                } else {
                    CatalogEmptyView(
                        systemImage: "lock.rectangle.stack",
                        message: gallery.loadError ?? L("Ничего не найдено"),
                        buttonTitle: "Обновить"
                    ) {
                        Task { await gallery.refreshRepos(forceRefresh: true) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if gallery.isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        }

                        if displayed.isEmpty {
                            CatalogEmptyView(systemImage: "magnifyingglass", message: L("Ничего не найдено"))
                                .padding(.top, 32)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 16) {
                                ForEach(Array(displayed.enumerated()), id: \.element.id) { index, themeItem in
                                    PasscodeGalleryCard(
                                        theme: themeItem,
                                        previewURL: gallery.previewURL(for: themeItem),
                                        isDownloading: gallery.isDownloading(themeItem),
                                        isPaused: !gallery.downloading.isEmpty
                                    ) {
                                        Task {
                                            do {
                                                let importedURL = try await gallery.downloadAndImport(themeItem)
                                                onImport?(importedURL)
                                                dismiss()
                                            } catch {
                                                alertMessage = error.localizedDescription
                                                showAlert = true
                                            }
                                        }
                                    }
                                    .onAppear { prefetchPreviews(after: index) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical)
                }
            }
        }
        .navigationTitle(L("Каталог тем пароля"))
        .navigationBarTitleDisplayMode(.inline)
        .searchableCompat(text: $searchTerm, prompt: "Поиск темы или автора")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showRepoMgr = true } label: {
                    Image(systemName: "shippingbox")
                }
            }
        }
        .sheet(isPresented: $showRepoMgr) { PasscodeRepoView() }
        .taskCompat { if gallery.themes.isEmpty { await gallery.loadThemes() } }
        .alert(L("Каталог Swiss Knife"), isPresented: $showAlert) {
            Button(L("Понятно"), role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }
    private func prefetchPreviews(after index: Int) {
        let start = index + 1
        let end = min(displayed.count, start + 6)
        guard start < end else { return }
        let urls = (start..<end).compactMap { gallery.previewURL(for: displayed[$0]) }
        CatalogThumbnailPrefetch.prefetch(urls)
    }
}

struct PasscodeGalleryCard: View {
    let theme: PasscodeGalleryTheme
    let previewURL: URL?
    let isDownloading: Bool
    let isPaused: Bool
    let onDownload: () -> Void

    var body: some View {
        Button(action: onDownload) {
            VStack(spacing: 6) {
                preview
                Text(theme.name)
                    .font(.caption.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: 32, alignment: .top)
            }
        }
        .buttonStyle(.plain)
        .disabled(isDownloading)
        .accessibilityLabel(theme.name)
    }

    private var preview: some View {
        ZStack {
            Color(.secondarySystemGroupedBackground)

            placeholderIcon
            CatalogThumbnailImage(url: previewURL, isPaused: isPaused)

            if isDownloading {
                Color.black.opacity(0.35)
                ProgressView().tintCompat(.white)
            }
        }
        .aspectRatio(1.25, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var placeholderIcon: some View {
        Image(systemName: "lock.rectangle.stack")
            .font(.title2)
            .foregroundStyle(.tertiary)
    }
}

struct PasscodeRepoView: View {
    @ObservedObject var gallery = PasscodeGalleryManager.shared
    @State var showAddRepo = false
    @State var newRepoURL = ""

    var body: some View {
        compatibleNavigationStack {
            List {
                ForEach(gallery.repos) { repo in
                    Section {
                        CatalogRepositoryCard(
                            name: repo.data?.name ?? repo.url,
                            subtitle: repo.data?.author,
                            url: repo.url,
                            iconURL: repo.data?.icon.flatMap { URL(string: $0) },
                            count: repo.data?.themes.count,
                            isLoading: repo.isLoading,
                            error: repo.error
                        ) {
                            withAnimation(PasscodeFluidSpring.snappy) {
                                gallery.removeRepo(repo.url)
                            }
                        }
                    }
                }

                Section {
                    CatalogPrimaryButton(title: "Добавить репозиторий", systemImage: "plus") {
                        newRepoURL = ""
                        showAddRepo = true
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L("Репозитории тем"))
            .navigationBarTitleDisplayMode(.inline)
            .alert(L("Добавить репозиторий"), isPresented: $showAddRepo) {
                TextField("https://...", text: $newRepoURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                Button(L("Добавить")) {
                    let url = newRepoURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !url.isEmpty { Task { await gallery.addRepo(url) } }
                }
                Button(L("Отмена"), role: .cancel) {}
            } message: {
                Text(L("Введите прямую ссылку на themes.json."))
            }
        }
    }
}

struct PasscodeInstructionSheet: View {
    @Environment(\.dismiss) var dismiss
    let title: String
    @State var isButtonGlowing = false
    @State var isArrowBouncing = false

    var body: some View {
        VStack(spacing: 20) {
            Capsule().fill(Color.secondary.opacity(0.3)).frame(width: 36, height: 5).padding(.top, 12)
            Text(L(title)).font(.title2.bold()).multilineTextAlignment(.center)
            Text("Чтобы увидеть новый экран код-пароля:").font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal)
            HStack(spacing: 16) {
                VStack(spacing: 8) { PhoneHardwareMockupView(isGlowing: isButtonGlowing); Text("1. Зажми кнопки").font(.caption.bold()) }
                Image(systemName: "arrow.right").font(.title3.bold()).foregroundColor(.secondary.opacity(0.5)).padding(.top, -15)
                VStack(spacing: 8) { PowerDownMenuMockupView(isArrowBouncing: isArrowBouncing); Text("2. Жми Отмена").font(.caption.bold()) }
            }.padding(.vertical, 6)

            Button { dismiss() } label: {
                Text("Понятно")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PasscodeFluidPressButtonStyle())
            .padding(.horizontal, 24).padding(.bottom, 14)
        }
        .applyiOS16InstructionSheetModifiers()
        .onAppear {
            withAnimation(Animation.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) { isButtonGlowing = true }
            withAnimation(Animation.easeInOut(duration: 0.65).repeatForever(autoreverses: true)) { isArrowBouncing = true }
        }
    }
}
