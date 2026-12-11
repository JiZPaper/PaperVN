import CoreImage
import SwiftUI

// Replay 的画面风格与运动。画面的主体是用户自己的作品：封面排成横带、数字大到一屏放不下。
// 每期回顾用哪种风格由服务器剧本的 `style` 指定，App 里内置几种。
//
// 运动的规矩：
// 1. 每页的动作由数据决定（见 Replay编排.swift），不是所有东西都朝同一个方向滑。
// 2. 入场没有“起步”：一出现就是最快的速度，然后按指数衰减慢下来。
// 3. 封面带和大数字永远不停：入场的速度衰减之后接上匀速的缓慢漂移，中间速度连续。
// 4. 文字从模糊里显现，离开时重新模糊淡掉，不跟着画面跑。
// 5. 快速移动的封面拖出几张残影，停下时叠回一张。
// 6. 按屏幕刷新率画，不限制帧率。

/// 剧本可以指定的风格。不认识的值按默认处理。
enum Replay风格: String {
    /// 默认：封面横向拖影做背景、封面横带、跑马大数字。
    case 拖影 = "streak"
    /// 流动网格渐变，不用封面做背景（封面少或都受限时也会退回这种）。
    case 渐变 = "mesh"

    init(剧本 script: Replay剧本) {
        self = script.style.flatMap(Replay风格.init(rawValue:)) ?? .拖影
    }
}

// MARK: - 时钟

/// 一页的时间轴。页面里的元素都按它算位置：到了各自的时刻入场，页面离场时一起向左平移。
nonisolated struct Replay时钟: Equatable, Sendable {
    /// 这一页开始入场的时刻（按住暂停后会往后推）。默认在很久以前，页面之外使用时直接是落定的样子。
    var 开始 = Date.distantPast
    var 暂停于: Date?
    /// 开始离场的时刻；nil 表示还在播放。
    var 离场于: Date?
    /// 整页的宽度。
    var 宽度: CGFloat = 393

    /// 整页的坐标空间，封面带用它找到屏幕左边缘。
    static let 坐标空间 = "Replay页"
    /// 离场的页面保留多久。
    /// 实测 Apple 的离场约 0.7 秒：先慢后快地加速移出。
    static let 离场时长 = 0.75
    /// 翻页是硬切，新页的文字不用等上一页的文字淡掉。
    static let 文字等待 = 0.0
    /// 自动翻页前留多久给画面做离场动作（飞走、落下），之后硬切。
    static let 收尾时长 = 0.5

    /// 这一页已经播放的秒数（还没开始时是负数）。暂停时停住；离场之后继续走，封面带接着漂移。
    func 时间(_ now: Date) -> Double {
        let moment = 离场于 == nil ? (暂停于 ?? now) : now
        return moment.timeIntervalSince(开始)
    }

    /// 离场开始以来的秒数；还没离场时为 nil。
    func 离场时间(_ now: Date) -> Double? {
        离场于.map { max(0, now.timeIntervalSince($0)) }
    }

    /// 离场时整页向左平移的距离：匀加速，不到一秒移出一屏。
    static func 平移(经过 elapsed: Double, 宽度: CGFloat) -> Double {
        let t = min(max(0, elapsed), 离场时长 * 1.5)
        return 1100 * Double(宽度) / 393 * t * t
    }

    /// 等页面时间走到 `时刻`。到了返回 true；暂停中或任务取消返回 false。
    /// 时刻还没到时先调用 `复位`（回到这一页开头重播时，把已经入场的元素放回去）。
    @MainActor
    func 等到(_ 时刻: Double, 复位: () -> Void) async -> Bool {
        let remaining = 时刻 - 时间(.now)
        guard remaining > 0 else { return true }
        复位()
        guard 暂停于 == nil else { return false }
        try? await Task.sleep(for: .seconds(remaining), tolerance: .zero)
        return !Task.isCancelled
    }
}

extension EnvironmentValues {
    @Entry var replay时钟 = Replay时钟()
}

// MARK: - 运动

/// 和 `Replay曲线.衰减` 同一条曲线：带着速度进来，按指数衰减落定，不回弹。
nonisolated struct Replay衰减: CustomAnimation {
    var 时间常数: Double
    /// 动画开始时已经过去的时间：触发得晚了就从曲线的这个位置接上，和页面时钟对齐。
    var 已过: Double = 0

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        let remaining = Replay曲线.剩余(time + 已过, 时间常数)
        guard remaining > 0.002 else { return nil }
        return value.scaled(by: 1 - remaining)
    }
}

/// 匀加速：位移与时间的平方成正比，和离场的整页平移是同一条曲线。
nonisolated struct Replay加速: CustomAnimation {
    var 时长: Double

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard time < 时长 else { return nil }
        let progress = time / 时长
        return value.scaled(by: progress * progress)
    }
}

extension Animation {
    /// 指数衰减，τ 越大滑得越久。
    nonisolated static func replay衰减(_ 时间常数: Double, 已过: Double = 0) -> Animation {
        Animation(Replay衰减(时间常数: 时间常数, 已过: 已过))
    }

    nonisolated static func replay加速(_ 时长: Double) -> Animation {
        Animation(Replay加速(时长: 时长))
    }
}

/// 封面带、跑马文字这类“带子”的位置，都是时间的函数。
nonisolated enum Replay运动 {
    struct 带: Equatable {
        /// 带子左端相对屏幕左边缘的位置。
        var 位移: Double
        /// 带子右边截到哪里（离场时带尾跟着移出去）。
        var 尾: Double
        var 透明度: Double
    }

    /// 带头的位置：从屏幕右边缘进来，速度按指数衰减落到 `停在`（屏宽的几分之几）附近，同时一直以 `速度` 向左漂移。
    static func 带头(_ t: Double, 屏宽: Double, 停在: Double, 速度: Double, 时间常数: Double = 0.32) -> Double {
        屏宽 * 停在 + 屏宽 * (1 - 停在) * Replay曲线.剩余(t, 时间常数) - 速度 * t
    }

    /// 带头移出左边之后首尾相接地循环。
    static func 循环(_ x: Double, 周期: Double) -> Double {
        x >= 0 || 周期 <= 0 ? x : -((-x).truncatingRemainder(dividingBy: 周期))
    }
}

enum Replay阶段 {
    case 未到, 在场, 离场
}

/// 元素怎么入场。
enum Replay入场方式 {
    /// 从模糊里显现，离开时重新模糊淡掉。文字都用这种。
    case 显现
    /// 从右边滑进来，离场时跟着整页向左匀加速平移（封面页的大字）。
    case 右滑
    /// 从下面升上来，离场时往下掉（卡片这类大块）。
    case 上升
}

/// 文字、图表这些元素的入场与离场：到了时刻按 `方式` 出现（位移按指数衰减，透明度很快到位）。
/// 打开减弱动态效果时只淡入淡出。
struct Replay入场: ViewModifier {
    var 延迟: Double
    var 方式 = Replay入场方式.显现
    var 距离: CGFloat = 64
    var 时间常数: Double = 0.28
    /// 离场时用多久淡掉。
    var 淡出: Double = 0.2
    @Environment(\.replay时钟) private var 时钟
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var 阶段 = Replay阶段.未到
    /// 入场触发得比预定时刻晚了多少。
    @State private var 迟到 = 0.0

    func body(content: Content) -> some View {
        content
            // 里面的图形在移动途中自己也在变（日历亮起、数字计数）：先把这一块的位置定下来，里面的变化跟着它一起动
            .geometryGroup()
            .blur(radius: 模糊)
            .animation(模糊动画, value: 阶段)
            .offset(x: 位移.width, y: 位移.height)
            .animation(位移动画, value: 阶段)
            // 离场时不淡出，靠位移离开（翻页是硬切）
            .opacity(阶段 == .未到 ? 0 : 1)
            .animation(阶段 == .未到 ? nil : .linear(duration: 阶段 == .离场 ? 淡出 : 0.2), value: 阶段)
            .task(id: 时钟) {
                if 时钟.离场于 != nil {
                    // 收尾时文字不淡出，留到硬切那一刻；滑入、升起的大块跟着画面离开
                    if 方式 != .显现 { 阶段 = .离场 }
                } else if await 时钟.等到(延迟 + Replay时钟.文字等待, 复位: { if 阶段 != .未到 { 阶段 = .未到 } }), 阶段 != .在场 {
                    // 晚了一点就从曲线中间接上；晚了很多（页面早就开始了才出现）照常从头入场
                    let late = 时钟.时间(.now) - 延迟 - Replay时钟.文字等待
                    迟到 = late < 0.25 ? max(0, late) : 0
                    阶段 = .在场
                }
            }
    }

    private var 模糊: CGFloat {
        guard !reduceMotion, 方式 == .显现 else { return 0 }
        return switch 阶段 {
        case .未到: 14
        case .在场: 0
        case .离场: 10
        }
    }

    private var 模糊动画: Animation? {
        switch 阶段 {
        case .未到: nil
        case .在场: .replay衰减(0.18, 已过: 迟到)
        case .离场: .linear(duration: 淡出)
        }
    }

    private var 位移: CGSize {
        guard !reduceMotion else { return .zero }
        switch (方式, 阶段) {
        case (_, .在场), (.显现, _): return .zero
        case (.右滑, .未到): return CGSize(width: 距离, height: 0)
        case (.右滑, .离场): return CGSize(width: -Replay时钟.平移(经过: Replay时钟.离场时长, 宽度: 时钟.宽度), height: 0)
        case (.上升, .未到): return CGSize(width: 0, height: 距离)
        case (.上升, .离场): return CGSize(width: 0, height: Replay时钟.平移(经过: Replay时钟.离场时长, 宽度: 时钟.宽度))
        }
    }

    private var 位移动画: Animation? {
        switch 阶段 {
        case .未到: nil
        case .在场: .replay衰减(时间常数, 已过: 迟到)
        case .离场: .replay加速(Replay时钟.离场时长)
        }
    }
}

extension View {
    /// 页面时间到了 `延迟` 秒时入场；`距离` 是滑动入场的距离。
    func replay入场(_ 延迟: Double, 方式: Replay入场方式 = .显现, 距离: CGFloat = 64, 时间常数: Double = 0.28, 淡出: Double = 0.2) -> some View {
        modifier(Replay入场(延迟: 延迟, 方式: 方式, 距离: 距离, 时间常数: 时间常数, 淡出: 淡出))
    }
}

/// 跟着页面时钟走的开关：页面时间到了 `延迟` 秒变成 true，回到这一页开头重播时复位。
/// 用来触发图形的生长、亮起、数字计数。
struct Replay到时<Content: View>: View {
    var 延迟: Double
    @ViewBuilder var content: (Bool) -> Content
    @Environment(\.replay时钟) private var 时钟
    @State private var 已到 = false

    var body: some View {
        content(已到)
            .task(id: 时钟) {
                if await 时钟.等到(延迟, 复位: { if 已到 { 已到 = false } }) {
                    已到 = true
                }
            }
    }
}

// MARK: - 拖影

/// 整页背景：一张封面的横向拖影铺满、放大，染上这一页的颜色，一直缓慢向左平移。
/// 没有封面时退回流动网格渐变。
struct Replay拖影背景: View {
    let 图片: CGImage?
    let 配色: Replay剧本.配色
    var 相位 = 0
    /// 主色压在封面上的浓度：越大封面越像远处的残影。
    var 染色 = 0.4
    @State private var 出现 = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let 图片 {
            GeometryReader { proxy in
                TimelineView(.animation(paused: reduceMotion)) { context in
                    let time = reduceMotion ? 0 : min(60, context.date.timeIntervalSince(出现))
                    // 画面比屏幕宽，从偏右的位置出发匀速向左移，一页的时间里走不到头
                    Image(decorative: 图片, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width * 1.8, height: proxy.size.height * 1.05)
                        .blur(radius: 2)
                        .offset(x: proxy.size.width * 0.3 - CGFloat(time) * 10)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            }
            .overlay {
                // 染色：主色压住封面原来的颜色，留一点封面的明暗
                配色.背景颜色.dropFirst().first.map { $0.opacity(染色) } ?? Color.clear
            }
            .overlay {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.25), location: 0),
                    .init(color: .clear, location: 0.25),
                    .init(color: .clear, location: 0.6),
                    .init(color: .black.opacity(0.35), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .background(.black)
        } else {
            Replay背景(配色: 配色, 相位: 相位)
        }
    }
}

// MARK: - 跑马数字

/// 大到一屏放不下的数字或文字：从屏幕右边缘进来，一开始最快，速度衰减后接上匀速，像字幕一样一直向左走、首尾相接。
/// 一屏放得下时滑到左边停住。
struct Replay跑马文字: View {
    let 文字: String
    var 字号: CGFloat = 160
    var 延迟: Double = 0.06
    @State private var 文字宽度: CGFloat = 0
    @Environment(\.replay时钟) private var 时钟
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var 标签: some View {
        Text(verbatim: 文字)
            .font(.system(size: 字号, weight: .bold))
            .lineLimit(1)
            .fixedSize()
    }

    var body: some View {
        let screen = Double(max(时钟.宽度, 1))
        let gap = 字号 * 0.55
        let loop = Double(文字宽度 + gap)
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 字号 * 1.15)
            .overlay(alignment: .topLeading) {
                GeometryReader { proxy in
                    let origin = Double(proxy.frame(in: .named(Replay时钟.坐标空间)).minX)
                    let fits = 文字宽度 <= proxy.size.width - 56
                    let copies = fits ? 1 : Int((screen / max(loop, 1)).rounded(.up)) + 1
                    let line = HStack(spacing: gap) {
                        ForEach(0..<copies, id: \.self) { _ in 标签 }
                    }
                    .fixedSize()
                    TimelineView(.animation(paused: 时钟.暂停于 != nil && 时钟.离场于 == nil)) { context in
                        let state = 状态(context.date, 屏宽: screen, 原点: origin, 容器宽度: Double(proxy.size.width), 放得下: fits, 周期: loop)
                        line
                            .offset(x: state.位移 - origin)
                            .opacity(文字宽度 > 0 ? state.透明度 : 0)
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                    }
                }
            }
            .background {
                // 量文字的宽度
                标签
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { 文字宽度 = $0 }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: 文字))
    }

    /// 返回的位移相对屏幕左边缘。
    private func 状态(_ now: Date, 屏宽: Double, 原点: Double, 容器宽度: Double, 放得下: Bool, 周期: Double) -> Replay运动.带 {
        let t = 时钟.时间(now) - 延迟
        let leaving = 时钟.离场时间(now)
        // 文字离场时很快淡掉
        // 翻页是硬切，大字不淡出
        let fade = 1.0
        let rest = 原点 + 28
        if reduceMotion {
            // 不移动：放不下时露出末尾
            let x = 放得下 ? rest : 原点 + 容器宽度 - 28 - Double(文字宽度)
            return .init(位移: x, 尾: 屏宽, 透明度: min(1, max(0, t / 0.3)) * fade)
        }
        guard t >= 0 else { return .init(位移: 屏宽, 尾: 屏宽, 透明度: 0) }
        let pan = leaving.map { Replay时钟.平移(经过: $0, 宽度: 时钟.宽度) } ?? 0
        let opacity = min(1, t / 0.12) * fade
        if 放得下 {
            return .init(位移: rest + (屏宽 - rest) * exp(-t / 0.32) - pan, 尾: 屏宽, 透明度: opacity)
        }
        // 一页的时间里大约走完一遍
        let speed = min(150, max(70, 周期 / 7.5))
        let x = Replay运动.带头(t, 屏宽: 屏宽, 停在: 0.18, 速度: speed, 时间常数: 0.4)
        return .init(位移: Replay运动.循环(x - pan, 周期: 周期), 尾: 屏宽, 透明度: opacity)
    }
}
