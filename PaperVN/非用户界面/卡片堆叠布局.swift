import SwiftUI

// 搜索结果的作品组卡片堆（iPad 与 Mac 共用），从 主界面/搜索.swift 原样搬来。

/// 按下时卡片变暗，与系统列表行一致。
struct 综合搜索卡片按钮样式: ButtonStyle {
    let 形状: RoundedRectangle

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if configuration.isPressed {
                    形状.fill(Color.primary.opacity(0.08))
                }
            }
    }
}

/// 作品组的卡片堆：第一个子视图是作品卡片，其余是下属卡片。
/// 前 `平铺数量` 张下属卡片在作品卡片下面依次平铺（左右各内缩 `内缩`，居中）；
/// 其余的叠在作品卡片后面，底边依次往下错开 `露出`、宽度依次收窄，只露出边缘。
/// 在动画里逐张改变 `平铺数量`，卡片就一张张从作品卡片后面弹出或收回。
struct 卡片堆叠布局: Layout {
    var 平铺数量: Int
    var 露出: CGFloat
    var 内缩: CGFloat
    /// 作品卡片和第一张平铺卡片之间留出放胶囊的空隙
    var 胶囊间距: CGFloat
    var 间距: CGFloat = 8
    /// 展开时整组外面灰框的内边距。给出时，叠着的卡片也按展开后的位置和宽度排版，
    /// 看起来的收窄由卡片自己的背景做（每深一层两侧各收 `叠放收窄`），这样展开时卡片里的文字只移动、不重新排版。
    /// 为 nil 时叠着的卡片直接按收窄后的宽度排版
    var 外框边距: CGFloat? = nil

    static let 叠放收窄: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let 作品 = subviews.first else { return .zero }
        let 宽 = proposal.width ?? 作品.sizeThatFits(.unspecified).width
        let 作品高 = 作品.sizeThatFits(.init(width: 宽, height: nil)).height
        let 下属 = Array(subviews.dropFirst())
        guard !下属.isEmpty else { return CGSize(width: 宽, height: 作品高) }
        let 平铺 = min(平铺数量, 下属.count)
        if 平铺 == 0 {
            return CGSize(width: 宽, height: 作品高 + 露出 * CGFloat(min(下属.count, 2)))
        }
        var 高 = 作品高 + 胶囊间距 - 间距
        for 卡片 in 下属.prefix(平铺) {
            高 += 间距 + 卡片.sizeThatFits(.init(width: 宽 - 内缩 * 2, height: nil)).height
        }
        return CGSize(width: 宽, height: 高)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let 作品 = subviews.first else { return }
        let 宽 = bounds.width
        let 作品高 = 作品.sizeThatFits(.init(width: 宽, height: nil)).height
        作品.place(at: bounds.origin, anchor: .topLeading, proposal: .init(width: 宽, height: 作品高))
        var y = bounds.minY + 作品高 + 胶囊间距 - 间距
        for (序号, 卡片) in subviews.dropFirst().enumerated() {
            if 序号 < 平铺数量 {
                let 卡片宽 = 宽 - 内缩 * 2
                let 高 = 卡片.sizeThatFits(.init(width: 卡片宽, height: nil)).height
                y += 间距
                卡片.place(at: CGPoint(x: bounds.minX + 内缩, y: y), anchor: .topLeading, proposal: .init(width: 卡片宽, height: 高))
                y += 高
            } else {
                // 还叠着的卡片：和作品卡片一样高，藏在作品卡片后面，底边错开露出边缘
                // （卡片本身可能比作品卡片高，按作品卡片的高度裁剪，否则会从作品卡片上方露出来）。
                // 宽度和横向位置与展开后相同，两侧收窄由卡片背景完成。
                // 已经有卡片平铺时外框的内边距已经让出来了，不能再内缩一次，否则逐张展开时后面的卡片会先变窄、文字重新排版
                let 深度 = CGFloat(min(序号 - 平铺数量 + 1, 2))
                let 收窄 = 外框边距.map { 平铺数量 > 0 ? 0 : $0 } ?? 深度 * Self.叠放收窄
                卡片.place(
                    at: CGPoint(x: bounds.minX + 收窄, y: bounds.minY + 露出 * 深度),
                    anchor: .topLeading,
                    proposal: .init(width: 宽 - 收窄 * 2, height: 作品高)
                )
            }
        }
    }
}
