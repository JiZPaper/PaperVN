import AppKit
import Combine
import ImageIO
import SwiftUI

/// 沉浸详情的封面：图片（画封面与背景）和取样用的色彩图。色彩图与 iOS 共用（沉浸封面文字分析缓存）。
@MainActor
final class Mac沉浸封面: ObservableObject {
    @Published private(set) var 图片: Image?
    @Published private(set) var 源图: CGImage?
    @Published private(set) var 图片键: String?
    @Published private(set) var 宽高比: CGFloat?
    /// 色彩图已经准备好，可以取样文字颜色
    @Published private(set) var 可以取样 = false
    private(set) var url: URL?

    func 载入(_ url: URL?) async {
        guard url != self.url || 图片 == nil else { return }
        self.url = url
        guard let url else {
            图片 = nil
            源图 = nil
            图片键 = nil
            可以取样 = false
            return
        }
        可以取样 = 沉浸封面文字分析缓存.shared.containsMap(for: url)
        // 可能用到 MAL 封面时不先显示列表里的原图，免得先清楚、再模糊、再清楚
        let 可能是MAL = 作品封面.请求地址(url).contains(where: 作品封面.是MAL图片)
        if let image = Mac图片缓存.shared.已缓存(Self.清楚版本键(url)) ?? (可能是MAL ? nil : Mac图片缓存.shared.已缓存(url)) {
            显示(image, url: url)
        }
        guard let (data, source) = try? await 作品封面.下载原图(url), url == self.url else { return }
        var final = data
        if 作品封面.是MAL图片(source) {
            // 只有 MAL 的封面：超分辨率处理完之前先显示高斯模糊的原图，处理完再换成清楚的图
            let needsWait = await Task.detached(priority: .userInitiated) {
                封面超分辨率.需要等待处理(source)
            }.value
            guard url == self.url else { return }
            if needsWait, 图片 == nil {
                let preview = await Task.detached(priority: .userInitiated) {
                    封面超分辨率.模糊预览(data)
                }.value
                guard url == self.url else { return }
                if let preview {
                    显示(NSImage(cgImage: preview, size: NSSize(width: preview.width, height: preview.height)), url: url)
                }
            }
            final = await 封面超分辨率.shared.处理(data, 地址: source)
            guard url == self.url else { return }
            if let image = await Task.detached(priority: .userInitiated, operation: { Self.解码(final) }).value,
               url == self.url {
                Mac图片缓存.shared.记下(image, for: Self.清楚版本键(url))
                显示(image, url: url)
            }
        } else if let image = await Mac图片缓存.shared.图片(url), url == self.url {
            显示(image, url: url)
        }
        guard !可以取样, url == self.url else { return }
        await 沉浸封面文字分析缓存.shared.prepare(data: final, for: url)
        if url == self.url { 可以取样 = 沉浸封面文字分析缓存.shared.containsMap(for: url) }
    }

    private func 显示(_ image: NSImage, url: URL) {
        let cg = 沉浸封面预渲染.cgImage(from: image)
        let key = "\(url.absoluteString)#\(ObjectIdentifier(image).hashValue)"
        withAnimation(.easeInOut(duration: 0.3)) {
            图片 = Image(nsImage: image)
            源图 = cg
            图片键 = key
        }
        if image.size.width > 0, image.size.height > 0 {
            宽高比 = image.size.width / image.size.height
        }
    }

    /// 超分辨率之后的图片在解码缓存里的键（和列表里的原图分开）。
    private static func 清楚版本键(_ url: URL) -> URL {
        URL(string: url.absoluteString + (url.fragment == nil ? "#" : "&") + "papervn-sr") ?? url
    }

    nonisolated private static func 解码(_ data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

/// 整页的模糊封面底图，参数与 iOS 相同（沉浸封面背景层参数），铺到工具栏下面。
struct Mac沉浸背景: View {
    let 图片: Image?
    var 源图: CGImage? = nil
    var 图片键: String? = nil

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                if 图片 != nil || 源图 != nil {
                    沉浸预渲染模糊底图图层(
                        当前图: 图片,
                        当前源图: 源图,
                        当前键: 图片键,
                        淡出图: nil,
                        淡出源图: nil,
                        淡出键: nil,
                        宽高比: nil,
                        淡入进度: 1,
                        减弱动态效果: false,
                        视口尺寸: proxy.size
                    )
                    .transition(.opacity)
                }
                Color(nsColor: .windowBackgroundColor)
                    .opacity(沉浸封面背景层参数.系统背景覆盖不透明度)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// 沉浸详情的排版常数（照 iPad 常规宽度）。
enum Mac沉浸布局 {
    static let 封面高度: CGFloat = 420
    static let 渐隐延伸: CGFloat = 72
    /// 主要信息卡片压在封面底部的高度
    static let 重叠: CGFloat = 154
    static let 页面边距: CGFloat = 28
    static let 卡片圆角: CGFloat = 26

    /// 封面图层延伸到信息区下方的长度
    static func 信息区延伸(有简介: Bool, 有标签: Bool) -> CGFloat {
        guard 有简介 || 有标签 else { return 0 }
        return 有标签 ? 284 : 120
    }
}

/// 取样区域上报：相对封面图层（坐标空间“Mac沉浸封面”）的位置。
struct Mac沉浸取样框Key: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    func Mac沉浸取样框(_ key: String) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: Mac沉浸取样框Key.self,
                    value: [key: proxy.frame(in: .named("Mac沉浸封面"))]
                )
            }
        }
    }

    /// 按取样结果上色的文字（颜色变化时渐变）
    func Mac沉浸文字(_ color: Color, _ style: 沉浸详情文字样式) -> some View {
        foregroundStyle(color)
            .shadow(color: style.contrastShadowColor, radius: style.contrastShadowRadius, y: style.contrastShadowYOffset)
            .animation(.easeInOut(duration: 0.28), value: style.colorAnimationKey)
    }

    /// 文字下面的玻璃。“透明”外观加取样得到的补偿色调，“减少使用”换成材质；
    /// 圣诞主题期间自动调整详情页液态玻璃色调。
    func Mac沉浸玻璃背景<S: Shape>(
        _ appearance: 沉浸详情外观,
        sample: 沉浸玻璃文字取样结果? = nil,
        fallbackTint: Color? = nil,
        提亮材质: Bool = false,
        in shape: S
    ) -> some View {
        modifier(
            Mac沉浸玻璃背景修饰器(
                appearance: appearance,
                sample: sample,
                fallbackTint: fallbackTint,
                提亮材质: 提亮材质,
                shape: shape
            )
        )
    }

    /// 高透明的提亮材质（不是 Liquid Glass）：沉浸详情的标签胶囊在所有外观下都用它，和 iOS 的 高透明提亮材质背景 相同。
    func Mac提亮材质背景<S: Shape>(in shape: S) -> some View {
        background {
            shape.fill(.ultraThinMaterial).opacity(0.48)
                .overlay { shape.fill(.white.opacity(0.08)) }
                .allowsHitTesting(false)
        }
        .overlay { shape.stroke(.white.opacity(0.2), lineWidth: 0.5).allowsHitTesting(false) }
    }

    /// 封面下方的内容卡片：没有取样，按外观决定（与 iOS 的相关内容卡片相同）。
    func Mac沉浸卡片(_ appearance: 沉浸详情外观) -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .Mac沉浸玻璃背景(appearance, in: Mac圆角.卡片形状)
    }
}

private struct Mac沉浸玻璃背景修饰器<S: Shape>: ViewModifier {
    let appearance: 沉浸详情外观
    let sample: 沉浸玻璃文字取样结果?
    let fallbackTint: Color?
    let 提亮材质: Bool
    let shape: S

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private var 节日主题 = 节日主题中心.shared

    @ViewBuilder
    func body(content: Content) -> some View {
        if appearance == .reduced {
            if 提亮材质 {
                content.Mac提亮材质背景(in: shape)
            } else {
                content.background { shape.fill(.ultraThinMaterial) }
                    .environment(\.colorScheme, sample.map { $0.usesDarkText ? .light : .dark } ?? .dark)
            }
        } else {
            let tint: Color? = if 节日主题.当前.是圣诞 {
                暖金冬夜配色(colorScheme: colorScheme, contrast: colorSchemeContrast)
                    .详情液态玻璃色调(
                        appearance: appearance,
                        sample: sample,
                        fallbackTint: fallbackTint
                    )
            } else {
                appearance == .clear ? (sample?.glassTint?.color ?? fallbackTint) : nil
            }
            content.background {
                shape.fill(.clear)
                    .glassEffect(appearance.glass(tint: tint).glass, in: shape)
                    .animation(.easeInOut(duration: 0.28), value: sample?.glassTint)
            }
        }
    }
}

/// 封面图层：清晰、中度、重度模糊三层按渐变叠加后渐隐（与 iOS 共用 沉浸封面绘制）。
struct Mac沉浸封面图层: View {
    let 图片: Image?
    var 源图: CGImage? = nil
    var 图片键: String? = nil
    let 宽高比: CGFloat?
    let 宽度: CGFloat
    let 高度: CGFloat
    let 过渡起点: CGFloat
    /// 内容安全：模糊或隐藏封面
    var 限制: Bool = false
    var 隐藏: Bool = false
    /// 渐变方案：默认是视觉小说的常规宽度方案；角色详情与 iPad 相同用紧凑方案
    var 渐变: 沉浸封面渐变方案? = nil

    var body: some View {
        Group {
            if !隐藏 {
                沉浸封面绘制.渲染(
                    沉浸封面绘制.图片(
                        当前: 图片,
                        淡出: nil,
                        淡入进度: 1,
                        宽高比: 宽高比,
                        减弱动态效果: false,
                        常规宽度: true,
                        当前源图: 源图,
                        当前键: 图片键
                    ),
                    宽度: 宽度,
                    高度: 高度,
                    最小画布高度: 高度,
                    画布宽度: 宽度,
                    最大高度: 高度,
                    渐变: 渐变 ?? .常规(transitionStart: 过渡起点),
                    展开进度: 0
                )
                .blur(radius: 限制 ? 30 : 0)
            }
        }
        .frame(width: 宽度, height: 高度, alignment: .top)
        .clipped()
        .allowsHitTesting(false)
    }
}
