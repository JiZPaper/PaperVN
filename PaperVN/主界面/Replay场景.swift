import SwiftUI

// Replay 每页的整屏画面。画面是主角，文字只有一句话或“标签＋大名字”。
//
// 风格（从 Apple Music Replay 学来的，不是照搬某一页）：
// 1. 图大到出屏：主角封面占屏宽的八成，封面墙铺满整屏，边缘被裁掉。
// 2. 东西从屏幕一边流进来、从另一边流出去，像河，不是“出现—停住—消失”。
// 3. 落定之后就停住：不做没有含义的漂浮、推近（用户明确不要）。
// 4. 翻页时下一页的画面在上一页离开的同时就进来，中间没有空白。
// 5. 快速移动的封面拖着一串残影，慢下来时叠回一张。

typealias Replay封面 = (CGImage?, 作品类型)

/// 整屏画面：按页面时钟逐帧画，铺满整页（忽略安全区域）。
struct Replay场景: View {
    let 绘制: (GraphicsContext, CGSize, Double, Double?) -> Void

    var body: some View {
        Replay画布(外扩: CGSize(width: 0, height: 0), 绘制: 绘制)
            .ignoresSafeArea()
    }
}

nonisolated enum Replay随机 {
    /// 固定的伪随机数（0..<1）：同一个序号每次都一样，画面每帧稳定。
    static func 数(_ index: Int, _ salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(index &* 2_654_435_761 &+ salt &* 40_503 &+ 97))
        x ^= x >> 33
        x = x &* 0xff51afd7ed558ccd
        x ^= x >> 33
        x = x &* 0xc4ceb9fe1a85ec53
        x ^= x >> 33
        return Double(x % 100_000) / 100_000
    }
}

extension GraphicsContext {
    // MARK: 开场：封面拖影一张张横扫过去

    /// 每张封面的横向拖影铺满整屏，从右往左扫过，一张接一张，颜色随之变化。
    func replay开场(_ streaks: [CGImage], size: CGSize, t: Double, leaving: Double?) {
        guard !streaks.isEmpty else { return }
        let interval = 0.7, life = 1.25
        // 翻页是硬切，拖影不淡出
        let fade = 1.0
        let first = max(0, Int((t - life) / interval))
        for k in first...max(first, Int(t / interval)) {
            let u = t - Double(k) * interval
            guard u >= 0, u <= life else { continue }
            let image = streaks[k % streaks.count]
            let alpha = Replay曲线.夹(u / 0.18) * Replay曲线.夹((life - u) / 0.35) * fade
            let height = size.height * 1.1
            let width = max(size.width * 1.8, height * CGFloat(image.width) / CGFloat(max(image.height, 1)))
            let x = size.width * 0.6 - (width - size.width * 0.2) * (u / life)
            var layer = self
            layer.opacity = alpha
            layer.draw(Image(decorative: image, scale: 1), in: CGRect(x: x - width / 2 + size.width / 2, y: (size.height - height) / 2, width: width, height: height))
        }
    }

    // MARK: 作品：封面像河一样流过

    /// 本月作品的封面分成远近几层，从右往左流过整屏；近的大、快，远的小、慢。
    func replay封面河(_ covers: [Replay封面], size: CGSize, t: Double, leaving: Double?) {
        guard !covers.isEmpty else { return }
        let count = 20
        let items = (0..<count).map { ($0, 0.45 + 0.85 * Replay随机.数($0, 1)) }.sorted { $0.1 < $1.1 }
        let rush = leaving.map { 1500 * $0 * $0 } ?? 0
        for (index, depth) in items {
            let width = size.width * 0.3 * depth
            let speed = 120 + 230 * depth
            let start = Replay随机.数(index, 3) * 3.2 - 0.3
            let y = size.height * (0.12 + 0.8 * Replay随机.数(index, 2))
            let cover = covers[index % covers.count]
            replay回声(份数: depth > 1 ? 3 : 1, 间隔: 0.03, 时间: t, 离场: nil) { t, _ in
                let x = size.width + width / 2 + 10 - speed * (t - start) - rush
                guard x > -width, x < size.width + width else { return }
                replay画封面(cover, 中心: CGPoint(x: x, y: y), 宽: width)
            }
        }
    }

    // MARK: 时长：封面墙从右下进来，铺开后停住

    func replay封面墙(_ covers: [Replay封面], size: CGSize, t: Double, leaving: Double?, 起始: Double, 顶部: CGFloat) {
        guard !covers.isEmpty, t >= 起始 else { return }
        let columns = 4, rows = 5
        let cellWidth = size.width * 0.34, gap: CGFloat = 8
        let cellHeight = cellWidth / 0.7
        let u = t - 起始
        let enter = Replay曲线.剩余(u, 0.42)
        var offset = CGPoint(x: size.width * 0.9 * enter, y: size.height * 0.45 * enter)
        if let leaving { offset.y += 1600 * leaving * leaving }
        for row in 0..<rows {
            for column in 0..<columns {
                let index = row * columns + column
                let center = CGPoint(
                    x: size.width * 0.06 + cellWidth / 2 + CGFloat(column) * (cellWidth + gap) + offset.x,
                    y: 顶部 + cellHeight / 2 + CGFloat(row) * (cellHeight + gap) + offset.y
                )
                // 后面的一格晚一点点，墙进来时像一片片铺开
                let lag = Double(row + column) * 0.04
                let late = CGFloat(Replay曲线.剩余(u - lag, 0.2) - Replay曲线.剩余(u, 0.2)) * 60
                // 进场时有些格子一开始就在屏幕里，淡入而不是凭空出现
                let alpha = Replay曲线.夹((u - lag) / 0.25)
                replay画封面(covers[(index * 7 + row) % covers.count], 中心: CGPoint(x: center.x + late, y: center.y + late), 宽: cellWidth, 透明度: alpha)
            }
        }
    }

    // MARK: 最常玩前奏：大小不一的封面从下面升上来

    /// 玩过的作品封面从下面升上来，大小按时长；第一名最大，正好在这页中间经过屏幕中央，然后继续升走。
    func replay升起(_ items: [(封面: Replay封面, 权重: Double)], 陪衬: [Replay封面], size: CGSize, t: Double, leaving: Double?) {
        var sprites: [(cover: Replay封面, width: CGFloat, x: CGFloat, start: Double, speed: Double)] = []
        for (index, cover) in 陪衬.prefix(8).enumerated() {
            let width = size.width * (0.16 + 0.1 * Replay随机.数(index, 7))
            // 前两张一翻页就开始升，翻页时画面不空
            let start = index < 2 ? 0 : Replay随机.数(index, 9) * 1.4
            sprites.append((cover, width, size.width * (0.1 + 0.8 * Replay随机.数(index, 8)), start, 260 + 120 * Replay随机.数(index, 10)))
        }
        let slots: [CGFloat] = [0.5, 0.22, 0.8]
        for (rank, item) in items.prefix(3).enumerated() {
            let width = size.width * (0.28 + 0.4 * Replay曲线.夹(item.权重))
            let start = 0.15 + Double(2 - rank) * 0.3
            // 第一名在 2.3 秒左右经过屏幕中央
            let distance = Double(size.height / 2 + width / 0.7 / 2 + 30)
            let speed = rank == 0 ? distance / (2.3 - start) : 210 + 50 * Double(rank)
            sprites.append((item.封面, width, size.width * slots[rank], start, speed))
        }
        let rush = leaving.map { 1500 * $0 * $0 } ?? 0
        for sprite in sprites.sorted(by: { $0.width < $1.width }) {
            replay回声(份数: 3, 间隔: 0.045, 时间: t, 离场: nil) { t, _ in
                guard t >= sprite.start else { return }
                let height = sprite.width / 0.7
                let y = size.height + height / 2 + 30 - sprite.speed * (t - sprite.start) - rush
                guard y > -height else { return }
                replay画封面(sprite.cover, 中心: CGPoint(x: sprite.x, y: y), 宽: sprite.width)
            }
        }
    }

    // MARK: 主角：一部作品从右边带着残影飞进来

    /// 封面占屏宽的八成，从右边带着残影飞进来，落定后停住；离场时带着残影向左飞走。
    func replay主角(_ cover: Replay封面, size: CGSize, t: Double, leaving: Double?, 中心高度: CGFloat, 高宽比: CGFloat = 1 / 0.7) {
        let width = min(size.width * 0.8, size.height * 0.5 / 高宽比)
        replay回声(份数: 5, 间隔: 0.05, 时间: t, 离场: leaving) { t, l in
            guard t >= 0 else { return }
            let enter = Replay曲线.剩余(t, 0.3)
            var x = size.width / 2 + size.width * 1.15 * enter
            let y = 中心高度 + 50 * enter
            if let l { x -= 1700 * l * l }
            replay画封面(cover, 中心: CGPoint(x: x, y: y), 宽: width, 高宽比: 高宽比)
        }
    }

    // MARK: 关键词：巨大的字一行行横穿屏幕

    func replay关键词(_ words: [String], size: CGSize, t: Double, leaving: Double?, 顶部: CGFloat) {
        let rush = leaving.map { 1500 * $0 * $0 } ?? 0
        var y = 顶部
        for (index, word) in words.prefix(6).enumerated() {
            let fontSize: CGFloat = index == 0 ? 96 : 68
            let text = resolve(Text(verbatim: word).font(.system(size: fontSize, weight: .bold)).foregroundStyle(.white))
            let width = text.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity)).width
            // 关键词是文字：等旧页文字淡掉再进来
            let start = Replay时钟.文字等待 + Double(index) * 0.12
            y += fontSize * 0.62
            defer { y += fontSize * 0.62 + 6 }
            guard t >= start else { continue }
            let speed = 40 + 28 * Double(index % 3)
            let x = 24 + size.width * Replay曲线.剩余(t - start, 0.38) - speed * (t - start) - rush
            let gap = fontSize * 0.6
            var layer = self
            layer.opacity = index == 0 ? 1 : 0.88
            var copy = 0
            while x + Double(copy) * Double(width + gap) < Double(size.width) && copy < 6 {
                layer.draw(text, at: CGPoint(x: x + Double(copy) * Double(width + gap), y: Double(y)), anchor: .leading)
                copy += 1
            }
        }
    }

    // MARK: 评分：屏幕底部十根柱长到平均分

    func replay评分柱(平均 average: Double, 强调: Color, size: CGSize, t: Double, leaving: Double?) {
        let margin: CGFloat = 20, gap: CGFloat = 8
        let width = (size.width - margin * 2 - gap * 9) / 10
        let maxHeight = size.height * 0.34
        let shrink = leaving.map { 1 - Replay曲线.夹($0 / 0.35) } ?? 1
        for index in 0..<10 {
            // 十根柱一根根长出来，约 1.3 秒长完，和上面的数字一起数上去
            let start = 0.2 + Double(index) * 0.11
            let grown = CGFloat(Replay曲线.衰减(t - start, 0.3)) * CGFloat(shrink)
            let full = maxHeight * (0.35 + 0.065 * CGFloat(index)) * grown
            let x = margin + CGFloat(index) * (width + gap)
            let bottom = size.height + 24
            fill(Path(roundedRect: CGRect(x: x, y: bottom - full, width: width, height: full), cornerRadius: 8, style: .continuous), with: .color(.white.opacity(0.12)))
            let filled = full * CGFloat(Replay曲线.夹(average - Double(index)))
            fill(Path(roundedRect: CGRect(x: x, y: bottom - filled, width: width, height: filled), cornerRadius: 8, style: .continuous), with: .color(强调))
        }
    }
}
