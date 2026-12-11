import CoreImage
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - 沉浸封面与全屏模糊底图预渲染

/// 详情页沉浸模糊底图与封面三层渐进模糊的后台预渲染与缓存。
/// 把原本每帧在主渲染树上实时运行的 96pt 全屏高斯模糊、16~42pt 三层封面模糊与离屏 drawingGroup
/// 改为后台一次性 GPU 预渲染为静态位图纹理，滚动与录屏时零实时模糊开销，视觉效果保持一致。
nonisolated enum 沉浸封面预渲染 {
    #if canImport(UIKit)
    typealias 平台图 = UIImage
    #elseif canImport(AppKit)
    typealias 平台图 = NSImage
    #endif

    /// 在编码空间做模糊（与 SwiftUI `.blur(radius:)` 及取样器一致），不缓存中间纹理。
    private static let encodedContext = CIContext(options: [
        .workingColorSpace: NSNull(),
        .outputColorSpace: NSNull(),
        .cacheIntermediates: false
    ])

    /// 非 RGB 源图（灰度、CMYK 等）回退到 sRGB 工作空间，避免 CIContext 输出异常。
    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let sRGBContext = CIContext(options: [
        .workingColorSpace: sRGBColorSpace,
        .outputColorSpace: sRGBColorSpace,
        .cacheIntermediates: false
    ])

    private final class 缓存箱: @unchecked Sendable {
        let backdropCache: NSCache<NSString, 平台图> = {
            let cache = NSCache<NSString, 平台图>()
            cache.countLimit = 48
            cache.totalCostLimit = 16 * 1024 * 1024
            return cache
        }()

        let heroCache: NSCache<NSString, 平台图> = {
            let cache = NSCache<NSString, 平台图>()
            cache.countLimit = 12
            cache.totalCostLimit = 64 * 1024 * 1024
            return cache
        }()

        let blurLayerCache: NSCache<NSString, 平台图> = {
            let cache = NSCache<NSString, 平台图>()
            cache.countLimit = 24
            cache.totalCostLimit = 24 * 1024 * 1024
            return cache
        }()
    }

    private static let caches = 缓存箱()

    private actor 渲染协调器 {
        static let shared = 渲染协调器()

        private var tasks: [String: Task<CGImage?, Never>] = [:]

        func run(key: String, work: @escaping @Sendable () -> CGImage?) async -> CGImage? {
            if let existing = tasks[key] {
                return await existing.value
            }
            guard !Task.isCancelled else { return nil }
            let task: Task<CGImage?, Never> = Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled else { return nil }
                return work()
            }
            tasks[key] = task
            let result = await task.value
            tasks[key] = nil
            return result
        }
    }

    static func swiftUIImage(_ image: 平台图) -> Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #elseif canImport(AppKit)
        Image(nsImage: image)
        #endif
    }

    static func cgImage(from image: 平台图) -> CGImage? {
        #if canImport(UIKit)
        image.cgImage
        #elseif canImport(AppKit)
        image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }

    static func platformImage(from cgImage: CGImage, scale: CGFloat = 1) -> 平台图 {
        #if canImport(UIKit)
        UIImage(cgImage: cgImage, scale: max(scale, 1), orientation: .up)
        #elseif canImport(AppKit)
        let s = max(scale, 1)
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: CGFloat(cgImage.width) / s, height: CGFloat(cgImage.height) / s)
        )
        #endif
    }

    private static func imageCost(_ cgImage: CGImage) -> Int {
        max(cgImage.width * cgImage.height * 4, 1)
    }

    private static func quantizedViewport(_ size: CGSize) -> (Int, Int) {
        let w = max(40, Int(((max(size.width, 1) / 40).rounded()) * 40))
        let h = max(40, Int(((max(size.height, 1) / 40).rounded()) * 40))
        return (w, h)
    }

    // MARK: 全屏模糊底图（96pt 模糊 + 1.55× 缩放 + 1.18 饱和度）

    static func backdropCacheKey(imageKey: String, viewportSize: CGSize) -> String {
        let (qw, qh) = quantizedViewport(viewportSize)
        return "bd|\(imageKey)|\(qw)x\(qh)"
    }

    static func cachedBackdrop(imageKey: String, viewportSize: CGSize) -> 平台图? {
        let key = backdropCacheKey(imageKey: imageKey, viewportSize: viewportSize)
        return caches.backdropCache.object(forKey: key as NSString)
    }

    static func renderBackdrop(
        source: CGImage,
        imageKey: String,
        viewportSize: CGSize
    ) async -> 平台图? {
        let key = backdropCacheKey(imageKey: imageKey, viewportSize: viewportSize)
        if let cached = caches.backdropCache.object(forKey: key as NSString) {
            return cached
        }
        let (qw, qh) = quantizedViewport(viewportSize)
        let targetSize = CGSize(width: qw, height: qh)
        guard let cg = await 渲染协调器.shared.run(key: key, work: {
            makeBackdropCGImage(source: source, viewportSize: targetSize)
        }) else {
            return nil
        }
        let result = platformImage(from: cg, scale: 1)
        caches.backdropCache.setObject(result, forKey: key as NSString, cost: imageCost(cg))
        return result
    }

    /// 按 `沉浸封面背景层参数` 渲染全屏模糊底图（与 SwiftUI `.scaleEffect(1.55).blur(radius: 96).saturation(1.18)` 等价）。
    static func makeBackdropCGImage(source: CGImage, viewportSize: CGSize) -> CGImage? {
        let vpW = max(viewportSize.width, 1)
        let vpH = max(viewportSize.height, 1)
        let srcW = CGFloat(source.width)
        let srcH = CGFloat(source.height)
        guard srcW > 0, srcH > 0 else { return nil }

        // 96pt 高斯模糊没有任何高频细节，在 ~240px 长边下渲染与全分辨率模糊视觉完全一致。
        let downscale = min(0.35, 240.0 / max(vpW, vpH))
        let cw = max(2, Int((vpW * downscale).rounded()))
        let ch = max(2, Int((vpH * downscale).rounded()))
        let canvasW = CGFloat(cw)
        let canvasH = CGFloat(ch)

        let sourceAspect = srcW / srcH
        let canvasAspect = canvasW / canvasH
        let fillW: CGFloat
        let fillH: CGFloat
        if sourceAspect > canvasAspect {
            fillH = canvasH
            fillW = canvasH * sourceAspect
        } else {
            fillW = canvasW
            fillH = canvasW / sourceAspect
        }

        let scale = 沉浸封面背景层参数.缩放
        let scaledW = fillW * scale
        let scaledH = fillH * scale
        let originX = (canvasW - scaledW) / 2
        let originY = (canvasH - scaledH) / 2

        let isRGB = source.colorSpace?.model == .rgb
        let context = isRGB ? encodedContext : sRGBContext
        let targetColorSpace = isRGB ? (source.colorSpace ?? sRGBColorSpace) : sRGBColorSpace

        let input = CIImage(cgImage: source)
            .transformed(
                by: CGAffineTransform(scaleX: scaledW / srcW, y: scaledH / srcH)
                    .concatenating(CGAffineTransform(translationX: originX, y: originY))
            )

        let sigma = Double(沉浸封面背景层参数.模糊半径)
            * 沉浸取样校准常量.模糊半径换算标准差
            * Double(downscale)
        let blurred = input.applyingFilter(
            "CIGaussianBlur",
            parameters: [kCIInputRadiusKey: sigma]
        )
        let saturated = blurred.applyingFilter(
            "CIColorControls",
            parameters: [kCIInputSaturationKey: 沉浸封面背景层参数.饱和度]
        )
        let outputRect = CGRect(x: 0, y: 0, width: canvasW, height: canvasH)
        return context.createCGImage(
            saturated,
            from: outputRect,
            format: .RGBA8,
            colorSpace: targetColorSpace
        )
    }

    // MARK: 收起态三层渐进模糊封面合成（展开进度 == 0）

    static func heroCacheKey(
        imageKey: String,
        width: CGFloat,
        height: CGFloat,
        aspectRatio: CGFloat?,
        regularWidth: Bool,
        gradient: 沉浸封面渐变方案,
        scale: CGFloat
    ) -> String {
        let w = Int(width.rounded())
        let h = Int(height.rounded())
        let ar = aspectRatio.map { Int(($0 * 1000).rounded()) } ?? -1
        let s = Int((scale * 10).rounded())
        let g = gradientSignature(gradient)
        return "hero|\(imageKey)|\(w)x\(h)|ar\(ar)|rw\(regularWidth ? 1 : 0)|s\(s)|\(g)"
    }

    static func cachedHero(
        imageKey: String,
        width: CGFloat,
        height: CGFloat,
        aspectRatio: CGFloat?,
        regularWidth: Bool,
        gradient: 沉浸封面渐变方案,
        scale: CGFloat
    ) -> 平台图? {
        let key = heroCacheKey(
            imageKey: imageKey,
            width: width,
            height: height,
            aspectRatio: aspectRatio,
            regularWidth: regularWidth,
            gradient: gradient,
            scale: scale
        )
        return caches.heroCache.object(forKey: key as NSString)
    }

    static func renderHero(
        source: CGImage,
        imageKey: String,
        width: CGFloat,
        height: CGFloat,
        aspectRatio: CGFloat?,
        regularWidth: Bool,
        gradient: 沉浸封面渐变方案,
        scale: CGFloat
    ) async -> 平台图? {
        let key = heroCacheKey(
            imageKey: imageKey,
            width: width,
            height: height,
            aspectRatio: aspectRatio,
            regularWidth: regularWidth,
            gradient: gradient,
            scale: scale
        )
        if let cached = caches.heroCache.object(forKey: key as NSString) {
            return cached
        }
        guard let cg = await 渲染协调器.shared.run(key: key, work: {
            makeCollapsedHeroCGImage(
                source: source,
                width: width,
                height: height,
                aspectRatio: aspectRatio,
                regularWidth: regularWidth,
                gradient: gradient,
                scale: scale
            )
        }) else {
            return nil
        }
        let effectiveScale = effectiveHeroScale(source: source, width: width, requestedScale: scale)
        let result = platformImage(from: cg, scale: effectiveScale)
        caches.heroCache.setObject(result, forKey: key as NSString, cost: imageCost(cg))
        return result
    }

    private static func effectiveHeroScale(
        source: CGImage,
        width: CGFloat,
        requestedScale: CGFloat
    ) -> CGFloat {
        let clampedRequested = max(min(requestedScale, 3), 1)
        guard width > 1 else { return clampedRequested }
        let nativeDensity = CGFloat(source.width) / width
        // 至少 2x 保证视网膜清晰度，原图更高清时最多用到设备原生 scale，不无意义放大像素
        return min(clampedRequested, max(2, min(clampedRequested, nativeDensity)))
    }

    /// 一次性将清晰 + 中度模糊 + 重度模糊 + 整体渐隐合成为单张静态 CGImage（展开进度为 0 时使用）。
    static func makeCollapsedHeroCGImage(
        source: CGImage,
        width: CGFloat,
        height: CGFloat,
        aspectRatio: CGFloat?,
        regularWidth: Bool,
        gradient: 沉浸封面渐变方案,
        scale: CGFloat
    ) -> CGImage? {
        guard width > 1, height > 1, source.width > 0, source.height > 0 else { return nil }
        let renderScale = effectiveHeroScale(source: source, width: width, requestedScale: scale)
        let pw = max(2, Int((width * renderScale).rounded()))
        let ph = max(2, Int((height * renderScale).rounded()))
        let boxW = CGFloat(pw)
        let boxH = CGFloat(ph)
        let heroRect = CGRect(x: 0, y: 0, width: boxW, height: boxH)

        let srcW = CGFloat(source.width)
        let srcH = CGFloat(source.height)
        let sourceAspect = aspectRatio ?? (srcW / srcH)
        let boxAspect = width / height
        let drawWPoints: CGFloat
        let drawHPoints: CGFloat
        if sourceAspect > boxAspect {
            drawHPoints = height
            drawWPoints = height * sourceAspect
        } else {
            drawWPoints = width
            drawHPoints = width / sourceAspect
        }
        let drawW = drawWPoints * renderScale
        let drawH = drawHPoints * renderScale
        let topOffsetPoints: CGFloat = regularWidth ? -60 : 0
        let originX = ((width - drawWPoints) / 2) * renderScale
        let originY = (height - drawHPoints - topOffsetPoints) * renderScale

        let isRGB = source.colorSpace?.model == .rgb
        let context = isRGB ? encodedContext : sRGBContext
        let targetColorSpace = isRGB ? (source.colorSpace ?? sRGBColorSpace) : sRGBColorSpace

        let aligned = CIImage(cgImage: source)
            .transformed(
                by: CGAffineTransform(scaleX: drawW / srcW, y: drawH / srcH)
                    .concatenating(CGAffineTransform(translationX: originX, y: originY))
            )
            .cropped(to: heroRect)

        // 中度模糊（0.5× 降采样模糊）
        let mediumDown: CGFloat = 0.5
        let mediumSigma = Double(gradient.mediumBlurRadius)
            * 沉浸取样校准常量.模糊半径换算标准差
            * Double(renderScale * mediumDown)
        let medium = aligned
            .transformed(by: CGAffineTransform(scaleX: mediumDown, y: mediumDown))
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: mediumSigma])
            .transformed(by: CGAffineTransform(scaleX: 1 / mediumDown, y: 1 / mediumDown))
            .cropped(to: heroRect)

        // 重度模糊（0.25× 降采样模糊）
        let heavyDown: CGFloat = 0.25
        let heavySigma = Double(gradient.heavyBlurRadius)
            * 沉浸取样校准常量.模糊半径换算标准差
            * Double(renderScale * heavyDown)
        let heavy = aligned
            .transformed(by: CGAffineTransform(scaleX: heavyDown, y: heavyDown))
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: heavySigma])
            .transformed(by: CGAffineTransform(scaleX: 1 / heavyDown, y: 1 / heavyDown))
            .cropped(to: heroRect)

        guard let sharpMask = makeVerticalAlphaMask(stops: gradient.sharp, width: pw, height: ph),
              let mediumMask = makeVerticalAlphaMask(stops: gradient.medium, width: pw, height: ph),
              let heavyMask = makeVerticalAlphaMask(stops: gradient.heavy, width: pw, height: ph),
              let fadeMask = makeVerticalAlphaMask(stops: gradient.fade, width: pw, height: ph) else {
            return nil
        }

        let sharpLayer = aligned.applyingFilter(
            "CISourceInCompositing",
            parameters: [kCIInputBackgroundImageKey: sharpMask]
        )
        let mediumLayer = medium.applyingFilter(
            "CISourceInCompositing",
            parameters: [kCIInputBackgroundImageKey: mediumMask]
        )
        let heavyLayer = heavy.applyingFilter(
            "CISourceInCompositing",
            parameters: [kCIInputBackgroundImageKey: heavyMask]
        )
        let combined = heavyLayer
            .composited(over: mediumLayer.composited(over: sharpLayer))
            .applyingFilter(
                "CISourceInCompositing",
                parameters: [kCIInputBackgroundImageKey: fadeMask]
            )
            .cropped(to: heroRect)

        return context.createCGImage(
            combined,
            from: heroRect,
            format: .RGBA8,
            colorSpace: targetColorSpace
        )
    }

    // MARK: 下拉展开动画用的预模糊独立图层（消除拖动时的实时高斯模糊）

    static func blurLayerCacheKey(
        imageKey: String,
        blurRadius: CGFloat,
        referenceWidth: CGFloat,
        referenceHeight: CGFloat
    ) -> String {
        let r = Int((blurRadius * 10).rounded())
        let rw = max(40, Int(((max(referenceWidth, 1) / 40).rounded()) * 40))
        let rh = max(40, Int(((max(referenceHeight, 1) / 40).rounded()) * 40))
        return "bl|\(imageKey)|r\(r)|\(rw)x\(rh)"
    }

    static func cachedBlurLayer(
        imageKey: String,
        blurRadius: CGFloat,
        referenceWidth: CGFloat,
        referenceHeight: CGFloat
    ) -> 平台图? {
        let key = blurLayerCacheKey(
            imageKey: imageKey,
            blurRadius: blurRadius,
            referenceWidth: referenceWidth,
            referenceHeight: referenceHeight
        )
        return caches.blurLayerCache.object(forKey: key as NSString)
    }

    static func renderBlurLayer(
        source: CGImage,
        imageKey: String,
        blurRadius: CGFloat,
        referenceWidth: CGFloat,
        referenceHeight: CGFloat
    ) async -> 平台图? {
        let key = blurLayerCacheKey(
            imageKey: imageKey,
            blurRadius: blurRadius,
            referenceWidth: referenceWidth,
            referenceHeight: referenceHeight
        )
        if let cached = caches.blurLayerCache.object(forKey: key as NSString) {
            return cached
        }
        guard let cg = await 渲染协调器.shared.run(key: key, work: {
            makeBlurLayerCGImage(
                source: source,
                blurRadius: blurRadius,
                referenceWidth: referenceWidth,
                referenceHeight: referenceHeight
            )
        }) else {
            return nil
        }
        let result = platformImage(from: cg, scale: 1)
        caches.blurLayerCache.setObject(result, forKey: key as NSString, cost: imageCost(cg))
        return result
    }

    private static func makeBlurLayerCGImage(
        source: CGImage,
        blurRadius: CGFloat,
        referenceWidth: CGFloat,
        referenceHeight: CGFloat
    ) -> CGImage? {
        let srcW = CGFloat(source.width)
        let srcH = CGFloat(source.height)
        guard srcW > 0, srcH > 0, referenceWidth > 1, referenceHeight > 1 else { return nil }

        // 模糊半径越大，需要保留的像素越少（中度 ~320px、重度 ~180px）
        let maxSide: CGFloat = blurRadius >= 28 ? 180 : 320
        let downscale = min(1, maxSide / max(srcW, srcH))
        let dw = max(2, Int((srcW * downscale).rounded()))
        let dh = max(2, Int((srcH * downscale).rounded()))
        let fillScale = max(referenceWidth / srcW, referenceHeight / srcH)
        let sigma = Double(blurRadius)
            * 沉浸取样校准常量.模糊半径换算标准差
            * Double(downscale)
            / max(Double(fillScale), 0.0001)

        let isRGB = source.colorSpace?.model == .rgb
        let context = isRGB ? encodedContext : sRGBContext
        let targetColorSpace = isRGB ? (source.colorSpace ?? sRGBColorSpace) : sRGBColorSpace

        let extent = CGRect(x: 0, y: 0, width: dw, height: dh)
        let downsampled = CIImage(cgImage: source)
            .transformed(by: CGAffineTransform(scaleX: CGFloat(dw) / srcW, y: CGFloat(dh) / srcH))
        let blurred = downsampled
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: sigma])
            .cropped(to: extent)

        return context.createCGImage(
            blurred,
            from: extent,
            format: .RGBA8,
            colorSpace: targetColorSpace
        )
    }

    private static func makeVerticalAlphaMask(
        stops: [沉浸封面遮罩节点],
        width: Int,
        height: Int
    ) -> CIImage? {
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: height * 4)
        for row in 0..<height {
            let location = (CGFloat(row) + 0.5) / CGFloat(height)
            let opacity = min(max(stops.不透明度(at: location), 0), 1)
            let alpha = UInt8((opacity * 255).rounded())
            let offset = row * 4
            bytes[offset] = alpha
            bytes[offset + 1] = alpha
            bytes[offset + 2] = alpha
            bytes[offset + 3] = alpha
        }
        let data = Data(bytes)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgMask = CGImage(
                  width: 1,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: 4,
                  space: sRGBColorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            return nil
        }
        return CIImage(cgImage: cgMask)
            .transformed(by: CGAffineTransform(scaleX: CGFloat(width), y: 1))
    }

    private static func gradientSignature(_ gradient: 沉浸封面渐变方案) -> String {
        func sig(_ nodes: [沉浸封面遮罩节点]) -> String {
            nodes.map { "\(Int(($0.location * 1000).rounded())):\(Int(($0.opacity * 1000).rounded()))" }
                .joined(separator: ",")
        }
        return "\(Int((gradient.mediumBlurRadius * 10).rounded()))-\(Int((gradient.heavyBlurRadius * 10).rounded()))-\(sig(gradient.sharp))|\(sig(gradient.fade))"
    }
}

/// 沉浸详情页（视觉小说、角色、发行版本、作品、AniList 人物）共用的封面绘制。
/// 各页面只负责封面区域的布局与图片载入状态，封面怎么画统一在这里。
enum 沉浸封面绘制 {
    /// 绘制封面所需的图片状态。
    struct 图片 {
        /// 当前封面；为 nil 时只画淡出中的旧封面，都没有时画占位色。
        var 当前: Image?
        /// 换封面时正在淡出的旧封面。
        var 淡出: Image?
        /// 当前封面的淡入进度。
        var 淡入进度: CGFloat
        /// 封面原图的宽高比；为 nil 时按视图大小填充。
        var 宽高比: CGFloat?
        var 减弱动态效果: Bool
        /// 常规宽度下封面收起时上移 60pt，展开后归位。
        var 常规宽度: Bool
        /// 后台预渲染用源图与唯一缓存键（传入后自动免去每帧实时高斯模糊与 drawingGroup）。
        var 当前源图: CGImage? = nil
        var 当前键: String? = nil
        var 淡出源图: CGImage? = nil
        var 淡出键: String? = nil
    }

    /// 下拉展开后封面完整显示的大小：宽度不超过可用宽度（扣掉两侧留白与侧栏），高度不超过收起时的封面高度。
    static func 展开尺寸(
        宽度 width: CGFloat,
        收起高度 collapsedHeight: CGFloat,
        宽高比: CGFloat?,
        常规宽度: Bool,
        侧栏宽度: CGFloat
    ) -> CGSize {
        let sourceAspectRatio = 宽高比 ?? (1 / 0.72)
        let horizontalInset: CGFloat = (常规宽度 ? 48 : 32) + 侧栏宽度
        let expandedWidth = max(
            min(width - horizontalInset, collapsedHeight * sourceAspectRatio),
            1
        )
        return CGSize(width: expandedWidth, height: max(expandedWidth / sourceAspectRatio, 1))
    }

    /// 封面延伸到信息区下方时：常规宽度按信息区的位置过渡，紧凑宽度按有没有侧栏选择。
    static func 渐变(
        延伸到信息区: Bool,
        常规宽度: Bool,
        常规过渡起点: CGFloat,
        有侧边栏: Bool
    ) -> 沉浸封面渐变方案 {
        if 延伸到信息区, 常规宽度 {
            return .常规(transitionStart: 常规过渡起点)
        }
        return 延伸到信息区 ? .紧凑延伸(有侧边栏: 有侧边栏) : .紧凑标准
    }

    /// 统一渲染入口：保持单一稳定视图树，仅在图片载入后一次性在后台预模糊中/重度模糊纹理。
    /// 正常滚动、顶部下拉、弹簧展开/收起全程不切换视图结构、不重跑后台模糊，也不做每帧实时高斯模糊。
    static func 渲染(
        _ 图片: 图片,
        宽度 width: CGFloat,
        高度 renderedHeight: CGFloat,
        最小画布高度 minimumRasterHeight: CGFloat,
        画布宽度 rasterWidth: CGFloat,
        最大高度 maximumRenderedHeight: CGFloat,
        渐变 gradient: 沉浸封面渐变方案,
        展开进度 revealProgress: CGFloat
    ) -> some View {
        沉浸封面预渲染视图(
            图片: 图片,
            宽度: width,
            高度: renderedHeight,
            画布宽度: rasterWidth,
            最大高度: maximumRenderedHeight,
            渐变: gradient,
            展开进度: revealProgress
        )
    }

    /// 在离屏画布上绘制封面，再裁到当前大小。
    static func 离屏绘制<Content: View>(
        宽度 width: CGFloat,
        高度 renderedHeight: CGFloat,
        最小画布高度 minimumRasterHeight: CGFloat,
        画布宽度 rasterWidth: CGFloat,
        最大高度 maximumRenderedHeight: CGFloat,
        @ViewBuilder 内容: () -> Content
    ) -> some View {
        let rasterBucket: CGFloat = 128
        let rasterHeight = (
            max(minimumRasterHeight, maximumRenderedHeight, renderedHeight)
                / rasterBucket
        ).rounded(.up) * rasterBucket
        let rasterWidth = max(rasterWidth, width).rounded(.up)

        return ZStack(alignment: .top) {
            内容()
                .frame(width: width, height: renderedHeight)
        }
        .frame(width: rasterWidth, height: rasterHeight, alignment: .top)
        .drawingGroup(opaque: false, colorMode: .nonLinear)
        .frame(width: width, height: renderedHeight, alignment: .top)
        .clipped()
    }

    /// 清晰、中度模糊、重度模糊三层封面按渐变叠加，再整体渐隐；展开进度为 1 时是完整的清晰封面。
    /// 始终维持同一套视图结构（不做 `if/else` 分支切换），确保 `withAnimation(.spring)` 在 0↔1 之间完整插值。
    static func 合成(
        _ 图片: 图片,
        渐变 gradient: 沉浸封面渐变方案,
        展开进度 revealProgress: CGFloat,
        中度模糊覆盖当前: Image? = nil,
        中度模糊覆盖淡出: Image? = nil,
        重度模糊覆盖当前: Image? = nil,
        重度模糊覆盖淡出: Image? = nil
    ) -> some View {
        let revealProgress = min(max(revealProgress, 0), 1)
        let hasPreBlurredMedium = (图片.当前 == nil || 中度模糊覆盖当前 != nil)
            && (图片.淡出 == nil || 中度模糊覆盖淡出 != nil)
        let hasPreBlurredHeavy = (图片.当前 == nil || 重度模糊覆盖当前 != nil)
            && (图片.淡出 == nil || 重度模糊覆盖淡出 != nil)

        return ZStack {
            图层(图片, 展开进度: revealProgress)
                .mask {
                    ZStack {
                        LinearGradient(
                            stops: gradient.sharp.gradientStops,
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        Color.white.opacity(revealProgress)
                    }
                }

            图层(
                图片,
                展开进度: revealProgress,
                当前覆盖: 中度模糊覆盖当前,
                淡出覆盖: 中度模糊覆盖淡出
            )
            .blur(radius: hasPreBlurredMedium ? 0 : gradient.mediumBlurRadius)
            .mask {
                LinearGradient(
                    stops: gradient.medium.gradientStops,
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .opacity(1 - revealProgress)

            图层(
                图片,
                展开进度: revealProgress,
                当前覆盖: 重度模糊覆盖当前,
                淡出覆盖: 重度模糊覆盖淡出
            )
            .blur(radius: hasPreBlurredHeavy ? 0 : gradient.heavyBlurRadius)
            .mask {
                LinearGradient(
                    stops: gradient.heavy.gradientStops,
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .opacity(1 - revealProgress)
        }
        .compositingGroup()
        .mask {
            ZStack {
                LinearGradient(
                    stops: gradient.fade.gradientStops,
                    startPoint: .top,
                    endPoint: .bottom
                )
                Color.white.opacity(revealProgress)
            }
        }
    }

    /// 一层封面：旧封面在下，新封面淡入叠在上面。
    @ViewBuilder
    private static func 图层(
        _ 图片: 图片,
        展开进度 revealProgress: CGFloat,
        当前覆盖: Image? = nil,
        淡出覆盖: Image? = nil
    ) -> some View {
        let current = 当前覆盖 ?? 图片.当前
        let outgoing = 淡出覆盖 ?? 图片.淡出
        if current != nil || outgoing != nil {
            ZStack {
                if let outgoing {
                    对齐(outgoing, 图片, 展开进度: revealProgress)
                }
                if let current {
                    对齐(current, 图片, 展开进度: revealProgress)
                        .opacity(图片.淡入进度)
                        .animation(
                            图片.减弱动态效果 ? nil : .easeInOut(duration: 0.3),
                            value: 图片.淡入进度
                        )
                }
            }
        } else {
            Color.secondary.opacity(0.12)
        }
    }

    private static func 对齐(
        _ image: Image,
        _ 图片: 图片,
        展开进度 revealProgress: CGFloat
    ) -> some View {
        GeometryReader { proxy in
            image
                .resizable()
                .aspectRatio(图片.宽高比, contentMode: .fill)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .offset(y: 图片.常规宽度 ? -60 * (1 - revealProgress) : 0)
        }
        .clipped()
    }
}

private struct 沉浸封面预渲染视图: View {
    let 图片: 沉浸封面绘制.图片
    let 宽度: CGFloat
    let 高度: CGFloat
    let 画布宽度: CGFloat
    let 最大高度: CGFloat
    let 渐变: 沉浸封面渐变方案
    let 展开进度: CGFloat

    @State private var currentMediumBlur: (key: String, image: Image)?
    @State private var currentHeavyBlur: (key: String, image: Image)?
    @State private var outgoingMediumBlur: (key: String, image: Image)?
    @State private var outgoingHeavyBlur: (key: String, image: Image)?

    private var referenceWidth: CGFloat { max(画布宽度, 1) }
    private var referenceHeight: CGFloat { max(最大高度, 1) }

    private func resolvedBlurLayer(
        imageKey: String?,
        blurRadius: CGFloat,
        state: (key: String, image: Image)?
    ) -> Image? {
        guard let imageKey, referenceWidth > 1, referenceHeight > 1 else { return nil }
        let cacheKey = 沉浸封面预渲染.blurLayerCacheKey(
            imageKey: imageKey,
            blurRadius: blurRadius,
            referenceWidth: referenceWidth,
            referenceHeight: referenceHeight
        )
        if state?.key == cacheKey { return state?.image }
        if let cached = 沉浸封面预渲染.cachedBlurLayer(
            imageKey: imageKey,
            blurRadius: blurRadius,
            referenceWidth: referenceWidth,
            referenceHeight: referenceHeight
        ) {
            return 沉浸封面预渲染.swiftUIImage(cached)
        }
        return nil
    }

    /// 仅依赖图片键、模糊半径与稳态画布尺寸（量化到 40pt 桶），
    /// 下拉、展开、收起、回弹全程保持不变，绝不触发重复的后台渲染任务。
    private var blurTaskID: String {
        let curMed = 图片.当前键.map {
            沉浸封面预渲染.blurLayerCacheKey(
                imageKey: $0,
                blurRadius: 渐变.mediumBlurRadius,
                referenceWidth: referenceWidth,
                referenceHeight: referenceHeight
            )
        } ?? ""
        let curHeavy = 图片.当前键.map {
            沉浸封面预渲染.blurLayerCacheKey(
                imageKey: $0,
                blurRadius: 渐变.heavyBlurRadius,
                referenceWidth: referenceWidth,
                referenceHeight: referenceHeight
            )
        } ?? ""
        let outMed = 图片.淡出键.map {
            沉浸封面预渲染.blurLayerCacheKey(
                imageKey: $0,
                blurRadius: 渐变.mediumBlurRadius,
                referenceWidth: referenceWidth,
                referenceHeight: referenceHeight
            )
        } ?? ""
        let outHeavy = 图片.淡出键.map {
            沉浸封面预渲染.blurLayerCacheKey(
                imageKey: $0,
                blurRadius: 渐变.heavyBlurRadius,
                referenceWidth: referenceWidth,
                referenceHeight: referenceHeight
            )
        } ?? ""
        return "\(curMed)|\(curHeavy)|\(outMed)|\(outHeavy)"
    }

    var body: some View {
        let mediumCur = resolvedBlurLayer(
            imageKey: 图片.当前键,
            blurRadius: 渐变.mediumBlurRadius,
            state: currentMediumBlur
        )
        let heavyCur = resolvedBlurLayer(
            imageKey: 图片.当前键,
            blurRadius: 渐变.heavyBlurRadius,
            state: currentHeavyBlur
        )
        let mediumOut = resolvedBlurLayer(
            imageKey: 图片.淡出键,
            blurRadius: 渐变.mediumBlurRadius,
            state: outgoingMediumBlur
        )
        let heavyOut = resolvedBlurLayer(
            imageKey: 图片.淡出键,
            blurRadius: 渐变.heavyBlurRadius,
            state: outgoingHeavyBlur
        )

        沉浸封面绘制.合成(
            图片,
            渐变: 渐变,
            展开进度: 展开进度,
            中度模糊覆盖当前: mediumCur,
            中度模糊覆盖淡出: mediumOut,
            重度模糊覆盖当前: heavyCur,
            重度模糊覆盖淡出: heavyOut
        )
        .frame(width: 宽度, height: 高度, alignment: .top)
        .clipped()
        .task(id: blurTaskID) {
            await preparePreBlurredLayers()
        }
    }

    private func preparePreBlurredLayers() async {
        let refW = referenceWidth
        let refH = referenceHeight
        guard refW > 1, refH > 1 else { return }

        if let src = 图片.当前源图, let imageKey = 图片.当前键 {
            let mediumKey = 沉浸封面预渲染.blurLayerCacheKey(
                imageKey: imageKey,
                blurRadius: 渐变.mediumBlurRadius,
                referenceWidth: refW,
                referenceHeight: refH
            )
            if currentMediumBlur?.key != mediumKey,
               let rendered = await 沉浸封面预渲染.renderBlurLayer(
                   source: src,
                   imageKey: imageKey,
                   blurRadius: 渐变.mediumBlurRadius,
                   referenceWidth: refW,
                   referenceHeight: refH
               ),
               !Task.isCancelled {
                currentMediumBlur = (mediumKey, 沉浸封面预渲染.swiftUIImage(rendered))
            }

            let heavyKey = 沉浸封面预渲染.blurLayerCacheKey(
                imageKey: imageKey,
                blurRadius: 渐变.heavyBlurRadius,
                referenceWidth: refW,
                referenceHeight: refH
            )
            if currentHeavyBlur?.key != heavyKey,
               let rendered = await 沉浸封面预渲染.renderBlurLayer(
                   source: src,
                   imageKey: imageKey,
                   blurRadius: 渐变.heavyBlurRadius,
                   referenceWidth: refW,
                   referenceHeight: refH
               ),
               !Task.isCancelled {
                currentHeavyBlur = (heavyKey, 沉浸封面预渲染.swiftUIImage(rendered))
            }
        }

        if let src = 图片.淡出源图, let imageKey = 图片.淡出键 {
            let mediumKey = 沉浸封面预渲染.blurLayerCacheKey(
                imageKey: imageKey,
                blurRadius: 渐变.mediumBlurRadius,
                referenceWidth: refW,
                referenceHeight: refH
            )
            if outgoingMediumBlur?.key != mediumKey,
               let rendered = await 沉浸封面预渲染.renderBlurLayer(
                   source: src,
                   imageKey: imageKey,
                   blurRadius: 渐变.mediumBlurRadius,
                   referenceWidth: refW,
                   referenceHeight: refH
               ),
               !Task.isCancelled {
                outgoingMediumBlur = (mediumKey, 沉浸封面预渲染.swiftUIImage(rendered))
            }

            let heavyKey = 沉浸封面预渲染.blurLayerCacheKey(
                imageKey: imageKey,
                blurRadius: 渐变.heavyBlurRadius,
                referenceWidth: refW,
                referenceHeight: refH
            )
            if outgoingHeavyBlur?.key != heavyKey,
               let rendered = await 沉浸封面预渲染.renderBlurLayer(
                   source: src,
                   imageKey: imageKey,
                   blurRadius: 渐变.heavyBlurRadius,
                   referenceWidth: refW,
                   referenceHeight: refH
               ),
               !Task.isCancelled {
                outgoingHeavyBlur = (heavyKey, 沉浸封面预渲染.swiftUIImage(rendered))
            }
        }
    }
}

/// 全屏模糊底图图层：优先使用后台 GPU 预渲染的 96pt 模糊+饱和度位图纹理（零实时模糊开销），
/// 无 CGImage 源图时平滑回退到实时模糊。
struct 沉浸预渲染模糊底图图层: View {
    let 当前图: Image?
    let 当前源图: CGImage?
    let 当前键: String?
    let 淡出图: Image?
    let 淡出源图: CGImage?
    let 淡出键: String?
    let 宽高比: CGFloat?
    let 淡入进度: CGFloat
    let 减弱动态效果: Bool
    let 视口尺寸: CGSize

    @State private var currentBackdrop: (key: String, image: Image)?
    @State private var outgoingBackdrop: (key: String, image: Image)?

    private var currentCacheKey: String? {
        guard let key = 当前键, 当前源图 != nil, 视口尺寸.width > 1, 视口尺寸.height > 1 else {
            return nil
        }
        return 沉浸封面预渲染.backdropCacheKey(imageKey: key, viewportSize: 视口尺寸)
    }

    private var outgoingCacheKey: String? {
        guard let key = 淡出键, 淡出源图 != nil, 视口尺寸.width > 1, 视口尺寸.height > 1 else {
            return nil
        }
        return 沉浸封面预渲染.backdropCacheKey(imageKey: key, viewportSize: 视口尺寸)
    }

    private var resolvedCurrent: Image? {
        guard let key = currentCacheKey, let imageKey = 当前键 else { return nil }
        if currentBackdrop?.key == key { return currentBackdrop?.image }
        if let cached = 沉浸封面预渲染.cachedBackdrop(imageKey: imageKey, viewportSize: 视口尺寸) {
            return 沉浸封面预渲染.swiftUIImage(cached)
        }
        return nil
    }

    private var resolvedOutgoing: Image? {
        guard let key = outgoingCacheKey, let imageKey = 淡出键 else { return nil }
        if outgoingBackdrop?.key == key { return outgoingBackdrop?.image }
        if let cached = 沉浸封面预渲染.cachedBackdrop(imageKey: imageKey, viewportSize: 视口尺寸) {
            return 沉浸封面预渲染.swiftUIImage(cached)
        }
        return nil
    }

    private var renderTaskID: String {
        "\(currentCacheKey ?? "")|\(outgoingCacheKey ?? "")"
    }

    var body: some View {
        Group {
            if 当前源图 != nil || 淡出源图 != nil {
                ZStack {
                    if let outgoing = resolvedOutgoing {
                        outgoing
                            .resizable()
                            .frame(width: 视口尺寸.width, height: 视口尺寸.height)
                    }
                    if let current = resolvedCurrent {
                        current
                            .resizable()
                            .frame(width: 视口尺寸.width, height: 视口尺寸.height)
                            .opacity(淡入进度)
                            .animation(
                                减弱动态效果 ? nil : .easeInOut(duration: 0.3),
                                value: 淡入进度
                            )
                            .transition(.opacity)
                    }
                }
                .opacity(沉浸封面背景层参数.不透明度)
                .animation(
                    减弱动态效果 ? nil : .easeInOut(duration: 0.22),
                    value: resolvedCurrent != nil
                )
            } else if 当前图 != nil || 淡出图 != nil {
                ZStack {
                    if let 淡出图 {
                        淡出图
                            .resizable()
                            .aspectRatio(宽高比, contentMode: .fill)
                    }
                    if let 当前图 {
                        当前图
                            .resizable()
                            .aspectRatio(宽高比, contentMode: .fill)
                            .opacity(淡入进度)
                            .animation(
                                减弱动态效果 ? nil : .easeInOut(duration: 0.3),
                                value: 淡入进度
                            )
                    }
                }
                .frame(width: 视口尺寸.width, height: 视口尺寸.height)
                .scaleEffect(沉浸封面背景层参数.缩放)
                .blur(radius: 沉浸封面背景层参数.模糊半径)
                .saturation(沉浸封面背景层参数.饱和度)
                .opacity(沉浸封面背景层参数.不透明度)
            } else {
                Color.secondary.opacity(0.12)
                    .opacity(沉浸封面背景层参数.不透明度)
            }
        }
        .task(id: renderTaskID) {
            await prepareBackdrops()
        }
    }

    private func prepareBackdrops() async {
        if let src = 当前源图, let imageKey = 当前键, let key = currentCacheKey,
           resolvedCurrent == nil {
            if let rendered = await 沉浸封面预渲染.renderBackdrop(
                source: src,
                imageKey: imageKey,
                viewportSize: 视口尺寸
            ), !Task.isCancelled {
                currentBackdrop = (key, 沉浸封面预渲染.swiftUIImage(rendered))
            }
        }
        if let src = 淡出源图, let imageKey = 淡出键, let key = outgoingCacheKey,
           resolvedOutgoing == nil {
            if let rendered = await 沉浸封面预渲染.renderBackdrop(
                source: src,
                imageKey: imageKey,
                viewportSize: 视口尺寸
            ), !Task.isCancelled {
                outgoingBackdrop = (key, 沉浸封面预渲染.swiftUIImage(rendered))
            }
        }
    }
}
