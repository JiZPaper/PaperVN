import SwiftUI

/// 有搜索词、范围是“全部”时的结果（和 iPad 的综合搜索相同）：
/// Paper智能（设备端的智能搜索模型）排好的顺序，和 VNDB 搜到的结果合在一起（见 `综合搜索合并`），一张张圆角卡片。
/// 视觉小说下面挂着搜到的角色和同系列的作品，卡片下方“角色N · 系列N”的胶囊点按后展开；
/// 动画的其他各季同样收在一起。窗口宽时分两列，左右交替排列。
struct Mac综合搜索结果: View {
    let 条目: [综合搜索条目]
    let 正在载入: Bool
    let 正在加载下一页: Bool
    let 加载更多: () -> Void
    /// 和搜索词相关的编号（VNDB 按关键词搜到的、智能搜索判断名字匹配的）与智能搜索的名次：
    /// 下属条目比作品本身更像要找的内容时，卡片堆默认展开（和 iPad 相同）
    var 相关编号: Set<String> = []
    var 名次: [String: Int] = [:]
    /// 第一个结果有把握就是要找的内容时，单独放在最上面的“最佳结果”里（和“音乐”App 相同）
    var 有最佳结果 = false
    /// 第一次使用、设备上还没有智能搜索的索引：载入占位上方显示“正在准备智能搜索…”
    var 正在首次准备 = false

    @State private var 宽度: CGFloat = 0
    /// 用户点按后每组平铺开的下属卡片张数；没点按过时按是否有要突出的下属决定
    @State private var 平铺选择: [String: Int] = [:]
    @State private var 动画代次: [String: Int] = [:]

    private var 列数: Int { 宽度 >= 900 ? 2 : 1 }

    var body: some View {
        ScrollView {
            Group {
                if 正在载入 {
                    if 正在首次准备 {
                        Mac智能搜索准备提示()
                            .padding(.bottom, 12)
                    }
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(0..<列数, id: \.self) { _ in
                            VStack(spacing: 12) {
                                ForEach(0..<5, id: \.self) { _ in 占位卡片 }
                            }
                        }
                    }
                    .accessibilityHidden(true)
                } else if 条目.isEmpty {
                    ContentUnavailableView.search
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    let 最佳 = 有最佳结果 ? 条目.first : nil
                    let 编号条目 = Array(条目.enumerated()).filter { 最佳 == nil || $0.offset > 0 }
                    VStack(alignment: .leading, spacing: 12) {
                        if let 最佳 {
                            Text("最佳结果")
                                .font(.title3.weight(.semibold))
                            卡片(最佳)
                                .frame(maxWidth: 列数 == 1 ? .infinity : 宽度 / 2 - 32, alignment: .leading)
                            if !编号条目.isEmpty {
                                Text("结果")
                                    .font(.title3.weight(.semibold))
                                    .padding(.top, 12)
                            }
                        }
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(0..<列数, id: \.self) { 列 in
                                LazyVStack(spacing: 12) {
                                    ForEach(编号条目.enumerated().filter { $0.offset % 列数 == 列 }.map(\.element), id: \.element.id) { 序号, item in
                                        卡片(item)
                                            .onAppear {
                                                if 序号 >= 条目.count - 6 * 列数 { 加载更多() }
                                            }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .top)
                            }
                        }
                        if 正在加载下一页 {
                            ProgressView().controlSize(.small).padding()
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .frame(maxWidth: 列数 == 1 ? 760 : 1480)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { 宽度 = $0 }
    }

    // MARK: 卡片

    @ViewBuilder
    private func 卡片(_ item: 综合搜索条目) -> some View {
        switch item {
        case let .作品(组):
            作品组卡片(组)
        case let .角色(角色):
            卡片链接(角色路由(角色)) { Mac综合角色行(角色: 角色) }
        case let .制作人员(人员):
            卡片链接(.视觉小说一览(.staff(id: 人员.id, name: 人员.name), 标题: 人员.name)) {
                Mac综合人物行(图标: "person.crop.square", 名字: 人员.name, 原名: 人员.original, 说明: String(localized: "制作人员"))
            }
        case let .会社(会社):
            卡片链接(.视觉小说一览(.producer(id: 会社.id, name: 会社.name), 标题: 会社.name)) {
                Mac综合人物行(图标: "building.2", 名字: 会社.name, 原名: 会社.original, 说明: String(localized: "会社"))
            }
        case let .动画漫画(组):
            动画漫画组卡片(组)
        }
    }

    // MARK: 卡片堆（和 iPad 的作品组卡片堆相同）

    private enum 下属: Identifiable {
        case 角色(角色搜索结果)
        case 作品(视觉小说搜索结果)
        case 动画漫画(作品搜索结果)

        var id: String {
            switch self {
            case let .角色(item): item.id
            case let .作品(item): item.id
            case let .动画漫画(item): item.id
            }
        }
    }

    private struct 分类: Identifiable {
        let id: String
        let 条目: [下属]
    }

    private static let 框内边距: CGFloat = 8
    private static let 行圆角: CGFloat = 10
    private static let 下属封面宽度: CGFloat = 40

    private func 作品组卡片(_ 组: 综合作品组) -> some View {
        var 列表: [分类] = []
        if !组.角色.isEmpty { 列表.append(.init(id: "characters", 条目: 组.角色.map(下属.角色))) }
        if !组.同系列.isEmpty { 列表.append(.init(id: "series", 条目: 组.同系列.map(下属.作品))) }
        // 下属条目比作品本身更像要找的内容时（作品只是角色的所属作品，或下属在智能搜索里排在作品前面），默认展开
        let 下属编号 = 组.角色.map(\.id) + 组.同系列.map(\.id)
        let 作品相关 = 相关编号.contains(组.作品.id)
        let 作品名次 = 名次[组.作品.id] ?? .max
        let 突出 = 下属编号.contains { 编号 in 相关编号.contains(编号) && (!作品相关 || (名次[编号] ?? .max) < 作品名次) }
        return 卡片堆(
            id: 组.id,
            摘要: 作品组摘要(角色数: 组.角色.count, 系列数: 组.同系列.count),
            分类: 列表,
            默认展开: 突出,
            路由: .视觉小说(.init(组.作品))
        ) {
            Mac综合视觉小说行(作品: 组.作品)
        }
    }

    private func 动画漫画组卡片(_ 组: 动画漫画组) -> some View {
        let 列表: [分类] = 组.同系列.isEmpty ? [] : [.init(id: "series", 条目: 组.同系列.map(下属.动画漫画))]
        return 卡片堆(id: 组.id, 摘要: 作品组摘要(角色数: 0, 系列数: 组.同系列.count), 分类: 列表, 默认展开: false, 路由: 组.作品.Mac路由值) {
            Mac综合作品行(作品: 组.作品)
        }
    }

    /// 一部作品和挂在它下面的角色、系列作品。收起时“角色”“系列”两张卡片真的叠在作品卡片后面，只露出边缘；
    /// 点按作品卡片下面的胶囊（或露出的边缘），两张卡片一张张弹出来平铺，整组用一个灰色大框框起来；再点按一张张收回去。
    private func 卡片堆<Top: View>(id: String, 摘要: String, 分类 列表: [分类], 默认展开: Bool, 路由: Mac路由?, @ViewBuilder 作品: () -> Top) -> some View {
        let 平铺数量 = min(平铺选择[id] ?? (默认展开 ? 列表.count : 0), 列表.count)
        let 已展开 = 平铺数量 > 0
        let 切换 = { 切换(id, 当前: 平铺数量, 总数: 列表.count) }
        let 框内边距 = Self.框内边距
        return 卡片堆叠布局(平铺数量: 平铺数量, 露出: 9, 内缩: 0, 胶囊间距: 22, 外框边距: 框内边距) {
            // 内边距放在链接里面：按下时整张卡片变暗，不只是中间的内容
            卡片链接(路由, 右侧留白: !列表.isEmpty && !已展开 ? 框内边距 * 2 : 0) { 作品() }
                .overlay(alignment: .bottom) {
                    if !列表.isEmpty {
                        摘要胶囊(摘要, 已展开: 已展开, 切换: 切换)
                            .offset(y: 11)
                    }
                }
                // 叠起来时作品卡片投下一点阴影，和后面的卡片边缘分开
                .shadow(color: .black.opacity(!列表.isEmpty && !已展开 ? 0.1 : 0), radius: 3, y: 1)
                .zIndex(Double(列表.count + 1))

            ForEach(Array(列表.enumerated()), id: \.element.id) { 序号, 类 in
                分类卡片(类, 已展开: 序号 < 平铺数量, 深度: 序号 - 平铺数量 + 1, 外框已显示: 已展开, 展开: 切换)
                    .zIndex(Double(列表.count - 序号))
            }
        }
        .padding(已展开 ? 框内边距 : 0)
        .background {
            if 已展开 {
                RoundedRectangle(cornerRadius: Mac圆角.卡片 + 框内边距, style: .continuous)
                    .fill(.fill.tertiary)
                    .transition(.opacity)
            }
        }
    }

    /// “角色”或“系列”卡片：一行行条目。收起时只是作品卡片后面的一层卡片边缘（内容透明，点按展开整组）。
    private func 分类卡片(_ 类: 分类, 已展开: Bool, 深度: Int, 外框已显示: Bool, 展开: @escaping () -> Void) -> some View {
        let 形状 = RoundedRectangle(cornerRadius: Self.行圆角 + 4, style: .continuous)
        // 叠着的卡片按展开后的宽度排版，只把看得见的背景两侧收窄；外框还没出现时布局已经内缩了外框内边距，这里少收那一段
        let 收窄 = 已展开 ? 0 : max(0, 卡片堆叠布局.叠放收窄 * CGFloat(min(深度, 2)) - (外框已显示 ? 0 : Self.框内边距))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(类.条目.enumerated()), id: \.element.id) { 序号, 条目 in
                if 序号 > 0 {
                    Divider().padding(.leading, 12 + Self.下属封面宽度 + 10)
                }
                下属行(条目)
            }
        }
        .padding(4)
        // 内容始终按完整高度排版，叠着时只是被裁成作品卡片的高度（展开时各行不会从挤压的位置跳开）
        .fixedSize(horizontal: false, vertical: true)
        .opacity(已展开 ? 1 : 0)
        .allowsHitTesting(已展开)
        .frame(maxWidth: .infinity, minHeight: 已展开 ? nil : 0, maxHeight: 已展开 ? nil : .infinity, alignment: .topLeading)
        .background {
            ZStack {
                不透明卡片背景(形状)
                // 叠在后面的卡片越靠后越暗
                形状.fill(Color.primary.opacity(已展开 ? 0 : 0.05 * Double(min(深度, 2))))
            }
            .padding(.horizontal, 收窄)
        }
        .mask { 形状.padding(.horizontal, 收窄) }
        .overlay {
            if !已展开 {
                形状.fill(Color.clear)
                    .contentShape(形状)
                    .padding(.horizontal, 收窄)
                    .onTapGesture(perform: 展开)
            }
        }
        .shadow(color: .black.opacity(已展开 ? 0 : 0.08), radius: 2, y: 1)
        // 第三张以后的卡片收起时完全藏在后面
        .opacity(已展开 || 深度 <= 2 ? 1 : 0)
        .accessibilityHidden(!已展开)
    }

    private func 下属行(_ 条目: 下属) -> some View {
        let 行形状 = RoundedRectangle(cornerRadius: Self.行圆角, style: .continuous)
        let 内容 = HStack(spacing: 8) {
            Group {
                switch 条目 {
                case let .角色(角色): Mac综合角色行(角色: 角色, 紧凑: true)
                case let .作品(作品): Mac综合视觉小说行(作品: 作品, 紧凑: true)
                case let .动画漫画(作品): Mac综合作品行(作品: 作品, 紧凑: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(8)
        .padding(.trailing, 4)
        .contentShape(行形状)
        return Group {
            switch 条目 {
            case let .角色(角色): NavigationLink(value: 角色路由(角色)) { 内容 }
            case let .作品(作品): NavigationLink(value: Mac路由.视觉小说(.init(作品))) { 内容 }
            case let .动画漫画(作品): NavigationLink(value: 作品.Mac路由值) { 内容 }
            }
        }
        .buttonStyle(综合搜索卡片按钮样式(形状: 行形状))
    }

    /// 卡片底色要不透明：叠在后面的卡片不能透出来。窗口底色上叠一层四级填充色（浅色模式下是淡灰）
    private func 不透明卡片背景<S: Shape>(_ 形状: S) -> some View {
        ZStack {
            形状.fill(.background)
            形状.fill(.fill.quaternary)
        }
    }

    /// 一张接一张地弹出或收回：展开时从第一张往后，收起时从最后一张往前，每张错开一点时间（和 iPad 相同）
    private func 切换(_ id: String, 当前: Int, 总数: Int) {
        let 目标 = 当前 > 0 ? 0 : 总数
        let 代次 = (动画代次[id] ?? 0) + 1
        动画代次[id] = 代次
        let 步骤 = 目标 > 当前 ? Array((当前 + 1)...目标) : Array((目标..<当前).reversed())
        Task { @MainActor in
            for (序号, 数量) in 步骤.enumerated() {
                if 序号 > 0 { try? await Task.sleep(for: .milliseconds(目标 > 当前 ? 55 : 40)) }
                guard 动画代次[id] == 代次 else { return }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                    平铺选择[id] = 数量
                }
            }
        }
    }

    // MARK: 组件

    /// 一张可以点按的卡片：内边距在链接里面，按下时整张卡片变暗（和 iPad 相同）。
    /// `右侧留白`：卡片堆收起时先把展开后灰框占的宽度留在右侧，展开动画里文字区域宽度不变，长标题不会重新换行。
    private func 卡片链接<Content: View>(_ 路由: Mac路由?, 右侧留白: CGFloat = 0, @ViewBuilder _ content: () -> Content) -> some View {
        let 形状 = Mac圆角.卡片形状
        let 内容 = content()
            .padding(12)
            .padding(.trailing, 右侧留白)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(形状)
        return Group {
            if let 路由 {
                NavigationLink(value: 路由) { 内容 }
            } else {
                内容
            }
        }
        .buttonStyle(综合搜索卡片按钮样式(形状: 形状))
        .background { 不透明卡片背景(形状) }
    }

    /// 和 iPad 相同：“角色N · 系列N”，点按展开或收起
    private func 摘要胶囊(_ text: String, 已展开: Bool, 切换: @escaping () -> Void) -> some View {
        Button(action: 切换) {
            HStack(spacing: 4) {
                Image(systemName: "square.stack")
                Text(verbatim: text)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(已展开 ? 180 : 0))
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            // 不透明：压在卡片边缘上，不能透出下面的卡片
            .background {
                ZStack {
                    Capsule().fill(.background)
                    Capsule().fill(.fill.secondary)
                }
            }
            .overlay { Capsule().strokeBorder(.separator, lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(已展开 ? "已展开" : "已收起"))
    }

    private func 作品组摘要(角色数: Int, 系列数: Int) -> String {
        var 部分: [String] = []
        if 角色数 > 0 { 部分.append(String(localized: "\(角色数)个角色")) }
        if 系列数 > 0 { 部分.append(String(localized: "\(系列数)部系列作品")) }
        return 部分.joined(separator: " · ")
    }

    private func 角色路由(_ 角色: 角色搜索结果) -> Mac路由 {
        .角色(.init(id: 角色.id, 名字: 角色.name, 原名: 角色.original, 图片: 角色.image))
    }

    private var 占位卡片: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.fill.tertiary).frame(width: 56, height: 78)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(.fill.tertiary).frame(width: 180, height: 12)
                Capsule().fill(.fill.quaternary).frame(width: 120, height: 10)
            }
            Spacer()
        }
        .padding(12)
        .background(.fill.quaternary, in: Mac圆角.卡片形状)
    }
}

// MARK: - 行

/// 视觉小说：封面、标题、发行年份与开发商
private struct Mac综合视觉小说行: View {
    let 作品: 视觉小说搜索结果
    var 紧凑 = false
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全

    var body: some View {
        let titles = 作品标题覆盖.shared.应用(作品.titles, 作品键: 本地资料库条目.视觉小说ID(作品.id), 类型: .visualNovel)
        HStack(spacing: 12) {
            Mac安全图片(作品.image?.url.flatMap(URL.init(string:)), sexual: 作品.image?.sexual, violence: 作品.image?.violence,
                        额外限制: 安全.视觉小说需要限制(作品) && !安全.图片需要限制(sexual: 作品.image?.sexual, violence: 作品.image?.violence))
                .frame(width: 紧凑 ? 40 : 56, height: 紧凑 ? 56 : 78)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Mac标题文本(标题偏好.主标题(titles, 默认: 作品.title), 基础大小: 紧凑 ? 14 : 15, 粗体: true, 日文字体: "HiraginoSans-W5")
                    .lineLimit(2)
                Text(verbatim: 作品.Mac说明)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// 动画、漫画与轻小说：封面、标题、类型与年份
private struct Mac综合作品行: View {
    let 作品: 作品搜索结果
    var 紧凑 = false
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全

    var body: some View {
        let titles = 作品标题覆盖.shared.应用(作品.多语言标题, 作品键: 作品.作品键, 类型: 作品.类型)
        HStack(spacing: 12) {
            Mac安全图片(作品.封面.flatMap(URL.init(string:)), sexual: nil, violence: nil, 额外限制: 作品.成人内容 && 安全.色情标签需要限制(true))
                .frame(width: 紧凑 ? 40 : 56, height: 紧凑 ? 56 : 78)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Mac标题文本(标题偏好.主标题(titles, 默认: 作品.标题), 基础大小: 紧凑 ? 14 : 15, 粗体: true, 日文字体: "HiraginoSans-W5")
                    .lineLimit(2)
                Text(verbatim: [作品.类型.localizedTitle, 作品.年份.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// 角色：头像和名字（按“制作人员语言”显示原名或罗马字）
private struct Mac综合角色行: View {
    let 角色: 角色搜索结果
    var 紧凑 = false

    var body: some View {
        HStack(spacing: 12) {
            Mac安全图片(角色.image?.url.flatMap(URL.init(string:)), sexual: 角色.image?.sexual, violence: 角色.image?.violence)
                .frame(width: 紧凑 ? 32 : 48, height: 紧凑 ? 32 : 48)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Mac人名文本(name: 角色.name, original: 角色.original, 基础大小: 紧凑 ? 14 : 15, 粗体: true, 日文字体: "HiraginoSans-W6")
                if !紧凑 {
                    Text("角色").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// 制作人员与会社：图标和名字
private struct Mac综合人物行: View {
    let 图标: String
    let 名字: String
    let 原名: String?
    let 说明: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: 图标)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 48, height: 48)
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Mac人名文本(name: 名字, original: 原名, 基础大小: 15, 粗体: true, 日文字体: "HiraginoSans-W6")
                Text(verbatim: 说明).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// 第一次使用时在设备上建立智能搜索索引的提示（同 iOS 的 智能搜索准备提示），准备完成后消失。
struct Mac智能搜索准备提示: View {
    var body: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在准备智能搜索…")
                .font(.headline)
            Text("首次使用需要从数据库建立索引。这可能需要一些时间。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
