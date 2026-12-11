import SwiftUI

/// 搜索页没有搜索词时的首页。iPad（常规宽度）和 Mac 相同：最近搜索、浏览类别、本季新番、最近发行、热门标签（Mac 热门标签在最近发行前）；
/// iPhone（紧凑宽度）只有浏览类别的卡片，不写分区标题。
/// 点按类别打开这一类的浏览页（就是原来搜索页的浏览列表，可以排序与筛选）。
struct 搜索首页: View {
    /// 可以浏览的类别（随“显示类型”与延迟免费设置）
    let 类别: [搜索浏览类别]
    /// 点按最近搜索的关键词
    let 搜索关键词: (String) -> Void

    @EnvironmentObject private var auth: 用户登录
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject private var 最近 = 最近搜索记录.shared
    /// 最近发行（VNDB 按热度排的热门作品长期不变，换成最近发行）
    @StateObject private var 最近发行 = 探索分页视图模型(source: .visualNovel(.recent))
    /// 从最近发行的作品里统计的热门标签
    @State private var 热门标签: [探索标签] = []
    /// 内容限制为“模糊”时，轻点两次后显示被模糊的色情标签
    @State private var 已解除色情标签 = false
    @StateObject private var 本季 = 作品浏览视图模型()
    @StateObject private var blurRevealConfirmation = 模糊解除确认器()
    @State private var 已解除封面: Set<String> = []
    @作品列表标题偏好读取 private var 标题偏好
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold) private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold) private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred

    /// iPhone 只显示浏览类别
    private var 只有类别: Bool { horizontalSizeClass != .regular }
    private var 显示本季新番: Bool { !只有类别 && 类别.contains(.anime) }
    private var 显示视觉小说: Bool { !只有类别 && 类别.contains(.visualNovel) }
    private var 页面边距: CGFloat { horizontalSizeClass == .regular ? 28 : 16 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if !只有类别, !最近.关键词.isEmpty { 最近搜索 }
                浏览类别
                if 显示本季新番 { 本季新番 }
                if 显示视觉小说 {
                    最近发行区
                    热门标签区
                }
            }
            .padding(.vertical, 16)
        }
        // iPhone 只有类别卡片，放得下时不滚动（字体很大放不下时仍可以滚动）
        .scrollBounceBehavior(只有类别 ? .basedOnSize : .automatic)
        .平台柔和滚动边缘(for: .top)
        .task {
            guard 显示本季新番 else { return }
            本季.设置排序(作品浏览排序选择(sort: .popularity), for: .anime)
            本季.设置筛选(作品浏览筛选.本季(), for: .anime)
            本季.加载首页(.anime)
        }
        .task {
            guard 显示视觉小说 else { return }
            if 最近发行.itemsAreEmpty { await 最近发行.loadFirstPage() }
        }
        // 只用第一页统计：往下加载更多时标签不跟着跳
        .onChange(of: 最近发行.visualNovels.prefix(40).map(\.id), initial: true) { 更新热门标签() }
        .onChange(of: contentFilterEnabled) { 更新热门标签() }
        .onChange(of: filterMode) { 更新热门标签() }
        .onChange(of: contentRestrictionMethod) { 更新热门标签() }
        .overlay(alignment: .bottom) {
            模糊解除提示(isPresented: blurRevealConfirmation.isPromptVisible)
                .padding(.bottom, 18)
        }
        .onDisappear { blurRevealConfirmation.cancel() }
    }

    // MARK: 分区

    private func 分区标题<Accessory: View>(_ title: LocalizedStringKey, @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title2.weight(.bold))
            Spacer(minLength: 8)
            accessory()
        }
        .padding(.horizontal, 页面边距)
    }

    private var 最近搜索: some View {
        VStack(alignment: .leading, spacing: 10) {
            分区标题("最近搜索") {
                Button("清除") { withAnimation { 最近.清除() } }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(最近.关键词, id: \.self) { text in
                        Button {
                            搜索关键词(text)
                        } label: {
                            Label(text, systemImage: "clock.arrow.circlepath")
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .contextMenu {
                            Button("删除", systemImage: "trash", role: .destructive) { 最近.删除(text) }
                        }
                    }
                }
                .padding(.horizontal, 页面边距)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var 浏览类别: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !只有类别 {
                分区标题("浏览类别") { EmptyView() }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: horizontalSizeClass == .regular ? 200 : 150), spacing: 12)], spacing: 12) {
                ForEach(类别) { item in
                    NavigationLink {
                        搜索类别页面(类别: item)
                    } label: {
                        搜索类别卡片(类别: item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 页面边距)
        }
    }

    private var 本季新番: some View {
        let items = Array((本季.结果[.anime] ?? []).prefix(20))
        return VStack(alignment: .leading, spacing: 10) {
            分区标题("本季新番") {
                NavigationLink("查看全部") { 搜索类别页面(类别: .anime) }
            }
            switch 本季.页面状态(.anime) {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            case .empty, .failed:
                Text("无结果").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            case .loaded:
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(items) { item in
                            Senkou导航链接 {
                                作品详情(目标: item.详情目标)
                            } label: {
                                Today推荐海报(
                                    封面: URL(string: item.封面 ?? ""),
                                    标题: 标题偏好.主标题(作品标题覆盖.shared.应用(item.多语言标题, 作品键: item.作品键, 类型: item.类型), 默认: item.标题),
                                    类型: nil,
                                    isRestricted: false,
                                    restrictionMethod: contentRestrictionMethod,
                                    canRevealCover: false,
                                    revealCover: {}
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, 页面边距, for: .scrollContent)
                .scrollIndicators(.hidden)
            }
        }
    }

    private var 热门标签区: some View {
        VStack(alignment: .leading, spacing: 10) {
            分区标题("热门标签") {
                NavigationLink("查看全部") { 搜索类别页面(类别: .tag) }
            }
            if 热门标签.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            } else {
                // 与 Mac 相同：自动换行，从左往右排
                FlowLayout(spacing: 8) {
                    ForEach(热门标签) { tag in
                        // 与详情页的标签相同：内容限制为“模糊”时色情标签先模糊，轻点两次显示（“隐藏”时统计里已经去掉）
                        if 色情标签需要限制(tag), !已解除色情标签 {
                            Button {
                                guard 内容安全限制判定.允许手动解除模糊(色情限制: true) else { return }
                                blurRevealConfirmation.request(id: "search-home-tags") {
                                    withAnimation(.easeInOut(duration: 0.22)) { 已解除色情标签 = true }
                                }
                            } label: {
                                Text(verbatim: Self.标签名(tag))
                                    .lineLimit(1)
                                    .blur(radius: 5)
                                    .opacity(0.72)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .accessibilityLabel(Text("内容已隐藏"))
                        } else {
                            NavigationLink {
                                搜索(标签浏览: 搜索首页.标签浏览(
                                    tag,
                                    候选: 热门标签.filter { !色情标签需要限制($0) || 已解除色情标签 },
                                    候选标题: String(localized: "热门标签")
                                ))
                            } label: {
                                Text(verbatim: Self.标签名(tag))
                                    .lineLimit(1)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                    }
                }
                .padding(.horizontal, 页面边距)
            }
        }
    }

    private func 色情标签需要限制(_ tag: 探索标签) -> Bool {
        内容安全限制判定.色情标签需要限制(tag.category == "ero", enabled: contentFilterEnabled, mode: filterMode)
    }

    private func 更新热门标签() {
        let 隐藏 = contentRestrictionMethod == .hidden
        热门标签 = 最近发行热门标签.统计(Array(最近发行.visualNovels.prefix(40))) { tag in
            隐藏 && 内容安全限制判定.色情标签需要限制(tag.category == "ero", enabled: contentFilterEnabled, mode: filterMode)
        }
    }

    private var 最近发行区: some View {
        VStack(alignment: .leading, spacing: 10) {
            分区标题("最近发行") {
                NavigationLink("查看全部") { 最近发行列表页面() }
            }
            if 最近发行.visualNovels.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(最近发行.visualNovels.prefix(30)) { item in
                            let revealed = 已解除封面.contains(item.id)
                            let restricted = 内容安全限制判定.图片需要限制(
                                sexual: item.image?.sexual, violence: item.image?.violence,
                                enabled: contentFilterEnabled, sexualThreshold: sexualThreshold,
                                violenceThreshold: violenceThreshold, mode: filterMode
                            ) && !revealed
                            NavigationLink {
                                视觉小说详情(
                                    vnID: item.id, auth: auth, initialTitle: item.title, initialTitles: item.详情多语言标题,
                                    initialImageURL: item.image?.url, initialImageSexual: item.image?.sexual,
                                    initialImageViolence: item.image?.violence, initialImageDimensions: item.image?.dims
                                )
                            } label: {
                                Today推荐海报(
                                    封面: URL(string: item.image?.url ?? item.image?.thumbnail ?? ""),
                                    标题: 标题偏好.主标题(item.详情多语言标题, 默认: item.title),
                                    类型: nil,
                                    isRestricted: restricted,
                                    restrictionMethod: contentRestrictionMethod,
                                    canRevealCover: true,
                                    revealCover: {
                                        blurRevealConfirmation.request(id: "search-home-\(item.id)") {
                                            withAnimation(.easeInOut(duration: 0.22)) { _ = 已解除封面.insert(item.id) }
                                        }
                                    }
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, 页面边距, for: .scrollContent)
                .scrollIndicators(.hidden)
            }
        }
    }

    // MARK: 工具

    static func 标签名(_ tag: 探索标签) -> String {
        let value = 视觉小说标签(id: tag.id, name: tag.name, rating: 0, spoiler: 0, lie: nil, category: tag.category)
        return VNDB标签人工翻译.界面译文(for: value) ?? tag.name
    }

    /// 点按标签：搜索页的标签浏览（同时带有这个标签的视觉小说，可以再加标签、筛选）
    /// `候选` 是页面上的其他标签（热门标签、标签列表前面的），进入后作为“+”菜单的候选
    static func 标签浏览(_ tag: 探索标签, 候选: [探索标签] = [], 候选标题: String? = nil) -> 标签浏览 {
        .init(
            对象: .视觉小说,
            已选: [.init(值: tag.id, 名称: 标签名(tag))],
            候选: 候选.filter { $0.id != tag.id }.map { .init(值: $0.id, 名称: 标签名($0)) },
            候选标题: 候选.isEmpty ? nil : 候选标题
        )
    }
}

/// 搜索首页“最近发行”的“查看全部”：已经发行的视觉小说，按发行日期从新到旧。
private struct 最近发行列表页面: View {
    @StateObject private var model = 探索分页视图模型(source: .visualNovel(.recent))

    var body: some View {
        平台滚动页面 {
            探索内联视觉小说列表(viewModel: model, emptyTitle: "无结果")
        }
        .探索列表样式()
        .navigationTitle("最近发行")
        .平台内联导航标题()
        .task {
            if model.itemsAreEmpty { await model.loadFirstPage() }
        }
        .refreshable {
            await model.loadFirstPage(forceRefresh: true)
        }
    }
}

/// 浏览类别里的一类：标签是标签列表，其他是搜索页的浏览列表（固定这一类，不显示搜索框）。
struct 搜索类别页面: View {
    let 类别: 搜索浏览类别

    var body: some View {
        if 类别 == .tag {
            搜索标签列表页面()
        } else if 类别 == .trait {
            搜索特征列表页面()
        } else {
            搜索(showsSearchField: false, 浏览类别: 类别)
        }
    }
}

/// 标签（跨类型）：在筛选菜单里选作品类型和分类。视觉小说是 VNDB 的标签（按作品数排列，分类有内容、技术、色情）；
/// 动画、漫画、轻小说是 AniList 的类型与标签（内置目录，按分类排列）。点按打开带有这个标签的作品。
struct 搜索标签列表页面: View {
    @State private var 已选类型: 作品类型?
    @State private var 类别: 探索标签类别?
    /// AniList 的分类；“Genre”是类型
    @State private var AniList分类: String?
    @AppStorage(作品类型显示设置.键(.anime)) private var animeEnabled = true
    @AppStorage(作品类型显示设置.键(.manga)) private var mangaEnabled = true
    @AppStorage(作品类型显示设置.键(.lightNovel)) private var lightNovelEnabled = true
    @AppStorage(作品类型显示设置.键(.visualNovel)) private var visualNovelEnabled = true
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    private var 可选类型: [作品类型] {
        var types: Set<作品类型> = []
        if visualNovelEnabled { types.insert(.visualNovel) }
        if animeEnabled { types.insert(.anime) }
        if mangaEnabled { types.insert(.manga) }
        if lightNovelEnabled { types.insert(.lightNovel) }
        if senkou.隐藏延迟免费功能 { types.subtract([.anime, .manga, .lightNovel]) }
        let result = 搜索浏览类别.tag.可选作品类型(已启用: types)
        return result.isEmpty ? [.visualNovel] : result
    }

    private var 当前类型: 作品类型 {
        let types = 可选类型
        return 已选类型.flatMap { types.contains($0) ? $0 : nil } ?? types[0]
    }

    /// 内容限制为“隐藏”时不列出色情标签，分类里也没有“色情”
    private var 隐藏色情标签: Bool {
        contentRestrictionMethod == .hidden
            && 内容安全限制判定.色情标签需要限制(true, enabled: contentFilterEnabled, mode: filterMode)
    }

    var body: some View {
        Group {
            if 当前类型 == .visualNovel {
                搜索标签列表(来源: 类别.map { .category($0) } ?? .popular)
                    .id(类别)
            } else {
                AniList标签列表(类型: 当前类型, 分类: AniList分类)
            }
        }
        .navigationTitle(搜索浏览类别.tag.标题)
        .平台内联导航标题()
        .搜索类别副标题(可选类型.count > 1 ? 当前类型.localizedTitle : nil)
        .toolbar {
            ToolbarItem(placement: .平台主操作) {
                Menu {
                    if 可选类型.count > 1 {
                        Section("作品类型") {
                            Picker("作品类型", selection: Binding(get: { 当前类型 }, set: { 已选类型 = $0 })) {
                                ForEach(可选类型, id: \.self) { type in
                                    Label(type.localizedTitle, systemImage: type.symbolName).tag(type)
                                }
                            }
                            .pickerStyle(.inline)
                        }
                    }
                    Section("类别") {
                        if 当前类型 == .visualNovel {
                            Picker("类别", selection: $类别) {
                                Text("全部").tag(探索标签类别?.none)
                                ForEach(探索标签类别.allCases.filter { !(隐藏色情标签 && $0.rawValue == "ero") }) { category in
                                    let style = 视觉小说标签类别样式(category: category.rawValue)
                                    Label(style.title, systemImage: style.systemImage).tag(探索标签类别?.some(category))
                                }
                            }
                            .pickerStyle(.inline)
                        } else {
                            Picker("类别", selection: $AniList分类) {
                                Text("全部").tag(String?.none)
                                ForEach(AniList标签列表.分类, id: \.self) { category in
                                    Label(AniList标签列表.分类名称(category), systemImage: AniList标签列表.分类图标(category))
                                        .tag(String?.some(category))
                                }
                            }
                            .pickerStyle(.inline)
                        }
                    }
                } label: {
                    let 已筛选 = 当前类型 == .visualNovel ? 类别 != nil : AniList分类 != nil
                    Label("筛选", systemImage: 已筛选 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                }
            }
        }
        .onChange(of: 隐藏色情标签) { _, hidden in
            if hidden, 类别?.rawValue == "ero" { 类别 = nil }
        }
    }
}

/// AniList 的类型与标签（内置目录，不含成人标签）。
private struct AniList标签列表: View {
    let 类型: 作品类型
    let 分类: String?

    static let 分类: [String] = ["Genre"] + AniList标签.目录.map(\.分类)

    static func 分类名称(_ category: String) -> String {
        category == "Genre" ? String(localized: "类型") : AniList标签.分类名称(category)
    }

    static func 分类图标(_ category: String) -> String {
        switch category {
        case "Genre": "square.grid.2x2"
        case "Theme": "lightbulb"
        case "Setting": "map"
        case "Cast": "person.2"
        case "Demographic": "person.3"
        case "Technical": "wrench.and.screwdriver"
        default: "tag"
        }
    }

    private static func 标签(_ category: String) -> [String] {
        category == "Genre" ? 作品浏览筛选.类型名称 : AniList标签.目录.first { $0.分类 == category }?.标签 ?? []
    }

    var body: some View {
        List {
            ForEach(分类.map { [$0] } ?? Self.分类, id: \.self) { category in
                Section {
                    ForEach(Self.标签(category), id: \.self) { name in
                        NavigationLink {
                            搜索(标签浏览: 标签浏览(
                                对象: .作品(类型),
                                已选: [.init(值: name, 名称: AniList标签.显示名称(name))],
                                候选: []
                            ))
                        } label: {
                            Label {
                                Text(verbatim: AniList标签.显示名称(name))
                            } icon: {
                                Image(systemName: Self.分类图标(category))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    if 分类 == nil { Text(verbatim: Self.分类名称(category)) }
                }
            }
        }
    }
}

private struct 搜索标签列表: View {
    @StateObject private var model: 探索分页视图模型
    @StateObject private var blurRevealConfirmation = 模糊解除确认器()
    @State private var 已解除色情标签 = false
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred

    init(来源: 探索标签来源) {
        _model = StateObject(wrappedValue: 探索分页视图模型(source: .tag(来源)))
    }

    private func 需要限制(_ tag: 探索标签) -> Bool {
        内容安全限制判定.色情标签需要限制(tag.category == "ero", enabled: contentFilterEnabled, mode: filterMode)
    }

    /// 与搜索首页的热门标签相同：内容限制为“隐藏”时不列出色情标签，“模糊”时模糊、轻点两次显示
    private var 显示的标签: [探索标签] {
        contentRestrictionMethod == .hidden ? model.tags.filter { !需要限制($0) } : model.tags
    }

    var body: some View {
        Group {
            if model.itemsAreEmpty, let error = model.errorMessage {
                ContentUnavailableView {
                    Label("无法加载", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(verbatim: error)
                } actions: {
                    Button("重试") { Task { await model.loadFirstPage(forceRefresh: true) } }
                }
            } else if model.itemsAreEmpty, model.initialLoadState == .finished {
                ContentUnavailableView("无结果", systemImage: "tag")
            } else if model.itemsAreEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let tags = 显示的标签
                List(tags) { tag in
                    Group {
                        if 需要限制(tag), !已解除色情标签 {
                            Button {
                                guard 内容安全限制判定.允许手动解除模糊(色情限制: true) else { return }
                                blurRevealConfirmation.request(id: "search-tag-list") {
                                    withAnimation(.easeInOut(duration: 0.22)) { 已解除色情标签 = true }
                                }
                            } label: {
                                行(tag)
                                    .blur(radius: 5)
                                    .opacity(0.72)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("内容已隐藏"))
                        } else {
                            NavigationLink {
                                // 列表前面的标签（按作品数）作为“+”菜单的候选
                                搜索(标签浏览: 搜索首页.标签浏览(tag, 候选: tags.prefix(30).filter { !需要限制($0) || 已解除色情标签 }, 候选标题: String(localized: "常用标签")))
                            } label: {
                                行(tag)
                            }
                        }
                    }
                    .onAppear { model.loadMoreIfNeeded(currentID: tag.id) }
                }
            }
        }
        .overlay(alignment: .bottom) {
            模糊解除提示(isPresented: blurRevealConfirmation.isPromptVisible)
                .padding(.bottom, 18)
        }
        .onDisappear { blurRevealConfirmation.cancel() }
        .task {
            if model.itemsAreEmpty { await model.loadFirstPage() }
        }
    }

    private func 行(_ tag: 探索标签) -> some View {
        HStack(spacing: 12) {
            let style = 视觉小说标签类别样式(category: tag.category ?? "")
            Image(systemName: style.systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 24)
            Text(verbatim: 搜索首页.标签名(tag))
            Spacer(minLength: 8)
            if let count = tag.visualNovelCount {
                Text(count, format: .number)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .contentShape(Rectangle())
    }
}

/// VNDB 的特征（发色、性格等）：按带有这个特征的角色数排列，点按打开带有这个特征的角色（可以再加特征、筛选）。
/// 从“角色”类别（视觉小说）筛选菜单里的“按特征浏览”进入。
struct 搜索特征列表页面: View {
    @StateObject private var model = 探索分页视图模型(source: .trait(.popular))
    @StateObject private var blurRevealConfirmation = 模糊解除确认器()
    @State private var 已解除色情特征 = false
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred

    private func 需要限制(_ trait: 探索特征) -> Bool {
        内容安全限制判定.色情特征需要限制(trait.sexual, enabled: contentFilterEnabled, mode: filterMode)
    }

    /// 与角色详情的特征相同：内容限制为“隐藏”时不列出色情特征，“模糊”时模糊、轻点两次显示
    private var 显示的特征: [探索特征] {
        contentRestrictionMethod == .hidden ? model.traits.filter { !需要限制($0) } : model.traits
    }

    private static func 浏览特征(_ trait: 探索特征) -> 标签浏览.标签 {
        .特征(值: trait.id, 名称: trait.显示名称, 分组: trait.分组显示名称 ?? "")
    }

    var body: some View {
        Group {
            if model.itemsAreEmpty, let error = model.errorMessage {
                ContentUnavailableView {
                    Label("无法加载", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(verbatim: error)
                } actions: {
                    Button("重试") { Task { await model.loadFirstPage(forceRefresh: true) } }
                }
            } else if model.itemsAreEmpty, model.initialLoadState == .finished {
                ContentUnavailableView("无结果", systemImage: 搜索浏览类别.trait.symbolName)
            } else if model.itemsAreEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let traits = 显示的特征
                List(traits) { trait in
                    Group {
                        if 需要限制(trait), !已解除色情特征 {
                            Button {
                                guard 内容安全限制判定.允许手动解除模糊(色情限制: true) else { return }
                                blurRevealConfirmation.request(id: "search-trait-list") {
                                    withAnimation(.easeInOut(duration: 0.22)) { 已解除色情特征 = true }
                                }
                            } label: {
                                行(trait)
                                    .blur(radius: 5)
                                    .opacity(0.72)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("内容已隐藏"))
                        } else {
                            NavigationLink {
                                // 列表前面的特征（按角色数）作为“+”菜单的候选
                                搜索(标签浏览: 标签浏览(
                                    对象: .角色,
                                    已选: [Self.浏览特征(trait)],
                                    候选: traits.prefix(30)
                                        .filter { $0.id != trait.id && (!需要限制($0) || 已解除色情特征) }
                                        .map(Self.浏览特征),
                                    候选标题: String(localized: "常用特征")
                                ))
                            } label: {
                                行(trait)
                            }
                        }
                    }
                    .onAppear { model.loadMoreIfNeeded(currentID: trait.id) }
                }
            }
        }
        .overlay(alignment: .bottom) {
            模糊解除提示(isPresented: blurRevealConfirmation.isPromptVisible)
                .padding(.bottom, 18)
        }
        .onDisappear { blurRevealConfirmation.cancel() }
        .navigationTitle(搜索浏览类别.trait.标题)
        .平台内联导航标题()
        .task {
            if model.itemsAreEmpty { await model.loadFirstPage() }
        }
    }

    private func 行(_ trait: 探索特征) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: trait.显示名称)
                if let group = trait.分组显示名称 {
                    Text(verbatim: group)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let count = trait.characterCount {
                Text(count, format: .number)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .contentShape(Rectangle())
    }
}
