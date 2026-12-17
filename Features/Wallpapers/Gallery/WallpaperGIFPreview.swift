import Combine
import CryptoKit
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers



struct CatalogThumbnailImage: View {
    let url: URL?
    let isPaused: Bool
    @StateObject private var model = CatalogThumbnailModel()

    init(url: URL?, isPaused: Bool = false) {
        self.url = url
        self.isPaused = isPaused
    }

    var body: some View {
        Group {
            if let animation = model.animation, animation.isAnimated, !isPaused {
                TimelineView(.animation) { context in
                    if let frame = animation.frame(at: context.date.timeIntervalSince(model.animationStart)) {
                        Image(uiImage: frame)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                    }
                }
            } else if let image = model.image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .onAppear { model.load(url, paused: isPaused) }
        .onDisappear { model.cancel() }
        .onChange(of: url) { _ in model.load(url, paused: isPaused) }
        .onChange(of: isPaused) { _ in model.load(url, paused: isPaused) }
    }
}

private final class CatalogThumbnailModel: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var animation: CatalogGIFAnimation?
    @Published private(set) var animationStart = Date.distantPast
    private var url: URL?
    private var isPaused = false
    private var task: Task<Void, Never>?

    func load(_ newURL: URL?, paused: Bool) {
        guard url != newURL || isPaused != paused else { return }
        let preserveImage = url == newURL
        task?.cancel()
        url = newURL
        isPaused = paused
        animation = nil
        animationStart = .distantPast
        if !preserveImage { image = nil }
        let existingImage = image
        guard let newURL else { return }

        task = Task(priority: .utility) {
            let loadedImage: UIImage?
            if let existingImage {
                loadedImage = existingImage
            } else {
                loadedImage = await CatalogThumbnailStore.shared.image(for: newURL)
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.url == newURL else { return }
                self.image = loadedImage
            }

            await Task.yield()
            guard !paused, newURL.pathExtension.lowercased() == "gif", !Task.isCancelled else { return }
            let downloaded = await CatalogAnimatedThumbnailStore.shared.animation(for: newURL)
            guard let downloaded, !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.url == newURL, !self.isPaused else { return }
                self.animationStart = Date()
                self.animation = downloaded
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        url = nil
        image = nil
        animation = nil
        animationStart = .distantPast
    }
}

private actor CatalogThumbnailStore {
    static let shared = CatalogThumbnailStore()

    private let memory = NSCache<NSURL, UIImage>()
    private let disk = CatalogThumbnailDisk()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    private init() {
        memory.countLimit = 80
        memory.totalCostLimit = 48 * 1024 * 1024
    }

    func image(for url: URL) async -> UIImage? {
        let key = url as NSURL
        if let cached = memory.object(forKey: key) { return cached }
        if let existing = inFlight[url] { return await existing.value }

        let disk = self.disk
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            if let cached = disk.image(for: url) { return cached }

            await CatalogThumbnailDownloadLimiter.shared.acquire()
            let downloaded = await Self.downloadThumbnail(for: url, disk: disk)
            await CatalogThumbnailDownloadLimiter.shared.release()
            return downloaded
        }
        inFlight[url] = task

        let image = await task.value
        inFlight[url] = nil
        if let image {
            let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
            memory.setObject(image, forKey: key, cost: cost)
        }
        return image
    }

    private static func downloadThumbnail(for url: URL, disk: CatalogThumbnailDisk) async -> UIImage? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .useProtocolCachePolicy

        do {
            let (temporaryURL, response) = try await URLSession.shared.download(for: request)
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode) else { return nil }
            return disk.downloadAndStoreThumbnail(from: temporaryURL, sourceURL: url)
        } catch {
            return nil
        }
    }
}


private actor CatalogThumbnailDownloadLimiter {
    static let shared = CatalogThumbnailDownloadLimiter()
    private let limit = 3
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if active < limit {
            active += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty {
            active = max(0, active - 1)
        } else {
            waiters.removeFirst().resume()
        }
    }
}



nonisolated private final class CatalogThumbnailDisk: @unchecked Sendable {
    private let directory: URL
    private let lock = NSLock()
    private var writesSincePrune = 0
    private let maximumPixelSize = 640
    private let maximumBytes = 64 * 1024 * 1024
    private let prunedBytes = 48 * 1024 * 1024

    fileprivate init() {
        var directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        directory.appendPathComponent("CatalogPreviewArchive", isDirectory: true)
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
    }

    func image(for sourceURL: URL) -> UIImage? {
        Self.decodeThumbnail(at: fileURL(for: sourceURL), maximumPixelSize: maximumPixelSize)
    }

    func downloadAndStoreThumbnail(from temporaryURL: URL, sourceURL: URL) -> UIImage? {
        guard let image = Self.decodeThumbnail(at: temporaryURL, maximumPixelSize: maximumPixelSize),
              let cgImage = image.cgImage else { return nil }

        lock.lock()
        defer { lock.unlock() }

        let destination = fileURL(for: sourceURL)
        let encoded = Self.encode(cgImage, to: destination)
        if encoded {
            writesSincePrune += 1
            if writesSincePrune >= 20 {
                writesSincePrune = 0
                pruneIfNeeded()
            }
        }
        return image
    }

    private func fileURL(for sourceURL: URL) -> URL {
        let digest = SHA256.hash(data: Data(sourceURL.absoluteString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name).appendingPathExtension("thumbnail")
    }

    private static func decodeThumbnail(at url: URL, maximumPixelSize: Int) -> UIImage? {
        guard FileManager.default.fileExists(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }

        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image)
    }

    private static func encode(_ image: CGImage, to destination: URL) -> Bool {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }

        let options = [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary
        for type in [UTType.heic.identifier, UTType.jpeg.identifier] {
            guard let output = CGImageDestinationCreateWithURL(temporary as CFURL, type as CFString, 1, nil) else {
                continue
            }
            CGImageDestinationAddImage(output, image, options)
            guard CGImageDestinationFinalize(output) else { continue }

            do {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporary, to: destination)
                return true
            } catch {
                return false
            }
        }
        return false
    }

    private func pruneIfNeeded() {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return }

        let entries = files.compactMap { url -> (url: URL, date: Date, size: Int)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > maximumBytes else { return }

        for entry in entries.sorted(by: { $0.date < $1.date }) {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
            if total <= prunedBytes { break }
        }
    }
}





private actor CatalogAnimatedThumbnailStore {
    static let shared = CatalogAnimatedThumbnailStore()

    private let memory = NSCache<NSURL, CatalogGIFAnimation>()

    private init() {
        memory.countLimit = 24
        memory.totalCostLimit = 32 * 1024 * 1024
    }

    func animation(for url: URL) async -> CatalogGIFAnimation? {
        let key = url as NSURL
        if let cached = memory.object(forKey: key) { return cached }

        let acquired = await CatalogGIFLoadLimiter.shared.acquire()
        guard acquired else { return nil }
        if let cached = memory.object(forKey: key) {
            await CatalogGIFLoadLimiter.shared.release()
            return cached
        }

        let animation: CatalogGIFAnimation?
        if Task.isCancelled {
            animation = nil
        } else {
            animation = await Self.downloadAndDecode(url)
        }
        await CatalogGIFLoadLimiter.shared.release()

        if let animation {
            memory.setObject(animation, forKey: key, cost: animation.cost)
        }
        return animation
    }

    private static func downloadAndDecode(_ url: URL) async -> CatalogGIFAnimation? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .useProtocolCachePolicy

        do {
            let (temporaryURL, response) = try await URLSession.shared.download(for: request)
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode) else { return nil }
            try Task.checkCancellation()
            return await CatalogGIFDecoder.decode(at: temporaryURL)
        } catch {
            return nil
        }
    }
}


private actor CatalogGIFLoadLimiter {
    static let shared = CatalogGIFLoadLimiter()
    private let limit = 1
    private var active = 0
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    func acquire() async -> Bool {
        if active < limit {
            active += 1
            return true
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiters.append((waiterID, continuation))
                }
            }
        }, onCancel: {
            Task { await CatalogGIFLoadLimiter.shared.cancel(waiterID: waiterID) }
        })
    }

    func release() {
        active = max(0, active - 1)
        while active < limit, !waiters.isEmpty {
            let waiter = waiters.removeFirst()
            active += 1
            waiter.continuation.resume(returning: true)
        }
    }

    private func cancel(waiterID: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == waiterID }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: false)
    }
}



private final class CatalogGIFAnimation: NSObject {
    let images: [UIImage]
    let delays: [TimeInterval]
    let duration: TimeInterval
    let cost: Int
    private let endpoints: [TimeInterval]

    init(images: [UIImage], delays: [TimeInterval]) {
        self.images = images
        self.delays = delays

        var total = 0.0
        var endpoints: [TimeInterval] = []
        endpoints.reserveCapacity(delays.count)
        for delay in delays {
            total += delay
            endpoints.append(total)
        }
        self.duration = total
        self.endpoints = endpoints
        self.cost = images.reduce(0) { result, frame in
            guard let image = frame.cgImage else { return result }
            return result + image.bytesPerRow * image.height
        }
    }

    var isAnimated: Bool { images.count > 1 }

    func frame(at elapsed: TimeInterval) -> UIImage? {
        guard let first = images.first else { return nil }
        guard isAnimated, duration > 0 else { return first }
        var position = elapsed.truncatingRemainder(dividingBy: duration)
        if position < 0 { position += duration }

        var lower = 0
        var upper = images.count - 1
        while lower < upper {
            let middle = (lower + upper) / 2
            if position < endpoints[middle] {
                upper = middle
            } else {
                lower = middle + 1
            }
        }
        return images[lower]
    }
}


private enum CatalogGIFDecoder {
    private static let maximumPixelSize = 260

    static func decode(at url: URL) async -> CatalogGIFAnimation? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }

        let durations = (0..<count).map { frameDuration(source: source, index: $0) }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary

        var frames: [UIImage] = []
        var delays: [TimeInterval] = []
        frames.reserveCapacity(count)
        delays.reserveCapacity(count)

        for index in 0..<count {
            if Task.isCancelled { return nil }
            autoreleasepool {
                guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { return }
                frames.append(UIImage(cgImage: frame))
                delays.append(durations[index])
            }
            if index % 4 == 3 {
                await Task.yield()
            }
        }

        guard !frames.isEmpty, frames.count == delays.count else { return nil }
        return CatalogGIFAnimation(images: frames, delays: delays)
    }

    private static func frameDuration(source: CGImageSource, index: Int) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
              let gif = properties[kCGImagePropertyGIFDictionary as String] as? [String: Any] else {
            return 0.1
        }
        let unclamped = (gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? NSNumber)?.doubleValue
        let clamped = (gif[kCGImagePropertyGIFDelayTime as String] as? NSNumber)?.doubleValue
        return max(unclamped ?? clamped ?? 0.1, 0.02)
    }
}



enum CatalogThumbnailPrefetch {
    static func prefetch(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task.detached(priority: .utility) {
            for url in urls {
                _ = await CatalogThumbnailStore.shared.image(for: url)
            }
        }
    }
}
