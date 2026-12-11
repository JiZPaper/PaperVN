import Combine
import ImageIO
import SwiftUI

// MARK: - 封面

/// 一张封面：没有图片时显示带类型图标的占位，不露出受限的封面。
struct Replay封面图: View {
    let 图片: CGImage?
    let 类型: 作品类型
    var 圆角: CGFloat = 10

    var body: some View {
        RoundedRectangle(cornerRadius: 圆角, style: .continuous)
            .fill(.white.opacity(0.12))
            .overlay {
                if let 图片 {
                    Image(decorative: 图片, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: 类型.symbolName)
                        .font(.title2)
                        .opacity(0.5)
                }
            }
            .aspectRatio(0.7, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 圆角, style: .continuous))
    }
}

// MARK: - 数字

/// 从 0 往上数到目标值的数字：一开始数得最快，越接近目标越慢。打开减弱动态效果时直接显示。
struct Replay计数文本: View {
    let 值: Double
    var 格式: (Double) -> String = { Int($0.rounded()).formatted(.number) }
    /// 页面时间到了这一刻开始数。
    var 延迟: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Replay到时(延迟: 延迟) { started in
            Replay插值文本(值: started || reduceMotion ? 值 : 0, 格式: 格式)
                .animation(started && !reduceMotion ? .replay衰减(0.4) : nil, value: started)
        }
        .accessibilityLabel(Text(verbatim: 格式(值)))
    }
}

private struct Replay插值文本: View, Animatable {
    var 值: Double
    let 格式: (Double) -> String

    var animatableData: Double {
        get { 值 }
        set { 值 = newValue }
    }

    var body: some View {
        Text(verbatim: 格式(值))
            .monospacedDigit()
    }
}

// MARK: - 日历

/// 一个月的活跃日历（热力图）：每天一格，颜色越深这天投入越多（游玩时长与资料库更新）。按本地化的一周首日排列。
struct Replay活跃日历: View {
    let 月份: Replay月份
    let 每日: [Replay月度报告.每日活动]
    let 强调: Color
    /// 页面时间到了这一刻开始一格格亮起。
    var 起始延迟 = 0.4

    private var 日历: Calendar { .current }

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        let offset = 首日偏移
        LazyVGrid(columns: columns, spacing: 6) {
            // 三组的 ID 不能重复，否则同一个网格里会把 ID 相同的格子合并掉
            ForEach(星期标题.indices.map { "w\($0)" }, id: \.self) { key in
                Text(verbatim: 星期标题[Int(key.dropFirst())!])
                    .font(.caption2.weight(.semibold))
                    .opacity(0.6)
            }
            ForEach((0..<offset).map { "e\($0)" }, id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
            ForEach(每日, id: \.日) { day in
                // 格子一开始都是暗的，有活动的日子按日期一格一格亮起来，像这个月一天天过去（约 1.7 秒亮完）
                Replay到时(延迟: 起始延迟 + Double(day.日) * 0.055) { reached in
                    let lit = reached && day.有活动
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.white.opacity(0.08))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(强调.opacity(0.25 + day.强度 * 0.75))
                                .opacity(lit ? 1 : 0)
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            Text(verbatim: "\(day.日)")
                                .font(.caption2)
                                // 亮的格子上用深色字，保持对比度
                                .foregroundStyle(lit && day.强度 > 0.4 ? AnyShapeStyle(.black.opacity(0.7)) : AnyShapeStyle(.white.opacity(day.有活动 ? 0.9 : 0.4)))
                        }
                        .animation(reached ? .easeOut(duration: 0.35) : nil, value: reached)
                }
                .accessibilityElement()
                .accessibilityLabel(Text(无障碍描述(day)))
            }
        }
    }

    private var 首日偏移: Int {
        guard let start = 月份.开始(日历) else { return 0 }
        let weekday = 日历.component(.weekday, from: start)
        return (weekday - 日历.firstWeekday + 7) % 7
    }

    private var 星期标题: [String] {
        let symbols = 日历.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + 日历.firstWeekday - 1) % 7] }
    }

    private func 无障碍描述(_ day: Replay月度报告.每日活动) -> String {
        let date = 月份.开始(日历).flatMap { 日历.date(byAdding: .day, value: day.日 - 1, to: $0) }
        let title = date.map { $0.formatted(.dateTime.month().day()) } ?? "\(day.日)"
        guard day.有活动 else { return title }
        return day.秒数 >= 60 ? "\(title), \(游玩路径统计.时长文本(day.秒数))" : title
    }
}
