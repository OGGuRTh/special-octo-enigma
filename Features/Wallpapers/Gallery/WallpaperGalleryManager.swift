import Combine
import Foundation

struct WallpaperGalleryItem: Identifiable, Decodable, Equatable {
    let remoteID: String
    let name: String
    let description: String?
    let url: String
    let preview: String
    let authors: String?
    let contest: String?
    var category: String = ""
    var sourceURL: String = ""
    var baseURL: URL?

    var id: String { "\(sourceURL):\(category):\(url)" }

    private enum CodingKeys: String, CodingKey {
        case remoteID = "id", name, description, url, file, preview, authors, creator, contest
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let id = try? container.decode(Int.self, forKey: .remoteID) {
            remoteID = String(id)
        } else {
            remoteID = try container.decodeIfPresent(String.self, forKey: .remoteID) ?? ""
        }
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        url = try container.decodeIfPresent(String.self, forKey: .url)
            ?? container.decodeIfPresent(String.self, forKey: .file)
            ?? ""
        preview = try container.decodeIfPresent(String.self, forKey: .preview) ?? ""
        authors = try container.decodeIfPresent(String.self, forKey: .authors)
            ?? container.decodeIfPresent(String.self, forKey: .creator)
        contest = try container.decodeIfPresent(String.self, forKey: .contest)
    }
}

struct WallpaperRepoSource: Codable, Equatable {
    let url: String
    let category: String
}

struct WallpaperRepoData {
    let name: String
    let author: String?
    let icon: String?
    let items: [WallpaperGalleryItem]
}

struct WallpaperRepoState: Identifiable {
    let url: String
    let category: String
    var isLoading: Bool
    var error: String?
    var data: WallpaperRepoData?

    var id: String { url }
}

private let wallpaperRepoKey = "wallpaperCatalogReposV1"
private let wallpaperCaPlaygroundMigrationKey = "wallpaperCatalogCaPlaygroundV1"
private let defaultWallpaperRepos = [
    WallpaperRepoSource(
        url: "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-custom.json",
        category: "Cowabunga"
    ),
    WallpaperRepoSource(
        url: "https://raw.githubusercontent.com/SerStars/Nugget-Wallpapers/main/wallpapers-apple.json",
        category: "Apple"
    ),
    WallpaperRepoSource(
        url: "https://raw.githubusercontent.com/CAPlayground/wallpapers/main/wallpapers.json",
        category: "CaPlayground"
    )
]

@MainActor
final class WallpaperGalleryManager: ObservableObject {
    static let shared = WallpaperGalleryManager()

    @Published private(set) var repos: [WallpaperRepoState] = []
    @Published private(set) var wallpapers: [WallpaperGalleryItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String?
    @Published private(set) var downloading: Set<String> = []

    private var sources: [WallpaperRepoSource] = loadWallpaperRepoSources()

    func previewURL(for wallpaper: WallpaperGalleryItem) -> URL? {
        resolvedURL(wallpaper.preview, baseURL: wallpaper.baseURL)
    }

    func downloadURL(for wallpaper: WallpaperGalleryItem) -> URL? {
        guard let url = resolvedURL(wallpaper.url, baseURL: wallpaper.baseURL),
              url.pathExtension.lowercased() == "tendies" else { return nil }
        return url
    }

    func isDownloading(_ wallpaper: WallpaperGalleryItem) -> Bool {
        downloading.contains(wallpaper.id)
    }

    func loadWallpapers(forceRefresh: Bool = false) async {
        guard !isLoading else { return }
        guard forceRefresh || wallpapers.isEmpty else { return }
        await refreshRepositories(forceRefresh: forceRefresh)
    }

    @discardableResult
    func addRepo(_ urlString: String) async -> Bool {
        guard !isLoading else { return false }
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              !sources.contains(where: { $0.url == trimmed }) else { return false }

        sources.append(WallpaperRepoSource(url: trimmed, category: ""))
        saveWallpaperRepoSources(sources)
        await refreshRepositories(forceRefresh: false)
        return true
    }

    func removeRepo(_ url: String) {
        sources.removeAll { $0.url == url }
        repos.removeAll { $0.url == url }
        saveWallpaperRepoSources(sources)
        rebuildPublishedContent()
    }

    func download(_ wallpaper: WallpaperGalleryItem) async throws -> URL {
        guard !isDownloading(wallpaper) else { throw URLError(.cancelled) }
        guard let fileURL = downloadURL(for: wallpaper) else { throw URLError(.badURL) }

        downloading.insert(wallpaper.id)
        defer { downloading.remove(wallpaper.id) }

        let (temporaryURL, response) = try await URLSession.shared.download(from: fileURL)
        try Self.validate(response)

        let values = try temporaryURL.resourceValues(forKeys: [.fileSizeKey])
        guard (values.fileSize ?? 0) > 0 else { throw URLError(.cannotOpenFile) }

        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WallpaperCatalog", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let destination = directory
            .appendingPathComponent("\(UUID().uuidString)-\(Self.safeFilename(wallpaper.name))")
            .appendingPathExtension("tendies")
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        return destination
    }

    private func refreshRepositories(forceRefresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let previousData = Dictionary(uniqueKeysWithValues: repos.map { ($0.url, $0.data) })
        let requestSources = sources
        repos = requestSources.map {
            WallpaperRepoState(
                url: $0.url,
                category: $0.category,
                isLoading: true,
                error: nil,
                data: previousData[$0.url] ?? nil
            )
        }
        rebuildPublishedContent()

        await withTaskGroup(of: (String, Result<WallpaperRepoData, Error>).self) { group in
            for source in requestSources {
                group.addTask {
                    do {
                        let data = try await self.fetchRepo(source: source, forceRefresh: forceRefresh)
                        return (source.url, .success(data))
                    } catch {
                        return (source.url, .failure(error))
                    }
                }
            }

            for await (url, result) in group {
                guard let index = repos.firstIndex(where: { $0.url == url }) else { continue }
                repos[index].isLoading = false
                switch result {
                case .success(let data):
                    repos[index].data = data
                    repos[index].error = nil
                case .failure(let error):
                    repos[index].error = error.localizedDescription
                }
                rebuildPublishedContent()
            }
        }

        rebuildPublishedContent()
    }

    private func rebuildPublishedContent() {
        wallpapers = repos.flatMap { $0.data?.items ?? [] }
        let errors = repos.compactMap { $0.error }
        loadError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    private func fetchRepo(source: WallpaperRepoSource, forceRefresh: Bool) async throws -> WallpaperRepoData {
        guard let url = URL(string: source.url) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        if forceRefresh { request.cachePolicy = .reloadIgnoringLocalCacheData }

        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response)
        var baseURL = url.deletingLastPathComponent()

        struct RepoJSON: Decodable {
            let repo_name: String?
            let repo_author: String?
            let repo_icon: String?
            let base_url: String?
            let wallpapers: [WallpaperGalleryItem]
        }

        let name: String
        let author: String?
        let icon: String?
        let items: [WallpaperGalleryItem]
        if let decoded = try? JSONDecoder().decode([WallpaperGalleryItem].self, from: data) {
            name = defaultWallpaperRepoName(for: source) ?? url.deletingPathExtension().lastPathComponent
            author = nil
            icon = nil
            items = decoded
        } else {
            let decoded = try JSONDecoder().decode(RepoJSON.self, from: data)
            name = decoded.repo_name ?? defaultWallpaperRepoName(for: source) ?? url.deletingPathExtension().lastPathComponent
            author = decoded.repo_author
            icon = decoded.repo_icon
            items = decoded.wallpapers
            if let manifestBase = decoded.base_url,
               let resolvedBase = URL(string: manifestBase, relativeTo: url)?.absoluteURL {
                baseURL = resolvedBase
            }
        }

        let mapped = items.map { decoded in
            var wallpaper = decoded
            wallpaper.category = source.category
            wallpaper.sourceURL = source.url
            wallpaper.baseURL = baseURL
            return wallpaper
        }
        return WallpaperRepoData(name: name, author: author, icon: icon, items: mapped)
    }

    private func defaultWallpaperRepoName(for source: WallpaperRepoSource) -> String? {
        guard let index = defaultWallpaperRepos.firstIndex(of: source) else { return nil }
        switch index {
        case 0: return "Cowabunga"
        case 1: return "Apple"
        case 2: return "CaPlayground"
        default: return nil
        }
    }

    private func resolvedURL(_ path: String, baseURL: URL?) -> URL? {
        if let absoluteURL = URL(string: path), let scheme = absoluteURL.scheme?.lowercased() {
            guard scheme == "http" || scheme == "https" else { return nil }
            return absoluteURL
        }
        return baseURL?.appendingPathComponent(path)
    }

    private static func validate(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }

    private static func safeFilename(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let cleaned = String(name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "wallpaper" : trimmed
    }
}

private func loadWallpaperRepoSources() -> [WallpaperRepoSource] {
    let defaults = UserDefaults.standard
    if let data = defaults.data(forKey: wallpaperRepoKey),
       var sources = try? JSONDecoder().decode([WallpaperRepoSource].self, from: data) {
        if !defaults.bool(forKey: wallpaperCaPlaygroundMigrationKey) {
            if !sources.isEmpty,
               let caPlayground = defaultWallpaperRepos.last,
               !sources.contains(where: { $0.url == caPlayground.url }) {
                sources.append(caPlayground)
                saveWallpaperRepoSources(sources)
            }
            defaults.set(true, forKey: wallpaperCaPlaygroundMigrationKey)
        }
        return sources
    }
    defaults.set(true, forKey: wallpaperCaPlaygroundMigrationKey)
    return defaultWallpaperRepos
}

private func saveWallpaperRepoSources(_ sources: [WallpaperRepoSource]) {
    if let encoded = try? JSONEncoder().encode(sources) {
        UserDefaults.standard.set(encoded, forKey: wallpaperRepoKey)
    }
}
