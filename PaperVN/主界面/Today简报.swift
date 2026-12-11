import Combine
import SwiftUI

// MARK: - 问候语

// MARK: - 资料库里的角色生日

// MARK: - 简报

/// 每天第一次打开Today时弹出的简报。和新功能介绍一样一页一页翻。
/// 1. 问候与过去一天的摘要（编辑维护）；2. 今天的Today卡片；3. 资料库里今天播出或发售的作品；
/// 4. 玩过或看过的作品里今天过生日的角色。没有内容的页面跳过。
struct Today简报页面<精选内容: View>: View {
    let 摘要: [Today摘要]
    let 有精选: Bool
    /// Debug 预览：资料库里没有内容时，“不要忘了…”和“还记得吗？”用今天的播出表和热门角色代替。
    var 示例 = false
    let onFinish: () -> Void
    @ViewBuilder let 精选: () -> 精选内容

    enum 页: Hashable {
        case 摘要, 精选, 更新, 生日
    }

    @EnvironmentObject private var auth: 用户登录
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @ObservedObject private var schedule = Today放送表模型.shared
    @ObservedObject private var library = 本地资料库.shared
    @ObservedObject private var sync = PaperVNSync中心.shared
    @ObservedObject private var birthdays = Today资料库生日模型.shared
    @ObservedObject private var popularBirthdays = Today生日模型.shared

    @AppStorage(Today问候名称.来源键) private var nameSource = ""
    /// 问候语可以用 Paper账户的昵称：登录、改昵称后要更新
    @ObservedObject private var paperAccount = PaperAccount账户.shared

    @State private var 当前: 页 = .摘要
    /// 换页方向：向后翻时新页面从右侧进入，返回时从左侧进入。
    @State private var 向后翻页 = true
    @State private var 问候 = Today问候.选择()
    @State private var 打开的摘要: Today摘要?
    @Namespace private var 摘要转场
    private var 节日主题 = 节日主题中心.shared

    private var enabledTypes: Set<作品类型> {
        // “显示类型”只影响搜索结果，Today 显示所有类型
        Set(作品类型.allCases)
    }

    private var 更新: [Today今日更新条目] {
        let items = Today今日更新条目.今天(资料库: library.条目, 放送表: schedule, 动画: true, 视觉小说: true)
        guard 示例, items.isEmpty else { return items }
        return schedule.放送(第: Today放送表模型.今天序号()).filter(\.默认显示).prefix(3).map { item in
            var entry = 本地资料库条目(id: item.作品键, 类型: .anime, 平台ID: [:], 标题: item.作品.标题, 加入时间: nil)
            entry.状态 = .inProgress
            return .放送(item, entry)
        }
    }

    /// 简报只说今天的生日。
    private var 生日角色: [Today生日角色] {
        let today = birthdays.今天的角色
        guard 示例, today.isEmpty else { return today }
        return Array(popularBirthdays.角色.prefix(9))
    }

    /// 关闭的作品类型的摘要不显示（角色属于视觉小说）。
    private var 显示的摘要: [Today摘要] {
        摘要.filter { item in
            guard let subject = item.subject else { return true }
            return enabledTypes.contains(subject.type.作品类型 ?? .visualNovel)
        }
    }

    private var 页面: [页] {
        var pages: [页] = [.摘要]
        if 有精选 { pages.append(.精选) }
        if !更新.isEmpty { pages.append(.更新) }
        if !生日角色.isEmpty { pages.append(.生日) }
        return pages
    }

    private var 序号: Int { 页面.firstIndex(of: 当前) ?? 0 }
    private var 是最后一页: Bool { 序号 == 页面.count - 1 }

    var body: some View {
        ZStack {
            单页(当前)
                .id(当前)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .move(edge: 向后翻页 ? .trailing : .leading),
                            removal: .move(edge: 向后翻页 ? .leading : .trailing)
                        )
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if 节日主题.当前.是圣诞, 当前 == .摘要 {
                圣诞顶部轻雪层(
                    活跃: 当前 == .摘要,
                    高度: 380
                )
                .ignoresSafeArea(edges: .top)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: 当前)
        // 不能 clipped()：内容要滚到顶栏和底栏下面，柔和滚动边缘才有东西可以淡出
        .background(Color.平台分组背景.ignoresSafeArea())
        .平台柔和滚动边缘(for: .top)
        .平台柔和滚动边缘(for: .bottom)
        .navigationBarTitleDisplayMode(.inline)
        // 第一页没有返回按钮，导航栏也要保持显示，否则标题会比其他页面高
        .toolbarVisibility(.visible, for: .navigationBar)
        .toolbar {
            if 序号 > 0 {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        翻页(到: 序号 - 1)
                    } label: {
                        Label("上一页", systemImage: "chevron.backward")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onFinish) {
                    Label("关闭", systemImage: "xmark")
                }
            }
        }
        .平台安全区域栏(edge: .bottom) {
            VStack(spacing: 14) {
                页数指示
                继续按钮
                    .frame(maxWidth: 320)
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $打开的摘要) { item in
            if let introduction = item.introduction {
                Today介绍页面(摘要: item, introduction: introduction)
                    .平台近全屏弹窗(dragIndicator: .visible)
                    .弹窗缩放转场(sourceID: item.id, in: 摘要转场)
            }
        }
        .task(id: "\(library.修订号)|\(enabledTypes.map(\.rawValue).sorted())") {
            await Today资料库生日模型.shared.载入(资料库: library.条目, 类型: enabledTypes)
        }
    }

    private func 单页(_ page: 页) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                标题(page)
                内容(page)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        // 和延迟免费说明一样：底栏（页数指示、继续按钮）下面只用系统的柔和滚动边缘（底部模糊），不再叠加渐变遮罩
    }

    private func 标题(_ page: 页) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if page == .摘要 {
                Text(verbatim: "PaperVN Today")
                    .font(.headline)
                    .foregroundStyle(.tint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: 标题文字(page))
                    .foregroundStyle(.primary)
                Text(verbatim: 副标题文字(page))
                    .foregroundStyle(.secondary)
            }
            .font(.largeTitle.bold())
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func 标题文字(_ page: 页) -> String {
        switch page {
        case .摘要: Today问候.文本(问候, 名字: Today问候名称.名字(auth: auth, 选择: nameSource))
        case .精选: String(localized: "我们为你选出了一些作品")
        case .更新: String(localized: "不要忘了…")
        case .生日: String(localized: "还记得吗？")
        }
    }

    private func 副标题文字(_ page: 页) -> String {
        switch page {
        case .摘要:
            显示的摘要.isEmpty
                ? 中西文间距.去除空格(Date().formatted(.dateTime.month().day().weekday(.wide).locale(locale)))
                : String(localized: "过去一天的摘要")
        case .精选: String(localized: "来自社区推荐")
        case .更新: String(localized: "有\(更新.count)部作品今日播出或发行")
        case .生日: String(localized: "玩过或看过的作品中有\(生日角色.count)名角色生日")
        }
    }

    @ViewBuilder
    private func 内容(_ page: 页) -> some View {
        switch page {
        case .摘要:
            VStack(spacing: 14) {
                ForEach(显示的摘要) { item in
                    Today摘要卡片(item: item) {
                        打开的摘要 = item
                    }
                    .matchedTransitionSource(id: item.id, in: 摘要转场)
                }
            }
        case .精选:
            精选()
        case .更新:
            Today今日更新列表(items: 更新, usesWideLayout: false, zoom: 摘要转场)
        case .生日:
            // 卡片宽度跟随列宽（以前是固定宽度，列比卡片窄时相邻的卡片会重叠）
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100, maximum: 160), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(生日角色) { character in
                    Today生日角色单元(character: character, zoom: 摘要转场)
                }
            }
        }
    }

    /// 与系统的页面指示器一样：当前页是一个拉长的胶囊，其余是小圆点。
    private var 页数指示: some View {
        HStack(spacing: 8) {
            ForEach(页面.indices, id: \.self) { 位置 in
                Capsule()
                    .fill(位置 == 序号 ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 位置 == 序号 ? 20 : 8, height: 8)
            }
        }
        .animation(.smooth(duration: 0.3), value: 序号)
        .animation(.smooth(duration: 0.3), value: 页面.count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("第\(序号 + 1)页，共\(页面.count)页"))
    }

    @ViewBuilder
    private var 继续按钮: some View {
        let 按钮 = Button {
            if 是最后一页 {
                onFinish()
            } else {
                翻页(到: 序号 + 1)
            }
        } label: {
            Text(是最后一页 ? "进入Today" : "继续")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)

        if #available(iOS 26.0, *) {
            按钮.buttonStyle(.glassProminent)
        } else {
            按钮.buttonStyle(.borderedProminent)
        }
    }

    /// 先更新方向，下一帧再换页：被移除的页面会沿用它上一次渲染时的转场。
    private func 翻页(到 目标: Int) {
        let pages = 页面
        guard pages.indices.contains(目标), 目标 != 序号 else { return }
        向后翻页 = 目标 > 序号
        Task { @MainActor in
            withAnimation(.smooth(duration: 0.4)) {
                当前 = pages[目标]
            }
        }
    }
}

// MARK: - 摘要卡片

/// 一条摘要：配图（有的话）与文字；没有配图时搭配的作品封面或角色头像在文字右侧。
/// 写了介绍时，点按整张卡片打开介绍页（和Today卡片的介绍页一样）。
struct Today摘要卡片: View {
    let item: Today摘要
    let onOpen: () -> Void

    @State private var 主题: Today摘要主题?

    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold) private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold) private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred

    private static let 圆角: CGFloat = 24

    var body: some View {
        if item.可以打开 {
            Button(action: onOpen) {
                卡片
            }
            .buttonStyle(.plain)
        } else {
            卡片
        }
    }

    private var 卡片: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image = item.image {
                Color.clear
                    .aspectRatio(image.aspectRatio, contentMode: .fit)
                    .overlay {
                        Today异步图片(url: image.url, maximumPixelSize: 1_600)
                    }
                    .clipped()
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Today摘要文字.富文本(item.text))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let detail = item.detail {
                        Text(Today摘要文字.富文本(detail))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    // 有介绍页的摘要可以点按，用强调色标出来
                    if item.可以打开 {
                        HStack(spacing: 2) {
                            Text("进一步了解")
                            Image(systemName: "chevron.forward")
                                .imageScale(.small)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                        .padding(.top, 4)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                if let subject = item.subject, item.image == nil {
                    主题封面(subject)
                }
            }
            .padding(18)
        }
        .background(Color.平台次级分组背景)
        .clipShape(RoundedRectangle(cornerRadius: Self.圆角, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Self.圆角, style: .continuous))
        .task(id: item.subject.map { "\($0.type.rawValue):\($0.id)" }) {
            guard let subject = item.subject else { return }
            主题 = await Today摘要主题缓存.shared.读取(subject)
        }
    }

    /// 没有配图时文字右侧的封面（角色是圆形头像）。
    private func 主题封面(_ subject: Today关联内容) -> some View {
        let isCharacter = subject.type == .character
        let image = 主题?.图片
        let isRestricted = 内容安全限制判定.图片需要限制(
            sexual: image?.sexual,
            violence: image?.violence,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            violenceThreshold: violenceThreshold,
            mode: filterMode
        )
        let shape = isCharacter
            ? AnyShape(Circle())
            : AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        return Today异步图片(url: URL(string: image?.url ?? ""), maximumPixelSize: 400)
            .frame(width: isCharacter ? 64 : 60, height: isCharacter ? 64 : 84)
            .应用不安全内容限制(isRestricted, method: contentRestrictionMethod, blurRadius: 10)
            .clipShape(shape)
            .overlay {
                shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
    }
}

extension Today介绍页面 {
    /// 摘要的介绍页：封面用自己配的图，没有时用搭配的作品封面或角色图片。
    @MainActor
    init(摘要 item: Today摘要, introduction: Today介绍内容) {
        let subject = item.subject
        let cached = subject.flatMap { Today摘要主题缓存.shared.已缓存($0) }
        self.init(
            imageURL: item.image?.url ?? cached?.图片.url.flatMap(URL.init(string:)),
            visualNovelID: subject?.type == .visualNovel ? subject?.id ?? "" : "",
            eyebrow: String(localized: "过去一天的摘要"),
            description: Today摘要文字.富文本(item.text),
            releaseDate: item.detail,
            introduction: introduction
        )
    }
}

// MARK: - 示例

#if DEBUG
extension Today摘要 {
    /// 预览简报用的示例摘要（只在 Debug 构建、带 `-TodayBriefingSample` 启动参数时使用）。
    /// 文字是示例，不是真实消息。
    static let 示例: [Today摘要] = [
        Today摘要(
            id: "sample-1",
            text: "《とける風花とシロうさぎ》公开了新的宣传图。",
            detail: "示例摘要：可以配一张自己的图，同时搭配作品。",
            subject: Today关联内容(type: .visualNovel, id: "v60331", title: "とける風花とシロうさぎ", original: nil),
            image: Today图片(path: "images/2026-08-07/v60331.jpg", width: 1200, height: 849),
            introduction: Today介绍内容(blocks: [
                Today介绍段落(markdown: "这里是点开摘要后的**详细描述**，和Today卡片的介绍页一样，用`introduction`编写。\n\n"),
                Today介绍段落(style: .secondary, markdown: "灰色的段落可以写补充说明。"),
            ])
        ),
        Today摘要(
            id: "sample-2",
            text: "《葬送的芙莉莲》第二季的新一话播出后，社区评价“**节奏刚刚好**”。",
            detail: "示例摘要：不配图时，作品封面显示在右侧。",
            subject: Today关联内容(type: .anime, id: "a52991", title: "葬送のフリーレン", original: nil),
            introduction: Today介绍内容(blocks: [
                Today介绍段落(markdown: "示例介绍：没有配图时，介绍页顶部使用作品封面。"),
            ])
        ),
        Today摘要(
            id: "sample-3",
            text: "今天是宫泽有纪宁的生日。",
            detail: "示例摘要：没有写介绍时，卡片不能点开。",
            subject: Today关联内容(type: .character, id: "c15850", title: "宮沢有紀寧", original: "宮沢 有紀寧")
        ),
        Today摘要(
            id: "sample-4",
            text: "只有文字的摘要也可以。"
        ),
    ]
}
#endif
