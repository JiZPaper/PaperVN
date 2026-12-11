import SwiftUI

// MARK: - 类别浏览页

/// 搜索首页“浏览类别”里点按一类打开。和 iOS 搜索页没有关键词时的分类相同：
/// 视觉小说与角色用 VNDB 的空关键词搜索，动画、漫画、轻小说用 AniList 的浏览，制作人员与会社用 VNDB 的扩展搜索，
/// 都可以排序，并有和 iPad 相同的高级筛选（Mac高级筛选）；标签按作品数排列，可按类别筛选。
/// 排序是工具栏右边的菜单（和资料库相同），可以切换网格或列表的页面另有显示方式。
struct Mac类别浏览页面: View {
    let 类别: 搜索浏览类别

    var body: some View {
        switch 类别 {
        case .visualNovel:
            Mac视觉小说浏览()
        case .anime, .manga, .lightNovel:
            Mac作品类别浏览(类型: 类别.作品类型值 ?? .anime)
        case .character:
            Mac角色浏览()
        case .staff:
            Mac制作人员会社浏览(范围: .staff)
        case .producer:
            Mac制作人员会社浏览(范围: .producer)
        case .tag:
            Mac标签浏览()
        case .trait:
            Mac特征浏览()
        case .release:
            // Mac 的搜索首页不列出发行版本（iOS 才有这一类）
            ContentUnavailableView("发行版本", systemImage: 搜索浏览类别.release.symbolName)
        }
    }
}

// MARK: - 排序与筛选菜单

/// 排序菜单：排序依据 + 升序／降序（和资料库的排序菜单相同）。换排序依据时顺序回到这种排序的默认值。
struct Mac排序菜单<Sort: Hashable & Identifiable>: View {
    let 选项: [Sort]
    @Binding var 排序: Sort
    @Binding var 降序: Bool
    let 标题: (Sort) -> String
    let 图标: (Sort) -> String
    let 默认降序: (Sort) -> Bool

    var body: some View {
        Menu {
            Picker("排序方式", selection: Binding(get: { 排序 }, set: { value in
                排序 = value
                降序 = 默认降序(value)
            })) {
                ForEach(选项) { sort in
                    Label(标题(sort), systemImage: 图标(sort)).tag(sort)
                }
            }
            .pickerStyle(.inline)
            Picker("顺序", selection: $降序) {
                Text("降序").tag(true)
                Text("升序").tag(false)
            }
            .pickerStyle(.inline)
        } label: {
            Label("排序方式", systemImage: "arrow.up.arrow.down")
        }
        .help("排序方式")
    }
}

/// 工具栏的“筛选”：打开和 iPad 相同的高级筛选
struct Mac筛选按钮: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("筛选", systemImage: "line.3.horizontal.decrease")
        }
        // 只有图标的工具栏按钮做成正圆：默认按图标宽度定宽，宽的筛选图标会变成横向的椭圆
        .buttonBorderShape(.circle)
        .help("筛选")
    }
}

/// 跨类型的类别（角色、制作人员、会社、标签）可以选的作品类型：设置里打开的、这一类支持的（与 iOS 相同）
struct Mac浏览可选类型: DynamicProperty {
    let 类别: 搜索浏览类别
    @AppStorage(作品类型显示设置.键(.anime)) private var animeEnabled = true
    @AppStorage(作品类型显示设置.键(.manga)) private var mangaEnabled = true
    @AppStorage(作品类型显示设置.键(.lightNovel)) private var lightNovelEnabled = true
    @AppStorage(作品类型显示设置.键(.visualNovel)) private var visualNovelEnabled = true
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    init(_ 类别: 搜索浏览类别) { self.类别 = 类别 }

    var 类型: [作品类型] {
        var types: Set<作品类型> = []
        if visualNovelEnabled { types.insert(.visualNovel) }
        if animeEnabled { types.insert(.anime) }
        if mangaEnabled { types.insert(.manga) }
        if lightNovelEnabled { types.insert(.lightNovel) }
        // 隐藏延迟免费功能时没有动画、漫画、轻小说
        if senkou.隐藏延迟免费功能 { types.subtract([.anime, .manga, .lightNovel]) }
        let result = 类别.可选作品类型(已启用: types)
        return result.isEmpty ? [.visualNovel] : result
    }

    func 当前(_ selected: 作品类型?) -> 作品类型 {
        let types = 类型
        return selected.flatMap { types.contains($0) ? $0 : nil } ?? types[0]
    }
}

/// 跨类型的类别（角色、制作人员、会社）的筛选菜单，与 iOS 的 类别筛选菜单 相同：
/// 先选作品类型；视觉小说还可以打开 VNDB 的筛选条件，角色还可以按特征浏览。
struct Mac跨类型筛选菜单: View {
    let 可选类型: [作品类型]
    @Binding var 类型: 作品类型
    /// 视觉小说设置了筛选条件
    let 已筛选: Bool
    var 按特征浏览: (() -> Void)? = nil
    let 更多筛选条件: () -> Void

    var body: some View {
        Menu {
            if 可选类型.count > 1 {
                // macOS 的 inline Picker 自己以标签为分组标题，不再包 Section（否则标题出现两次）
                Picker("作品类型", selection: $类型) {
                    ForEach(可选类型, id: \.self) { type in
                        Label(type.localizedTitle, systemImage: type.symbolName).tag(type)
                    }
                }
                .pickerStyle(.inline)
            }
            if 类型 == .visualNovel {
                Section {
                    if let 按特征浏览 {
                        Button(action: 按特征浏览) {
                            Label("按特征浏览", systemImage: 搜索浏览类别.trait.symbolName)
                        }
                    }
                    Button(action: 更多筛选条件) {
                        Label("更多筛选条件…", systemImage: "slider.horizontal.3")
                    }
                }
            }
        } label: {
            Label("筛选", systemImage: 类型 == .visualNovel && 已筛选 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .help("筛选")
    }
}

/// 动画、漫画、轻小说的角色、制作人员与动画公司（AniList，与 iOS 相同没有排序与筛选）的载入、失败与下一页
private struct MacAniList人物列表<Content: View>: View {
    @ObservedObject var model: AniList人物浏览视图模型
    let 键: AniList人物浏览视图模型.键
    @ViewBuilder let content: ([AniList人物]) -> Content

    var body: some View {
        Mac浏览状态(
            状态: model.页面状态(键),
            无结果图标: 键.scope.systemImage,
            重试: { model.加载首页(键, 强制: true) }
        ) {
            content(model.结果[键] ?? [])
        }
        .task(id: 键) { model.加载首页(键) }
    }
}

/// 和 iOS 搜索筛选相同的选项与名称
enum Mac扩展筛选选项 {
    static var 生日月份: [VNDB筛选选项] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        let symbols = calendar.standaloneMonthSymbols
        return (1...12).map { .init(code: "\($0)", name: symbols.indices.contains($0 - 1) ? symbols[$0 - 1] : "\($0)") }
    }

    static var 角色类型: [VNDB筛选选项] {
        [
            .init(code: "main", name: String(localized: "主角")),
            .init(code: "primary", name: String(localized: "主要角色")),
            .init(code: "side", name: String(localized: "次要角色")),
            .init(code: "appears", name: String(localized: "登场角色")),
        ]
    }

    static var 职位: [VNDB筛选选项] {
        [
            .init(code: "scenario", name: String(localized: "剧本")),
            .init(code: "director", name: String(localized: "导演")),
            .init(code: "chardesign", name: String(localized: "角色设计")),
            .init(code: "art", name: String(localized: "美术")),
            .init(code: "music", name: String(localized: "音乐")),
            .init(code: "songs", name: String(localized: "歌曲")),
            .init(code: "translator", name: String(localized: "翻译")),
            .init(code: "editor", name: String(localized: "编辑")),
            .init(code: "qa", name: String(localized: "质量保证")),
            .init(code: "staff", name: String(localized: "其他人员")),
        ]
    }

    static var 会社类型: [VNDB筛选选项] {
        [
            .init(code: "co", name: String(localized: "会社")),
            .init(code: "in", name: String(localized: "个人")),
            .init(code: "ng", name: String(localized: "同人制作组")),
        ]
    }

    static func 会社类型名称(_ code: String?) -> String {
        guard let code else { return "" }
        return 会社类型.first { $0.code == code }?.name ?? code
    }
}

/// 载入中、失败、无结果
private struct Mac浏览状态<Content: View>: View {
    let 状态: 搜索视图模型.页面状态
    let 无结果图标: String
    let 重试: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch 状态 {
        case .idle, .loading:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            ContentUnavailableView("无结果", systemImage: 无结果图标)
        case let .failed(message):
            Mac载入视图(正在载入: false, 错误: message, 重试: 重试) { EmptyView() }
        case .loaded:
            content()
        }
    }
}

// MARK: - 视觉小说

/// 和 iOS 相同：VNDB 空关键词搜索，按发行日期、评分、评分人数或标题排序
private struct Mac视觉小说浏览: View {
    @StateObject private var model = 搜索视图模型()
    @State private var 排序 = 视觉小说搜索排序选择()
    @State private var 筛选 = 视觉小说搜索筛选()
    @State private var 显示筛选 = false
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全
    @AppStorage(App设置键.macSearchLayout) private var 布局: Mac显示方式 = .grid

    private var items: [视觉小说搜索结果] {
        安全.method == .hidden ? model.视觉小说结果.filter { !安全.视觉小说需要限制($0) } : model.视觉小说结果
    }

    private func 标题(_ item: 视觉小说搜索结果) -> 标题工具.标题结果 {
        let titles = 作品标题覆盖.shared.应用(item.titles, 作品键: 本地资料库条目.视觉小说ID(item.id), 类型: .visualNovel)
        return 标题偏好.主标题(titles, 默认: item.title)
    }

    private struct 请求: Equatable {
        var 排序: 视觉小说搜索排序选择
        var 筛选: 视觉小说搜索筛选
    }

    private func 额外限制(_ item: 视觉小说搜索结果) -> Bool {
        安全.视觉小说需要限制(item) && !安全.图片需要限制(sexual: item.image?.sexual, violence: item.image?.violence)
    }

    var body: some View {
        Mac浏览状态(状态: model.当前页面状态(for: .visualNovel), 无结果图标: 作品类型.visualNovel.symbolName, 重试: { model.重试(范围: .visualNovel) }) {
            if 布局 == .list {
                Mac作品表格(行们: items.map { item in
                    Mac作品表格行(
                        id: item.id, 内容: 作品列表行内容(item, 主标题: 标题(item), 标题: 标题偏好),
                        封面: item.image?.url, 色情: item.image?.sexual, 暴力: item.image?.violence,
                        额外限制: 额外限制(item), 路由: .视觉小说(.init(item))
                    )
                }) {
                    if model.是否还有更多(for: .visualNovel) { model.加载下一页(范围: .visualNovel) }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: Mac网格.作品列, alignment: .leading, spacing: 22) {
                        ForEach(items) { item in
                            NavigationLink(value: Mac路由.视觉小说(.init(item))) {
                                Mac作品卡片(
                                    封面: item.image?.url, 色情: item.image?.sexual, 暴力: item.image?.violence,
                                    额外限制: 额外限制(item), 标题: 标题(item), 说明: item.Mac说明
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if item.id == items.last?.id, model.是否还有更多(for: .visualNovel) {
                                    model.加载下一页(范围: .visualNovel)
                                }
                            }
                        }
                    }
                    if model.是否正在加载下一页(for: .visualNovel) {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
                    }
                }
                .contentMargins(24, for: .scrollContent)
            }
        }
        .navigationTitle(作品类型.visualNovel.localizedTitle)
        .sheet(isPresented: $显示筛选) {
            Mac高级筛选(视觉小说: 筛选) { 筛选 = $0 }
        }
        #if DEBUG
        // `-MacFilterSample YES`：打开时带两个示例筛选项并弹出筛选（截图用）
        .onAppear {
            guard UserDefaults.standard.bool(forKey: "MacFilterSample") else { return }
            筛选 = 视觉小说搜索筛选(rules: [视觉小说筛选规则组(conditions: [
                视觉小说筛选条件(field: .language, stringValues: ["ja"]),
                视觉小说筛选条件(field: .rating, minimumRating: 70),
            ])])
            显示筛选 = true
        }
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Mac筛选按钮 { 显示筛选 = true }
            }
            ToolbarItem(placement: .primaryAction) {
                Mac排序菜单(
                    选项: 视觉小说搜索排序.available(hasSearchText: false),
                    排序: $排序.sort, 降序: $排序.isDescending,
                    标题: \.localizedTitle, 图标: \.symbolName, 默认降序: \.defaultIsDescending
                )
            }
            ToolbarItem(placement: .primaryAction) {
                Mac显示方式选择(方式: $布局)
            }
        }
        .task(id: 请求(排序: 排序, 筛选: 筛选)) {
            model.更新搜索(
                关键词: "", 范围: .visualNovel, 筛选: 筛选,
                排序: 排序.sort, 降序: 排序.isDescending, 允许空搜索: true, 立即: true
            )
        }
    }
}

// MARK: - 动画、漫画、轻小说

struct Mac作品类别浏览: View {
    let 类型: 作品类型
    /// 从标签页打开时：带有这个标签的作品（AniList 原名），标题是标签名
    var 标签: (值: String, 名称: String)? = nil

    @StateObject private var model = 作品浏览视图模型()
    @State private var 显示筛选 = false
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全
    @AppStorage(App设置键.macSearchLayout) private var 布局: Mac显示方式 = .grid

    private var items: [作品搜索结果] {
        let list = model.结果[类型] ?? []
        return 安全.method == .hidden ? list.filter { !($0.成人内容 && 安全.色情标签需要限制(true)) } : list
    }

    private var 排序: Binding<作品浏览排序> {
        Binding(get: { model.排序(类型).sort }, set: { value in
            var selection = model.排序(类型)
            selection.sort = value
            model.设置排序(selection, for: 类型)
        })
    }

    private var 降序: Binding<Bool> {
        Binding(get: { model.排序(类型).isDescending }, set: { value in
            var selection = model.排序(类型)
            selection.isDescending = value
            model.设置排序(selection, for: 类型)
        })
    }

    var body: some View {
        Mac浏览状态(状态: model.页面状态(类型), 无结果图标: 类型.symbolName, 重试: { model.加载首页(类型, 强制: true) }) {
            if 布局 == .list {
                Mac作品表格(行们: items.map { item in
                    Mac作品表格行(
                        id: item.id, 内容: 作品列表行内容(item, 标题: 标题偏好), 封面: item.封面,
                        额外限制: item.成人内容 && 安全.色情标签需要限制(true), 路由: item.Mac路由值
                    )
                }) {
                    model.加载下一页(类型)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: Mac网格.作品列, alignment: .leading, spacing: 22) {
                        ForEach(items) { item in
                            NavigationLink(value: item.Mac路由值) {
                                Mac作品卡片(
                                    封面: item.封面, 额外限制: item.成人内容 && 安全.色情标签需要限制(true),
                                    标题: 标题偏好.主标题(作品标题覆盖.shared.应用(item.多语言标题, 作品键: item.作品键, 类型: item.类型), 默认: item.标题),
                                    说明: item.年份.map(String.init)
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if item.id == items.last?.id { model.加载下一页(类型) }
                            }
                        }
                    }
                    if model.正在加载下一页.contains(类型) {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
                    }
                }
                .contentMargins(24, for: .scrollContent)
            }
        }
        .navigationTitle(标签?.名称 ?? 类型.localizedTitle)
        .navigationSubtitle(标签 == nil ? "" : 类型.localizedTitle)
        .sheet(isPresented: $显示筛选) {
            Mac高级筛选(作品: 类型, filter: model.筛选(类型)) { model.设置筛选($0, for: 类型) }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Mac筛选按钮 { 显示筛选 = true }
            }
            ToolbarItem(placement: .primaryAction) {
                Mac排序菜单(
                    选项: 作品浏览排序.allCases, 排序: 排序, 降序: 降序,
                    标题: \.localizedTitle, 图标: \.symbolName, 默认降序: \.defaultIsDescending
                )
            }
            ToolbarItem(placement: .primaryAction) {
                Mac显示方式选择(方式: $布局)
            }
        }
        .task {
            if let 标签, model.筛选(类型).isEmpty {
                model.设置筛选(作品浏览筛选(rules: [作品筛选规则组(conditions: [作品筛选条件(field: .标签, values: [标签.值])])]), for: 类型)
            }
            model.加载首页(类型)
        }
    }
}

// MARK: - 角色

/// 角色（跨类型，与 iOS 相同）：筛选菜单里选作品类型。
/// 视觉小说是 VNDB 空关键词搜索角色，按名称或新增日期排序，可以按生日月份与类型（主角、主要角色……）筛选，也可以按特征浏览；
/// 动画、漫画、轻小说是 AniList 热门作品里的角色。
private struct Mac角色浏览: View {
    @StateObject private var model = 搜索视图模型()
    @StateObject private var 人物模型 = AniList人物浏览视图模型()
    @State private var 已选类型: 作品类型?
    @State private var 排序 = 搜索扩展排序选择()
    @State private var 筛选 = 搜索扩展筛选()
    @State private var 显示筛选 = false
    @State private var 显示特征 = false
    @Mac内容安全设置读取 private var 安全
    @作品列表标题偏好读取 private var 标题偏好
    private let 可选 = Mac浏览可选类型(.character)

    private var 当前类型: 作品类型 { 可选.当前(已选类型) }

    private var items: [角色搜索结果] {
        guard 安全.method == .hidden else { return model.角色结果 }
        return model.角色结果.filter { !安全.图片需要限制(sexual: $0.image?.sexual, violence: $0.image?.violence) }
    }

    private struct 请求: Equatable {
        var 排序: 搜索扩展排序选择
        var 筛选: 搜索扩展筛选
    }

    var body: some View {
        Group {
            if 当前类型 == .visualNovel {
                视觉小说角色
            } else {
                MacAniList人物列表(model: 人物模型, 键: .init(type: 当前类型, scope: .角色)) { people in
                    AniList角色网格(people, 键: .init(type: 当前类型, scope: .角色))
                }
            }
        }
        .navigationTitle(String(localized: "角色"))
        .navigationSubtitle(当前类型.localizedTitle)
        #if DEBUG
        // `-MacBrowseType anime`：打开时选这个作品类型（截图用）
        .onAppear {
            if let value = UserDefaults.standard.string(forKey: "MacBrowseType"), let type = 作品类型(rawValue: value) { 已选类型 = type }
        }
        #endif
        .sheet(isPresented: $显示筛选) {
            Mac高级筛选(扩展: .character, filter: 筛选) { 筛选 = $0 }
        }
        .navigationDestination(isPresented: $显示特征) { Mac特征浏览() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Mac跨类型筛选菜单(
                    可选类型: 可选.类型,
                    类型: Binding(get: { 当前类型 }, set: { 已选类型 = $0 }),
                    已筛选: !筛选.isEmpty,
                    // 特征只有视觉小说的角色有，不在首页单独列出，从这里进入
                    按特征浏览: { 显示特征 = true },
                    更多筛选条件: { 显示筛选 = true }
                )
            }
            if 当前类型 == .visualNovel {
                ToolbarItem(placement: .primaryAction) {
                    Mac排序菜单(
                        选项: 搜索扩展排序.available(for: .character), 排序: $排序.sort, 降序: $排序.isDescending,
                        标题: \.localizedTitle, 图标: \.symbolName, 默认降序: \.defaultIsDescending
                    )
                }
            }
        }
    }

    private var 视觉小说角色: some View {
        Mac浏览状态(状态: model.当前页面状态(for: .character), 无结果图标: "person.crop.square", 重试: { model.重试(范围: .character) }) {
            ScrollView {
                LazyVGrid(columns: Mac网格.角色列, alignment: .center, spacing: 18) {
                    ForEach(items) { item in
                        NavigationLink(value: Mac路由.角色(.init(id: item.id, 名字: item.name, 原名: item.original, 图片: item.image))) {
                            Mac角色卡片(图片: item.image, 名字: item.name, 原名: item.original)
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if item.id == items.last?.id, model.是否还有更多(for: .character) {
                                model.加载下一页(范围: .character)
                            }
                        }
                    }
                }
                if model.是否正在加载下一页(for: .character) {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
                }
            }
            .contentMargins(24, for: .scrollContent)
        }
        .task(id: 请求(排序: 排序, 筛选: 筛选)) {
            model.更新搜索(
                关键词: "", 范围: .character, 筛选: .init(),
                扩展筛选: 筛选, 扩展排序: 排序.sort, 扩展降序: 排序.isDescending,
                允许空搜索: true, 立即: true
            )
        }
    }

    /// 和视觉小说的角色相同的圆形头像网格，名字下面是出自哪部作品
    private func AniList角色网格(_ people: [AniList人物], 键: AniList人物浏览视图模型.键) -> some View {
        ScrollView {
            LazyVGrid(columns: Mac网格.角色列, alignment: .center, spacing: 18) {
                ForEach(people) { person in
                    NavigationLink(value: Mac路由.AniList人物(person)) {
                        Mac角色卡片(
                            图片: 角色图片(url: person.图片, dims: nil, sexual: nil, violence: nil),
                            名字: person.名字, 原名: person.原名,
                            说明: person.作品.map { 作品标题(of: $0) }
                        )
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if person.id == people.last?.id { 人物模型.加载下一页(键) }
                    }
                }
            }
            Mac下一页状态(model: 人物模型, 键: 键)
        }
        .contentMargins(24, for: .scrollContent)
    }

    private func 作品标题(of work: 作品搜索结果) -> String {
        标题偏好.主标题(作品标题覆盖.shared.应用(work.多语言标题, 作品键: work.作品键, 类型: work.类型), 默认: work.标题).text
    }
}

/// AniList 列表下一页的载入与失败
private struct Mac下一页状态: View {
    @ObservedObject var model: AniList人物浏览视图模型
    let 键: AniList人物浏览视图模型.键

    var body: some View {
        if model.正在加载下一页.contains(键) {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
        } else if let error = model.下一页错误[键] {
            VStack(spacing: 8) {
                Text(verbatim: error).font(.caption).foregroundStyle(.secondary)
                Button("重试") { model.加载下一页(键) }
            }
            .frame(maxWidth: .infinity, minHeight: 60)
        }
    }
}

// MARK: - 制作人员与会社

/// 制作人员与会社（跨类型，与 iOS 相同）：筛选菜单里选作品类型，会社只有视觉小说和动画（动画公司）。
/// 视觉小说是 VNDB 扩展搜索（Mac视觉小说制作人员会社表格）；动画、漫画、轻小说是 AniList 热门作品的制作人员与动画公司。
private struct Mac制作人员会社浏览: View {
    let 范围: 搜索范围

    @StateObject private var 人物模型 = AniList人物浏览视图模型()
    @State private var 已选类型: 作品类型?
    @State private var 排序 = 搜索扩展排序选择()
    @State private var 筛选 = 搜索扩展筛选()
    @State private var 显示筛选 = false
    private let 可选: Mac浏览可选类型

    init(范围: 搜索范围) {
        self.范围 = 范围
        可选 = Mac浏览可选类型(范围 == .staff ? .staff : .producer)
    }

    private var 当前类型: 作品类型 { 可选.当前(已选类型) }
    private var AniList范围: 作品浏览范围 { 范围 == .staff ? .制作人员 : .会社 }

    private var 标题: String {
        if 当前类型 != .visualNovel { return AniList范围.localizedTitle(for: 当前类型) }
        return 范围 == .staff ? String(localized: "制作人员") : String(localized: "会社")
    }

    var body: some View {
        Group {
            if 当前类型 == .visualNovel {
                Mac视觉小说制作人员会社表格(范围: 范围, 排序: 排序, 筛选: 筛选)
            } else {
                let key = AniList人物浏览视图模型.键(type: 当前类型, scope: AniList范围)
                MacAniList人物列表(model: 人物模型, 键: key) { people in
                    MacAniList人物表格(人物: people, model: 人物模型, 键: key)
                }
            }
        }
        .sheet(isPresented: $显示筛选) {
            Mac高级筛选(扩展: 范围, filter: 筛选) { 筛选 = $0 }
        }
        .navigationTitle(标题)
        .navigationSubtitle(当前类型.localizedTitle)
        #if DEBUG
        // `-MacBrowseType anime`：打开时选这个作品类型（截图用）
        .onAppear {
            if let value = UserDefaults.standard.string(forKey: "MacBrowseType"), let type = 作品类型(rawValue: value) { 已选类型 = type }
        }
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Mac跨类型筛选菜单(
                    可选类型: 可选.类型,
                    类型: Binding(get: { 当前类型 }, set: { 已选类型 = $0 }),
                    已筛选: !筛选.isEmpty,
                    更多筛选条件: { 显示筛选 = true }
                )
            }
            if 当前类型 == .visualNovel {
                ToolbarItem(placement: .primaryAction) {
                    Mac排序菜单(
                        选项: 搜索扩展排序.available(for: 范围), 排序: $排序.sort, 降序: $排序.isDescending,
                        标题: \.localizedTitle, 图标: \.symbolName, 默认降序: \.defaultIsDescending
                    )
                }
            }
        }
    }
}

/// 和 iOS 相同：VNDB 扩展搜索，按名称或新增日期排序，制作人员按职位、会社按类型筛选。
/// 用 Mac 原生的表格列出名称、另一种写法、语言（会社另有类型），双击或点按打开这个人或会社的作品一览。
private struct Mac视觉小说制作人员会社表格: View {
    let 范围: 搜索范围
    let 排序: 搜索扩展排序选择
    let 筛选: 搜索扩展筛选

    @StateObject private var model = 扩展搜索视图模型()
    @State private var 选中: Set<String> = []
    @State private var 打开: Mac路由?
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji

    struct 行: Identifiable {
        let id: String
        let name: String
        let original: String?
        let 语言: String
        let 类型: String
        let 路由: Mac路由
    }

    private var 行们: [行] {
        if 范围 == .staff {
            return model.制作人员结果.map { item in
                行(id: item.id, name: item.name, original: item.original,
                   语言: item.language.map { VNDB显示工具.语言名称($0) } ?? "", 类型: "",
                   路由: .视觉小说一览(.staff(id: item.id, name: item.name), 标题: item.name))
            }
        }
        return model.会社结果.map { item in
            行(id: item.id, name: item.name, original: item.original,
               语言: item.language.map { VNDB显示工具.语言名称($0) } ?? "", 类型: Mac扩展筛选选项.会社类型名称(item.type),
               路由: .视觉小说一览(.producer(id: item.id, name: item.name), 标题: item.name))
        }
    }

    private struct 请求: Equatable {
        var 排序: 搜索扩展排序选择
        var 筛选: 搜索扩展筛选
    }

    var body: some View {
        let rows = 行们
        Mac浏览状态(状态: model.当前状态, 无结果图标: 范围 == .staff ? "person.2" : "building.2", 重试: { model.重试() }) {
            Table(rows, selection: $选中) {
                TableColumn("名称") { row in
                    Mac人名文本(name: row.name, original: row.original, 基础大小: 13)
                        .lineLimit(1)
                        .onAppear {
                            if row.id == rows.last?.id { model.加载下一页() }
                        }
                }
                TableColumn("其他名称") { row in
                    Text(verbatim: 人物名称工具.备用名称(name: row.name, original: row.original, 偏好: staffNameLang) ?? "")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                TableColumn("语言") { row in
                    Text(verbatim: row.语言).foregroundStyle(.secondary)
                }
                .width(min: 80, ideal: 120)
                if 范围 == .producer {
                    TableColumn("类型") { row in
                        Text(verbatim: row.类型).foregroundStyle(.secondary)
                    }
                    .width(min: 80, ideal: 110)
                }
            }
            // 列表（表格）的顶部边缘用硬边缘，和“访达”“音乐”的列表相同
            .scrollEdgeEffectStyle(.hard, for: .top)
            .contextMenu(forSelectionType: String.self) { _ in
                EmptyView()
            } primaryAction: { ids in
                guard let id = ids.first, let row = rows.first(where: { $0.id == id }) else { return }
                打开 = row.路由
            }
            .safeAreaInset(edge: .bottom) {
                if model.正在加载下一页 {
                    ProgressView().controlSize(.small).padding(8)
                }
            }
        }
        .navigationDestination(item: $打开) { $0.目标页面 }
        .task(id: 请求(排序: 排序, 筛选: 筛选)) {
            model.更新搜索(关键词: "", 范围: 范围, 筛选: 筛选, 排序: 排序.sort, 降序: 排序.isDescending, 立即: true)
        }
    }
}

/// AniList 的制作人员与动画公司：和视觉小说的表格相同，列出名称、另一种写法（制作人员）与代表作，双击或点按打开详情
private struct MacAniList人物表格: View {
    let 人物: [AniList人物]
    @ObservedObject var model: AniList人物浏览视图模型
    let 键: AniList人物浏览视图模型.键

    @State private var 选中: Set<String> = []
    @State private var 打开: Mac路由?
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji
    @作品列表标题偏好读取 private var 标题偏好

    private func 作品标题(_ work: 作品搜索结果) -> String {
        标题偏好.主标题(作品标题覆盖.shared.应用(work.多语言标题, 作品键: work.作品键, 类型: work.类型), 默认: work.标题).text
    }

    var body: some View {
        Table(人物, selection: $选中) {
            TableColumn("名称") { person in
                HStack(spacing: 8) {
                    if 键.scope == .制作人员 {
                        Mac安全图片(person.图片, sexual: nil, violence: nil)
                            .frame(width: 22, height: 22)
                            .clipShape(Circle())
                    }
                    Mac人名文本(name: person.名字, original: person.原名, 基础大小: 13)
                        .lineLimit(1)
                }
                .onAppear {
                    if person.id == 人物.last?.id { model.加载下一页(键) }
                }
            }
            if 键.scope == .制作人员 {
                TableColumn("其他名称") { person in
                    Text(verbatim: 人物名称工具.备用名称(name: person.名字, original: person.原名, 偏好: staffNameLang) ?? "")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            TableColumn("代表作") { person in
                if let work = person.作品 {
                    Label {
                        Text(verbatim: 作品标题(work)).lineLimit(1)
                    } icon: {
                        Image(systemName: work.类型.symbolName)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        // 列表（表格）的顶部边缘用硬边缘，和“访达”“音乐”的列表相同
        .scrollEdgeEffectStyle(.hard, for: .top)
        .contextMenu(forSelectionType: String.self) { _ in
            EmptyView()
        } primaryAction: { ids in
            guard let id = ids.first, let person = 人物.first(where: { $0.id == id }) else { return }
            打开 = .AniList人物(person)
        }
        .safeAreaInset(edge: .bottom) {
            if model.正在加载下一页.contains(键) {
                ProgressView().controlSize(.small).padding(8)
            } else if let error = model.下一页错误[键] {
                HStack {
                    Text(verbatim: error).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Button("重试") { model.加载下一页(键) }
                }
                .padding(8)
            }
        }
        .navigationDestination(item: $打开) { $0.目标页面 }
    }
}

// MARK: - 标签

/// 标签（跨类型，与 iOS 相同）：筛选菜单里选作品类型和分类。视觉小说是 VNDB 的标签（按作品数排列，表格列出名称、类别、作品数与说明）；
/// 动画、漫画、轻小说是 AniList 的类型与标签。双击或点按打开带有这个标签的作品。
private struct Mac标签浏览: View {
    @State private var 已选类型: 作品类型?
    @State private var 类别: 探索标签类别?
    @State private var AniList分类: String?
    @Mac内容安全设置读取 private var 安全
    private let 可选 = Mac浏览可选类型(.tag)

    private var 可选类型: [作品类型] { 可选.类型 }
    private var 当前类型: 作品类型 { 可选.当前(已选类型) }

    var body: some View {
        Group {
            if 当前类型 == .visualNovel {
                Mac标签表格(来源: 类别.map { .category($0) } ?? .popular)
                    .id(类别)
            } else {
                Mac作品标签表格(类型: 当前类型, 分类: AniList分类)
            }
        }
        .navigationTitle(String(localized: "标签"))
        .navigationSubtitle(可选类型.count > 1 ? 当前类型.localizedTitle : "")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if 可选类型.count > 1 {
                        Picker("作品类型", selection: Binding(get: { 当前类型 }, set: { 已选类型 = $0 })) {
                            ForEach(可选类型, id: \.self) { type in
                                Label(type.localizedTitle, systemImage: type.symbolName).tag(type)
                            }
                        }
                        .pickerStyle(.inline)
                    }
                    if 当前类型 == .visualNovel {
                        Picker("类别", selection: $类别) {
                            Text("全部").tag(探索标签类别?.none)
                            ForEach(探索标签类别.allCases.filter { !(安全.method == .hidden && 安全.色情标签需要限制(true) && $0.rawValue == "ero") }) { category in
                                let style = 视觉小说标签类别样式(category: category.rawValue)
                                Label(style.title, systemImage: style.systemImage).tag(探索标签类别?.some(category))
                            }
                        }
                        .pickerStyle(.inline)
                    } else {
                        Picker("类别", selection: $AniList分类) {
                            Text("全部").tag(String?.none)
                            ForEach(Mac作品标签表格.分类, id: \.self) { category in
                                Label(Mac作品标签表格.分类名称(category), systemImage: Mac作品标签表格.分类图标(category))
                                    .tag(String?.some(category))
                            }
                        }
                        .pickerStyle(.inline)
                    }
                } label: {
                    let 已筛选 = 当前类型 == .visualNovel ? 类别 != nil : AniList分类 != nil
                    Label("筛选", systemImage: 已筛选 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                }
                .help("筛选")
            }
        }
    }
}

/// AniList 的类型与标签（内置目录，与 iOS 相同）：表格列出名称与分类。
private struct Mac作品标签表格: View {
    let 类型: 作品类型
    let 分类: String?
    @State private var 选中: Set<String> = []
    @State private var 打开: Mac路由?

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

    struct 行: Identifiable {
        let id: String
        let 名称: String
        let 分类: String
    }

    private var 行们: [行] {
        (分类.map { [$0] } ?? Self.分类).flatMap { category in
            let names = category == "Genre" ? 作品浏览筛选.类型名称 : AniList标签.目录.first { $0.分类 == category }?.标签 ?? []
            return names.map { 行(id: $0, 名称: AniList标签.显示名称($0), 分类: category) }
        }
    }

    var body: some View {
        let rows = 行们
        Table(rows, selection: $选中) {
            TableColumn("名称") { row in
                Text(verbatim: row.名称).lineLimit(1)
            }
            TableColumn("类别") { row in
                Label(Self.分类名称(row.分类), systemImage: Self.分类图标(row.分类))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 120)
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .contextMenu(forSelectionType: String.self) { _ in
            EmptyView()
        } primaryAction: { ids in
            guard let id = ids.first, let row = rows.first(where: { $0.id == id }) else { return }
            打开 = .作品标签(类型, 标签: row.id, 名称: row.名称)
        }
        .navigationDestination(item: $打开) { $0.目标页面 }
        .id(类型)
    }
}

private struct Mac标签表格: View {
    @StateObject private var model: 探索分页视图模型
    @State private var 选中: Set<String> = []
    @State private var 打开: Mac路由?
    @Mac内容安全设置读取 private var 安全

    /// 与 iOS 相同：内容限制为“隐藏”时不列出色情标签，“模糊”时名称模糊、不能打开
    private func 需要限制(_ tag: 探索标签) -> Bool { 安全.色情标签需要限制(tag.category == "ero") }

    init(来源: 探索标签来源) {
        _model = StateObject(wrappedValue: 探索分页视图模型(source: .tag(来源)))
    }

    private var 状态: 搜索视图模型.页面状态 {
        if model.itemsAreEmpty, let error = model.errorMessage { return .failed(error) }
        if model.itemsAreEmpty { return model.initialLoadState == .finished ? .empty : .loading }
        return .loaded
    }

    var body: some View {
        let tags = 安全.method == .hidden ? model.tags.filter { !需要限制($0) } : model.tags
        Mac浏览状态(状态: 状态, 无结果图标: "tag", 重试: { Task { await model.loadFirstPage(forceRefresh: true) } }) {
            Table(tags, selection: $选中) {
                TableColumn("名称") { tag in
                    Text(verbatim: Mac搜索首页.标签名(tag))
                        .lineLimit(1)
                        .blur(radius: 需要限制(tag) ? 4 : 0)
                        .onAppear { model.loadMoreIfNeeded(currentID: tag.id) }
                }
                TableColumn("类别") { tag in
                    let style = 视觉小说标签类别样式(category: tag.category ?? "")
                    // 表格里不用类别的颜色（一整列红蓝灰太花），和其他列一样用次要颜色
                    Label(style.title, systemImage: style.systemImage)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(min: 80, ideal: 100)
                TableColumn("作品数") { tag in
                    Text(tag.visualNovelCount ?? 0, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 60, ideal: 80)
                TableColumn("说明") { tag in
                    Text(verbatim: Self.说明(tag))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .blur(radius: 需要限制(tag) ? 4 : 0)
                        .help(需要限制(tag) ? "" : Self.说明(tag))
                }
            }
            // 列表（表格）的顶部边缘用硬边缘，和“访达”“音乐”的列表相同
            .scrollEdgeEffectStyle(.hard, for: .top)
            .contextMenu(forSelectionType: String.self) { _ in
                EmptyView()
            } primaryAction: { ids in
                guard let id = ids.first, let tag = tags.first(where: { $0.id == id }), !需要限制(tag) else { return }
                打开 = .视觉小说一览(.tag(id: tag.id, name: tag.name), 标题: Mac搜索首页.标签名(tag))
            }
        }
        .navigationDestination(item: $打开) { $0.目标页面 }
        .task {
            if model.itemsAreEmpty { await model.loadFirstPage() }
        }
    }

    /// VNDB 的说明是英文 BBCode，表格里只显示第一段的纯文字
    private static func 说明(_ tag: 探索标签) -> String {
        guard let text = tag.description else { return "" }
        let firstParagraph = text.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        return firstParagraph.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
    }
}


// MARK: - 特征

/// VNDB 的特征（发色、性格等）：按带有这个特征的角色数排列。表格列出名称、所属的组与角色数，
/// 双击或点按打开带有这个特征的角色。
private struct Mac特征浏览: View {
    @StateObject private var model = 探索分页视图模型(source: .trait(.popular))
    @State private var 选中: Set<String> = []
    @State private var 打开: Mac路由?
    @Mac内容安全设置读取 private var 安全

    private var 状态: 搜索视图模型.页面状态 {
        if model.itemsAreEmpty, let error = model.errorMessage { return .failed(error) }
        if model.itemsAreEmpty { return model.initialLoadState == .finished ? .empty : .loading }
        return .loaded
    }

    var body: some View {
        // 与角色详情的特征相同：“隐藏”时不列出色情特征，“模糊”时名称模糊、不能打开
        let traits = 安全.method == .hidden ? model.traits.filter { !安全.色情特征需要限制($0.sexual) } : model.traits
        Mac浏览状态(状态: 状态, 无结果图标: 搜索浏览类别.trait.symbolName, 重试: { Task { await model.loadFirstPage(forceRefresh: true) } }) {
            Table(traits, selection: $选中) {
                TableColumn("名称") { trait in
                    Text(verbatim: trait.显示名称)
                        .lineLimit(1)
                        .blur(radius: 安全.色情特征需要限制(trait.sexual) ? 4 : 0)
                        .onAppear { model.loadMoreIfNeeded(currentID: trait.id) }
                }
                TableColumn("类别") { trait in
                    Text(verbatim: trait.分组显示名称 ?? "")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                TableColumn("角色数") { trait in
                    Text(trait.characterCount ?? 0, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 60, ideal: 80)
            }
            // 列表（表格）的顶部边缘用硬边缘，和“访达”“音乐”的列表相同
            .scrollEdgeEffectStyle(.hard, for: .top)
            .contextMenu(forSelectionType: String.self) { _ in
                EmptyView()
            } primaryAction: { ids in
                guard let id = ids.first, let trait = traits.first(where: { $0.id == id }), !安全.色情特征需要限制(trait.sexual) else { return }
                打开 = .特征角色(id: trait.id, 名称: trait.显示名称)
            }
        }
        .navigationDestination(item: $打开) { $0.目标页面 }
        .navigationTitle(搜索浏览类别.trait.标题)
        .task {
            if model.itemsAreEmpty { await model.loadFirstPage() }
        }
    }
}

/// 带有某个特征的角色（网格）
struct Mac特征角色页面: View {
    let 特征: String
    let 名称: String
    @StateObject private var model: 探索分页视图模型
    @Mac内容安全设置读取 private var 安全

    init(特征: String, 名称: String) {
        self.特征 = 特征
        self.名称 = 名称
        _model = StateObject(wrappedValue: 探索分页视图模型(source: .character(.trait(id: 特征, name: 名称))))
    }

    private var 状态: 搜索视图模型.页面状态 {
        if model.itemsAreEmpty, let error = model.errorMessage { return .failed(error) }
        if model.itemsAreEmpty { return model.initialLoadState == .finished ? .empty : .loading }
        return .loaded
    }

    var body: some View {
        Mac浏览状态(状态: 状态, 无结果图标: "person.crop.square", 重试: { Task { await model.loadFirstPage(forceRefresh: true) } }) {
            ScrollView {
                LazyVGrid(columns: Mac网格.角色列, alignment: .center, spacing: 18) {
                    ForEach(model.characters.filter { item in
                        !(安全.method == .hidden && 安全.图片需要限制(sexual: item.image?.sexual, violence: item.image?.violence))
                    }) { item in
                        let image = item.image.map { 角色图片(url: $0.url, dims: $0.dims, sexual: $0.sexual, violence: $0.violence) }
                        NavigationLink(value: Mac路由.角色(.init(id: item.id, 名字: item.name, 原名: item.original, 图片: image))) {
                            Mac角色卡片(图片: image, 名字: item.name, 原名: item.original)
                        }
                        .buttonStyle(.plain)
                        .onAppear { model.loadMoreIfNeeded(currentID: item.id) }
                    }
                }
                if model.isLoadingMore {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
                }
            }
            .contentMargins(24, for: .scrollContent)
        }
        .navigationTitle(名称)
        .task {
            if model.itemsAreEmpty { await model.loadFirstPage() }
        }
    }
}
