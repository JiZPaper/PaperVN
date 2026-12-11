import Foundation
import ImageIO
import SwiftUI
import UIKit

private typealias PaperVNCachedImage = UIImage

private enum 图片加载错误: Error {
    case invalidResponse
    case httpStatus(Int)
    case invalidImageData

    var shouldRetry: Bool {
        switch self {
        case .invalidResponse, .invalidImageData:
            return true
        case .httpStatus(let statusCode):
            return statusCode == 408 || statusCode == 429
                || (500...599).contains(statusCode)
        }
    }

    var isRateLimited: Bool {
        if case .httpStatus(429) = self { return true }
        return false
    }
}

private actor 图片数据请求协调器 {
    static let shared = 图片数据请求协调器()

    private struct Key: Hashable {
        let url: URL
        let bypassingCache: Bool
    }

    private struct InFlightEntry {
        let task: Task<已下载图片, Error>
        var waiters: Int
    }

    private var entries: [Key: InFlightEntry] = [:]

    func data(
        from url: URL,
        bypassingCache: Bool
    ) async throws -> 已下载图片 {
        let key = Key(url: url, bypassingCache: bypassingCache)
        let task: Task<已下载图片, Error>
        if var existing = entries[key] {
            existing.waiters += 1
            entries[key] = existing
            task = existing.task
        } else {
            let newTask = Task {
                try await Self.fetchData(
                    from: url,
                    bypassingCache: bypassingCache
                )
            }
            entries[key] = InFlightEntry(task: newTask, waiters: 1)
            task = newTask
        }

        return try await withTaskCancellationHandler {
            do {
                let result = try await task.value
                releaseWaiter(for: key, task: task)
                return result
            } catch {
                releaseWaiter(for: key, task: task)
                throw error
            }
        } onCancel: {
            Task {
                await self.cancelWaiter(for: key, task: task)
            }
        }
    }

    private func releaseWaiter(for key: Key, task: Task<已下载图片, Error>) {
        guard var entry = entries[key], entry.task == task else { return }
        entry.waiters -= 1
        if entry.waiters <= 0 {
            entries[key] = nil
        } else {
            entries[key] = entry
        }
    }

    private func cancelWaiter(for key: Key, task: Task<已下载图片, Error>) {
        guard var entry = entries[key], entry.task == task else { return }
        entry.waiters -= 1
        if entry.waiters <= 0 {
            entry.task.cancel()
            entries[key] = nil
        } else {
            entries[key] = entry
        }
    }

    /// 封面地址带着备用地址时（见 `作品封面.请求地址`）读不到就换备用的。返回原图，超分辨率由详情页的封面自己做。
    private static func fetchData(
        from url: URL,
        bypassingCache: Bool
    ) async throws -> 已下载图片 {
        let candidates = 作品封面.请求地址(url)
        for (index, candidate) in candidates.enumerated() {
            do {
                let data = try await fetchOriginalData(from: candidate, bypassingCache: bypassingCache)
                return 已下载图片(data: data, source: candidate)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError where error.code == .cancelled {
                throw error
            } catch let error as 图片加载错误 where error.isRateLimited {
                // 遇到 429 限流时不再立刻请求备用尺寸（cover/medium），避免翻倍撞上限流
                throw error
            } catch {
                guard index < candidates.count - 1 else { throw error }
            }
        }
        throw 图片加载错误.invalidResponse
    }

    private static func fetchOriginalData(
        from url: URL,
        bypassingCache: Bool
    ) async throws -> Data {
        var request = URLRequest(
            url: url,
            cachePolicy: bypassingCache
                ? .reloadIgnoringLocalCacheData
                : .useProtocolCachePolicy,
            timeoutInterval: 30
        )
        if bypassingCache {
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }

        let (data, httpResponse) = try await PaperVNConnect网络设置.发送图片请求(
            request,
            session: .shared
        )
        guard (200...299).contains(httpResponse.statusCode) else {
            throw 图片加载错误.httpStatus(httpResponse.statusCode)
        }
        guard !data.isEmpty else {
            throw 图片加载错误.invalidImageData
        }
        return data
    }
}

/// 下载到的原图和实际读到它的地址（可能是备用地址）。
private struct 已下载图片: Sendable {
    let data: Data
    let source: URL
}

private struct 已加载图片资源 {
    let source: URL
    let image: PaperVNCachedImage
    let data: Data
}

/// 后台解码与缩略图降采样（严格脱离 @MainActor 执行，避免原图解码阻塞主线程）。
nonisolated private enum 图片后台解码 {
    static func decode(
        data: Data,
        maxPixelSize: CGFloat?
    ) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            decodeSync(data: data, maxPixelSize: maxPixelSize)
        }.value
    }

    static func decodeSync(
        data: Data,
        maxPixelSize: CGFloat?
    ) -> UIImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return UIImage(data: data)
        }

        if let maxPixelSize, maxPixelSize > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelSize.rounded(.up))
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return UIImage(cgImage: cgImage)
            }
        }

        // 全分辨率解码并立即光栅化（避免首次上屏在主线程触发懒解码）
        let fullOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let cgImage = CGImageSourceCreateImageAtIndex(source, 0, fullOptions as CFDictionary) {
            let orientation = imageOrientation(from: source)
            return UIImage(cgImage: cgImage, scale: 1, orientation: orientation)
        }
        return UIImage(data: data)
    }

    private static func imageOrientation(from source: CGImageSource) -> UIImage.Orientation {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let raw = props[kCGImagePropertyOrientation] as? UInt32,
              let cgOrientation = CGImagePropertyOrientation(rawValue: raw) else {
            return .up
        }
        switch cgOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        }
    }
}

struct CachedAsyncImage: View {
    private static let decodedImageCache: NSCache<NSString, PaperVNCachedImage> = {
        let cache = NSCache<NSString, PaperVNCachedImage>()
        cache.countLimit = 280
        // 解码后的原图按像素占内存，配合缩略图降采样后内存占用大幅下降
        cache.totalCostLimit = 220 * 1024 * 1024
        return cache
    }()

    /// 记录最近一次为沉浸详情页封面展示的平台图（包含 MAL 超分辨率模糊预览与最终超分图）。
    private static let heroPlatformImageCache: NSCache<NSString, PaperVNCachedImage> = {
        let cache = NSCache<NSString, PaperVNCachedImage>()
        cache.countLimit = 32
        cache.totalCostLimit = 128 * 1024 * 1024
        return cache
    }()

    let url: URL?
    var contentMode: ContentMode = .fill
    var preservesOriginalAspectRatio = false
    var maximumRetryAttempts: Int? = nil
    var onImageLoaded: ((URL, Image, CGSize) -> Void)? = nil
    var onImageReady: ((URL) -> Void)? = nil
    var onImageLoadFailed: ((URL) -> Void)? = nil
    /// 详情页铺满顶部的封面：只有 MAL 的封面时做超分辨率，处理完之前先给高斯模糊的原图（见 `封面超分辨率`）。
    var superResolution = false
    /// 列表行/卡片/头像等小尺寸容器可指定最大像素边长做降采样解码；nil 表示全分辨率解码（用于封面与大图预览）。
    var targetMaxPixelSize: CGFloat? = nil

    @State private var loadedImage: Image?
    @State private var loadedURL: URL?

    init(
        url: URL?,
        contentMode: ContentMode = .fill,
        preservesOriginalAspectRatio: Bool = false,
        maximumRetryAttempts: Int? = nil,
        onImageLoaded: ((URL, Image, CGSize) -> Void)? = nil,
        onImageReady: ((URL) -> Void)? = nil,
        onImageLoadFailed: ((URL) -> Void)? = nil,
        superResolution: Bool = false,
        targetMaxPixelSize: CGFloat? = nil
    ) {
        self.url = url
        self.contentMode = contentMode
        self.preservesOriginalAspectRatio = preservesOriginalAspectRatio
        self.maximumRetryAttempts = maximumRetryAttempts
        self.onImageLoaded = onImageLoaded
        self.onImageReady = onImageReady
        self.onImageLoadFailed = onImageLoadFailed
        self.superResolution = superResolution
        self.targetMaxPixelSize = targetMaxPixelSize

        if let remoteURL = Self.validatedRemoteURL(url),
           let cached = Self.cachedDecodedImage(
               for: remoteURL,
               superResolution: superResolution,
               maxPixelSize: targetMaxPixelSize
           ) {
            _loadedImage = State(initialValue: Image(uiImage: cached))
            _loadedURL = State(initialValue: remoteURL)
        } else {
            _loadedImage = State(initialValue: nil)
            _loadedURL = State(initialValue: nil)
        }
    }

    private static func validatedRemoteURL(_ url: URL?) -> URL? {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    private var remoteURL: URL? {
        Self.validatedRemoteURL(url)
    }

    private static func pixelBucket(_ maxPixelSize: CGFloat?) -> Int {
        guard let maxPixelSize, maxPixelSize > 0 else { return 0 }
        return max(64, Int(((maxPixelSize / 64).rounded(.up)) * 64))
    }

    private static func cacheKeyString(
        for url: URL,
        superResolution: Bool,
        maxPixelSize: CGFloat?
    ) -> String {
        let base: String
        if superResolution, 作品封面.请求地址(url).contains(where: 作品封面.是MAL图片) {
            base = url.absoluteString + "|sr"
        } else {
            base = url.absoluteString
        }
        let bucket = pixelBucket(maxPixelSize)
        return bucket > 0 ? "\(base)|px\(bucket)" : base
    }

    static func cachedDecodedImage(
        for url: URL,
        superResolution: Bool = false,
        maxPixelSize: CGFloat? = nil
    ) -> UIImage? {
        let key = cacheKeyString(for: url, superResolution: superResolution, maxPixelSize: maxPixelSize)
        if let hit = decodedImageCache.object(forKey: key as NSString) {
            return hit
        }
        // 请求缩略图时若全分辨率原图已在内存缓存中，直接复用，避免二次解码
        if maxPixelSize != nil {
            let fullKey = cacheKeyString(for: url, superResolution: superResolution, maxPixelSize: nil)
            if let full = decodedImageCache.object(forKey: fullKey as NSString) {
                return full
            }
        }
        return nil
    }

    /// 供沉浸详情页预渲染底图与封面使用：返回当前 URL 最新展示的 UIImage 及唯一位图标识。
    static func cachedHeroPlatformImage(
        for url: URL,
        superResolution: Bool = true
    ) -> (image: UIImage, key: String)? {
        if let hero = heroPlatformImageCache.object(forKey: url.absoluteString as NSString) {
            return (hero, "\(url.absoluteString)#\(ObjectIdentifier(hero).hashValue)")
        }
        if let decoded = cachedDecodedImage(for: url, superResolution: superResolution, maxPixelSize: nil) {
            return (decoded, "\(url.absoluteString)#\(ObjectIdentifier(decoded).hashValue)")
        }
        if superResolution,
           let base = cachedDecodedImage(for: url, superResolution: false, maxPixelSize: nil) {
            return (base, "\(url.absoluteString)#\(ObjectIdentifier(base).hashValue)")
        }
        return nil
    }

    private static func rememberHeroPlatformImage(_ image: UIImage, for url: URL) {
        let cost = max(Int(image.size.width * image.scale) * Int(image.size.height * image.scale) * 4, 1)
        heroPlatformImageCache.setObject(image, forKey: url.absoluteString as NSString, cost: cost)
    }

    private var displayedImage: Image? {
        if let loadedImage, loadedURL == remoteURL {
            return loadedImage
        }
        if let remoteURL,
           let cached = Self.cachedDecodedImage(
               for: remoteURL,
               superResolution: superResolution,
               maxPixelSize: targetMaxPixelSize
           ) {
            return Image(uiImage: cached)
        }
        return nil
    }

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)

            if let image = displayedImage {
                image
                    .resizable()
                    .aspectRatio(
                        contentMode: preservesOriginalAspectRatio
                            ? .fit
                            : contentMode
                    )
                    .transition(.opacity)
            }
        }
        .task(id: remoteURL) {
            guard let remoteURL else {
                loadedImage = nil
                loadedURL = nil
                return
            }

            if let cachedImage = Self.cachedDecodedImage(
                for: remoteURL,
                superResolution: superResolution,
                maxPixelSize: targetMaxPixelSize
            ) {
                if onImageLoaded != nil {
                    Self.rememberHeroPlatformImage(cachedImage, for: remoteURL)
                }
                let image = swiftUIImage(from: cachedImage)
                if loadedURL != remoteURL || loadedImage == nil {
                    loadedImage = image
                    loadedURL = remoteURL
                }
                await prepareImmersiveTextSamplesIfNeeded(for: remoteURL)
                guard !Task.isCancelled, remoteURL == self.remoteURL else {
                    return
                }
                onImageReady?(remoteURL)
                onImageLoaded?(remoteURL, image, cachedImage.size)
                return
            }

            if loadedURL != remoteURL {
                loadedImage = nil
                loadedURL = nil
            }
            await loadImageWithRetry(from: remoteURL)
        }
        .animation(.easeInOut(duration: 0.2), value: loadedURL)
    }

    private func loadImageWithRetry(from url: URL) async {
        var failedAttempts = 0
        var lastWasRateLimited = false

        while !Task.isCancelled {
            do {
                let resource = try await fetchImage(
                    from: url,
                    bypassingCache: failedAttempts > 0 && !lastWasRateLimited
                )
                guard !Task.isCancelled, remoteURL == url else { return }
                if superResolution, 作品封面.是MAL图片(resource.source) {
                    await showSuperResolvedImage(resource, for: url)
                    return
                }
                if onImageLoaded != nil {
                    Self.rememberHeroPlatformImage(resource.image, for: url)
                }
                let image = swiftUIImage(from: resource.image)
                loadedImage = image
                loadedURL = url
                await prepareImmersiveTextSamplesIfNeeded(
                    for: url,
                    data: resource.data
                )
                guard !Task.isCancelled, remoteURL == url else { return }
                onImageReady?(url)
                onImageLoaded?(url, image, resource.image.size)
                return
            } catch is CancellationError {
                return
            } catch let error as URLError where error.code == .cancelled {
                return
            } catch {
                guard !Task.isCancelled, remoteURL == url else { return }
                failedAttempts += 1
                let isRateLimited = (error as? 图片加载错误)?.isRateLimited == true
                lastWasRateLimited = isRateLimited
                if !isRateLimited {
                    removeCachedResponse(for: url)
                }

                if let imageError = error as? 图片加载错误,
                   !imageError.shouldRetry {
                    onImageLoadFailed?(url)
                    return
                }
                let maxAttempts = maximumRetryAttempts ?? 4
                if failedAttempts >= max(1, maxAttempts) {
                    onImageLoadFailed?(url)
                    return
                }

                if isRateLimited || failedAttempts > 1 {
                    let baseDelay: Double = isRateLimited
                        ? min(pow(2, Double(failedAttempts)) * 2, 30)
                        : min(pow(2, Double(failedAttempts - 1)), 12)
                    let delay = baseDelay + Double.random(in: 0...0.6)
                    do {
                        try await Task.sleep(for: .seconds(delay))
                    } catch {
                        return
                    }
                }
            }
        }
    }

    /// 只有 MAL 的封面：处理完之前显示高斯模糊的原图，处理完再换成清楚的图（同一个地址再回调一次）。
    private func showSuperResolvedImage(_ resource: 已加载图片资源, for url: URL) async {
        let needsWait = await Task.detached(priority: .userInitiated) {
            封面超分辨率.需要等待处理(resource.source)
        }.value
        guard !Task.isCancelled, remoteURL == url else { return }
        if needsWait, loadedImage == nil {
            let preview = await Task.detached(priority: .userInitiated) {
                封面超分辨率.模糊预览(resource.data)
            }.value
            guard !Task.isCancelled, remoteURL == url else { return }
            if let preview {
                let previewUI = UIImage(cgImage: preview)
                Self.rememberHeroPlatformImage(previewUI, for: url)
                let image = Image(uiImage: previewUI)
                loadedImage = image
                loadedURL = url
                onImageLoaded?(url, image, CGSize(width: preview.width, height: preview.height))
            }
        }
        let data = await 封面超分辨率.shared.处理(resource.data, 地址: resource.source)
        guard !Task.isCancelled, remoteURL == url else { return }
        var final = resource.image
        if data != resource.data,
           let decoded = await 图片后台解码.decode(data: data, maxPixelSize: nil) {
            guard !Task.isCancelled, remoteURL == url else { return }
            final = decoded
        }
        let srKey = Self.cacheKeyString(for: url, superResolution: true, maxPixelSize: nil)
        Self.decodedImageCache.setObject(
            final,
            forKey: srKey as NSString,
            cost: max(Int(final.size.width * final.scale) * Int(final.size.height * final.scale) * 4, 1)
        )
        Self.rememberHeroPlatformImage(final, for: url)
        let image = swiftUIImage(from: final)
        loadedImage = image
        loadedURL = url
        await prepareImmersiveTextSamplesIfNeeded(for: url, data: data)
        guard !Task.isCancelled, remoteURL == url else { return }
        onImageReady?(url)
        onImageLoaded?(url, image, final.size)
    }

    private func fetchImage(
        from url: URL,
        bypassingCache: Bool
    ) async throws -> 已加载图片资源 {
        let downloaded = try await 图片数据请求协调器.shared.data(
            from: url,
            bypassingCache: bypassingCache
        )
        let data = downloaded.data

        let key = Self.cacheKeyString(
            for: url,
            superResolution: false,
            maxPixelSize: targetMaxPixelSize
        )
        if let cachedImage = Self.decodedImageCache.object(forKey: key as NSString) {
            return 已加载图片资源(source: downloaded.source, image: cachedImage, data: data)
        }

        let maxPixels = Self.pixelBucket(targetMaxPixelSize)
        guard let decodedImage = await 图片后台解码.decode(
            data: data,
            maxPixelSize: maxPixels > 0 ? CGFloat(maxPixels) : nil
        ) else {
            throw 图片加载错误.invalidImageData
        }
        try Task.checkCancellation()
        Self.decodedImageCache.setObject(
            decodedImage,
            forKey: key as NSString,
            cost: max(Int(decodedImage.size.width * decodedImage.scale)
                * Int(decodedImage.size.height * decodedImage.scale) * 4, 1)
        )
        return 已加载图片资源(source: downloaded.source, image: decodedImage, data: data)
    }

    private func prepareImmersiveTextSamplesIfNeeded(
        for url: URL,
        data: Data? = nil
    ) async {
        guard onImageReady != nil else { return }

        if let data {
            await 沉浸封面文字分析缓存.shared.prepare(data: data, for: url)
            return
        }
        guard !沉浸封面文字分析缓存.shared.containsMap(for: url) else {
            return
        }
        guard let data = try? await 图片数据请求协调器.shared.data(
            from: url,
            bypassingCache: false
        ).data else {
            return
        }
        await 沉浸封面文字分析缓存.shared.prepare(data: data, for: url)
    }

    private func removeCachedResponse(for url: URL) {
        for candidate in 作品封面.请求地址(url) {
            URLCache.shared.removeCachedResponse(for: URLRequest(url: candidate))
        }
    }

    private func swiftUIImage(from image: PaperVNCachedImage) -> Image {
        Image(uiImage: image)
    }
}
