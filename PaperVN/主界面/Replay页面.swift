import SwiftUI

// MARK: - Today 卡片

/// Today 上的月度 Replay 卡片：只在窗口期（每月 1–7 日）显示上个月的报告，这个月什么都没有时不显示。
struct Replay今日卡片: View {
    @ObservedObject private var 中心 = Replay中心.shared
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @ObservedObject private var library = 本地资料库.shared
    @ObservedObject private var history = 游玩路径中心.shared
    @ObservedObject private var changes = 资料库更改历史.shared
    @StateObject private var 图片 = Replay图片中心()
    @State private var 显示页面 = false
    @State private var 封面配色: Replay剧本.配色?
    @Namespace private var namespace

    var body: some View {
        if let month = 中心.窗口月份(), library.已载入 || Replay中心.使用示例 {
            let report = 中心.报告(month, 包含全部类型: senkou.已解锁)
            if report.有内容 {
                let script = 中心.当前剧本(month)
                let palette = script.使用封面主色 ? (封面配色 ?? script.palette) : script.palette
                卡片(month: month, report: report, palette: palette)
                    .task(id: month) { await 中心.载入剧本(month) }
                    .task(id: "\(month.标识)-\(report.完成总数)-\(report.最常玩.count)") {
                        await 图片.载入(条目: Replay封面顺序.条目(report), 视觉小说: report.最常玩.map(\.vn))
                        封面配色 = Replay封面顺序.主图(report, 图片).flatMap {
                            Replay图片中心.主色配色($0)
                        }
                    }
                    .sheet(isPresented: $显示页面) {
                        Replay页面(月份: month, 剧本: script, 配色: palette, 报告: report, 图片: 图片)
                            .平台近全屏弹窗()
                            .弹窗缩放转场(sourceID: month.标识, in: namespace)
                    }
            }
        }
    }

    private func 卡片(month: Replay月份, report: Replay月度报告, palette: Replay剧本.配色) -> some View {
        Button {
            显示页面 = true
            中心.记下已看过(month)
        } label: {
            // 融合的流动色块，左上角是标题
            ZStack(alignment: .topLeading) {
                // Today 上一直在画，帧率低一些省电
                Replay背景(配色: palette, 最小间隔: 1 / 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Replay")
                        .font(.largeTitle.bold())
                    Text(month.标题(.current))
                        .font(.headline)
                        .opacity(0.85)
                }
                .padding(20)
            }
            .clipped()
            .frame(height: 180)
            .foregroundStyle(palette.文字颜色)
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .contentShape(.rect(cornerRadius: 28, style: .continuous))
            .animation(.easeInOut(duration: 0.8), value: palette)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: month.标识, in: namespace)
        .accessibilityHint(Text("打开Replay"))
    }
}

/// “Replay”字样：粗体紧排，纯白。
struct Replay字标: View {
    let 字号: CGFloat
    let 强调: Color

    var body: some View {
        Text(verbatim: "Replay")
            .font(.system(size: 字号, weight: .bold))
            .foregroundStyle(.white)
    }
}

/// 哪些作品的封面出现在 Replay 里，以及哪一张决定主色：最常玩的视觉小说，其次最常看、最常读的作品，再次本月完成的作品。
enum Replay封面顺序 {
    @MainActor
    static func 条目(_ report: Replay月度报告) -> [本地资料库条目] {
        var seen = Set<String>()
        var result: [本地资料库条目] = []
        let library = Dictionary(本地资料库.shared.条目.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Dictionary((report.添加 + report.完成).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func add(_ entry: 本地资料库条目?) {
            guard let entry, seen.insert(entry.id).inserted else { return }
            result.append(entry)
        }
        for item in report.最常玩 {
            let key = 本地资料库条目.视觉小说ID(item.vn)
            add(library[key] ?? known[key])
        }
        for item in report.最常看 + report.最常读 { add(library[item.作品] ?? known[item.作品]) }
        report.完成.forEach(add)
        report.添加.forEach(add)
        return result
    }

    @MainActor
    static func 主图(_ report: Replay月度报告, _ images: Replay图片中心) -> CGImage? {
        if let vn = report.最常玩.first, let image = images.封面(本地资料库条目.视觉小说ID(vn.vn)) { return image }
        for item in report.最常看 + report.最常读 {
            if let image = images.封面(item.作品) { return image }
        }
        return 条目(report).lazy.compactMap { images.封面($0.id) }.first
    }
}

/// 几张封面错开叠在一起（不旋转）。
struct Replay封面叠放: View {
    let 封面: [(CGImage?, 作品类型)]
    let 宽度: CGFloat

    var body: some View {
        if !封面.isEmpty {
            HStack(alignment: .top, spacing: -宽度 * 0.45) {
                ForEach(封面.indices, id: \.self) { index in
                    Replay封面图(图片: 封面[index].0, 类型: 封面[index].1, 圆角: 宽度 * 0.12)
                        .frame(width: 宽度)
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
                        .offset(y: CGFloat(index) * 宽度 * 0.18)
                        .zIndex(Double(封面.count - index))
                }
            }
            .accessibilityHidden(true)
        }
    }
}

// MARK: - 背景

/// 剧本配色的流动网格渐变：控制点缓慢漂移（不旋转、不出现光带）。翻页时颜色的位置换一换（硬切，不渐变过去）。
struct Replay背景: View {
    let 配色: Replay剧本.配色
    /// 第几页。每页颜色排布不同。
    var 相位 = 0
    /// 两帧之间最少隔多久；nil 按屏幕刷新率画。
    var 最小间隔: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 最小间隔, paused: reduceMotion)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate * 1.5
            MeshGradient(width: 4, height: 4, points: 控制点(time), colors: 颜色, smoothsColors: true)
        }
        .background(.black)
        .overlay {
            // 顶部压暗一点，进度条看得清
            LinearGradient(stops: [
                .init(color: .black.opacity(0.18), location: 0),
                .init(color: .clear, location: 0.22),
            ], startPoint: .top, endPoint: .bottom)
        }
    }

    /// 4×4 控制点：四角固定，边上的点沿边滑动，中间四个点各自缓慢绕圈，颜色带因此像液体一样弯曲流动。
    private func 控制点(_ t: TimeInterval) -> [SIMD2<Float>] {
        func w(_ speed: Double, _ phase: Double, _ amount: Double = 0.07) -> Float {
            Float(sin(t * speed + phase) * amount)
        }
        let a: Float = 1.0 / 3, b: Float = 2.0 / 3
        return [
            [0, 0], [a + w(0.19, 0.3), 0], [b + w(0.23, 1.7), 0], [1, 0],
            [0, a + w(0.17, 2.2)], [a + w(0.21, 0.9, 0.1), a + w(0.18, 3.1, 0.1)], [b + w(0.16, 4.0, 0.1), a + w(0.22, 1.4, 0.1)], [1, a + w(0.2, 5.1)],
            [0, b + w(0.18, 0.6)], [a + w(0.2, 2.8, 0.1), b + w(0.17, 5.5, 0.1)], [b + w(0.24, 3.6, 0.1), b + w(0.19, 0.2, 0.1)], [1, b + w(0.16, 2.5)],
            [0, 1], [a + w(0.22, 4.4), 1], [b + w(0.18, 1.1), 1], [1, 1],
        ]
    }

    /// 主色一整片，中间一条互补色的“液带”斜穿过去，和主色融在一起（像 Apple Replay 橙色里流着一道青色）。
    /// 每页液带走向不同，换页时渐变过去。
    private var 颜色: [Color] {
        let stops = 配色.背景颜色
        let deep = stops.first ?? .black
        let v = stops.count > 1 ? stops[stops.count / 2] : deep
        let g = v.mix(with: stops.last ?? v, by: 0.6)
        let d = v.mix(with: deep, by: 0.4)
        let f = 配色.强调颜色.mix(with: v, by: 0.3)
        let layouts: [[Color]] = [
            [v, v, g, f,  v, g, f, v,  f, f, v, v,  v, v, v, d],
            [v, f, v, v,  g, f, v, v,  v, v, f, g,  d, v, v, f],
            [f, v, v, v,  v, f, g, v,  v, v, f, v,  v, d, v, f],
            [v, v, f, v,  v, g, v, f,  f, v, v, v,  v, f, v, d],
        ]
        return layouts[((相位 % layouts.count) + layouts.count) % layouts.count]
    }
}

// MARK: - 页面

/// 月度 Replay：像故事一样一页页自动播放。轻点右侧下一页、左侧上一页，按住暂停，也可以左右轻扫。没有内容的页面不显示。
/// 翻页像镜头向右平移：旧页的内容向左匀加速离开，新页的内容紧跟着从右边进来（见 Replay风格.swift 里运动的规矩）。
struct Replay页面: View {
    let 月份: Replay月份
    let 剧本: Replay剧本
    let 配色: Replay剧本.配色
    let 报告: Replay月度报告
    @ObservedObject var 图片: Replay图片中心

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @作品列表标题偏好读取 private var 标题偏好
    @State private var 作品内容: [String: 作品列表行内容] = [:]
    @State private var 主题曲: Replay主题曲?
    @State private var 系列: Replay系列补全?
    @State private var 关键词: [String] = []
    @State private var 当前页 = 0
    @State private var 分享图: Image?
    /// 这一页开始播放的时间（暂停时往后推）。第一页等弹窗展开后再开始。
    @State private var 开始 = Date.now.addingTimeInterval(0.4)
    @State private var 暂停于: Date?
    @State private var 按下于: Date?
    /// 这一页开始收尾（画面做离场动作）的时刻；自动翻页前 0.5 秒设上，翻页时清掉。
    @State private var 收尾于: Date?
    @State private var 屏幕高度: CGFloat = 852

    /// 最常玩、评分各有两页：先用画面和一句话铺垫（前奏），再揭晓主角。
    /// 动画、漫画不做“最常看/最常读”：按本月话数排，集数多的作品天然排第一，说明不了什么。
    private enum 页: Hashable {
        case 封面, 作品, 时长, 日历, 最常玩前奏, 最常玩
        case 分布, 关键词, 评分, 评分最高, 主题曲, 系列, 分享
    }

    private var 页面: [页] {
        var pages: [页] = [.封面]
        if 报告.添加总数 + 报告.完成总数 > 0 { pages.append(.作品) }
        if 报告.游玩秒数 > 0 { pages.append(.时长) }
        if 报告.活跃天数 > 0 { pages.append(.日历) }
        if !报告.最常玩.isEmpty { pages += [.最常玩前奏, .最常玩] }
        if 报告.类型分布.count > 1 { pages.append(.分布) }
        if 关键词.count >= 2 { pages.append(.关键词) }
        if 报告.评分 != nil { pages += [.评分, .评分最高] }
        if 主题曲 != nil { pages.append(.主题曲) }
        if 系列 != nil { pages.append(.系列) }
        pages.append(.分享)
        return pages
    }

    /// 每页停留的秒数；最后一页不自动结束。每页只说一件事，停留得短，动画本身不赶。
    /// 画面大约 1 秒落定，之后留不到两秒就进下一页（实测 Apple 每页 2–3 秒），不让画面停着干等。
    /// 日历逐日亮起、时长大数字走过、主题曲从墙里放大这几页本身动得久，留得长一些。
    private func 时长(_ page: 页) -> TimeInterval {
        switch page {
        case .最常玩前奏, .最常玩, .评分, .评分最高: 3
        case .日历, .时长: 4
        case .主题曲: 4.5
        case .分享: .infinity
        default: 3.5
        }
    }

    private var 文案: Replay剧本.文案? { 剧本.当前文案() }

    var body: some View {
        let pages = 页面
        let index = min(当前页, pages.count - 1)
        let page = pages[index]
        NavigationStack {
            GeometryReader { proxy in
                let clock = Replay时钟(开始: 开始, 暂停于: 暂停于, 离场于: 收尾于, 宽度: proxy.size.width)
                // 翻页是硬切：上一页瞬间换成这一页，不叠加、不淡出；离场动作在页内收尾时做完
                ZStack {
                    场景(page)
                    内容(page)
                        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .leading)
                        .padding(.horizontal, 28)
                        .padding(.top, 56)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement(children: .contain)
                }
                .id(page)
                .environment(\.replay时钟, clock)
                .transition(.identity)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { 屏幕高度 = $0 }
                .coordinateSpace(.named(Replay时钟.坐标空间))
                .contentShape(.rect)
                .gesture(触摸(宽度: proxy.size.width))
            }
            .overlay(alignment: .top) { 进度条(总数: pages.count, 序号: index, 本页: page) }
            .background {
                // 背景跟着翻页硬切
                背景层(page, index)
                    .ignoresSafeArea()
            }
            .foregroundStyle(配色.文字颜色)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Label("关闭", systemImage: "xmark")
                    }
                }
            }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityAction(named: Text("下一页")) { 前往(当前页 + 1) }
        .accessibilityAction(named: Text("上一页")) { 前往(当前页 - 1) }
        .task(id: "\(index)-\(暂停于 == nil)") { await 自动翻页(page) }
        .task { await 载入作品标题() }
        .task { await 载入附加内容() }
    }

    /// 分段换颜色：开场与“这个月”一段、排行一段、其余一段，每段一种对比鲜明的颜色。
    /// 揭晓主角的那几页用主角封面的颜色，背景里留着它的残影。
    private func 页配色(_ index: Int) -> Replay剧本.配色 {
        let pages = 页面
        let page = pages[min(index, pages.count - 1)]
        if let key = 主角作品(page), let palette = 图片.主色[key] {
            return palette
        }
        let section: Int = switch page {
        case .封面, .作品, .时长, .日历, .分享: 0
        case .最常玩前奏, .最常玩: 1
        default: 2
        }
        return Replay图片中心.段落配色(配色, 段: section)
    }

    /// 这一页的主角作品（决定颜色与背景残影）。
    private func 主角作品(_ page: 页) -> String? {
        switch page {
        case .最常玩前奏, .最常玩: 报告.最常玩.first.map { 本地资料库条目.视觉小说ID($0.vn) }
        case .评分最高: 报告.评分?.最高作品
        default: nil
        }
    }

    // MARK: 播放

    private func 前往(_ target: Int) {
        let pages = 页面
        guard target != 当前页 else { return }
        guard pages.indices.contains(target) else {
            // 第一页再往前：从头播放这一页
            if target < 0 {
                开始 = Date.now.addingTimeInterval(0.1)
                暂停于 = nil
            }
            return
        }
        // 硬切：新页从头开始，上一页不再留着
        收尾于 = nil
        当前页 = target
        开始 = Date.now
        暂停于 = nil
    }

    /// 按下就暂停；很快松开算轻点（左侧三分之一上一页，其余下一页），左右轻扫翻页，向下轻扫关闭，按住后松开继续播放。
    private func 触摸(宽度 width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard 按下于 == nil else { return }
                按下于 = .now
                设置暂停(true)
            }
            .onEnded { value in
                let held = 按下于.map { Date.now.timeIntervalSince($0) } ?? 0
                按下于 = nil
                设置暂停(false)
                let dx = value.translation.width, dy = value.translation.height
                if abs(dx) > 60, abs(dx) > abs(dy) {
                    前往(当前页 + (dx < 0 ? 1 : -1))
                } else if dy > 120, dy > abs(dx) * 1.5 {
                    // 这个手势会挡住弹窗自带的下拉关闭，向下轻扫时自己关闭
                    dismiss()
                } else if held < 0.3, abs(dx) < 12, abs(dy) < 12 {
                    前往(value.location.x < width * 0.3 ? 当前页 - 1 : 当前页 + 1)
                }
            }
    }

    private func 设置暂停(_ pressing: Bool) {
        if pressing {
            if 暂停于 == nil { 暂停于 = .now }
        } else if let paused = 暂停于 {
            开始 = 开始.addingTimeInterval(Date.now.timeIntervalSince(paused))
            暂停于 = nil
        }
    }

    /// 旁白开着时不自动翻页，用“下一页”操作翻。
    private func 自动翻页(_ page: 页) async {
        guard 暂停于 == nil, !voiceOver else { return }
        let remaining = 时长(page) - Date.now.timeIntervalSince(开始)
        guard remaining.isFinite else { return }
        // 翻页前最后 0.5 秒是收尾：画面做完离场动作（飞走、落下），然后硬切到下一页
        let ending = reduceMotion ? 0 : min(Replay时钟.收尾时长, max(0, remaining))
        if 收尾于 == nil {
            try? await Task.sleep(for: .seconds(max(0, remaining - ending)))
            guard !Task.isCancelled, 暂停于 == nil else { return }
            if ending > 0 { 收尾于 = .now }
        }
        let left = 收尾于.map { Replay时钟.收尾时长 - Date.now.timeIntervalSince($0) } ?? 0
        try? await Task.sleep(for: .seconds(max(0, left)))
        guard !Task.isCancelled, 暂停于 == nil else { return }
        前往(当前页 + 1)
    }

    private func 进度条(总数 count: Int, 序号 index: Int, 本页 page: 页) -> some View {
        TimelineView(.animation(paused: 暂停于 != nil)) { context in
            let elapsed = (暂停于 ?? context.date).timeIntervalSince(开始)
            let duration = 时长(page)
            let current = duration.isFinite ? min(1, max(0, elapsed / duration)) : 1
            VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(0..<count, id: \.self) { item in
                    GeometryReader { proxy in
                        Capsule()
                            .fill(.white.opacity(0.22))
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(.white)
                                    .frame(width: proxy.size.width * (item < index ? 1 : item > index ? 0 : current))
                            }
                    }
                    .frame(height: 3)
                }
            }
            // 每页都有的标签：左边 Replay，右边月份
            HStack {
                Text(verbatim: "Replay")
                    .font(.headline)
                Spacer()
                Text(月份.标题(.current))
                    .font(.subheadline.weight(.semibold))
            }
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 3)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .accessibilityHidden(true)
    }

    // MARK: 各页

    private var 风格: Replay风格 { Replay风格(剧本: 剧本) }

    @ViewBuilder
    private func 背景层(_ page: 页, _ index: Int) -> some View {
        // 揭晓主角的页面：主角封面的残影铺在背景里，染上它的颜色
        if 风格 == .拖影, let key = 主角作品(page), [.最常玩, .评分最高].contains(page),
           let ghost = 图片.拖影[key] {
            Replay拖影背景(图片: ghost, 配色: 页配色(index), 相位: index, 染色: 0.72)
                .id(key)
        } else {
            Replay背景(配色: 页配色(index), 相位: index)
        }
    }

    /// 本月经手的作品封面（有图片的在前；都没有图片时用占位）。
    private var 月封面: [Replay封面] {
        let entries = Replay封面顺序.条目(报告)
        let shown = entries.compactMap { entry in 图片.卡片图(entry.id).map { ($0 as CGImage?, entry.类型) } }
        return shown.isEmpty ? entries.map { (nil, $0.类型) } : shown
    }

    private func 封面(_ key: String?, _ type: 作品类型) -> Replay封面 {
        (key.flatMap { 图片.卡片图($0) }, type)
    }

    /// 整屏的画面，在文字后面。
    @ViewBuilder
    private func 场景(_ page: 页) -> some View {
        switch page {
        case .封面:
            let streaks = Replay封面顺序.条目(报告).compactMap { 图片.拖影[$0.id] }
            Replay场景 { g, size, t, l in g.replay开场(streaks, size: size, t: t, leaving: l) }
        case .作品:
            let covers = 月封面
            Replay场景 { g, size, t, l in g.replay封面河(covers, size: size, t: t, leaving: l) }
        case .时长:
            // 时长只算视觉小说，墙也只用这个月玩过的视觉小说
            let covers = 游玩封面
            Replay场景 { g, size, t, l in g.replay封面墙(covers, size: size, t: t, leaving: l, 起始: 0.3, 顶部: size.height * 0.6) }
        case .最常玩前奏:
            let maximum = max(报告.最常玩.first?.秒数 ?? 1, 1)
            let items = 报告.最常玩.map { (封面: 封面(本地资料库条目.视觉小说ID($0.vn), .visualNovel), 权重: $0.秒数 / maximum) }
            let tops = Set(报告.最常玩.map { 本地资料库条目.视觉小说ID($0.vn) })
            let others = Replay封面顺序.条目(报告).filter { !tops.contains($0.id) }.compactMap { entry in 图片.卡片图(entry.id).map { ($0 as CGImage?, entry.类型) } }
            Replay场景 { g, size, t, l in g.replay升起(items, 陪衬: others, size: size, t: t, leaving: l) }
        case .最常玩, .评分最高:
            let type: 作品类型 = page == .最常玩 ? .visualNovel : 已知条目(作品: 报告.评分?.最高作品 ?? "")?.类型 ?? .visualNovel
            let cover = 封面(主角作品(page), type)
            Replay场景 { g, size, t, l in g.replay主角(cover, size: size, t: t, leaving: l, 中心高度: size.height * 0.4) }
        case .关键词:
            let words = 关键词
            Replay场景 { g, size, t, l in g.replay关键词(words, size: size, t: t, leaving: l, 顶部: size.height * 0.24) }
        case .评分:
            if let rating = 报告.评分 {
                let accent = 配色.强调颜色
                Replay场景 { g, size, t, l in g.replay评分柱(平均: rating.平均 / 10, 强调: accent, size: size, t: t, leaving: l) }
            }
        case .主题曲:
            if let 主题曲 {
                Replay封面墙放大(封面: 月封面, 主图中心高度: 屏幕高度 * 0.38) {
                    if let artwork = 主题曲.歌曲.封面 {
                        AsyncImage(url: artwork) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Rectangle().fill(.white.opacity(0.12))
                        }
                    } else {
                        Rectangle().fill(.white.opacity(0.12))
                            .overlay { Image(systemName: "music.note").font(.largeTitle).opacity(0.6) }
                    }
                }
                .ignoresSafeArea()
            }
        case .日历, .分布, .系列, .分享:
            Color.clear
        }
    }

    /// 这个月玩过的视觉小说的封面（玩得久的在前）；一部都没有图片时用本月作品。
    private var 游玩封面: [Replay封面] {
        let played = 报告.最常玩.compactMap { 图片.卡片图(本地资料库条目.视觉小说ID($0.vn)).map { ($0 as CGImage?, 作品类型.visualNovel) } }
        return played.isEmpty ? 月封面.filter { $0.1 == .visualNovel } : played
    }

    @ViewBuilder
    private func 内容(_ page: 页) -> some View {
        switch page {
        case .封面: 封面页
        case .作品: 作品页
        case .时长: 时长页
        case .日历: 日历页
        case .最常玩前奏: 一句话页("有一部作品，你玩得最久。")
        case .最常玩:
            if let first = 报告.最常玩.first {
                主角页(标签: "本月最常玩", 作品: 本地资料库条目.视觉小说ID(first.vn), vn: first.vn, 备用标题: nil, 说明: 游玩路径统计.时长文本(first.秒数))
            }
        case .分布: 分布页
        case .关键词: 关键词页
        case .评分: if let rating = 报告.评分 { 评分页(rating) }
        case .评分最高:
            if let rating = 报告.评分 {
                主角页(标签: "评分最高", 作品: rating.最高作品, vn: nil, 备用标题: rating.最高标题,
                     说明: (Double(rating.最高分) / 10).formatted(.number.precision(.fractionLength(1))))
            }
        case .主题曲: if let 主题曲 { 主题曲页(主题曲) }
        case .系列: if let 系列 { 系列页(系列) }
        case .分享: 分享页
        }
    }

    private var 渐变: LinearGradient {
        // 文字一律纯白，不做渐变
        LinearGradient(colors: [.white, .white], startPoint: .top, endPoint: .bottom)
    }

    private func 小标题(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .opacity(0.85)
    }

    /// 前奏页：左上角一句话，画面在后面。
    private func 一句话页(_ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading) {
            Text(text)
                .font(.title.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .replay入场(0.05)
            Spacer()
        }
        .padding(.top, 12)
    }

    /// 揭晓页：主角封面在画面中间，左下角是标签、作品名和数字。
    private func 主角页(标签: LocalizedStringKey, 作品 key: String, vn: String?, 备用标题: String?, 说明: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer()
            // 实测 Apple：主角还在减速时（入场约 0.2 秒）文字就开始出现
            小标题(标签)
                .replay入场(0.2)
            主角标题(作品: key, vn: vn, 备用标题: 备用标题)
                .replay入场(0.26)
            Text(verbatim: 说明)
                .font(.headline)
                .monospacedDigit()
                .opacity(0.85)
                .replay入场(0.32)
        }
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func 主角标题(作品 key: String, vn: String?, 备用标题: String?) -> some View {
        if let entry = vn.flatMap({ 已知条目(vn: $0) }) ?? 已知条目(作品: key) {
            多语言列表文本(作品列表行内容(entry, 标题: 标题偏好).主标题, 层级: .大标题)
                .lineLimit(3)
        } else if let vn, let title = 作品内容[vn]?.主标题 {
            多语言列表文本(title, 层级: .大标题)
                .lineLimit(3)
        } else if let 备用标题 {
            Text(verbatim: 备用标题)
                .font(.title.bold())
                .lineLimit(3)
        } else {
            // 标题还没读到（或读取失败）时显示占位，不露出 VNDB 编号
            Text(verbatim: "Visual Novel Title")
                .font(.title.bold())
                .redacted(reason: .placeholder)
        }
    }

    private var 封面页: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer()
            // 字标最大、离镜头最近，滑得最远；月份和一句话跟在后面
            Replay字标(字号: 84, 强调: 配色.强调颜色)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .replay入场(0.06, 方式: .右滑, 距离: 180, 时间常数: 0.36)
            Text(月份.标题(.current))
                .font(.largeTitle.bold())
                .minimumScaleFactor(0.6)
                .lineLimit(2)
                .replay入场(0.08, 方式: .右滑, 距离: 110, 时间常数: 0.32)
            Text(文案?.cover ?? String(localized: "这个月，你和这些故事一起度过。"))
                .font(.title3)
                .opacity(0.9)
                .padding(.top, 8)
                .replay入场(0.16, 方式: .右滑)
        }
    }

    private var 作品页: some View {
        VStack(alignment: .leading) {
            Text("这个月你投入了\(作品块条目.count)部作品。")
                .font(.title.weight(.semibold))
                .replay入场(0.05)
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 40) {
                大数字(Double(报告.添加总数), 说明: "加入资料库", 延迟: 0.5)
                大数字(Double(报告.完成总数), 说明: "已完成", 延迟: 0.58)
            }
        }
        .padding(.top, 12)
    }

    /// 本月加入与完成的作品（去重，加入的在前）。
    private var 作品块条目: [本地资料库条目] {
        var seen = Set<String>()
        return (报告.添加 + 报告.完成).filter { seen.insert($0.id).inserted }
    }

    /// 热力图：一天一格，颜色越深这天投入越多，一格格亮起来。
    private var 日历页: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("这个月有\(报告.活跃天数)天和故事在一起。")
                .font(.title.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .replay入场(0.05)
            Spacer()
            Replay活跃日历(月份: 月份, 每日: 报告.每日, 强调: 配色.强调颜色, 起始延迟: 0.4)
                .replay入场(0.1, 方式: .上升, 距离: 160, 时间常数: 0.3, 淡出: 0.25)
            Text("颜色越深，这一天投入越多。")
                .font(.footnote)
                .opacity(0.7)
                .replay入场(0.25)
            Spacer()
        }
        .padding(.top, 12)
    }

    private var 时长页: some View {
        VStack(alignment: .leading, spacing: 12) {
            小标题("你玩了")
                .replay入场(0.06)
            // 时长大到一屏放不下，像字幕一样从右往左走
            Replay跑马文字(文字: 游玩路径统计.时长文本(报告.游玩秒数), 字号: 150, 延迟: 0.06 + Replay时钟.文字等待)
                .padding(.horizontal, -28)
            if let change = 报告.时长变化 {
                Text(时长变化文本(change))
                    .font(.title3.weight(.semibold))
                    .replay入场(0.4)
            }
            Spacer()
        }
        .padding(.top, 40)
    }

    private var 分布页: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("类型分布")
                .font(.title.weight(.semibold))
                .replay入场(0.05)
            Spacer()
            // 每种类型一列封面，从地下顶上来
            Replay类型列(列们: 报告.类型分布.map { item in
                .init(类型: item.类型, 数量: item.添加, 封面: 类型封面(item.类型))
            })
            .frame(height: 屏幕高度 * 0.5)
        }
        .padding(.top, 12)
    }

    /// 某种类型这个月经手的作品封面（没有图片的不要，全都没有时由画面画占位）。
    private func 类型封面(_ type: 作品类型) -> [(CGImage?, 作品类型)] {
        Replay封面顺序.条目(报告)
            .filter { $0.类型 == type }
            .compactMap { entry in 图片.卡片图(entry.id).map { ($0 as CGImage?, type) } }
    }

    private var 关键词页: some View {
        VStack(alignment: .leading) {
            小标题("本月关键词")
                .replay入场(0.06)
            Spacer()
        }
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: 关键词.formatted(.list(type: .and))))
    }

    private func 评分页(_ rating: Replay月度报告.评分统计) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("你给\(rating.数量)部作品打了分。")
                .font(.title.weight(.semibold))
                .replay入场(0.05)
            Replay计数文本(值: rating.平均 / 10, 格式: { $0.formatted(.number.precision(.fractionLength(1))) }, 延迟: 0.25 + Replay时钟.文字等待)
                .font(.system(size: 150, weight: .bold))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(.top, 24)
                .replay入场(0.25)
            小标题("平均评分")
                .replay入场(0.3)
            Spacer()
        }
        .padding(.top, 12)
    }

    private func 主题曲页(_ value: Replay主题曲) -> some View {
        let reveal = Replay封面墙放大<EmptyView>.放大
        return VStack(alignment: .leading, spacing: 6) {
            Spacer()
            小标题("本月的主题曲")
                .replay入场(reveal + 0.2)
            Text(verbatim: value.歌曲.曲名)
                .font(.title.weight(.bold))
                .lineLimit(2)
                .replay入场(reveal + 0.28)
            Text(verbatim: value.歌曲.歌手)
                .font(.headline)
                .opacity(0.85)
                .lineLimit(1)
                .replay入场(reveal + 0.34)
            作品标题(value.作品)
                .opacity(0.75)
                .replay入场(reveal + 0.4)
            if let link = value.歌曲.链接 {
                Link(destination: link) {
                    Label("在Apple Music中打开", systemImage: "music.note")
                        .font(.headline)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.white.opacity(0.18), in: .capsule)
                }
                .padding(.top, 10)
                .replay入场(reveal + 0.5)
            }
        }
        .padding(.bottom, 12)
    }

    private func 系列页(_ value: Replay系列补全) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("这个系列还有\(value.未添加.count)部作品不在资料库中。")
                .font(.title.weight(.semibold))
                .replay入场(0.05)
            Spacer()
            // 完成的作品落下，后面画出还空着的位置
            Replay空位(已完成: (图片.卡片图(value.已完成.id), value.已完成.类型), 空位: value.未添加.map(\.类型))
                .frame(height: 200)
            小标题("系列补全")
                .replay入场(0.3)
            作品标题(value.已完成)
                .replay入场(0.36)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(value.未添加.prefix(3).enumerated()), id: \.element.id) { index, entry in
                    作品标题(entry, 层级: .副标题)
                        .opacity(0.8)
                        .replay入场(0.6 + Double(index) * 0.18)
                }
            }
        }
        .padding(.vertical, 12)
    }

    /// 最后一页：要共享的那张卡片本身，不加别的画面。
    private var 分享页: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 8)
            分享卡片
                .frame(width: 270, height: 480)
                .scaleEffect(0.82)
                .frame(width: 222, height: 394)
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 28, y: 14)
                .accessibilityHidden(true)
                .replay入场(0.04, 方式: .上升, 距离: 520, 时间常数: 0.32, 淡出: 0.25)
            if let image = 分享图 {
                ShareLink(item: image, preview: SharePreview(Text(verbatim: "Replay"), image: image)) {
                    Label("共享", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 13)
                        .background(.white.opacity(0.2), in: .capsule)
                }
                .replay入场(0.3)
            }
            Text(文案?.closing ?? String(localized: "下个月见。"))
                .font(.title3.weight(.semibold))
                .replay入场(0.38)
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity)
        // 进入这一页时才渲染分享图，封面载入后再渲染一次
        .task(id: 图片.图片.count) { 分享图 = 分享图片(分享卡片) }
    }

    private var 分享卡片: Replay分享卡片 {
        Replay分享卡片(
            月份: 月份, 配色: 配色, 报告: 报告,
            主图: Replay封面顺序.主图(报告, 图片),
            封面: Replay封面顺序.条目(报告).prefix(4).map { (图片.封面($0.id), $0.类型) },
            主标题: 分享主标题
        )
    }

    /// 分享图上的代表作品：最常玩、最常看、最常读里的第一部，再次本月完成的第一部。
    private var 分享主标题: 标题工具.标题结果? {
        if let vn = 报告.最常玩.first?.vn {
            if let entry = 已知条目(vn: vn) { return 作品列表行内容(entry, 标题: 标题偏好).主标题 }
            return 作品内容[vn]?.主标题
        }
        if let item = (报告.最常看 + 报告.最常读).first {
            if let entry = 已知条目(作品: item.作品) { return 作品列表行内容(entry, 标题: 标题偏好).主标题 }
            return .init(text: item.标题, isJapanese: false)
        }
        return 报告.完成.first.map { 作品列表行内容($0, 标题: 标题偏好).主标题 }
    }

    @MainActor
    private func 分享图片(_ card: Replay分享卡片) -> Image? {
        let renderer = ImageRenderer(content: card.frame(width: 270, height: 480).environment(\.colorScheme, .dark))
        renderer.scale = 4
        guard let image = renderer.cgImage else { return nil }
        return Image(decorative: image, scale: 4)
    }

    // MARK: 组件

    private func 大数字(_ value: Double, 说明: LocalizedStringKey, 延迟: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Replay计数文本(值: value, 延迟: 延迟 + Replay时钟.文字等待 + 0.06)
                .font(.system(size: 104, weight: .bold))
                .foregroundStyle(渐变)
            Text(说明)
                .font(.headline)
                .opacity(0.85)
        }
        .replay入场(延迟, 距离: 120, 时间常数: 0.32, 淡出: 0.25)
    }

    private func 时长变化文本(_ change: Double) -> String {
        let percent = 中西文间距.去除空格(abs(change).formatted(.percent.precision(.fractionLength(0))))
        if abs(change) < 0.005 { return String(localized: "和上个月差不多。") }
        return change > 0
            ? String(localized: "比上个月多\(percent)。")
            : String(localized: "比上个月少\(percent)。")
    }

    @ViewBuilder
    private func 作品标题(_ entry: 本地资料库条目, 层级: 多语言列表文字层级 = .主标题) -> some View {
        let content = 作品列表行内容(entry, 标题: 标题偏好)
        多语言列表文本(content.主标题, 层级: 层级)
            .lineLimit(2)
    }

    @ViewBuilder
    private func 视觉小说标题(_ vnID: String) -> some View {
        if let entry = 已知条目(vn: vnID) {
            作品标题(entry)
        } else if let title = 作品内容[vnID]?.主标题 {
            多语言列表文本(title, 层级: .主标题)
                .lineLimit(2)
        } else {
            // 标题还没读到（或读取失败）时显示占位，不露出 VNDB 编号
            Text(verbatim: "Visual Novel Title")
                .font(.callout.weight(.semibold))
                .redacted(reason: .placeholder)
        }
    }

    /// 资料库或本月报告里的作品（已经从资料库删除的作品在报告里可能还有）。
    private func 已知条目(作品 id: String) -> 本地资料库条目? {
        let known = 报告.添加 + 报告.完成
        // 示例数据不混入自己的资料库
        if Replay中心.使用示例 { return known.first { $0.id == id } }
        return 本地资料库.shared.条目(id: id) ?? known.first { $0.id == id }
    }

    private func 已知条目(vn vnID: String) -> 本地资料库条目? {
        let known = 报告.添加 + 报告.完成
        if Replay中心.使用示例 { return known.first { $0.平台ID[.vndb] == vnID } }
        return 本地资料库.shared.条目.first { $0.平台ID[.vndb] == vnID }
            ?? known.first { $0.平台ID[.vndb] == vnID }
    }

    // MARK: 载入

    /// 最常玩里不在资料库中的视觉小说（例如已经从资料库删除）从 VNDB 读标题。
    private func 载入作品标题() async {
        let ids = 报告.最常玩.map(\.vn).filter { 已知条目(vn: $0) == nil && 作品内容[$0] == nil }
        guard !ids.isEmpty, let items = try? await VNDB探索服务.shared.视觉小说(编号: ids) else { return }
        for item in items { 作品内容[item.id] = 作品列表行内容(item, 标题: 标题偏好) }
    }

    /// 关键词、主题曲（只有动画，需要 PaperVN Senkou）与系列补全需要读取网络，读到了才加上这几页。
    private func 载入附加内容() async {
        async let words = Replay关键词.查找(报告)
        #if DEBUG
        if Replay中心.使用示例 {
            let value = await words
            关键词 = value
            return
        }
        #endif
        async let song = 报告.包含全部类型 ? Replay主题曲.查找(报告.完成) : nil
        async let series = Replay系列补全.查找(报告.完成)
        let (wordsValue, songValue, seriesValue) = await (words, song, series)
        关键词 = wordsValue
        主题曲 = songValue
        系列 = seriesValue
    }
}

/// 分享用的竖版卡片（9:16）。只有月份、几个数字和不受限的封面，不放 App 名。
struct Replay分享卡片: View {
    let 月份: Replay月份
    let 配色: Replay剧本.配色
    let 报告: Replay月度报告
    let 主图: CGImage?
    let 封面: [(CGImage?, 作品类型)]
    let 主标题: 标题工具.标题结果?

    var body: some View {
        ZStack {
            LinearGradient(colors: 配色.背景颜色, startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Replay字标(字号: 34, 强调: 配色.强调颜色)
                    Text(月份.标题(.current))
                        .font(.title3.weight(.bold))
                }
                if let 主图 {
                    Image(decorative: 主图, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 140)
                        .clipShape(.rect(cornerRadius: 14, style: .continuous))
                }
                if let 主标题 {
                    多语言列表文本(主标题, 层级: .主标题)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 8) {
                    if 报告.游玩秒数 > 0 {
                        数据行("gamecontroller", 游玩路径统计.时长文本(报告.游玩秒数))
                    }
                    if let anime = 报告.进度(.anime) {
                        数据行(作品类型.anime.symbolName, String(localized: "Replay动画话数", defaultValue: "看了\(anime.话)话"))
                    }
                    if let reading = 阅读总数文本 {
                        数据行(作品类型.manga.symbolName, reading)
                    }
                    if 报告.完成总数 > 0 {
                        数据行("checkmark.circle", String(localized: "完成了\(报告.完成总数)部作品"))
                    }
                    if 报告.活跃天数 > 0 {
                        数据行("calendar", String(localized: "活跃\(报告.活跃天数)天"))
                    }
                }
                if 封面.count > 1 {
                    Replay封面叠放(封面: Array(封面.dropFirst()), 宽度: 40)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(配色.文字颜色)
    }

    /// 漫画、轻小说本月读了多少（话、卷分开算）。
    private var 阅读总数文本: String? {
        let chapters = (报告.进度(.manga)?.话 ?? 0) + (报告.进度(.lightNovel)?.话 ?? 0)
        let volumes = (报告.进度(.manga)?.卷 ?? 0) + (报告.进度(.lightNovel)?.卷 ?? 0)
        guard chapters + volumes > 0 else { return nil }
        return 阅读文本(话: chapters, 卷: volumes)
    }

    private func 阅读文本(话 chapters: Int, 卷 volumes: Int) -> String {
        switch (chapters > 0, volumes > 0) {
        case (true, true): String(localized: "读了\(chapters)话、\(volumes)卷")
        case (false, true): String(localized: "读了\(volumes)卷")
        default: String(localized: "读了\(chapters)话")
        }
    }

    private func 数据行(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(配色.强调颜色)
        }
        .font(.subheadline.weight(.semibold))
    }
}

// MARK: - 附加内容

/// 本月关键词：本月完成与最常玩、最常看的作品里出现最多的标签。视觉小说用 VNDB 的内容标签（不含剧透与性内容），
/// 动画、漫画、轻小说用 AniList 的类型与标签（不含剧透与成人标签）。
enum Replay关键词 {
    @MainActor
    static func 查找(_ report: Replay月度报告) async -> [String] {
        #if DEBUG
        if Replay中心.使用示例 {
            return ["时间循环", "悬疑", "科幻", "群像剧", "反转", "多结局"]
        }
        #endif
        var weights: [String: Double] = [:]
        let vnIDs = Array(Set(report.最常玩.map(\.vn) + report.完成.compactMap { $0.类型 == .visualNovel ? $0.平台ID[.vndb] : nil })).prefix(12)
        if !vnIDs.isEmpty, let items = try? await VNDB探索服务.shared.视觉小说(编号: Array(vnIDs)) {
            for item in items {
                for tag in item.tags ?? [] where tag.spoiler == 0 && tag.lie != true && tag.category == "cont" && tag.rating >= 2 {
                    let value = 视觉小说标签(id: tag.id, name: tag.name, rating: tag.rating, spoiler: tag.spoiler, lie: tag.lie, category: tag.category)
                    weights[VNDB标签人工翻译.界面译文(for: value) ?? tag.name, default: 0] += tag.rating
                }
            }
        }
        if report.包含全部类型 {
            let others = (report.最常看.map(\.作品) + report.最常读.map(\.作品) + report.完成.filter { $0.类型 != .visualNovel }.map(\.id))
            let library = Dictionary(本地资料库.shared.条目.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for key in Array(Set(others)).prefix(6) {
                guard let entry = library[key] ?? report.完成.first(where: { $0.id == key }), let mal = entry.myAnimeList,
                      let detail = try? await 作品详情服务.shared.详情(kind: mal.kind, malID: mal.id, accessToken: nil) else { continue }
                for tag in detail.标签 where !tag.是剧透 && !tag.是成人 {
                    weights[AniList标签.显示名称(tag.名称), default: 0] += Double(tag.相关度 ?? 60) / 30
                }
            }
        }
        return weights.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(6).map(\.key)
    }
}

/// 本月完成的动画里，第一首在 Apple Music 中找到的片头曲（只用主题曲映射，不现场匹配）。
struct Replay主题曲 {
    let 作品: 本地资料库条目
    let 歌曲: AppleMusic主题曲匹配.候选

    static func 查找(_ finished: [本地资料库条目]) async -> Replay主题曲? {
        for entry in finished.filter({ $0.类型 == .anime }).prefix(3) {
            guard let malID = entry.malID,
                  let detail = try? await 作品详情服务.shared.详情(kind: .anime, malID: malID, accessToken: nil) else { continue }
            let songs = detail.主题曲.filter { $0.种类 == .片头曲 } + detail.主题曲.filter { $0.种类 == .片尾曲 }
            for song in songs {
                if case .歌曲(let candidate)? = 主题曲映射.查找(song.id) {
                    return .init(作品: entry, 歌曲: candidate)
                }
            }
        }
        return nil
    }
}

/// 本月完成的作品里，第一部所在系列还有作品不在资料库中的。和加入资料库时的提醒一样，选过“忽略”的系列不算。
struct Replay系列补全 {
    let 已完成: 本地资料库条目
    let 未添加: [本地资料库条目]

    static func 查找(_ finished: [本地资料库条目]) async -> Replay系列补全? {
        for entry in finished.prefix(4) {
            let result: 系列补全.结果?
            if entry.类型 == .visualNovel, let vnID = entry.平台ID[.vndb] {
                result = await 系列补全.检查(vnID: vnID)
            } else if entry.类型 != .visualNovel, let mal = entry.myAnimeList {
                result = await 系列补全.检查(kind: mal.kind, malID: mal.id, 作品键: entry.id, 类型: entry.类型, accessToken: nil)
            } else {
                result = nil
            }
            if let result, !result.作品.isEmpty {
                return .init(已完成: entry, 未添加: result.作品.map(\.条目))
            }
        }
        return nil
    }
}
