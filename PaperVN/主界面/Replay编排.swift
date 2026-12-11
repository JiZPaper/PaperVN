import SwiftUI

// Replay 的绘制基础：时间曲线、按页面时钟逐帧绘制的画布、封面与残影，以及几种放在文字之间的图形
// （类型分布的封面列、主题曲的封面墙、系列补全的空位）。整屏的画面在 Replay场景.swift。

// MARK: - 曲线

nonisolated enum Replay曲线 {
    /// 入场曲线（照 Apple Music Replay 录屏逐帧实测）：东西从屏幕外带着速度冲进来，剩余距离按指数衰减，
    /// 不回弹、不从静止起步。实测主角入场的时间常数约 0.19 秒（0.6–0.8 秒落定）。
    /// `时间常数` 是各处给的相对快慢，乘 0.65 换算成实测的尺度（主角给 0.3 → 0.195 秒）。
    /// 因为一出现就是最快的速度，入场的东西必须从屏幕外开始，或者同时很快淡入。
    static func 衰减(_ t: Double, _ 时间常数: Double) -> Double {
        1 - 剩余(t, 时间常数)
    }

    /// 还剩多少没走完（1 → 0）。
    static func 剩余(_ t: Double, _ 时间常数: Double) -> Double {
        t <= 0 ? 1 : exp(-t / (时间常数 * 0.65))
    }

    static func 夹(_ value: Double) -> Double { min(1, max(0, value)) }

    static func 插值(_ a: CGPoint, _ b: CGPoint, _ p: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p)
    }
}

// MARK: - 画布

/// 按页面时钟逐帧绘制的画布。画布比自己的布局大一圈（`外扩`），东西可以从屏幕外面进来、退到外面去；
/// 绘制时的坐标仍以布局的左上角为原点。打开减弱动态效果时直接画落定的样子，只淡入淡出。
struct Replay画布: View {
    var 外扩 = CGSize(width: 120, height: 420)
    /// (画布, 布局大小, 页面时间, 离场以来的时间)
    let 绘制: (GraphicsContext, CGSize, Double, Double?) -> Void
    @Environment(\.replay时钟) private var 时钟
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .overlay {
                TimelineView(.animation(paused: 时钟.暂停于 != nil && 时钟.离场于 == nil)) { context in
                    let now = context.date
                    let time = 时钟.时间(now)
                    let leaving = 时钟.离场时间(now)
                    Canvas { ctx, size in
                        var ctx = ctx
                        ctx.translateBy(x: 外扩.width, y: 外扩.height)
                        let box = CGSize(width: size.width - 外扩.width * 2, height: size.height - 外扩.height * 2)
                        if reduceMotion {
                            ctx.opacity = Replay曲线.夹(time / 0.3)
                            绘制(ctx, box, time < 0 ? time : 1000, nil)
                        } else {
                            绘制(ctx, box, time, leaving)
                        }
                    }
                    .padding(.horizontal, -外扩.width)
                    .padding(.vertical, -外扩.height)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension GraphicsContext {
    /// 画一张封面（0.7 的竖版，铺满裁切）。没有图片时画带类型图标的不透明占位，叠在一起也看不到下面那张。
    func replay画封面(_ cover: (CGImage?, 作品类型), 中心: CGPoint, 宽: CGFloat, 透明度: Double = 1, 高宽比: CGFloat = 1 / 0.7) {
        guard 透明度 > 0.001, 宽 > 0.5 else { return }
        let height = 宽 * 高宽比
        let rect = CGRect(x: 中心.x - 宽 / 2, y: 中心.y - height / 2, width: 宽, height: height)
        // 已经裁好圆角的卡片（`Replay图片中心.圆角卡片`）直接画，不用每帧裁切
        if let image = cover.0, abs(高宽比 - 1 / 0.7) < 0.001, image.width * 10 == image.height * 7 {
            var layer = self
            layer.opacity = 透明度
            layer.draw(Image(decorative: image, scale: 1), in: rect)
            return
        }
        let path = Path(roundedRect: rect, cornerRadius: 宽 * 0.06, style: .continuous)
        drawLayer { layer in
            layer.opacity = 透明度
            layer.clip(to: path)
            if let image = cover.0 {
                let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
                var fill = rect
                if aspect > rect.width / rect.height {
                    fill.size.width = rect.height * aspect
                    fill.origin.x = rect.midX - fill.width / 2
                } else {
                    fill.size.height = rect.width / max(aspect, 0.01)
                    fill.origin.y = rect.midY - fill.height / 2
                }
                layer.draw(Image(decorative: image, scale: 1), in: fill)
            } else {
                layer.fill(path, with: .color(Color(white: 0.22)))
                var symbol = layer.resolve(Image(systemName: cover.1.symbolName))
                symbol.shading = .color(.white.opacity(0.55))
                layer.draw(symbol, at: CGPoint(x: rect.midX, y: rect.midY))
            }
        }
    }

    /// 回声：同一样东西按稍早的时刻再画几遍，旧的在下面。移动得快时拉开成一串残影，停下时叠回一张。
    /// `位置` 收到 (页面时间, 离场时间) 并自己画出那一刻的样子。
    func replay回声(份数: Int, 间隔: Double, 时间 t: Double, 离场 leaving: Double?, _ 画: (Double, Double?) -> Void) {
        for copy in stride(from: max(份数, 1) - 1, through: 0, by: -1) {
            let delay = Double(copy) * 间隔
            let l = leaving.flatMap { $0 - delay >= 0 ? $0 - delay : nil }
            画(t - delay, l)
        }
    }
}

// MARK: - 类型分布：封面列

/// 每种类型一列封面，从地面下面一张张顶上来，列的高度按这种类型投入的作品数。地面下面是数量与类型名。
/// 离场时整列沉回地面下面。
struct Replay类型列: View {
    struct 列: Identifiable {
        let 类型: 作品类型
        let 数量: Int
        let 封面: [(CGImage?, 作品类型)]
        var id: 作品类型 { 类型 }
    }

    let 列们: [列]

    var body: some View {
        Replay画布 { ctx, size, t, leaving in
            let columns = Array(列们.prefix(4))
            guard !columns.isEmpty else { return }
            let width = size.width, height = size.height
            let gap: CGFloat = 14
            let cardWidth = min(width * 0.3, (width - gap * CGFloat(columns.count - 1)) / CGFloat(columns.count))
            let cardHeight = cardWidth / 0.7
            let ground = height - 58
            let maxCount = max(columns.map(\.数量).max() ?? 1, 1)
            let maxStack = min(6, maxCount)
            let step = maxStack > 1 ? min(cardHeight * 0.6, (ground - cardHeight) / CGFloat(maxStack - 1)) : 0
            let sink = leaving.map { 1500 * $0 * $0 } ?? 0

            for (index, column) in columns.enumerated() {
                let x = cardWidth / 2 + CGFloat(index) * (cardWidth + gap)
                let stack = max(1, Int((Double(column.数量) / Double(maxCount) * Double(maxStack)).rounded()))
                // 一列列顶上来，每列里一张张叠高，整个过程约 2 秒
                let columnStart = 0.15 + Double(index) * 0.35
                // 地面以下不画封面：封面像是从地下顶上来、沉回去
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: -200, y: -2000, width: width + 400, height: ground + 2000)))
                    for level in 0..<stack {
                        let start = columnStart + Double(level) * 0.12
                        guard t >= start else { continue }
                        let rise = (cardHeight + 24) * Replay曲线.剩余(t - start, 0.14)
                        let cover = column.封面.isEmpty ? (nil, column.类型) : column.封面[level % column.封面.count]
                        let point = CGPoint(x: x, y: ground - cardHeight / 2 - CGFloat(level) * step + rise + sink)
                        layer.replay画封面(cover, 中心: point, 宽: cardWidth)
                    }
                }
                // 地面下面：数量和类型名
                let labelAlpha = Replay曲线.夹((t - max(columnStart, Replay时钟.文字等待)) / 0.25)
                guard labelAlpha > 0 else { continue }
                var label = ctx
                label.opacity = labelAlpha
                label.draw(
                    Text(column.数量, format: .number).font(.title2.bold()).monospacedDigit().foregroundStyle(.white),
                    at: CGPoint(x: x - cardWidth / 2, y: ground + 8), anchor: .topLeading
                )
                label.draw(
                    Text(verbatim: column.类型.localizedTitle).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8)),
                    at: CGPoint(x: x - cardWidth / 2, y: ground + 38), anchor: .topLeading
                )
            }
            // 地面
            let lineAlpha = Replay曲线.夹((t - 0.2) / 0.3)
            ctx.fill(Path(CGRect(x: 0, y: ground, width: width, height: 1.5)), with: .color(.white.opacity(0.35 * lineAlpha)))
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: 列们.map { "\($0.类型.localizedTitle) \($0.数量)" }.formatted(.list(type: .and))))
    }
}

// MARK: - 主题曲：从墙里放大

/// 本月作品的封面铺满整屏成一面墙，歌曲封面在其中一格；`放大` 时刻起歌曲封面放大到 `主图中心`，其余封面向四周散开淡出。
/// 放在整页（忽略安全区域）。
struct Replay封面墙放大<Artwork: View>: View {
    let 封面: [Replay封面]
    let 主图中心高度: CGFloat
    @ViewBuilder var 主图: () -> Artwork
    static var 放大: Double { 0.9 }
    @Environment(\.replay时钟) private var 时钟
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(paused: 时钟.暂停于 != nil && 时钟.离场于 == nil)) { context in
                let raw = 时钟.时间(context.date)
                let t = reduceMotion && raw >= 0 ? 1000 : raw
                let leaving = reduceMotion ? nil : 时钟.离场时间(context.date)
                墙(size: proxy.size, t: t, leaving: leaving)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func 墙(size: CGSize, t: Double, leaving: Double?) -> some View {
        let columns = 4
        let gap: CGFloat = 8
        let cellWidth = (size.width * 1.1 - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let cellHeight = cellWidth / 0.7
        let rows = Int((size.height / (cellHeight + gap)).rounded(.up)) + 1
        let left = -size.width * 0.05
        let top = -cellHeight * 0.3
        func center(_ column: Int, _ row: Int) -> CGPoint {
            CGPoint(x: left + cellWidth / 2 + CGFloat(column) * (cellWidth + gap), y: top + cellHeight / 2 + CGFloat(row) * (cellHeight + gap))
        }
        let heroColumn = 1, heroRow = max(1, rows / 2 - 1)
        let origin = center(heroColumn, heroRow)
        let p = Replay曲线.衰减(t - Self.放大, 0.26)
        let heroSide = min(size.width * 0.8, size.height * 0.42)
        var heroCenter = Replay曲线.插值(origin, CGPoint(x: size.width / 2, y: 主图中心高度), p)
        if let leaving { heroCenter.x -= 1600 * leaving * leaving }
        let heroSize = cellWidth + (heroSide - cellWidth) * p
        let cells = (0..<(columns * rows)).filter { $0 != heroRow * columns + heroColumn }
        return ZStack(alignment: .topLeading) {
            ForEach(cells, id: \.self) { index in
                let position = center(index % columns, index / columns)
                // 一格格从下往上铺开；散开时离歌曲越远被推得越远
                let appear = Replay曲线.夹((t - Double(rows - index / columns) * 0.05) / 0.22)
                let pushed = CGPoint(
                    x: origin.x + (position.x - origin.x) * (1 + 1.4 * p),
                    y: origin.y + (position.y - origin.y) * (1 + 1.4 * p) + CGFloat(1 - appear) * 80
                )
                let cover = 封面.isEmpty ? (nil, 作品类型.anime) : 封面[(index * 5) % 封面.count]
                Replay封面图(图片: cover.0, 类型: cover.1, 圆角: cellWidth * 0.06)
                    .frame(width: cellWidth)
                    .opacity(appear * (1 - p * 0.92))
                    .position(pushed)
            }
            主图()
                .frame(width: heroSize, height: heroSize)
                .clipShape(.rect(cornerRadius: heroSize * 0.05, style: .continuous))
                .opacity(Replay曲线.夹((t - 0.2) / 0.2))
                .position(heroCenter)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

// MARK: - 系列补全：空位

/// 完成的作品从上面落下，后面一个个画出还空着的位置（虚线框），空位有几个就还差几部。
struct Replay空位: View {
    let 已完成: (CGImage?, 作品类型)
    /// 还没加入资料库的作品类型，最多显示三个空位。
    let 空位: [作品类型]

    var body: some View {
        Replay画布 { ctx, size, t, leaving in
            let slots = Array(空位.prefix(3))
            let gap: CGFloat = 12
            let cardWidth = min(110, (size.width - gap * 3) / 4, size.height * 0.7)
            let cardHeight = cardWidth / 0.7
            let y = size.height / 2
            ctx.replay回声(份数: 4, 间隔: 0.035, 时间: t, 离场: leaving) { t, l in
                guard t >= 0.05 else { return }
                var point = CGPoint(x: cardWidth / 2, y: y - (size.height + 300) * Replay曲线.剩余(t - 0.05, 0.2))
                if let l { point.y += 1600 * l * l }
                ctx.replay画封面(已完成, 中心: point, 宽: cardWidth)
            }
            for (index, type) in slots.enumerated() {
                let p = Replay曲线.衰减(t - 0.5 - Double(index) * 0.18, 0.2)
                guard p > 0 else { continue }
                let x = cardWidth / 2 + CGFloat(index + 1) * (cardWidth + gap)
                let rect = CGRect(x: x - cardWidth / 2, y: y - cardHeight / 2, width: cardWidth, height: cardHeight)
                let path = Path(roundedRect: rect, cornerRadius: cardWidth * 0.06, style: .continuous)
                let slot = ctx
                slot.fill(path, with: .color(.white.opacity(0.07 * p)))
                // 虚线框沿着边一笔画出来
                slot.stroke(path.trimmedPath(from: 0, to: p), with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                var symbol = slot.resolve(Image(systemName: type.symbolName))
                symbol.shading = .color(.white.opacity(0.5 * p))
                slot.draw(symbol, at: CGPoint(x: rect.midX, y: rect.midY))
            }
        }
    }
}
