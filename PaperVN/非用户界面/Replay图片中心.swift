import Combine
import ImageIO
import SwiftUI

/// Replay 用的封面：先读成 CGImage 放在内存里，页面和分享图（ImageRenderer 不等异步图片）用同一份。
/// 视觉小说封面按资料库的内容限制判断，受限的不显示；紧急回避、家长控制开着时所有封面都不显示。
@MainActor
final class Replay图片中心: ObservableObject {
    @Published private(set) var 图片: [String: CGImage] = [:]
    /// 作品 → 封面地址；nil 表示没有可以显示的封面。
    private var 地址: [String: URL?] = [:]

    private var 封面全部隐藏: Bool {
        紧急回避设置.会话正在进行() || 家长控制中心.shared.hasActiveParentalControls
    }

    /// 封面的横向拖影（后台生成，还没生成好时为 nil）。
    @Published private(set) var 拖影: [String: CGImage] = [:]
    /// 裁成 0.7 竖版、切好圆角的封面（后台生成）。逐帧画很多张时直接画它，不用每帧裁切。
    @Published private(set) var 卡片: [String: CGImage] = [:]
    /// 每张封面挑出的精选配色（后台算好；没有突出颜色的封面不在里面）。
    private(set) var 主色: [String: Replay剧本.配色] = [:]

    func 封面(_ 作品: String) -> CGImage? { 图片[作品] }
    func 卡片图(_ 作品: String) -> CGImage? { 卡片[作品] ?? 图片[作品] }

    /// 读取这些作品的封面。视觉小说可以只给 VNDB ID（不在资料库里的作品，例如已经删除的）。
    func 载入(条目 entries: [本地资料库条目], 视觉小说 vnIDs: [String] = []) async {
        guard !封面全部隐藏 else { return }
        var pending: [(String, URL)] = []
        var lookup: [String] = []
        for entry in entries where 地址[entry.id] == nil {
            if entry.类型 == .visualNovel {
                if let image = entry.vndb?.vn.image {
                    地址[entry.id] = Self.可显示(sexual: image.sexual, violence: image.violence)
                        ? (image.thumbnail ?? image.url).flatMap(URL.init(string:)) : nil
                } else if let vnID = entry.平台ID[.vndb] {
                    lookup.append(vnID)
                }
            } else {
                地址[entry.id] = entry.封面地址.flatMap(URL.init(string:))
            }
            if let url = 地址[entry.id] ?? nil { pending.append((entry.id, url)) }
        }
        lookup += vnIDs.filter { 地址[本地资料库条目.视觉小说ID($0)] == nil }
        if !lookup.isEmpty, let items = try? await VNDB探索服务.shared.视觉小说(编号: Array(Set(lookup))) {
            for item in items {
                let key = 本地资料库条目.视觉小说ID(item.id)
                let url = item.image.flatMap { image in
                    Self.可显示(sexual: image.sexual, violence: image.violence)
                        ? (image.thumbnail ?? image.url).flatMap(URL.init(string:)) : nil
                }
                地址[key] = url
                if let url { pending.append((key, url)) }
            }
        }
        await withTaskGroup(of: (String, CGImage?).self) { group in
            for (key, url) in pending where 图片[key] == nil {
                group.addTask { (key, await Self.下载(url)) }
            }
            for await (key, image) in group {
                if let image { 图片[key] = image }
            }
        }
        await 生成衍生图()
    }

    /// 拖影和圆角卡片在后台一次生成好，播放时主线程不卡。
    private func 生成衍生图() async {
        let pending = 图片.filter { 拖影[$0.key] == nil || 卡片[$0.key] == nil }
        guard !pending.isEmpty else { return }
        let results = await Task.detached(priority: .userInitiated) {
            pending.map { key, image in (key, Replay拖影.生成(image), Self.圆角卡片(image), Self.主色配色(image)) }
        }.value
        for (key, streak, card, palette) in results {
            主色[key] = palette
            if let streak { 拖影[key] = streak }
            if let card { 卡片[key] = card }
        }
    }

    /// 铺满裁成 0.7 的竖版并切好圆角（圆角为宽度的 6%，和 `replay画封面` 一样）。
    nonisolated static func 圆角卡片(_ image: CGImage) -> CGImage? {
        let width = 420, height = 600
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let radius = CGFloat(width) * 0.06
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.interpolationQuality = .high
        let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
        var fill = rect
        if aspect > rect.width / rect.height {
            fill.size.width = rect.height * aspect
            fill.origin.x = rect.midX - fill.width / 2
        } else {
            fill.size.height = rect.width / max(aspect, 0.01)
            fill.origin.y = rect.midY - fill.height / 2
        }
        context.draw(image, in: fill)
        return context.makeImage()
    }

    private static func 可显示(sexual: Double?, violence: Double?) -> Bool {
        let defaults = UserDefaults.standard
        return !内容安全限制判定.图片需要限制(
            sexual: sexual,
            violence: violence,
            enabled: defaults.bool(forKey: App设置键.contentFilterEnabled),
            sexualThreshold: defaults.object(forKey: App设置键.sexualThreshold) as? Double ?? 0.8,
            violenceThreshold: defaults.object(forKey: App设置键.violenceThreshold) as? Double ?? 1,
            mode: defaults.string(forKey: App设置键.filterMode).flatMap(内容过滤模式.init) ?? .both
        )
    }

    nonisolated private static func 下载(_ url: URL) async -> CGImage? {
        guard let data = try? await 作品封面.下载(url),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: 主色

    /// 精选配色：深底、主色、亮色三段背景，加一个互补的强调色。按封面最突出的色相挑一套，
    /// 不直接用封面的平均色（平均下来总是发灰发褐）。
    nonisolated static let 精选配色: [Replay剧本.配色] = [
        .init(background: ["#060A2E", "#1B2CC9", "#4C6EF5"], accent: "#FF6AC1", text: "#FFFFFF"), // 0 蓝 + 粉
        .init(background: ["#021A24", "#00708F", "#1FB5C9"], accent: "#FFD34D", text: "#FFFFFF"), // 1 青 + 金
        .init(background: ["#021C12", "#067A4B", "#1FBF7A"], accent: "#FF8A65", text: "#FFFFFF"), // 2 绿 + 珊瑚
        .init(background: ["#2A0012", "#C2410C", "#F97316"], accent: "#8CE8FF", text: "#FFFFFF"), // 3 橙 + 冰蓝
        .init(background: ["#10002B", "#5B16E0", "#9B5CFF"], accent: "#7CFFCB", text: "#FFFFFF"), // 4 紫 + 薄荷
        .init(background: ["#26000A", "#C0002B", "#FF3B5C"], accent: "#FFD166", text: "#FFFFFF"), // 5 红 + 金
        .init(background: ["#24001C", "#B0136E", "#F03E9E"], accent: "#9BF6FF", text: "#FFFFFF"), // 6 洋红 + 冰蓝
    ]

    /// 每套配色接下来两段用的配色：对比鲜明、互不相同（像 Apple Replay 一段橙、一段蓝）。
    nonisolated static let 段落顺序: [[Int]] = [
        [0, 3, 4], [1, 6, 3], [2, 4, 3], [3, 0, 6], [4, 1, 5], [5, 0, 2], [6, 1, 3],
    ]

    /// 第几段（0、1、2）用的配色。不是精选配色时（剧本固定配色）每段都用它。
    nonisolated static func 段落配色(_ palette: Replay剧本.配色, 段 section: Int) -> Replay剧本.配色 {
        guard let index = 精选配色.firstIndex(where: { $0.background == palette.background }) else { return palette }
        let order = 段落顺序[index]
        return 精选配色[order[section % order.count]]
    }

    /// 封面里最突出的色相（饱和、够亮的像素按饱和度×亮度加权）对应的精选配色；几乎没有颜色的封面返回 nil。
    nonisolated static func 主色配色(_ image: CGImage) -> Replay剧本.配色? {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var bins = [Double](repeating: 0, count: 36)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let (h, s, v) = 色相饱和亮度(Double(pixels[offset]) / 255, Double(pixels[offset + 1]) / 255, Double(pixels[offset + 2]) / 255)
            guard s > 0.25, v > 0.25 else { continue }
            // 肤色（偏橙、饱和度不高）在人物封面里占很大面积，不算作主色
            if h > 10.0 / 360, h < 50.0 / 360, s < 0.6 { continue }
            // 越饱和权重越高：头发、衣服、标题字的颜色优先
            bins[Int(h * 36) % 36] += s * s * v
        }
        // 相邻色相合在一起算，避免同一种颜色被拆成两格
        let smoothed = bins.indices.map { bins[($0 + 35) % 36] * 0.5 + bins[$0] + bins[($0 + 1) % 36] * 0.5 }
        guard let best = smoothed.indices.max(by: { smoothed[$0] < smoothed[$1] }), smoothed[best] > 2 else { return nil }
        let degrees = (Double(best) + 0.5) * 10
        let index: Int = switch degrees {
        case ..<15: 5
        case ..<60: 3
        case ..<170: 2
        case ..<210: 1
        case ..<255: 0
        case ..<300: 4
        case ..<340: 6
        default: 5
        }
        return 精选配色[index]
    }

    nonisolated private static func 色相饱和亮度(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let maxValue = max(r, g, b), minValue = min(r, g, b), delta = maxValue - minValue
        var hue = 0.0
        if delta > 0 {
            if maxValue == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxValue == g { hue = (b - r) / delta + 2 }
            else { hue = (r - g) / delta + 4 }
            hue = (hue / 6 + 1).truncatingRemainder(dividingBy: 1)
        }
        return (hue, maxValue == 0 ? 0 : delta / maxValue, maxValue)
    }
}

/// 封面横向动态模糊后的图，像高速移动时拍下的残影。很慢（几十毫秒一张），只在后台生成（见 `Replay图片中心`），
/// 画面里只读已经生成好的，主线程不等它。
nonisolated enum Replay拖影 {
    private static let 上下文 = CIContext()

    static func 生成(_ 原图: CGImage) -> CGImage? {
        let input = CIImage(cgImage: 原图)
        guard let filter = CIFilter(name: "CIMotionBlur", parameters: [
            kCIInputImageKey: input.clampedToExtent(),
            kCIInputRadiusKey: max(input.extent.width, input.extent.height) * 0.05,
            kCIInputAngleKey: 0,
        ]), let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return 上下文.createCGImage(output, from: input.extent)
    }
}
