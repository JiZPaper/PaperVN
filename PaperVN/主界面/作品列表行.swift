import SwiftUI

// MARK: - 场景与信息

// MARK: - 设置中心

// MARK: - 行内容

// MARK: - 行

/// 资料库、搜索结果、制作人员与会社的作品行：封面、标题和副标题固定，其余信息按该处的列表信息设置显示。
struct 作品列表行<Cover: View>: View {
    let 场景: 作品列表场景
    let 内容: 作品列表行内容
    /// 设置页面的预览直接传入正在编辑的配置与样式；其他地方读取已存储的设置。
    private let 指定配置: 作品列表配置?
    private let 指定样式: 作品列表样式?
    private let 封面: Cover

    private let 设置 = 作品列表设置.shared
    @ScaledMetric(relativeTo: .caption2) private var 紧凑行高: CGFloat = 16
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji

    init(
        场景: 作品列表场景,
        内容: 作品列表行内容,
        配置: 作品列表配置? = nil,
        样式: 作品列表样式? = nil,
        @ViewBuilder 封面: () -> Cover
    ) {
        self.场景 = 场景
        self.内容 = 内容
        self.指定配置 = 配置
        self.指定样式 = 样式
        self.封面 = 封面()
    }

    private var 样式: 作品列表样式 { 指定样式 ?? 设置.样式(for: 场景) }

    private enum 段: Identifiable {
        case 行([作品列表信息])
        /// 元数据组按出现的先后编号：组里的信息增减时组本身保持不变，只有那一项弹出或收起。
        case 元数据(序号: Int, [作品列表信息])

        var id: String {
            switch self {
            case let .行(items): items[0].rawValue
            case let .元数据(序号, _): "metadata-\(序号)"
            }
        }
    }

    /// 相邻的元数据放进同一组；相邻的语言和平台合成一行（与原来的显示一致）。
    private var 段们: [段] {
        let 信息 = (指定配置 ?? 设置.配置(for: 场景)).显示的信息(for: 场景)
            .filter(内容.有内容)
            // 海报风格的状态贴在封面上，紧凑风格的状态是行尾的图标，都不在文字里
            .filter { !((样式 == .poster || 样式 == .compact) && $0 == .status) }
        var 结果: [段] = []
        var 元数据组数 = 0
        var 元数据项数 = 0
        for item in 信息 {
            if 是元数据(item) {
                元数据项数 += 1
                if 元数据项数 > 样式.最多信息数 { continue }
            }
            switch (结果.last, 是元数据(item)) {
            case let (.元数据(序号, items)?, true):
                结果[结果.count - 1] = .元数据(序号: 序号, items + [item])
            case let (.行(items)?, false)
                where items.last.map({ Self.可合并($0, item) }) == true:
                结果[结果.count - 1] = .行(items + [item])
            case (_, true):
                结果.append(.元数据(序号: 元数据组数, [item]))
                元数据组数 += 1
            case (_, false):
                结果.append(.行([item]))
            }
        }
        return 结果
    }

    /// 在设置里开关信息或切换样式时，信息按弹簧动画缩放着弹出或收起（动画本身由设置页面的 `.bouncy` 提供）。
    private static var 信息过渡: AnyTransition {
        .scale(scale: 0.4, anchor: .leading).combined(with: .opacity)
    }

    /// 详细风格里，状态和日期、评分等一样是表格里的一行。
    private func 是元数据(_ item: 作品列表信息) -> Bool {
        item.是元数据 || (item == .status && 样式 == .detailed)
    }

    private static func 可合并(_ a: 作品列表信息, _ b: 作品列表信息) -> Bool {
        Set([a, b]) == [.languages, .platforms]
    }

    var body: some View {
        let 段们 = 段们

        let 比例 = 样式.封面比例
        HStack(alignment: .center, spacing: 12) {
            封面
                .scaleEffect(比例)
                .frame(width: 列表封面布局.宽度 * 比例, height: 列表封面布局.高度 * 比例)
                .overlay(alignment: .bottom) {
                    if 样式 == .poster, 显示状态, let status = 内容.状态 {
                        封面状态标签(status)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                        .transition(.scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
                    }
                }

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                多语言列表文本(
                    内容.主标题,
                    层级: .主标题,
                    系统字体粗细: 内容.主标题.languageCode
                        == 标题语言.chinese.langCode ? .medium : nil
                )
                .foregroundStyle(.primary)
                .lineLimit(样式 == .compact ? 1 : 2)
                .truncationMode(.tail)
                .padding(.bottom, 内容.副标题 == nil ? 场景.无副标题时标题下边距 : 0)

                if let subtitle = 内容.副标题 {
                    多语言列表文本(subtitle, 层级: .副标题)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                ForEach(段们) { 段 in
                    switch 段 {
                    case let .行(items):
                        行视图(items)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(Self.信息过渡)
                    case let .元数据(_, items):
                        元数据组(items)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            // 先占满整行再加过渡：组里的信息全部关掉后再打开一项时，整组随它一起弹出。
                            // 不占满时，缩放过渡会让 VStack 只给这一组最窄的宽度，信息被挤成多行
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(Self.信息过渡)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if 样式 == .compact, 显示状态, let status = 内容.状态 {
                // 状态图标，下面是看到第几话
                VStack(spacing: 2) {
                    Image(systemName: status.symbolName)
                        .font(.subheadline)
                    if 内容.进度 != nil || 内容.特别篇 != nil {
                        HStack(spacing: 3) {
                            if let 进度 = 内容.进度?.text {
                                Text(verbatim: 进度)
                                    .monospacedDigit()
                            }
                            if let 特别篇 = 内容.特别篇 {
                                特别篇标记(进度: 特别篇)
                            }
                        }
                        .font(.caption2)
                    }
                    if let 已有 = 内容.已有资源 {
                        HStack(spacing: 3) {
                            已有资源标记(text: 已有)
                            if let 特别篇 = 内容.特别篇, let 已下载 = 特别篇.已下载 {
                                特别篇标记(已完成: 已下载, 总数: 特别篇.总数, 是下载: true)
                            }
                        }
                        .font(.caption2)
                    }
                }
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: [status.title, 内容.进度?.text].compactMap { $0 }.joined(separator: " ")))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func 行视图(_ items: [作品列表信息]) -> some View {
        if items.count > 1 {
            // 语言与平台
            Text(verbatim: items.compactMap(可用性文本).joined(separator: "·"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        } else if let item = items.first {
            switch item {
            case .status:
                if let status = 内容.状态 {
                    资料库状态标签(symbolName: status.symbolName, title: status.title, 进度: 内容.进度?.text, 已有资源: 内容.已有资源, 特别篇: 内容.特别篇)
                }
            case .developers:
                开发商视图
            case .languages, .platforms:
                if let text = 可用性文本(item) {
                    Text(verbatim: text)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            default:
                EmptyView()
            }
        }
    }

    /// 这一处列表设置了显示状态（海报风格的封面标签也跟随这个设置）。
    private var 显示状态: Bool {
        (指定配置 ?? 设置.配置(for: 场景)).显示的信息(for: 场景).contains(.status)
    }

    /// 海报风格：贴在封面底部的状态标签。状态一行、进度一行，封面再窄也不会截断。
    private func 封面状态标签(_ status: (symbolName: String, title: String)) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: status.symbolName)
                Text(verbatim: status.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if 内容.进度 != nil || 内容.特别篇 != nil {
                HStack(spacing: 4) {
                    if let 进度 = 内容.进度?.text {
                        Text(verbatim: 进度)
                            .monospacedDigit()
                    }
                    if let 特别篇 = 内容.特别篇 {
                        特别篇标记(进度: 特别篇)
                    }
                }
                .opacity(0.75)
            }
            if let 已有 = 内容.已有资源 {
                HStack(spacing: 4) {
                    已有资源标记(text: 已有)
                    if let 特别篇 = 内容.特别篇, let 已下载 = 特别篇.已下载 {
                        特别篇标记(已完成: 已下载, 总数: 特别篇.总数, 是下载: true)
                    }
                }
                .opacity(0.75)
            }
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        // 深色模糊底，不用颜色，盖在封面上也看得清
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private var 开发商视图: some View {
        let names = ListFormatter.localizedString(byJoining:
            内容.开发商.prefix(2).map {
                人物名称工具.显示名称(name: $0.name, original: $0.original, 偏好: staffNameLang)
            }
        )
        return Text(
            标题工具.生成富文本(
                文本: names,
                isJapanese: staffNameLang == .original,
                基础大小: 12,
                日文字体名称: "HiraginoSans-W4",
                语言来源已知: false,
                空格视为日语: true
            )
        )
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func 可用性文本(_ item: 作品列表信息) -> String? {
        let names: [String] = switch item {
        case .languages: 内容.语言.prefix(3).map { VNDB显示工具.语言名称($0) }
        case .platforms: 内容.平台.prefix(2).map { VNDB显示工具.平台名称($0) }
        default: []
        }
        return names.isEmpty ? nil : ListFormatter.localizedString(byJoining: names)
    }

    // MARK: 元数据

    /// 各样式共用同一个布局和同一批视图，切换样式时只改参数：
    /// 各项移到新位置，胶囊底色、名称与分隔线淡入淡出，不会整组拆掉重建。
    private func 元数据组(_ items: [作品列表信息]) -> some View {
        let 详细 = 样式 == .detailed
        let 胶囊 = 样式 == .capsule
        let 分栏 = 样式 == .poster
        let 紧凑 = 样式 == .compact
        let 项布局 = 分栏
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
            : AnyLayout(HStackLayout(spacing: 3))
        return 作品列表元数据布局(
            每行一项: 详细,
            栏数: 分栏 ? 2 : 0,
            间距: 胶囊 ? 6 : 分栏 ? 12 : 场景.元数据间距,
            行距: 胶囊 || 分栏 ? 6 : 详细 ? 9 : 2
        ) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                元数据项(item) { icon, text in
                    项布局 {
                        if 详细 {
                            // 名称在左、数值靠右
                            Text(verbatim: item.localizedTitle)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .transition(.opacity)
                            Spacer(minLength: 12)
                        } else if 分栏 {
                            Text(verbatim: item.localizedTitle)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .fixedSize()
                                .transition(.opacity)
                        } else {
                            Image(systemName: icon)
                                .foregroundStyle(.tertiary)
                                .transition(.opacity)
                        }
                        if item == .status, let 已有 = 内容.已有资源, let 特别篇 = 内容.特别篇 {
                            VStack(alignment: 详细 ? .trailing : .leading, spacing: 3) {
                                元数据流式布局(间距: 4, 行距: 2, 对齐: 详细 ? .trailing : .leading) {
                                    Text(verbatim: text)
                                    if let 进度 = 内容.进度?.text {
                                        Text(verbatim: 进度)
                                            .foregroundStyle(.secondary)
                                    }
                                    特别篇标记(进度: 特别篇)
                                        .foregroundStyle(.secondary)
                                }
                                元数据流式布局(间距: 4, 行距: 2, 对齐: 详细 ? .trailing : .leading) {
                                    已有资源标记(text: 已有)
                                    if let 已下载 = 特别篇.已下载 {
                                        特别篇标记(已完成: 已下载, 总数: 特别篇.总数, 是下载: true)
                                    }
                                }
                                .foregroundStyle(.secondary)
                            }
                            .font(分栏 ? .caption.weight(.semibold) : 详细 ? .caption.weight(.medium) : .caption2)
                            .foregroundStyle(详细 ? .primary : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(分栏 ? 0.8 : 1)
                        } else {
                            let 数值布局 = item == .status
                                ? AnyLayout(元数据流式布局(间距: 4, 行距: 4, 对齐: 详细 ? .trailing : .leading))
                                : AnyLayout(HStackLayout(spacing: 4))
                            数值布局 {
                                Text(verbatim: text)
                                // 状态后面跟着看到第几话
                                if item == .status, let 进度 = 内容.进度?.text {
                                    Text(verbatim: 进度)
                                        .foregroundStyle(.secondary)
                                }
                                if item == .status, let 已有 = 内容.已有资源 {
                                    已有资源标记(text: 已有)
                                        .foregroundStyle(.secondary)
                                }
                                if item == .status, let 特别篇 = 内容.特别篇 {
                                    特别篇标记(进度: 特别篇)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .font(分栏 ? .caption.weight(.semibold) : 详细 ? .caption.weight(.medium) : .caption2)
                            .foregroundStyle(详细 ? .primary : .secondary)
                            .lineLimit(1)
                            // 分栏较窄，日期等放不下时稍微缩小，不截断
                            .minimumScaleFactor(分栏 ? 0.8 : 1)
                        }
                    }
                    .padding(.horizontal, 胶囊 ? 8 : 0)
                    .padding(.vertical, 胶囊 ? 3 : 0)
                    .background {
                        Capsule()
                            .fill(Color.secondary.opacity(0.08))
                            .overlay {
                                Capsule().stroke(Color.secondary.opacity(0.16), lineWidth: 0.5)
                            }
                            .opacity(胶囊 ? 1 : 0)
                    }
                    .overlay(alignment: .top) {
                        // 详细风格各行之间的细线
                        if 详细 && index > 0 {
                            Divider()
                                .offset(y: -5)
                                .transition(.opacity)
                        }
                    }
                }
                .transition(Self.信息过渡)
            }
        }
        .padding(.vertical, 胶囊 || 分栏 ? 2 : 详细 ? 4 : 0)
        // 紧凑风格只显示一行，放不下的信息不换行
        .frame(height: 紧凑 ? 紧凑行高 : nil, alignment: .topLeading)
        // 只有紧凑风格要裁掉放不下的信息；其他风格不裁，平均评分的模糊才能自然向外散开，不会被切成一条直边
        .clipShape(Rectangle().inset(by: 紧凑 ? 0 : -12))
    }

    /// 一项元数据：取出图标和文字交给各样式排版。视觉小说的平均评分要等合成结果，没有评分时整项不显示。
    @ViewBuilder
    private func 元数据项<外观视图: View>(
        _ item: 作品列表信息,
        @ViewBuilder 外观: @escaping (String, String) -> 外观视图
    ) -> some View {
        let icon = 元数据图标名称(item)
        if item == .rating, case let .视觉小说(vndbID, rating, voteCount)? = 内容.平均评分 {
            视觉小说统一评分内容(vndbID: vndbID, vndbRating: rating, vndbVoteCount: voteCount) { text in
                可模糊平均评分(外观(icon, text))
            }
        } else if let text = 元数据文本(item) {
            if item == .rating {
                可模糊平均评分(外观(icon, text))
            } else {
                外观(icon, text)
            }
        }
    }

    /// 没有自己的评分时可以先不看平均评分：模糊显示，点按后解除（第一次点按先提示，再点按一次才解除，由调用方处理）。
    /// 模糊与清晰是同一个视图，只改模糊半径：解除时数字从模糊渐渐变清楚，不会整项淡出再淡入。
    private func 可模糊平均评分<V: View>(_ view: V) -> some View {
        let 模糊 = 内容.平均评分已模糊 && 内容.显示平均评分 != nil
        return view
            .blur(radius: 模糊 ? 4 : 0)
            .overlay {
                if 模糊, let reveal = 内容.显示平均评分 {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(perform: reveal)
                        .accessibilityLabel("连按两次以解除模糊")
                }
            }
    }

    /// 类型与状态的图标随作品而变，其他用信息本身的图标。
    private func 元数据图标名称(_ item: 作品列表信息) -> String {
        switch item {
        case .type: 内容.类型?.symbolName ?? item.symbolName
        case .status: 内容.状态?.symbolName ?? item.symbolName
        default: item.symbolName
        }
    }

    private func 元数据文本(_ item: 作品列表信息) -> String? {
        switch item {
        case .type: 内容.类型?.localizedTitle
        case .status: 内容.状态?.title
        case .released: 内容.发行日期
        case .myRating: 内容.我的评分.map { String(format: "%.0f", Double($0) / 10) }
        case .rating:
            if case let .数值(value)? = 内容.平均评分 { String(format: "%.2f", value / 10) } else { nil }
        case .length: 内容.篇幅
        case .added: 内容.添加日期
        case .started: 内容.开始日期
        case .finished: 内容.结束日期
        default: nil
        }
    }
}

/// 元数据的排列：一项接一项、放不下时整项换行（标准、胶囊），或者每项一行（详细）。
/// 三种样式都用它，切换时 SwiftUI 会把每一项从旧位置移动到新位置。
private struct 作品列表元数据布局: Layout {
    var 每行一项: Bool
    /// 大于 0 时按固定的栏数排成等宽的几栏，各项上下对齐（海报风格）。
    var 栏数: Int = 0
    var 间距: CGFloat
    var 行距: CGFloat

    private func 栏宽(_ 宽度: CGFloat) -> CGFloat {
        (宽度 - 间距 * CGFloat(栏数 - 1)) / CGFloat(栏数)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let 行们 = 排列(subviews, 宽度: proposal.width ?? .infinity)
        let 宽 = 行们.map(\.宽).max() ?? 0
        let 高 = 行们.map(\.高).reduce(0, +) + 行距 * CGFloat(max(行们.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, 宽) } ?? 宽, height: 高)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for 行 in 排列(subviews, 宽度: bounds.width) {
            var x = bounds.minX
            for (下标, 尺寸) in 行.项 {
                let 宽 = 栏数 > 0 ? 栏宽(bounds.width) : 每行一项 ? bounds.width : min(尺寸.width, bounds.width)
                subviews[下标].place(
                    at: CGPoint(x: x, y: y + (栏数 > 0 ? 0 : (行.高 - 尺寸.height) / 2)),
                    proposal: ProposedViewSize(width: 宽, height: 尺寸.height)
                )
                x += (栏数 > 0 ? 宽 : 尺寸.width) + 间距
            }
            y += 行.高 + 行距
        }
    }

    private struct 行 {
        var 项: [(Int, CGSize)] = []
        var 宽: CGFloat = 0
        var 高: CGFloat = 0
    }

    private func 排列(_ subviews: Subviews, 宽度: CGFloat) -> [行] {
        var 行们: [行] = []
        var 当前 = 行()
        for (下标, subview) in subviews.enumerated() {
            // 每行一项时占满整行（详细风格的数值靠右）；分栏时按栏宽排版
            let 提议: ProposedViewSize = if 栏数 > 0 && 宽度.isFinite {
                ProposedViewSize(width: 栏宽(宽度), height: nil)
            } else if 每行一项 && 宽度.isFinite {
                ProposedViewSize(width: 宽度, height: nil)
            } else {
                .unspecified
            }
            let 尺寸 = subview.sizeThatFits(提议)
            // 没有内容的项（例如还没有评分）不占位置
            guard 尺寸.width > 0 else { continue }
            let 新宽 = 当前.项.isEmpty ? 尺寸.width : 当前.宽 + 间距 + 尺寸.width
            let 换行 = 栏数 > 0 ? 当前.项.count >= 栏数 : (每行一项 || 新宽 > 宽度)
            if !当前.项.isEmpty, 换行 {
                行们.append(当前)
                当前 = 行()
            }
            当前.宽 = 当前.项.isEmpty ? 尺寸.width : 当前.宽 + 间距 + 尺寸.width
            当前.高 = max(当前.高, 尺寸.height)
            当前.项.append((下标, 尺寸))
        }
        if !当前.项.isEmpty { 行们.append(当前) }
        return 行们
    }
}

/// 赛博仓鼠模式：资料库列表里“已下载”的标记，一个硬盘图标加已下载多少话。字体和颜色跟随所在的位置。
struct 已有资源标记: View {
    /// 空字符串只显示图标。
    let text: String

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "internaldrive.fill")
                .imageScale(.small)
            if !text.isEmpty {
                Text(verbatim: text)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [String(localized: "已下载"), text].filter { !$0.isEmpty }.joined(separator: " ")))
    }
}

// MARK: - 各处数据转成行内容

// MARK: - 编辑时的示例作品

/// 列表信息设置页面预览用的示例作品：每项信息都有值，勾选或取消勾选都能在预览里看到变化。
enum 作品列表示例 {
    struct 条目: Identifiable {
        let id: String
        let 内容: 作品列表行内容
        let 内置封面: String?
        let 类型: 作品类型
    }

    private static let 标题 = [
        用户多语言标题(lang: "ja", title: "Summer Pockets", latin: nil, official: true, main: true),
        用户多语言标题(lang: "zh-Hans", title: "夏日口袋", latin: nil, official: true, main: false),
    ]

    /// 动画示例用 ATRI（2024 年的 TV 动画），封面用内置的 ATRI 图片，不用联网。
    private static let 动画标题 = [
        用户多语言标题(lang: "ja", title: "ATRI -My Dear Moments-", latin: nil, official: true, main: true),
        用户多语言标题(lang: "zh-Hans", title: "亚托莉 -我挚爱的时光-", latin: nil, official: true, main: false),
    ]

    /// 示例作品：标题、开发商与日期取自 VNDB 与 MyAnimeList，评分等数字是大致的值，资料库部分是虚构的。
    static func 全部(场景: 作品列表场景, 标题偏好: 作品列表行内容.标题偏好) -> [条目] {
        var 视觉小说 = 作品列表行内容(
            主标题: 标题偏好.主标题(标题, 默认: "Summer Pockets"),
            副标题: 标题偏好.副标题(标题, 默认: "Summer Pockets")
        )
        视觉小说.开发商 = [.init(name: "Key", original: nil)]
        视觉小说.发行日期 = "2018-06-29"
        视觉小说.平均评分 = .数值(84.6)
        视觉小说.篇幅 = 作品列表行内容.篇幅文本(minutes: 2280, length: 4)
        视觉小说.语言 = ["ja", "zh-Hans", "en"]
        视觉小说.平台 = ["win", "swi", "ps4"]

        var 动画 = 作品列表行内容(
            主标题: 标题偏好.主标题(动画标题, 默认: "ATRI -My Dear Moments-"),
            副标题: 标题偏好.副标题(动画标题, 默认: "ATRI -My Dear Moments-")
        )
        动画.类型 = .anime

        switch 场景 {
        case .library:
            视觉小说.状态 = (用户列表筛选.finished.symbolName, 用户列表筛选.finished.localizedTitle)
            视觉小说.我的评分 = 90
            视觉小说.添加日期 = "2025-07-20"
            视觉小说.开始日期 = "2025-07-21"
            视觉小说.结束日期 = "2025-08-31"
            动画.发行日期 = "2024-07-13"
            动画.状态 = (资料库状态.inProgress.用户列表筛选.symbolName, 资料库状态.inProgress.localizedTitle(for: .anime))
            动画.进度 = ("play.rectangle", "7/13")
            动画.已有资源 = "13/13"
            动画.我的评分 = 80
            动画.平均评分 = .数值(70.2)
            动画.添加日期 = "2024-07-10"
            动画.开始日期 = "2024-07-13"
            return [
                条目(id: "sample-vn", 内容: 视觉小说, 内置封面: "WhatsNewSummerPockets", 类型: .visualNovel),
                条目(id: "sample-anime", 内容: 动画, 内置封面: "WhatsNewATRICover", 类型: .anime),
            ]
        case .search:
            动画.发行日期 = "2024"
            return [
                条目(id: "sample-vn", 内容: 视觉小说, 内置封面: "WhatsNewSummerPockets", 类型: .visualNovel),
                条目(id: "sample-anime", 内容: 动画, 内置封面: "WhatsNewATRICover", 类型: .anime),
            ]
        }
    }
}

/// 示例作品的一行，封面用内置图片或作品类型图标。
struct 作品列表示例行: View {
    let 场景: 作品列表场景
    let 条目: 作品列表示例.条目
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        作品列表行(场景: 场景, 内容: 条目.内容) {
            let 圆角 = 列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
            Group {
                if let 封面 = 条目.内置封面 {
                    Image(封面)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.secondary.opacity(0.12)
                        .overlay {
                            Image(systemName: 条目.类型.symbolName)
                                .font(.title2)
                                .foregroundStyle(.tertiary)
                        }
                }
            }
            .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)
            .clipShape(RoundedRectangle(cornerRadius: 圆角, style: .continuous))
            .accessibilityHidden(true)
        }
        .allowsHitTesting(false)
    }
}
