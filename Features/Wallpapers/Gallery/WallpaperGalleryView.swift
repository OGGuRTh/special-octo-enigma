import SwiftUI

struct WallpaperExploreView: View {
    @ObservedObject private var gallery = WallpaperGalleryManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var searchTerm = ""
    @State private var alertMessage: String?
    @State private var showAlert = false
    @State private var showRepoMgr = false

    var onImport: ((URL) -> Void)? = nil

    init(onImport: ((URL) -> Void)? = nil) {
        self.onImport = onImport
    }

    private var displayed: [WallpaperGalleryItem] {
        let items = gallery.wallpapers
        let query = searchTerm.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.name.lowercased().contains(query)
                || ($0.description?.lowercased().contains(query) ?? false)
                || ($0.authors?.lowercased().contains(query) ?? false)
                || $0.category.lowercased().contains(query)
        }
    }

    var body: some View {
        ZStack {
            CatalogBackground()

            if gallery.wallpapers.isEmpty {
                if gallery.isLoading {
                    ProgressView().controlSize(.large)
                } else {
                    CatalogEmptyView(
                        systemImage: "photo.on.rectangle.angled",
                        message: gallery.loadError ?? L("Ничего не найдено"),
                        buttonTitle: "Обновить"
                    ) {
                        Task { await gallery.loadWallpapers(forceRefresh: true) }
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
                            wallpaperGrid
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical)
                }
            }
        }
        .navigationTitle(L("Каталог обоев"))
        .navigationBarTitleDisplayMode(.inline)
        .searchableCompat(text: $searchTerm, prompt: "Поиск обоев или автора")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showRepoMgr = true } label: {
                    Image(systemName: "shippingbox")
                }
            }
        }
        .sheet(isPresented: $showRepoMgr) { WallpaperRepoView() }
        .taskCompat { await gallery.loadWallpapers() }
        .alert(L("Каталог Swiss Knife"), isPresented: $showAlert) {
            Button(L("Понятно"), role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var wallpaperGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 12)], spacing: 16) {
            ForEach(Array(displayed.enumerated()), id: \.element.id) { index, wallpaper in
                WallpaperGalleryCard(
                    wallpaper: wallpaper,
                    previewURL: gallery.previewURL(for: wallpaper),
                    isDownloading: gallery.isDownloading(wallpaper),
                    isPaused: !gallery.downloading.isEmpty
                ) {
                    importWallpaper(wallpaper)
                }
                .onAppear { prefetchPreviews(after: index) }
            }
        }
    }

    private func prefetchPreviews(after index: Int) {
        let start = index + 1
        let end = min(displayed.count, start + 9)
        guard start < end else { return }
        let urls = (start..<end).compactMap { gallery.previewURL(for: displayed[$0]) }
        CatalogThumbnailPrefetch.prefetch(urls)
    }

    private func importWallpaper(_ wallpaper: WallpaperGalleryItem) {
        Task {
            do {
                let url = try await gallery.download(wallpaper)
                onImport?(url)
                dismiss()
            } catch {
                alertMessage = error.localizedDescription
                showAlert = true
            }
        }
    }
}

private struct WallpaperGalleryCard: View {
    let wallpaper: WallpaperGalleryItem
    let previewURL: URL?
    let isDownloading: Bool
    let isPaused: Bool
    let onDownload: () -> Void

    var body: some View {
        Button(action: onDownload) {
            VStack(spacing: 6) {
                preview
                Text(wallpaper.name)
                    .font(.caption.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: 32, alignment: .top)
            }
        }
        .buttonStyle(.plain)
        .disabled(isDownloading)
        .accessibilityLabel(wallpaper.name)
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
        .aspectRatio(390.0 / 844.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var placeholderIcon: some View {
        Image(systemName: "photo")
            .font(.title2)
            .foregroundStyle(.tertiary)
    }
}

struct WallpaperRepoView: View {
    @ObservedObject private var gallery = WallpaperGalleryManager.shared
    @State private var showAddRepo = false
    @State private var newRepoURL = ""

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
                            count: repo.data?.items.count,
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
            .navigationTitle(L("Репозитории обоев"))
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
                Text(L("Введите прямую ссылку на JSON с обоями."))
            }
        }
    }
}
