import AppKit
import ImageIO
import SwiftUI

/// Mac 上的网络图片：解码好的图片放在内存缓存里，原始数据交给 URLCache（缓存策略.应用URLCache配置）。
/// 和 iOS 的 CachedAsyncImage 一样，严格在后台线程解码与按需降采样再交给界面，滚动时绝不在主线程解大图。
@MainActor
final class Mac图片缓存 {
    static let shared = Mac图片缓存()

    private let 解码缓存: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 300
        cache.totalCostLimit = 260 * 1024 * 1024
        return cache
    }()
    private var 进行中: [String: Task<NSImage?, Never>] = [:]

    private static func pixelBucket(_ maxPixelSize: CGFloat?) -> Int {
        guard let maxPixelSize, maxPixelSize > 0 else { return 0 }
        return max(64, Int(((maxPixelSize / 64).rounded(.up)) * 64))
    }

    private static func cacheKey(_ url: URL, maxPixelSize: CGFloat?) -> String {
        let bucket = pixelBucket(maxPixelSize)
        return bucket > 0 ? "\(url.absoluteString)|px\(bucket)" : url.absoluteString
    }

    private static func memoryCost(of image: NSImage) -> Int {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return max(1, cg.width * cg.height * 4)
        }
        let pixels = image.representations.first.map { $0.pixelsWide * $0.pixelsHigh } ?? 0
        if pixels > 0 { return max(1, pixels * 4) }
        return max(1, Int(image.size.width * image.size.height) * 4)
    }

    func 已缓存(_ url: URL, 最大像素边长: CGFloat? = nil) -> NSImage? {
        let key = Self.cacheKey(url, maxPixelSize: 最大像素边长)
        if let hit = 解码缓存.object(forKey: key as NSString) {
            return hit
        }
        if 最大像素边长 != nil,
           let full = 解码缓存.object(forKey: url.absoluteString as NSString) {
            return full
        }
        return nil
    }

    func 记下(_ image: NSImage, for url: URL, 最大像素边长: CGFloat? = nil) {
        let key = Self.cacheKey(url, maxPixelSize: 最大像素边长)
        解码缓存.setObject(image, forKey: key as NSString, cost: Self.memoryCost(of: image))
    }

    func 图片(_ url: URL, 最大像素边长: CGFloat? = nil) async -> NSImage? {
        if let image = 已缓存(url, 最大像素边长: 最大像素边长) { return image }
        let key = Self.cacheKey(url, maxPixelSize: 最大像素边长)
        if let task = 进行中[key] { return await task.value }
        let bucket = Self.pixelBucket(最大像素边长)
        let targetMax = bucket > 0 ? CGFloat(bucket) : nil
        // 使用 Task.detached 确保下载后的 ImageIO 解码严格脱离 @MainActor
        let task = Task.detached(priority: .userInitiated) { () -> NSImage? in
            await Self.下载(url, 最大像素边长: targetMax)
        }
        进行中[key] = task
        let image = await task.value
        进行中[key] = nil
        if let image {
            解码缓存.setObject(image, forKey: key as NSString, cost: Self.memoryCost(of: image))
        }
        return image
    }

    /// 封面带着备用地址时读不到就换备用的，见 `作品封面.下载`。列表里的图不做超分辨率。
    nonisolated private static func 下载(_ url: URL, 最大像素边长: CGFloat?) async -> NSImage? {
        var lastWasRateLimited = false
        for attempt in 0..<3 {
            do {
                let cachePolicy: URLRequest.CachePolicy = (attempt > 0 && !lastWasRateLimited)
                    ? .reloadIgnoringLocalCacheData
                    : .useProtocolCachePolicy
                let data = try await 作品封面.下载(url, cachePolicy: cachePolicy)
                return 解码(data, 最大像素边长: 最大像素边长)
            } catch is CancellationError {
                return nil
            } catch 作品封面.下载错误.状态码(429) {
                lastWasRateLimited = true
                try? await Task.sleep(for: .seconds(Double(attempt + 1) * 3))
            } catch 作品封面.下载错误.状态码(let code) where code < 500 {
                // 404 之类重试也没用
                return nil
            } catch {
                lastWasRateLimited = false
                try? await Task.sleep(for: .milliseconds(400 * (attempt + 1)))
            }
        }
        return nil
    }

    /// 用 ImageIO 一次解码（支持按容器尺寸降采样），避免在主线程懒解码整张原图。
    nonisolated private static func 解码(_ data: Data, 最大像素边长: CGFloat? = nil) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return NSImage(data: data)
        }
        if let 最大像素边长, 最大像素边长 > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(最大像素边长.rounded(.up))
            ]
            if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return NSImage(cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height))
            }
        }
        guard let image = CGImageSourceCreateImageAtIndex(
            source,
            0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        ) else {
            return NSImage(data: data)
        }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

/// 网络图片。没有地址或载入失败时显示占位色块。
struct Mac网络图片: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    var 占位图标: String? = "photo"
    var 最大像素边长: CGFloat? = nil

    @State private var image: NSImage?
    @State private var 已载入地址: URL?

    init(
        _ url: URL?,
        contentMode: ContentMode = .fill,
        占位图标: String? = "photo",
        最大像素边长: CGFloat? = nil
    ) {
        self.url = url
        self.contentMode = contentMode
        self.占位图标 = 占位图标
        self.最大像素边长 = 最大像素边长
        let cached = url.flatMap { url in
            MainActor.assumeIsolated { Mac图片缓存.shared.已缓存(url, 最大像素边长: 最大像素边长) }
        }
        _image = State(initialValue: cached)
        _已载入地址 = State(initialValue: cached == nil ? nil : url)
    }

    init(
        _ string: String?,
        contentMode: ContentMode = .fill,
        占位图标: String? = "photo",
        最大像素边长: CGFloat? = nil
    ) {
        self.init(string.flatMap(URL.init(string:)), contentMode: contentMode, 占位图标: 占位图标, 最大像素边长: 最大像素边长)
    }

    private var displayedImage: NSImage? {
        if let image, 已载入地址 == url { return image }
        if let url { return Mac图片缓存.shared.已缓存(url, 最大像素边长: 最大像素边长) }
        return nil
    }

    var body: some View {
        // 图片画在占位色块上面：尺寸只由外面决定，填满时不会把容器撑大
        Rectangle()
            .fill(.quaternary.opacity(0.6))
            .overlay {
                if let displayedImage {
                    Image(nsImage: displayedImage)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                } else if url == nil, let 占位图标 {
                    Image(systemName: 占位图标)
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .task(id: url) {
                guard let url, 已载入地址 != url || image == nil else { return }
                let loaded = await Mac图片缓存.shared.图片(url, 最大像素边长: 最大像素边长)
                guard !Task.isCancelled, url == self.url else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    image = loaded
                    已载入地址 = url
                }
            }
    }
}
