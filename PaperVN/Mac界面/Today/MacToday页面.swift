import Combine
import SwiftUI

/// Today：问候、系统状态、过去一天的摘要、编辑精选的故事、资料库的今日更新、放送表、为你推荐、今日生日、最近活动与随机语录。
/// iOS 每天第一次打开时弹出简报；Mac 不弹窗，摘要放在问候下面（MacToday摘要栏目）。
/// 数据层与 iOS 共用（Today视图模型、Today放送表模型、Today推荐视图模型等），Today 不按“显示类型”过滤推荐以外的内容。
struct MacToday页面: View {
    @EnvironmentObject private var auth: 用户登录
    @Environment(\.locale) private var locale
    @StateObject private var todayModel = Today视图模型()
    @StateObject private var names = Today关联名称视图模型()
    @StateObject private var recommendationModel = Today推荐视图模型()
    @StateObject private var quoteModel = Today语录视图模型()
    @StateObject private var systemStatusModel = 系统状态视图模型()
    @StateObject private var eventModel = PaperVN活动视图模型()
    @AppStorage(活动地区偏好.设置键) private var 活动地区 = 活动地区偏好.默认值
    @ObservedObject private var schedule = Today放送表模型.shared
    @ObservedObject private var birthdays = Today生日模型.shared
    @ObservedObject private var library = 本地资料库.shared
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全
    @AppStorage(为你推荐设置.启用键) private var recommendationEnabled = true
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false
    @AppStorage(Today问候名称.来源键) private var greetingNameSource = ""
    /// 问候语可以用 Paper账户的昵称：登录、改昵称后要更新
    @ObservedObject private var paperAccount = PaperAccount账户.shared
    @AppStorage(PaperVNConnect自动策略.自动转发状态键) private var connectEnabled = false
    @State private var config = Today显示配置.load()
    @State private var 介绍故事: Today故事?
    @State private var 页面边距: CGFloat = 32
    @State private var 页面可见 = false
    private var 节日主题 = 节日主题中心.shared

    private var 启用类型: Set<作品类型> {
        var types = 作品类型显示设置.已启用类型()
        if senkou.隐藏延迟免费功能 { types = types.intersection([.visualNovel]) }
        return types
    }

    private var 故事: [Today故事] {
        (todayModel.feed?.stories ?? []).filter { 启用类型.contains($0.作品类型) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                页眉
                if let notice = systemStatusModel.document?.notice {
                    Mac系统状态提示卡片(notice: notice)
                }
                if let document = systemStatusModel.document, document.summary(at: Date()) != nil {
                    Mac系统状态卡片(document: document, now: Date())
                }
                MacToday摘要栏目(摘要: todayModel.feed?.digest ?? [])
                故事区
                if config.showUpdates { 今日更新区 }
                if config.showAiringSchedule, !senkou.隐藏延迟免费功能 { 放送区 }
                if recommendationEnabled { 推荐区 }
                生日区
                if config.显示最近活动, todayModel.feed != nil || todayModel.errorMessage != nil { 活动区 }
                if config.showQuotes { 语录区 }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 26)
            .frame(maxWidth: 1240, alignment: .leading)
            .frame(maxWidth: .infinity)
            // 书架延伸到窗口边缘
            .environment(\.Mac书架外延, EdgeInsets(top: 0, leading: 页面边距, bottom: 0, trailing: 页面边距))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            页面边距 = (width - min(width, 1240)) / 2 + 32
        }
        .onScrollGeometryChange(for: Int.self) { geometry in
            let raw = geometry.contentOffset.y
            let clamped = raw.isFinite ? max(0, min(50_000, raw)) : 0
            return Int((clamped / 8).rounded())
        } action: { _, bucket in
            if 节日主题.当前.是圣诞 {
                圣诞积雪中心.shared.响应滚动格(bucket)
            }
        }
        .overlay(alignment: .top) {
            if 节日主题.当前.是圣诞 {
                圣诞顶部轻雪层(
                    活跃: 页面可见,
                    高度: 420
                )
                .ignoresSafeArea(edges: .top)
            }
        }
        .onAppear { 页面可见 = true }
        .onDisappear {
            页面可见 = false
            圣诞积雪中心.shared.重置滚动基线()
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Today")
        .sheet(item: $介绍故事) { story in
            MacToday介绍页面(故事: story, 名称: names)
        }
        .task { await systemStatusModel.load() }
        .task(id: config.显示最近活动 ? auth.token + "|" + auth.userID + "|" + 活动地区 : "") {
            guard config.显示最近活动 else { return }
            await eventModel.loadForLibrary(token: auth.token, userID: auth.userID)
        }
        .task(id: locale.identifier + String(connectEnabled)) { await 刷新(强制: false) }
        .task(id: todayModel.feed?.contentFingerprint) {
            if let feed = todayModel.feed { await names.load(stories: feed.stories) }
        }
        .task(id: 启用类型) {
            await birthdays.载入(类型: 启用类型)
            recommendationModel.更新显示类型(启用类型)
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            let latest = Today显示配置.load()
            if latest != config { config = latest }
        }
    }

    private func 刷新(强制: Bool) async {
        await todayModel.load(localeIdentifier: locale.identifier, connectEnabled: connectEnabled, forceRefresh: 强制)
        async let quote: Void = quoteModel.load(forceRefresh: 强制)
        async let airing: Void = schedule.载入(强制刷新: 强制)
        async let recommendations: Void = recommendationModel.loadRecommendations(
            类型: 启用类型, 包含成人内容: !安全.enabled
        )
        _ = await (quote, airing, recommendations)
    }

    // MARK: 页眉

    private var 页眉: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date.now, format: .dateTime.month(.wide).day().weekday(.wide))
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(verbatim: Today问候.文本(Today问候.选择(), 名字: Today问候名称.名字(auth: auth, 选择: greetingNameSource)))
                .font(.largeTitle.bold())
        }
    }

    // MARK: 故事

    @ViewBuilder
    private var 故事区: some View {
        if todayModel.isLoading && todayModel.feed == nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 220)
        } else if let error = todayModel.errorMessage, todayModel.feed == nil {
            ContentUnavailableView {
                Label("Today不可用", systemImage: "doc.text.image")
            } description: {
                Text(verbatim: error)
            } actions: {
                Button("重试") { Task { await 刷新(强制: true) } }
            }
        } else if !故事.isEmpty {
            // 和 iPad 一样是横向书架（4:3），Mac 窗口里一屏放 3 张
            Mac横向书架(间距: 20) {
                ForEach(故事) { story in
                    故事卡片(story)
                        .containerRelativeFrame(.horizontal, count: 3, span: 1, spacing: 20)
                }
            }
            #if DEBUG
            // 调试用：`-MacTodayStorySample YES` 打开第一个有介绍的故事
            .onAppear {
                guard UserDefaults.standard.bool(forKey: "MacTodayStorySample") else { return }
                介绍故事 = 故事.first { $0.introduction?.isSupported == true }
            }
            #endif
        }
    }

    @ViewBuilder
    private func 故事卡片(_ story: Today故事) -> some View {
        let card = MacToday故事卡片(故事: story, 名称: names)
        if story.introduction?.isSupported == true {
            Button { 介绍故事 = story } label: { card }
                .buttonStyle(.plain)
        } else if let route = 故事路由(story) {
            NavigationLink(value: route) { card }
                .buttonStyle(.plain)
        } else {
            card
        }
    }

    private func 故事路由(_ story: Today故事) -> Mac路由? {
        if let workID = story.workID {
            if let work = names.workNames[workID] { return work.Mac路由值 }
            guard let parsed = 作品搜索结果.解析(workID) else { return nil }
            return .作品(作品详情目标(
                kind: parsed.类型 == .anime ? .anime : .manga, malID: parsed.malID, 标题: story.accessibilityTitle, 封面: nil,
                aniListID: parsed.aniListID, bangumiID: parsed.bangumiID, 类型: parsed.类型
            ))
        }
        guard !story.visualNovelID.isEmpty else { return nil }
        let name = names.visualNovelNames[story.visualNovelID]
        return .视觉小说(.init(id: story.visualNovelID, 标题: name?.title ?? story.accessibilityTitle, 多语言标题: name?.titles, 封面: name?.imageURL?.absoluteString))
    }

    // MARK: 今日更新

    @ViewBuilder
    private var 今日更新区: some View {
        let items = Today今日更新条目.今天(
            资料库: library.条目, 放送表: schedule,
            动画: 启用类型.contains(.anime), 视觉小说: 启用类型.contains(.visualNovel)
        )
        if !items.isEmpty {
            Mac分区("今日更新") {
                Mac横向书架 {
                    ForEach(items) { item in
                        switch item {
                        case let .放送(airing, entry):
                            条目卡片(entry, 说明: String(localized: "第\(airing.话数)话 · \(airing.放送时间.formatted(date: .omitted, time: .shortened))"))
                        case let .发售(entry):
                            条目卡片(entry, 说明: String(localized: "今天发售"))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func 条目卡片(_ entry: 本地资料库条目, 说明: String) -> some View {
        let title = entry.显示标题(偏好: 标题偏好.偏好, 回退: 标题偏好.回退, 允许非官方: 标题偏好.允许非官方)
        let card = Mac作品卡片(
            封面: entry.Mac封面地址, 色情: entry.vndb?.vn.image?.sexual, 暴力: entry.vndb?.vn.image?.violence,
            标题: title, 说明: 说明, 宽度: 140, 圆角: Mac圆角.卡片
        )
        if let route = entry.Mac路由值(标题: title.text) {
            NavigationLink(value: route) { card }.buttonStyle(.plain)
        } else {
            card
        }
    }

    // MARK: 放送表（与 iOS 相同：没有标题，星期条本身说明这是放送表）

    private var 放送区: some View {
        Mac放送表()
    }

    // MARK: 为你推荐

    @ViewBuilder
    private var 推荐区: some View {
        let items = Array(recommendationModel.recommendations.prefix(18))
        if !items.isEmpty {
            Mac分区("为你推荐") {
                Mac横向书架 {
                    ForEach(items) { item in
                        switch item {
                        case let .视觉小说(recommendation):
                            let vn = recommendation.visualNovel
                            NavigationLink(value: Mac路由.视觉小说(vn.Mac入口)) {
                                Mac作品卡片(
                                    封面: vn.image?.url, 色情: vn.image?.sexual, 暴力: vn.image?.violence,
                                    标题: 标题偏好.主标题(vn.详情多语言标题, 默认: vn.title), 说明: vn.Mac说明, 宽度: 140, 圆角: Mac圆角.卡片
                                )
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { recommendationModel.记录打开(item) })
                        case let .作品(recommendation):
                            let work = recommendation.作品
                            NavigationLink(value: work.Mac路由值) {
                                Mac作品卡片(
                                    封面: work.封面, 额外限制: work.成人内容 && 安全.色情标签需要限制(true),
                                    标题: 标题偏好.主标题(作品标题覆盖.shared.应用(work.多语言标题, 作品键: work.作品键, 类型: work.类型), 默认: work.标题),
                                    说明: work.类型.localizedTitle, 宽度: 140, 圆角: Mac圆角.卡片
                                )
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { recommendationModel.记录打开(item) })
                        }
                    }
                }
                .onAppear { recommendationModel.记录展示(items) }
            }
        } else if recommendationModel.isLoading && !recommendationModel.hasLoaded {
            Mac分区("为你推荐") {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }

    // MARK: 今日生日

    @ViewBuilder
    private var 生日区: some View {
        let characters = birthdays.角色.filter { !$0.是明天 }
        if !characters.isEmpty {
            Mac分区("今日生日") {
                Mac横向书架(间距: 6) {
                    ForEach(characters) { character in
                        let image = 角色图片(url: character.图片, dims: nil, sexual: character.图片色情, violence: character.图片暴力)
                        let card = Mac角色卡片(图片: image, 名字: character.名字, 原名: character.原名)
                        switch character.来源 {
                        case let .视觉小说(source):
                            NavigationLink(value: Mac路由.角色(.init(id: source.id, 名字: source.name, 原名: source.original, 图片: image))) { card }
                                .buttonStyle(.plain)
                        case let .作品(work):
                            NavigationLink(value: work.Mac路由值) { card }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: 最近活动（与 iOS 相同：按资料库推荐相关的活动；推荐到时标题是“与你相关的活动”）

    private var 活动区: some View {
        Mac活动栏目(
            events: eventModel.events,
            isLoading: eventModel.isLoading,
            hasLoaded: eventModel.hasLoaded,
            errorMessage: eventModel.errorMessage,
            cardScene: .today,
            title: eventModel.isPersonalized ? String(localized: "与你相关的活动") : nil,
            hidesWhenEmpty: true,
            onRetry: {
                Task { await eventModel.loadForLibrary(token: auth.token, userID: auth.userID, forceRefresh: true) }
            }
        )
    }

    // MARK: 随机语录

    /// 来源行：图标、文字、右箭头（与 iOS 相同）
    private func 语录来源行(icon: String, text: AttributedString) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .center)
            Text(text)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var 语录区: some View {
        if let quote = quoteModel.quote {
            Mac分区("随机语录") {
                Button {
                    Task { await quoteModel.load(forceRefresh: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(quoteModel.isLoading)
                .accessibilityLabel("换一句")
            } content: {
                // 和 iOS 宽屏的随机语录相同：左边是引号和语录，分隔线右边是来源（角色、作品），不放角色头像
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: "quote.opening")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(verbatim: quote.quote)
                            .font(.body)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if quote.character != nil || quote.visualNovel != nil {
                        Divider()
                        VStack(alignment: .leading, spacing: 10) {
                            if let character = quote.character {
                                let image = 角色图片(url: character.image?.url, dims: character.image?.dims, sexual: character.image?.sexual, violence: character.image?.violence)
                                NavigationLink(value: Mac路由.角色(.init(id: character.id, 名字: character.name, 原名: character.original, 图片: image))) {
                                    语录来源行(icon: "person.crop.rectangle.stack", text: Today语录来源文本.角色(character, 偏好: staffNameLang))
                                }
                                .buttonStyle(.plain)
                            }
                            if let vn = quote.visualNovel {
                                NavigationLink(value: Mac路由.视觉小说(.init(
                                    id: vn.id, 标题: vn.title,
                                    多语言标题: vn.titles?.map { 用户多语言标题(lang: $0.lang, title: $0.title, latin: $0.latin, official: $0.official ?? false, main: $0.main ?? false) },
                                    封面: vn.image?.url, 封面色情: vn.image?.sexual, 封面暴力: vn.image?.violence
                                ))) {
                                    语录来源行(icon: "zipper.page", text: Today语录来源文本.作品(
                                        vn, 偏好: preferredTitleLang, 备用: fallbackTitleLang, 允许非官方标题: allowUnofficialTitles
                                    ))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 16)
                        .frame(maxWidth: 360, alignment: .leading)
                    }
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
        }
    }
}

/// Today 的故事卡片：大图上写着眉标与标题，下面是一句介绍。
struct MacToday故事卡片: View {
    let 故事: Today故事
    @ObservedObject var 名称: Today关联名称视图模型
    var 同心圆角 = false
    @作品列表标题偏好读取 private var 标题偏好

    private var 图片: URL? {
        if let workID = 故事.workID {
            return 故事.image?.url ?? 名称.workNames[workID]?.封面.flatMap(URL.init(string:))
        }
        return 故事.image?.url ?? 名称.visualNovelNames[故事.visualNovelID]?.imageURL
    }

    private var 标题: 标题工具.标题结果 {
        if let workID = 故事.workID, let work = 名称.workNames[workID] {
            return 标题偏好.主标题(作品标题覆盖.shared.应用(work.多语言标题, 作品键: work.作品键, 类型: work.类型), 默认: work.标题)
        }
        if let name = 名称.visualNovelNames[故事.visualNovelID] {
            return 标题偏好.主标题(name.titles, 默认: name.title)
        }
        return 标题工具.标题结果(text: 故事.accessibilityTitle, isJapanese: false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .aspectRatio(Today布局.iPadCardAspectRatio, contentMode: .fit)
                .overlay { Mac网络图片(图片) }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: 故事.eyebrow)
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.white.opacity(0.85))
                    Mac标题文本(标题, 基础大小: 18, 粗体: true, 日文字体: "HiraginoSans-W6")
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                .padding(16)
            }
            // 放在介绍弹窗里时和弹窗外框同心（圆角 = 弹窗圆角减去间距），其他地方用卡片圆角
            .clipShape(同心圆角 ? AnyShape(ConcentricRectangle(corners: .concentric(minimum: 12), isUniform: true)) : AnyShape(Mac圆角.卡片形状))
            .overlay(alignment: .top) {
                if !同心圆角, 节日主题中心.shared.当前.是圣诞 {
                    圣诞卡片动态积雪层(圆角: Mac圆角.卡片, 相位种子: 故事.id.hashValue)
                }
            }
            .shadow(color: .black.opacity(0.14), radius: 7, y: 4)
            .Mac书架图片()
            Text(verbatim: 故事.description)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
    }
}

/// 故事的介绍：标题图与正文（Markdown），下面列出相关的作品。
struct MacToday介绍页面: View {
    private static let 正文边距: CGFloat = 26
    let 故事: Today故事
    @ObservedObject var 名称: Today关联名称视图模型
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 标题图、图下的简介和正文左边在同一条线上（都离弹窗边框“正文边距”）。
                    // 圆角和弹窗外框同心；间距和弹窗圆角差不多大时同心圆角会太小，最小 12
                    MacToday故事卡片(故事: 故事, 名称: 名称, 同心圆角: true)
                        .allowsHitTesting(false)
                    if let introduction = 故事.introduction {
                        ForEach(Array(introduction.blocks.enumerated()), id: \.offset) { _, block in
                            Text((try? AttributedString(markdown: block.markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(block.markdown))
                                .font(block.style == .primary ? .body : .callout)
                                .foregroundStyle(block.style == .primary ? .primary : .secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let author = introduction.author {
                            Text(verbatim: author)
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(Self.正文边距)
            }
            Divider()
            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 620, height: 680)
    }
}


/// 这一周的放送：星期条选一天，海报写着播出时间（今天下一部是强调色）、标题与第几话；已播出的变淡。
/// 默认只列出有一定人气的作品，资料库里的作品不受限制（同 iOS 的 Today播出表栏目）。
private struct Mac放送表: View {
    @ObservedObject private var schedule = Today放送表模型.shared
    @ObservedObject private var library = 本地资料库.shared
    @作品列表标题偏好读取 private var 标题偏好
    @State private var selectedDay: Int?

    private var day: Int { selectedDay ?? Today放送表模型.今天序号() }

    var body: some View {
        let index = Today资料库动画索引(library.条目)
        let items = schedule.放送(第: day).filter { $0.默认显示 || index.查找($0) != nil }
        let isToday = day == Today放送表模型.今天序号()
        let nextID = isToday ? items.first(where: { $0.放送时间 > Date() })?.id : nil
        VStack(alignment: .leading, spacing: 14) {
            if !schedule.放送.isEmpty {
                Mac星期条(selection: Binding(get: { day }, set: { value in
                    withAnimation(.snappy(duration: 0.25)) { selectedDay = value }
                }))
                if items.isEmpty {
                    Text("这一天没有放送")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    Mac横向书架(间距: 14, 初始序号: nextID.flatMap { id in items.firstIndex { $0.id == id } }) {
                        ForEach(items) { item in
                            NavigationLink(value: item.作品.Mac路由值) {
                                海报(item, entry: index.查找(item), isNext: item.id == nextID)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .id(day)
                }
            } else if let message = schedule.错误信息 {
                VStack(spacing: 8) {
                    Text(verbatim: message).foregroundStyle(.secondary)
                    Button("重试") { Task { await schedule.载入(强制刷新: true) } }
                }
                .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text("正在加载放送表…")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 180)
            }
        }
    }

    private func 海报(_ item: Today放送, entry: 本地资料库条目?, isNext: Bool) -> some View {
        let titles = 作品标题覆盖.shared.应用(item.作品.多语言标题, 作品键: item.作品键, 类型: .anime)
        let title = 标题偏好.主标题(titles, 默认: item.作品.标题)
        let shape = Mac圆角.卡片形状
        return Color.clear
            .frame(width: 150, height: 150 * Today海报.高度 / Today海报.宽度)
            .overlay { Mac网络图片(item.作品.封面) }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0), location: 0.4),
                        .init(color: .black.opacity(0.35), location: 0.65),
                        .init(color: .black.opacity(0.82), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Mac标题文本(title, 基础大小: 15, 粗体: true, 日文字体: "HiraginoSans-W6")
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Text(Today日程格式.话数(item.话数)).opacity(0.8)
                        if let status = entry?.状态 {
                            Text(status.localizedTitle(for: .anime)).fontWeight(.semibold)
                        }
                    }
                    .font(.caption2)
                    .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(10)
            }
            .overlay(alignment: .topLeading) {
                Text(verbatim: Today日程格式.时间(item.放送时间))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(isNext ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background {
                        if isNext { Capsule().fill(.tint) } else { Capsule().fill(.regularMaterial) }
                    }
                    .padding(8)
            }
            .clipShape(shape)
            .overlay { shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5) }
            .opacity(item.放送时间 <= Date() ? 0.72 : 1)
            .contentShape(shape)
    }
}

/// 星期条：一周七天，今天是强调色，选中的一天是强调色胶囊。
private struct Mac星期条: View {
    @Binding var selection: Int
    @Environment(\.locale) private var locale
    @Namespace private var namespace

    var body: some View {
        let start = Today放送表模型.本周().start
        let today = Today放送表模型.今天序号()
        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { index in
                let date = Today放送表模型.日期(index, 周开始: start)
                let isSelected = index == selection
                Button {
                    selection = index
                } label: {
                    VStack(spacing: 1) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).locale(locale)))
                            .font(.caption2.weight(.semibold))
                        Text(verbatim: String(Today放送表模型.日历.component(.day, from: date)))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(
                        isSelected ? AnyShapeStyle(.white)
                            : index == today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            Capsule().fill(.tint).matchedGeometryEffect(id: "selection", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(date.formatted(.dateTime.month().day().weekday(.wide).locale(locale)))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.fill.quaternary, in: Capsule())
        .frame(maxWidth: 520)
    }
}
