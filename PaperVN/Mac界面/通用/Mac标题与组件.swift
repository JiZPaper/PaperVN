import SwiftUI
/// 作品标题，规则与 iOS 的 多语言列表文本 相同（精确字号，语言取自来源字段、不猜）：
/// - 拉丁字母和数字用系统字体；日文用冬青黑体，比系统字体轻一档；中文用苹方，标题是中文时整段 medium（在 生成富文本 里判断）。
/// - 标题：semibold 配 W5；大标题（详情页顶部）：bold 配 W6；副标题：regular 配 W5。
struct Mac标题文本: View {
    let 标题: 标题工具.标题结果
    var 基础大小: CGFloat = 15
    var 粗体 = false
    var 日文字体: String?

    init(_ 标题: 标题工具.标题结果, 基础大小: CGFloat = 15, 粗体: Bool = false, 日文字体: String? = nil) {
        self.标题 = 标题
        self.基础大小 = 基础大小
        self.粗体 = 粗体
        self.日文字体 = 日文字体
    }

    var body: some View {
        let japaneseFont = 日文字体 ?? "HiraginoSans-W5"
        Text(
            标题工具.生成富文本(
                文本: 标题.text,
                isJapanese: 标题.isJapanese,
                基础大小: 基础大小,
                是粗体: 粗体,
                日文字体名称: japaneseFont,
                // W6 是大标题：系统字体 bold（与 iOS 详情页标题相同）
                系统字体粗细: 粗体 && japaneseFont == "HiraginoSans-W6" ? .bold : nil,
                语言来源已知: true,
                语言代码: 标题.languageCode,
                精确字号: true
            )
        )
    }
}

/// 人名（角色、声优、制作人员）：按“制作人员语言”设置选原名或罗马字。人名没有语言字段，空格视为日语。
/// 与 iOS 相同：人名 regular 配 W4；角色名（卡片、详情页标题）bold 配 W6。
struct Mac人名文本: View {
    let name: String
    let original: String?
    var 基础大小: CGFloat = 15
    var 粗体 = false
    var 日文字体 = "HiraginoSans-W4"

    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji

    var body: some View {
        Text(
            标题工具.生成富文本(
                文本: 人物名称工具.显示名称(name: name, original: original, 偏好: staffNameLang),
                isJapanese: staffNameLang == .original,
                基础大小: 基础大小,
                是粗体: 粗体,
                日文字体名称: 粗体 && 日文字体 == "HiraginoSans-W4" ? "HiraginoSans-W6" : 日文字体,
                系统字体粗细: 粗体 ? .bold : nil,
                语言来源已知: false,
                空格视为日语: true,
                精确字号: true
            )
        )
    }
}

/// 封面：圆角、细描边，宽高比按 VNDB 封面的常见比例。
struct Mac封面: View {
    static let 默认宽高比: CGFloat = 0.7
    let url: String?
    var sexual: Double?
    var violence: Double?
    var 宽度: CGFloat
    var 宽高比: CGFloat = Mac封面.默认宽高比
    var 圆角: CGFloat = Mac圆角.卡片
    var 额外限制 = false
    var 允许解除 = false

    var body: some View {
        let height = 宽度 / 宽高比
        let maxPixel = ceil(max(宽度, height) * 2)
        Mac安全图片(
            url,
            sexual: sexual,
            violence: violence,
            允许解除: 允许解除,
            额外限制: 额外限制,
            最大像素边长: maxPixel
        )
            .frame(width: 宽度, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 圆角, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 圆角, style: .continuous)
                    .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
            }
    }
}

/// 页面载入状态：载入中、失败（可重试）、内容。
struct Mac载入视图<Content: View>: View {
    let 正在载入: Bool
    let 错误: String?
    let 重试: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let 错误 {
            ContentUnavailableView {
                Label("无法载入", systemImage: "exclamationmark.triangle")
            } description: {
                Text(verbatim: 错误)
            } actions: {
                Button("重试", action: 重试)
            }
        } else if 正在载入 {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            content()
        }
    }
}

/// 详情页的分区：标题加内容，和 Mac 上“关于本机”“App Store”一样用粗标题。
struct Mac分区<Content: View, Accessory: View>: View {
    let 标题: LocalizedStringKey
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let content: () -> Content

    init(_ 标题: LocalizedStringKey, @ViewBuilder accessory: @escaping () -> Accessory, @ViewBuilder content: @escaping () -> Content) {
        self.标题 = 标题
        self.accessory = accessory
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(标题)
                    .font(.title3.weight(.semibold))
                Spacer()
                accessory()
            }
            content()
        }
    }
}

extension Mac分区 where Accessory == EmptyView {
    init(_ 标题: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.init(标题, accessory: { EmptyView() }, content: content)
    }
}

extension EnvironmentValues {
    /// 页面左右边距：横向书架画到这里（滚到边缘的卡片不会在页面边距处突然消失），箭头也放在这里。
    @Entry var Mac书架外延 = EdgeInsets(top: 0, leading: 28, bottom: 0, trailing: 28)
}

/// 横向滚动的书架：不显示滚动条，用触控板横向滑动，或悬停时点按两侧的箭头翻页。
/// 翻页和“音乐”App 一样按卡片对齐：向右时，右边被切掉的第一张卡片移到最左；向左时退回一页，也停在卡片的边上。
/// 滚动区域延伸到页面左右边距（Mac书架外延），卡片一直画到窗口边缘才离开。
/// 书架里卡片的图片区域：卡片在图片上加 `.Mac书架图片()`，书架的翻页箭头就对着图片垂直居中（不算下面的标题）。
struct Mac书架图片框Key: PreferenceKey {
    static let 坐标空间 = "Mac横向书架"
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = value ?? nextValue()
    }
}

extension View {
    func Mac书架图片() -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: Mac书架图片框Key.self, value: proxy.frame(in: .named(Mac书架图片框Key.坐标空间)))
            }
        }
    }
}

struct Mac横向书架<Content: View>: View {
    var 间距: CGFloat = 14
    /// 出现时停在第几个项目（放送表停在下一部要播出的作品）
    var 初始序号: Int? = nil
    @ViewBuilder let content: () -> Content

    @Environment(\.Mac书架外延) private var 外延
    @State private var 位置 = ScrollPosition(edge: .leading)
    /// 仅保存影响布局与翻页按钮显隐的派生状态，避免横向滚动每一帧都触发整个书架重绘。
    @State private var 显示状态 = 书架显示状态()
    /// 实时滚动偏移存放在非观察盒子中，供点击翻页按钮与初始定位即时读取。
    @State private var 几何缓存 = 滚动几何盒子()
    @State private var 悬停 = false
    /// 卡片宽度（书架里的卡片一样宽，量第一张）与卡片张数
    @State private var 卡片宽度: CGFloat = 0
    @State private var 数量 = 0
    @State private var 已定位 = false
    /// 第一张卡片的图片区域（卡片用 .Mac书架图片() 标出）与书架高度：箭头和“音乐”App 一样对着图片垂直居中
    @State private var 图片框: CGRect?
    @State private var 书架高度: CGFloat = 0

    private struct 滚动几何: Equatable {
        var 偏移: CGFloat = 0
        var 内容宽度: CGFloat = 0
        var 可见宽度: CGFloat = 0
        var 前留白: CGFloat = 0
        var 后留白: CGFloat = 0

        var 最小偏移: CGFloat { -前留白 }
        var 最大偏移: CGFloat { max(内容宽度 - 可见宽度 + 后留白, 最小偏移) }
        /// 一页：去掉两侧边距后的可见宽度
        var 页宽: CGFloat { max(可见宽度 - 前留白 - 后留白, 1) }
    }

    private final class 滚动几何盒子 {
        var 当前 = 滚动几何()
    }

    private struct 书架显示状态: Equatable {
        var 页宽: CGFloat = 1
        var 可以向左 = false
        var 可以向右 = false
    }

    /// 相邻两张卡片左边之间的距离
    private var 步长: CGFloat { 卡片宽度 + 间距 }
    /// 一页能完整显示几张卡片
    private func 每页张数(页宽: CGFloat) -> Int {
        guard 步长 > 1 else { return 1 }
        return max(Int(((页宽 + 间距) / 步长).rounded(.down)), 1)
    }
    /// 现在最左边是第几张
    private func 当前序号(for geometry: 滚动几何) -> Int {
        guard 步长 > 1 else { return 0 }
        return max(Int(((geometry.偏移 - geometry.最小偏移) / 步长).rounded()), 0)
    }
    private func 计算显示状态(for geometry: 滚动几何) -> 书架显示状态 {
        let pageCount = 每页张数(页宽: geometry.页宽)
        let currentIndex = 当前序号(for: geometry)
        return 书架显示状态(
            页宽: geometry.页宽,
            可以向左: geometry.偏移 > geometry.最小偏移 + 1,
            可以向右: currentIndex + pageCount < 数量 && geometry.偏移 < geometry.最大偏移 - 1
        )
    }
    private func 同步显示状态() {
        let next = 计算显示状态(for: 几何缓存.当前)
        if next != 显示状态 {
            显示状态 = next
        }
    }

    /// 末尾补的空白：和“音乐”App 一样，翻到最后一页时第一张卡片也对齐到左边，右边不够一页就留白
    private var 末尾留白: CGFloat {
        let pageCount = 每页张数(页宽: 显示状态.页宽)
        guard 步长 > 1, 数量 > pageCount else { return 0 }
        // 按页翻时停在 0、每页张数、2×每页张数……（例如每页 5 张、共 12 张：0、5、10），要让第 10 张也能对齐到左边
        let 最远起点 = ((数量 - 1) / pageCount) * pageCount
        let 需要内容宽 = CGFloat(最远起点) * 步长 + 显示状态.页宽
        let 实际内容宽 = CGFloat(数量) * 步长 - 间距
        return max(需要内容宽 - 实际内容宽, 0)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 间距) {
                Group(subviews: content()) { subviews in
                    ForEach(subviews.indices, id: \.self) { index in
                        if index == 0 {
                            subviews[index]
                                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                                    if 卡片宽度 != width {
                                        卡片宽度 = width
                                        同步显示状态()
                                    }
                                    定位到初始项目()
                                }
                        } else {
                            subviews[index]
                        }
                    }
                    .onChange(of: subviews.count, initial: true) { _, count in
                        if 数量 != count {
                            数量 = count
                            同步显示状态()
                        }
                    }
                }
            }
            .padding(.trailing, 末尾留白)
            .scrollTargetLayout()
        }
        .coordinateSpace(.named(Mac书架图片框Key.坐标空间))
        .onPreferenceChange(Mac书架图片框Key.self) { rect in
            if let rect, 图片框 != rect { 图片框 = rect }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if 书架高度 != height { 书架高度 = height }
        }
        .contentMargins(.leading, 外延.leading, for: .scrollContent)
        .contentMargins(.trailing, 外延.trailing, for: .scrollContent)
        .scrollIndicators(.never)
        .scrollPosition($位置)
        .onScrollGeometryChange(for: 滚动几何.self) { geometry in
            滚动几何(
                偏移: geometry.contentOffset.x, 内容宽度: geometry.contentSize.width,
                可见宽度: geometry.containerSize.width,
                前留白: geometry.contentInsets.leading, 后留白: geometry.contentInsets.trailing
            )
        } action: { _, value in
            几何缓存.当前 = value
            同步显示状态()
            定位到初始项目()
        }
        // 箭头放在悬停区域里面：指向箭头时仍算在书架上，不会一闪一闪。
        // 和“音乐”App 一样放在页面边距里（盖在露出一半的卡片上，不压住第一张完整的卡片），对着图片垂直居中
        .overlay(alignment: .leading) {
            翻页按钮("chevron.left", 方向: -1)
                .padding(.leading, max(外延.leading - Self.箭头宽度 - Self.箭头间距, 4))
                .offset(y: 箭头偏移)
                .opacity(悬停 && 显示状态.可以向左 ? 1 : 0)
                .allowsHitTesting(悬停 && 显示状态.可以向左)
        }
        .overlay(alignment: .trailing) {
            翻页按钮("chevron.right", 方向: 1)
                .padding(.trailing, max(外延.trailing - Self.箭头宽度 - Self.箭头间距, 4))
                .offset(y: 箭头偏移)
                .opacity(悬停 && 显示状态.可以向右 ? 1 : 0)
                .allowsHitTesting(悬停 && 显示状态.可以向右)
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            let hovering = if case .active = phase { true } else { false }
            guard hovering != 悬停 else { return }
            withAnimation(.easeOut(duration: 0.15)) { 悬停 = hovering }
        }
        .padding(.leading, -外延.leading)
        .padding(.trailing, -外延.trailing)
    }

    /// 第几张卡片的左边对齐到页面左边距时的滚动位置
    private func 偏移(序号 index: Int, in geometry: 滚动几何) -> CGFloat {
        min(max(geometry.最小偏移 + CGFloat(index) * 步长, geometry.最小偏移), geometry.最大偏移)
    }

    /// 和“音乐”App 一样整页翻：向右时，右边没完整显示的第一张移到最左；向左时退回一整页。
    /// 用触控板滑到两张卡片之间后再点按，先按最近的一张对齐再翻页。
    private func 翻页(_ 方向: Int) {
        guard 步长 > 1 else { return }
        let geometry = 几何缓存.当前
        let pageCount = 每页张数(页宽: geometry.页宽)
        let currentIndex = 当前序号(for: geometry)
        let 最远起点 = max((数量 - 1) / pageCount * pageCount, 0)
        let target = 方向 > 0
            ? min(currentIndex + pageCount, 最远起点)
            : max(currentIndex - pageCount, 0)
        withAnimation(.smooth(duration: 0.45)) { 位置.scrollTo(x: 偏移(序号: target, in: geometry)) }
    }

    /// 第一次量到卡片宽度和可见宽度时直接滚到初始卡片（不加动画）
    private func 定位到初始项目() {
        let geometry = 几何缓存.当前
        guard !已定位, let 初始序号, 步长 > 1, geometry.可见宽度 > 0, 数量 > 0 else { return }
        已定位 = true
        // 停在初始卡片所在的那一页，以后按页翻时仍然对齐
        let page = min(初始序号, max(数量 - 1, 0))
        位置.scrollTo(x: 偏移(序号: page, in: geometry))
    }

    private static var 箭头宽度: CGFloat { 28 }
    private static var 箭头高度: CGFloat { 52 }
    /// 箭头和第一张完整卡片之间的距离
    private static var 箭头间距: CGFloat { 6 }

    /// 箭头默认在书架正中；卡片标出了图片区域时移到图片中间
    private var 箭头偏移: CGFloat {
        guard let 图片框, 书架高度 > 0 else { return 0 }
        return 图片框.midY - 书架高度 / 2
    }

    /// 和“音乐”App 一样：窄高的胶囊，里面是细的大箭头
    private func 翻页按钮(_ symbol: String, 方向: Int) -> some View {
        Button {
            翻页(方向)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .regular))
                .frame(width: Self.箭头宽度, height: Self.箭头高度)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Capsule())
        .contentShape(Capsule())
        .accessibilityLabel(方向 < 0 ? "向左滚动" : "向右滚动")
    }
}

/// 两列的信息表：名称在左、值在右，像“关于本机”。
struct Mac信息表: View {
    struct 行: Identifiable {
        let 名称: String
        let 值: String
        var id: String { 名称 }
    }

    let 行们: [行]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 7) {
            ForEach(行们) { item in
                GridRow {
                    Text(verbatim: item.名称)
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    Text(verbatim: item.值)
                        .textSelection(.enabled)
                }
            }
        }
        .font(.callout)
    }
}

/// 自动换行的标签排列。
struct Mac流式布局: Layout {
    var 间距: CGFloat = 6
    var 行距: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + 行距
                rowHeight = 0
            }
            x += size.width + 间距
            maxX = max(maxX, x - 间距)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + 行距
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + 间距
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 标签胶囊。
struct Mac标签胶囊: View {
    let text: String
    var 模糊 = false

    var body: some View {
        Text(verbatim: text)
            .font(.callout)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.7), in: Capsule())
            .blur(radius: 模糊 ? 4 : 0)
    }
}

/// 可以展开的长文本（简介）。
struct Mac可展开文本: View {
    let text: String
    var 行数 = 6
    /// “模糊视觉小说简介”打开时先模糊，点按后显示。
    var 模糊 = false
    var 解除模糊: () -> Void = {}
    @State private var 已展开 = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: text)
                .lineLimit(已展开 ? nil : 行数)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .blur(radius: 模糊 ? 6 : 0)
                .overlay {
                    if 模糊 {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { 解除模糊() } }
                    }
                }
            if text.count > 180, !模糊 {
                Button(已展开 ? "收起" : "更多") {
                    withAnimation(.easeInOut(duration: 0.2)) { 已展开.toggle() }
                }
                .buttonStyle(.link)
            }
        }
    }
}
