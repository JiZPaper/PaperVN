import Combine
import Foundation
import SwiftUI
import UIKit

private extension 搜索范围 {
    /// 顶部分段选择器用的短名称。分段平分屏幕宽度，每段只有约 58pt，
    /// 各语言单独翻译成放得下的词（英语 VNs、Chars 等），不影响其他地方的“视觉小说”等文案。
    var 短标题: String {
        switch self {
        case .visualNovel: return String(localized: "搜索分类.视觉小说", defaultValue: "视觉小说", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        case .character: return String(localized: "搜索分类.角色", defaultValue: "角色", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        case .release: return String(localized: "搜索分类.发行版本", defaultValue: "发行版本", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        case .staff: return String(localized: "搜索分类.制作人员", defaultValue: "制作人员", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        case .producer: return String(localized: "搜索分类.会社", defaultValue: "会社", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        }
    }
}

private struct 搜索资料库作品: Identifiable {
    let id: String
    let title: String
    let titles: [用户多语言标题]?
    let image: 用户列表项目.用户列表详细信息.用户列表图片?
    let rating: Double?
    let voteCount: Int?
    let released: String?

    init(_ result: 视觉小说搜索结果) {
        id = result.id
        title = result.title
        titles = 作品标题覆盖.shared.应用(result.titles, 作品键: 本地资料库条目.视觉小说ID(result.id), 类型: .visualNovel)
        image = result.image.map {
            .init(
                url: $0.url,
                thumbnail: $0.thumbnail,
                sexual: $0.sexual,
                violence: $0.violence,
                dims: $0.dims
            )
        }
        rating = result.rating
        voteCount = result.votecount
        released = result.released
    }

    init(_ work: 探索发行作品) {
        id = work.id
        title = work.title
        titles = work.详情多语言标题
        image = work.image.map {
            .init(
                url: $0.url,
                thumbnail: $0.thumbnail,
                sexual: $0.sexual,
                violence: $0.violence,
                dims: $0.dims
            )
        }
        rating = nil
        voteCount = nil
        released = nil
    }
}

private struct 搜索资料库编辑目标: Identifiable {
    let work: 搜索资料库作品
    let currentItem: 用户列表项目
    let initialReleaseID: String?

    var id: String { work.id }
}

private struct 搜索资料库删除目标: Identifiable {
    let work: 搜索资料库作品

    var id: String { work.id }
}

@MainActor
private final class 搜索输入存储 {
    /// 搜索框里已经上屏的文字（和 `.searchable` 的绑定一致）
    var text: String
    /// 搜索框里实际显示的文字和 `text` 不同时（输入法还没上屏的拼音、假名，SwiftUI 不更新绑定）为搜索框里的全部文字
    var 输入中文本: String?

    /// 用来搜索的文字：输入法还没上屏时也按搜索框里显示的文字搜索
    var 查询: String { 输入中文本 ?? text }

    init(text: String) {
        self.text = text
    }
}

struct 搜索: View {
    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var bangumiAccount: Bangumi账户
    @EnvironmentObject private var parentalControls: 家长控制中心
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var namespace
    @StateObject private var resultCommitGate: 搜索结果提交门
    @StateObject private var viewModel: 搜索视图模型
    @StateObject private var releaseSearchViewModel: 扩展搜索视图模型
    @StateObject private var staffSearchViewModel: 扩展搜索视图模型
    @StateObject private var producerSearchViewModel: 扩展搜索视图模型
    @StateObject private var blurRevealConfirmation = 模糊解除确认器()

    @State private var searchInput: 搜索输入存储
    /// 页面在屏幕上（没有被推入的页面盖住、所在的 Tab 是当前 Tab）。输入法还没上屏的文字只给可见的搜索页
    @State private var 页面可见 = false
    @State private var hasSearchTextState: Bool
    @State private var selectedSort = 视觉小说搜索排序选择()
    @State private var characterSort = 搜索扩展排序选择(sort: .added)
    @State private var releaseSort = 搜索扩展排序选择(sort: .released)
    @State private var staffSort = 搜索扩展排序选择(sort: .added)
    @State private var producerSort = 搜索扩展排序选择(sort: .added)
    /// 没有搜索词时顶部选择器选中的分类
    @State private var browseScope: 搜索范围 = .visualNovel
    /// 第一层选中的动画、漫画或轻小说；为 nil 时是视觉小说，第二层是 `browseScope`
    @State private var browseWorkType: 作品类型?
    @StateObject private var workBrowseModel = 作品浏览视图模型()
    /// 正在筛选的动画、漫画或轻小说列表
    @State private var workFilterType: 作品类型?
    /// 动画、漫画与轻小说下的对象（作品；跨类型的角色、制作人员、会社类别页里是对应的对象）
    @State private var workBrowseScope: 作品浏览范围 = .作品
    @StateObject private var personBrowseModel = AniList人物浏览视图模型()
    @State private var browseScopePickerHeight: CGFloat = 44
    /// 标签浏览：标签的显示名称（来源作品的标签，以及在筛选里新加的），和用户加入的先后
    @State private var 标签名称: [String: String] = [:]
    @State private var 标签顺序: [String] = []
    @State private var 标签栏高度: CGFloat = 52
    @State private var filters = 视觉小说搜索筛选()
    @State private var draftFilters = 视觉小说搜索筛选()
    @State private var characterFilters = 搜索扩展筛选()
    @State private var staffFilters = 搜索扩展筛选()
    @State private var producerFilters = 搜索扩展筛选()
    @State private var draftCharacterFilters = 搜索扩展筛选()
    @State private var draftStaffFilters = 搜索扩展筛选()
    @State private var draftProducerFilters = 搜索扩展筛选()
    @State private var showsFilters = false
    /// 跨类型的“角色”类别（视觉小说）筛选菜单里的“按特征浏览”
    @State private var 显示特征列表 = false
    @State private var revealedImageIDs: Set<String> = []
    @State private var libraryItemsByID: [String: 用户列表项目] = [:]
    @State private var libraryListLoadedForUserID: String?
    @State private var libraryMutationGeneration = 0
    @State private var libraryEditorTarget: 搜索资料库编辑目标?
    @State private var libraryDeleteTarget: 搜索资料库删除目标?
    @State private var libraryActionError: String?
    /// 加入资料库后，同一系列里还没加入的作品。
    @State private var 系列补全结果: 系列补全.结果?
    @State private var showLoginRequiredAlert = false
    @State private var isPerformingLibraryAction = false
    @StateObject private var smartSearch = 智能搜索视图模型()
    @State private var smartSearchModelState = 智能搜索模型下载状态.shared
    @State private var resultDestination: 综合搜索导航目标?
    /// 没有 PaperVN Senkou 时点按动画、漫画、轻小说，弹出订阅页面。
    @State private var 显示Senkou订阅 = false
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    private func 打开动画漫画(_ work: 作品搜索结果) {
        if senkou.已解锁 {
            resultDestination = .动画漫画(work)
        } else {
            显示Senkou订阅 = true
        }
    }
    /// 用户点按展开或收起过的作品组；换了搜索词就清空，回到按相关性决定的默认状态
    @State private var 作品组平铺选择: [String: Int] = [:]
    @State private var 综合搜索区域尺寸: CGSize = .zero
    @State private var 综合搜索折叠区域: CGRect?
    @State private var 作品组动画代次: [String: Int] = [:]
    @State private var keyboardSearchFieldClearance: CGFloat = 0
    /// 有搜索词时顶部的结果范围（和 Mac 的搜索范围相同）：“全部”是综合结果，其余只列出这一类
    @State private var 结果范围选择: 搜索结果范围 = .all
    @State private var 综合搜索滚动位置 = ScrollPosition(edge: .top)

    @AppStorage(搜索设置偏好.独立搜索Tab设置键)
    private var isIndependentSearchTab = 搜索设置偏好.独立搜索Tab默认值

    private let externalSearchText: Binding<String>?
    private let showsSearchField: Bool
    /// 从详情页的标签进入时固定的对象与标签；搜索 Tab 本身为 nil
    private let 固定标签浏览: 标签浏览?
    /// 从搜索首页的“浏览类别”进来时固定的一类（不显示搜索框和顶部的类型选择）
    private let 固定浏览类别: 搜索浏览类别?
    /// 标签浏览那一组筛选条件：顶部的标签就是这组里的标签（特征）条件。
    /// 放在 @State 里：页面结构体每次刷新都会重新初始化，编号要和第一次写进筛选的一致
    @State private var 标签规则ID: UUID

    @AppStorage(App设置键.preferredTitleLang)
    private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang)
    private var fallbackTitleLang: 标题语言 = .original
    @作品列表标题偏好读取 private var 标题偏好
    @AppStorage(App设置键.allowUnofficialTitles)
    private var allowUnofficialTitles = false
    @AppStorage(App设置键.staffNameLang)
    private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.contentFilterEnabled)
    private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold)
    private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold)
    private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode)
    private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod)
    private var contentRestrictionMethod: 内容限制方式 = .blurred
    @AppStorage(作品类型显示设置.键(.anime)) private var animeEnabled = true
    @AppStorage(作品类型显示设置.键(.manga)) private var mangaEnabled = true
    @AppStorage(作品类型显示设置.键(.lightNovel)) private var lightNovelEnabled = true
    @AppStorage(作品类型显示设置.键(.visualNovel)) private var visualNovelEnabled = true

    init(
        searchText: Binding<String>? = nil,
        showsSearchField: Bool = true,
        标签浏览 浏览: 标签浏览? = nil,
        浏览类别 类别: 搜索浏览类别? = nil
    ) {
        固定标签浏览 = 浏览
        固定浏览类别 = 类别
        if let 类别 {
            if let type = 类别.作品类型值, type != .visualNovel {
                _browseWorkType = State(initialValue: type)
            }
            if let scope = 类别.搜索范围值 {
                _browseScope = State(initialValue: scope)
            }
            if let scope = 类别.作品范围值 {
                _workBrowseScope = State(initialValue: scope)
            }
        }
        let ruleID = UUID()
        _标签规则ID = State(initialValue: ruleID)
        if let 浏览 {
            let values = Set(浏览.已选.map(\.值))
            switch 浏览.对象 {
            case .视觉小说:
                let initial = 视觉小说搜索筛选(rules: [
                    视觉小说筛选规则组(id: ruleID, conditions: [视觉小说筛选条件(field: .tag, stringValues: values)])
                ])
                _filters = State(initialValue: initial)
                _draftFilters = State(initialValue: initial)
            case .角色:
                let initial = 搜索扩展筛选(rules: [
                    搜索扩展筛选规则组(id: ruleID, conditions: [搜索扩展筛选条件(field: .trait, stringValues: values)])
                ])
                _characterFilters = State(initialValue: initial)
                _draftCharacterFilters = State(initialValue: initial)
                _browseScope = State(initialValue: .character)
            case let .作品(type):
                _browseWorkType = State(initialValue: type)
                _workBrowseModel = StateObject(wrappedValue: {
                    let model = 作品浏览视图模型()
                    model.设置筛选(
                        作品浏览筛选(rules: [
                            作品筛选规则组(id: ruleID, conditions: [作品筛选条件(field: .标签, values: values)])
                        ]),
                        for: type
                    )
                    return model
                }())
            }
            _标签名称 = State(initialValue: Dictionary(
                (浏览.已选 + 浏览.候选).map { ($0.值, $0.名称) },
                uniquingKeysWith: { first, _ in first }
            ))
            _标签顺序 = State(initialValue: 浏览.已选.map(\.值))
        }
        let initialSearchText = searchText?.wrappedValue ?? ""
        let initiallyHasSearchText = !initialSearchText.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
        _searchInput = State(
            initialValue: 搜索输入存储(text: initialSearchText)
        )
        _hasSearchTextState = State(
            initialValue: initiallyHasSearchText
        )
        let resultCommitGate = 搜索结果提交门()
        _resultCommitGate = StateObject(wrappedValue: resultCommitGate)
        _viewModel = StateObject(
            wrappedValue: 搜索视图模型(resultCommitGate: resultCommitGate)
        )
        _releaseSearchViewModel = StateObject(
            wrappedValue: 扩展搜索视图模型(resultCommitGate: resultCommitGate)
        )
        _staffSearchViewModel = StateObject(
            wrappedValue: 扩展搜索视图模型(resultCommitGate: resultCommitGate)
        )
        _producerSearchViewModel = StateObject(
            wrappedValue: 扩展搜索视图模型(resultCommitGate: resultCommitGate)
        )
        _selectedSort = State(
            initialValue: .init(
                sort: initiallyHasSearchText ? .relevance : .released
            )
        )
        externalSearchText = searchText
        self.showsSearchField = showsSearchField
    }

    private var searchTextBinding: Binding<String> {
        Binding(
            get: { searchInput.text },
            set: { updateSearchText($0) }
        )
    }

    private var searchText: String {
        searchInput.查询
    }

    private var externalSearchTextValue: String? {
        externalSearchText?.wrappedValue
    }

    /// 搜索 Tab：没有搜索词时是“搜索”，有搜索词时没有标题（和 Mac 相同，顶部换成结果范围）；类别页是类别名，标签浏览是标签名。
    private var searchNavigationTitle: String {
        if let 浏览 = 固定标签浏览 {
            let values = 当前标签值
            return values.count == 1 ? 标签显示名称(values[0]) : 浏览.对象.标题(数量: values.count)
        }
        if hasSearchText, 固定浏览类别 == nil {
            return ""
        }
        if 显示视觉小说范围选择器 { return 浏览范围.localizedTitle }
        if 显示作品范围选择器, let type = 当前浏览作品类型 { return 当前作品范围.localizedTitle(for: type) }
        if let 类别 = 固定浏览类别 { return 类别.标题 }
        return String(localized: "搜索")
    }

    /// 动画、漫画与轻小说下的对象：作品、角色、制作人员，动画还有动画公司。
    private var 当前作品范围: 作品浏览范围 {
        guard let type = 当前浏览作品类型 else { return .作品 }
        return 作品浏览范围.可用范围(for: type).contains(workBrowseScope) ? workBrowseScope : .作品
    }

    private var 显示作品范围选择器: Bool {
        固定标签浏览 == nil && !hasSearchText && !显示首页 && 当前浏览作品类型 != nil
    }

    private var searchPrompt: String {
        let types = [作品类型.visualNovel, .anime, .manga, .lightNovel].filter(已启用类型.contains)
        guard types.count < 作品类型.allCases.count else {
            return String(localized: "视觉小说、动画、漫画与轻小说")
        }
        return ListFormatter.localizedString(byJoining: types.map(\.localizedTitle))
    }

    /// iPad 常规宽度（Sidebar 布局）；窄窗口和 iPhone 一样
    private var usesIPadSearchLayout: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && horizontalSizeClass != .compact
    }

    /// iOS 27 的 iPhone 开启“独立搜索Tab”后，搜索 Tab 展开为 Tab 栏里的搜索框，
    /// 搜索框要用默认位置，不能固定在导航栏下方
    private var searchFieldLivesInTabBar: Bool {
        guard #available(iOS 27.0, *) else { return false }
        return !usesIPadSearchLayout && isIndependentSearchTab
    }

    /// iPhone（紧凑宽度）的搜索 Tab 本身：标题是“搜索”时用大标题
    private var 使用大标题: Bool {
        horizontalSizeClass == .compact && 固定标签浏览 == nil && 固定浏览类别 == nil
            && searchNavigationTitle == String(localized: "搜索")
    }

    /// iPhone 的搜索框在导航栏下方时（iOS 26）：搜索时让系统收起标题那一排，搜索框移到最上面，结果范围紧接在下面。
    /// 搜索结果没有标题和按钮，留着那一排只会把范围往下推（2026-11-16 用户在 iOS 26 真机上看到）
    private var 搜索时收起标题行: Bool {
        showsSearchField && !usesIPadSearchLayout && !searchFieldLivesInTabBar
    }

    /// 搜索结果没有标题，也没有排序和筛选，导航栏那一排是空的：iPhone 的搜索框在底部 Tab 栏里时隐藏导航栏，
    /// 结果范围直接排在最上面（上面不留空）。搜索框在导航栏下方（iOS 26）或 iPad 时导航栏不能隐藏
    private var 隐藏空导航栏: Bool {
        horizontalSizeClass == .compact && searchFieldLivesInTabBar && 显示结果范围
    }

    private var usesExplicitSearchToolbarItem: Bool {
        guard #available(iOS 26.0, *) else { return false }
        return usesIPadSearchLayout && showsSearchField
    }

    var body: some View {
        searchPage
    }

    private var searchPage: some View {
        Group {
            if usesIPadSearchLayout {
                if showsSearchField {
                    searchContent
                        .searchable(
                            text: searchTextBinding,
                            prompt: Text(searchPrompt)
                        )
                } else {
                    searchContent
                }
            } else if showsSearchField, searchFieldLivesInTabBar {
                searchContent
                    .searchable(
                        text: searchTextBinding,
                        prompt: Text(searchPrompt)
                    )
            } else if showsSearchField {
                searchContent
                    .searchable(
                        text: searchTextBinding,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text(searchPrompt)
                    )
            } else {
                searchContent
            }
        }
        .searchPresentationToolbarBehavior(搜索时收起标题行 ? .automatic : .avoidHidingContent)
        .modifier(
            iPad搜索工具栏项配置(
                usesExplicitSearchItem: usesExplicitSearchToolbarItem
            )
        )
    }

    private var searchContent: some View {
        searchPresentationContent
            .onAppear {
                页面可见 = true
                syncExternalSearchTextIfNeeded()
            }
            .onDisappear {
                页面可见 = false
                syncExternalSearchTextIfNeeded()
                blurRevealConfirmation.cancel()
            }
    }

    private var searchBaseContent: some View {
        searchRootContent
        .background(Color.平台分组背景.ignoresSafeArea())
        .navigationTitle(Text(verbatim: searchNavigationTitle))
        // iPhone 搜索 Tab 的“搜索”用大标题，和 Today 一样与工具栏按钮在同一排（系统的 inlineLarge）；
        // 推入的类别页、标签浏览，以及 iPad 仍是内联标题
        .toolbarTitleDisplayMode(使用大标题 ? .inlineLarge : .inline)
        .toolbarVisibility(隐藏空导航栏 ? .hidden : .automatic, for: .navigationBar)
        .搜索类别副标题(固定浏览类别?.跨类型 == true && !hasSearchText ? 当前大类.localizedTitle : nil)
        .navigationDestination(isPresented: $显示特征列表) {
            搜索特征列表页面()
        }
        .Senkou订阅弹出(isPresented: $显示Senkou订阅)
        .navigationDestination(item: $resultDestination) { item in
            resultDestinationView(item)
        }
        .平台键盘搜索栏避让($keyboardSearchFieldClearance)
        .modifier(
            搜索提交处理器 {
                syncExternalSearchTextIfNeeded()
                submitSearch(immediately: true)
                if hasSearchText { 最近搜索记录.shared.记录(searchText) }
            }
        )
        .task {
            submitSearch(immediately: true)
            guard smartSearchModelState.isModelAvailable else { return }
            await 智能搜索引擎.shared.预热()
        }
        .onChange(of: smartSearchModelState.isModelAvailable) { _, _ in
            updateSmartSearch()
        }
        .onChange(of: externalSearchTextValue) { _, newValue in
            guard let newValue, newValue != searchInput.text else { return }
            updateSearchText(newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { note in
            更新输入中文本(note.object as? UITextField)
        }
        .onChange(of: viewModel.视觉小说结果) { _, results in
            smartSearch.补充作品系列(results.map(\.id))
        }
        .onChange(of: viewModel.角色结果) { _, results in
            smartSearch.补充所属作品(results, 筛选: filters)
        }
        .task(id: "\(auth.userID)|\(auth.token)") {
            await loadLibraryItems()
        }
    }

    private var searchSortObservedContent: some View {
        searchBaseContent
        .onChange(of: selectedSort) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: characterSort) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: releaseSort) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: staffSort) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: producerSort) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: 浏览范围) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: 当前浏览作品类型) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: 当前作品范围) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: 已启用类型) { _, _ in
            submitSearch(immediately: true)
        }
    }

    private var searchFilterObservedContent: some View {
        searchSortObservedContent
        .onChange(of: filters) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: characterFilters) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: staffFilters) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: producerFilters) { _, _ in
            submitSearch(immediately: true)
        }
        .onChange(of: 当前标签值) { _, values in
            记住新标签名称(values)
        }
    }

    private var searchPresentationContent: some View {
        searchFilterObservedContent
        .toolbar {
            // iPad 的搜索框在右上角，展开时系统会把同一侧的其他按钮收进“…”，排序和筛选放到左侧
            ToolbarItemGroup(placement: 排序筛选位置) {
                排序按钮
                筛选按钮
            }
            // 筛选按钮会显示筛选是否生效，纵向栏空间不足时保留
            .平台可见优先级(.高)
            .平台优先纵向栏()

            if usesExplicitSearchToolbarItem, #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .平台主操作)

                DefaultToolbarItem(
                    kind: .search,
                    placement: .平台主操作
                )
            }


        }
        .sheet(item: $workFilterType) { type in
            NavigationStack {
                作品筛选页面(类型: type, filter: workBrowseModel.筛选(type)) { value in
                    // 先关掉弹窗再重新载入：载入时列表刷新，弹窗里的 dismiss 会被打断
                    workFilterType = nil
                    workBrowseModel.设置筛选(value, for: type)
                }
            }
            .弹窗缩放转场(sourceID: "SearchFilterSheet", in: namespace)
            .平台近全屏弹窗()
        }
        .sheet(isPresented: $showsFilters) {
            NavigationStack {
                综合搜索筛选页面(
                    visualNovelFilters: $draftFilters,
                    characterFilters: $draftCharacterFilters,
                    staffFilters: $draftStaffFilters,
                    producerFilters: $draftProducerFilters,
                    initialTarget: 筛选对象 ?? 浏览范围,
                    // 类别页和标签浏览只有一种对象，不显示“筛选对象”
                    固定对象: 固定浏览类别 != nil || 固定标签浏览 != nil,
                    补充标签: 固定标签浏览?.对象 == .视觉小说 ? 已知标签选项 : [],
                    补充特征: 固定标签浏览?.对象 == .角色 ? 已知标签选项 : []
                ) {
                    filters = draftFilters
                    characterFilters = draftCharacterFilters
                    staffFilters = draftStaffFilters
                    producerFilters = draftProducerFilters
                }
            }
            .弹窗缩放转场(sourceID: "SearchFilterSheet", in: namespace)
            .平台近全屏弹窗()
        }
        .sheet(item: $libraryEditorTarget) { target in
            资料库编辑页面(
                vnID: target.work.id,
                title: libraryDisplayTitle(for: target.work),
                token: auth.token,
                currentItem: target.currentItem,
                releases: [],
                loadsReleasesOnAppear: true,
                initialReleaseID: target.initialReleaseID
            ) {
                await refreshLibraryItem(for: target.work.id)
            }
            .平台近全屏弹窗(dragIndicator: .visible)
        }
        .alert("需要登录", isPresented: $showLoginRequiredAlert) {
            Button("好") { }
        } message: {
            Text("请先在“账户”中登录Paper账户或任意平台账户。")
        }
        .alert(
            "无法完成资料库操作",
            isPresented: Binding(
                get: { libraryActionError != nil },
                set: { if !$0 { libraryActionError = nil } }
            )
        ) {
            Button("好") { libraryActionError = nil }
        } message: {
            Text(verbatim: libraryActionError ?? "")
        }
        .系列补全提醒($系列补全结果) { works in
            try await 系列补全.添加视觉小说(works, auth: auth, bangumiAccount: bangumiAccount)
            for vnID in works.compactMap(\.vndbID) {
                await refreshLibraryItem(for: vnID, preservesExistingOnMissing: true)
            }
        }
        .alert(item: $libraryDeleteTarget) { target in
            Alert(
                title: Text("从资料库删除"),
                message: Text(
                    verbatim: libraryDeleteConfirmationMessage(
                        for: target.work
                    )
                ),
                primaryButton: .destructive(Text("从资料库删除")) {
                    deleteFromLibrary(target.work)
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .overlay(alignment: .bottom) {
            模糊解除提示(
                isPresented: blurRevealConfirmation.isPromptVisible
            )
            .padding(.bottom, 18)
        }
    }

    private var searchRootContent: some View {
        // 用 ZStack 而不是 Group：Group 会把后面的 overlay 分别挂到每个分支上，
        // 从视觉小说切到动画等分类时换了分支，顶部分段控件会被重建，切换动画也就被打断
        ZStack {
            if 显示首页 {
                搜索首页(类别: 首页类别) { text in
                    updateSearchText(text)
                    syncExternalSearchTextIfNeeded()
                    最近搜索记录.shared.记录(text)
                }
            } else if 使用综合搜索 {
                综合搜索滚动页面
            } else if let type = 当前浏览作品类型 {
                平台滚动页面 {
                    if 当前作品范围 == .作品 {
                        作品浏览内容(for: type)
                    } else {
                        人物浏览内容(.init(type: type, scope: 当前作品范围))
                    }
                }
                .transaction { transaction in
                    transaction.animation = nil
                }
                .平台分组列表样式()
                .contentMargins(
                    .top,
                    顶部栏高度,
                    for: .scrollContent
                )
                .记住滚动位置(key: "works-\(type.rawValue)")
            } else {
                平台滚动页面 {
                    浏览内容(for: 浏览范围)
                }
                .transaction { transaction in
                    transaction.animation = nil
                }
                .平台分组列表样式()
                .contentMargins(
                    .top,
                    顶部栏高度,
                    for: .scrollContent
                )
                .记住滚动位置(key: 浏览范围)
            }
        }
        .overlay {
            searchEmptyContentUnavailableView
        }
        .overlay(alignment: .top) {
            if let 浏览 = 固定标签浏览 {
                标签浏览栏(
                    对象: 浏览.对象,
                    标签: 当前标签值.map { .init(值: $0, 名称: 标签显示名称($0)) },
                    候选: 浏览.候选,
                    来源名称: 浏览.来源名称,
                    候选标题: 浏览.候选标题,
                    同时带有: 标签规则同时带有,
                    移除: { value in 设置标签值(当前标签值.filter { $0 != value }) },
                    添加: { tag in
                        标签名称[tag.值] = tag.名称
                        标签顺序.append(tag.值)
                        设置标签值(当前标签值 + [tag.值])
                    },
                    打开筛选: {
                        if case let .作品(type) = 浏览.对象 {
                            workFilterType = type
                        } else {
                            presentFilters()
                        }
                    }
                )
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if height > 0, 标签栏高度 != height {
                        标签栏高度 = height
                    }
                }
            } else if 显示浏览范围选择器 {
                浏览范围选择器
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if height > 0, browseScopePickerHeight != height {
                        browseScopePickerHeight = height
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: keyboardSearchFieldClearance)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var 顶部栏高度: CGFloat? {
        if 固定标签浏览 != nil { return 标签栏高度 }
        return 显示浏览范围选择器 ? browseScopePickerHeight : nil
    }

    // MARK: 标签浏览

    /// 标签浏览那组条件里的标签（特征）值，按加入的先后排列。
    private var 当前标签值: [String] {
        let order = 标签顺序
        return 标签规则().values.sorted {
            (order.firstIndex(of: $0) ?? .max, $0) < (order.firstIndex(of: $1) ?? .max, $1)
        }
    }

    /// 那组条件还是“同时带有”：在筛选里改成“任一”或“排除”后，顶部不再写“同时带有”。
    private var 标签规则同时带有: Bool {
        let rule = 标签规则()
        return rule.matchMode == .all && !rule.isExcluded
    }

    private func 标签规则() -> (values: Set<String>, matchMode: 视觉小说筛选匹配方式, isExcluded: Bool) {
        switch 固定标签浏览?.对象 {
        case .视觉小说:
            guard let rule = filters.rules.first(where: { $0.id == 标签规则ID }) else { break }
            let values = rule.conditions.filter { $0.field == .tag }.flatMap(\.normalizedStringValues)
            return (Set(values), rule.matchMode, rule.isExcluded)
        case .角色:
            guard let rule = characterFilters.rules.first(where: { $0.id == 标签规则ID }) else { break }
            let values = rule.conditions.filter { $0.field == .trait }.flatMap(\.normalizedStringValues)
            return (Set(values), rule.matchMode, rule.isExcluded)
        case let .作品(type):
            guard let rule = workBrowseModel.筛选(type).rules.first(where: { $0.id == 标签规则ID }) else { break }
            let values = rule.conditions.filter { $0.field == .标签 }.flatMap(\.values)
            return (Set(values), rule.matchMode, rule.isExcluded)
        case nil:
            break
        }
        return ([], .all, false)
    }

    /// 改那组条件里的标签；那组在筛选里被删掉了就重新加在最前面。
    private func 设置标签值(_ values: [String]) {
        let set = Set(values)
        switch 固定标签浏览?.对象 {
        case .视觉小说:
            var value = filters
            if let r = value.rules.firstIndex(where: { $0.id == 标签规则ID }) {
                value.rules[r].conditions.removeAll { $0.field == .tag }
                value.rules[r].conditions.insert(视觉小说筛选条件(field: .tag, stringValues: set), at: 0)
            } else {
                value.rules.insert(
                    视觉小说筛选规则组(id: 标签规则ID, conditions: [视觉小说筛选条件(field: .tag, stringValues: set)]),
                    at: 0
                )
            }
            filters = value
        case .角色:
            var value = characterFilters
            if let r = value.rules.firstIndex(where: { $0.id == 标签规则ID }) {
                value.rules[r].conditions.removeAll { $0.field == .trait }
                value.rules[r].conditions.insert(搜索扩展筛选条件(field: .trait, stringValues: set), at: 0)
            } else {
                value.rules.insert(
                    搜索扩展筛选规则组(id: 标签规则ID, conditions: [搜索扩展筛选条件(field: .trait, stringValues: set)]),
                    at: 0
                )
            }
            characterFilters = value
        case let .作品(type):
            var value = workBrowseModel.筛选(type)
            if let r = value.rules.firstIndex(where: { $0.id == 标签规则ID }) {
                value.rules[r].conditions.removeAll { $0.field == .标签 }
                value.rules[r].conditions.insert(作品筛选条件(field: .标签, values: set), at: 0)
            } else {
                value.rules.insert(
                    作品筛选规则组(id: 标签规则ID, conditions: [作品筛选条件(field: .标签, values: set)]),
                    at: 0
                )
            }
            workBrowseModel.设置筛选(value, for: type)
        case nil:
            break
        }
    }

    /// 在筛选里新加的标签没有现成的名称：从缓存的 VNDB 标签、特征目录里找，AniList 的直接翻译原名。
    private func 标签显示名称(_ value: String) -> String {
        if let name = 标签名称[value] { return name }
        switch 固定标签浏览?.对象 {
        case .视觉小说:
            if let tag = VNDB探索服务.shared.已缓存标签目录()?.first(where: { $0.id == value }) {
                let display = 视觉小说标签(id: tag.id, name: tag.name, rating: 0, spoiler: 0, lie: nil, category: nil)
                return VNDB标签人工翻译.界面译文(for: display) ?? tag.name
            }
        case .角色:
            if let trait = VNDB探索服务.shared.已缓存特征目录()?.first(where: { $0.id == value }) {
                return VNDB特征人工翻译.界面译文(trait.name) ?? trait.name
            }
        case .作品:
            return AniList标签.显示名称(value)
        case nil:
            break
        }
        return value
    }

    /// 打开筛选时带上已知的标签名称，筛选页面不会只显示编号。
    private var 已知标签选项: [VNDB筛选选项] {
        标签名称.map { VNDB筛选选项(code: $0.key, name: $0.value) }
    }

    /// 筛选里加了新标签时记下名称，顶部和标题不用每次都去目录里找。
    private func 记住新标签名称(_ values: [String]) {
        for value in values where 标签名称[value] == nil {
            标签名称[value] = 标签显示名称(value)
        }
    }

    @ViewBuilder
    private var searchEmptyContentUnavailableView: some View {
        if 显示首页 {
            EmptyView()
        } else if 使用综合搜索 {
            if !综合搜索正在载入,
               viewModel.视觉小说状态 != .loading,
               范围内综合搜索条目.isEmpty,
               !综合搜索失败 {
                ContentUnavailableView.search
            }
        } else if let type = 当前浏览作品类型 {
            if workBrowseModel.页面状态(type) == .empty {
                ContentUnavailableView.search
            }
        } else if 浏览页面状态(for: 浏览范围) == .empty {
            ContentUnavailableView.search
        }
    }

    private var 当前筛选为空: Bool {
        filters.isEmpty
            && characterFilters.isEmpty
            && staffFilters.isEmpty
            && producerFilters.isEmpty
    }

    private var hasSearchText: Bool {
        hasSearchTextState
    }

    private func updateSearchText(_ newValue: String) {
        let 原查询 = searchInput.查询
        searchInput.text = newValue
        searchInput.输入中文本 = nil
        查询已改变(原查询: 原查询)
    }

    /// 输入法还没上屏时 `.searchable` 的绑定不会更新，这里直接读搜索框里显示的文字，边拼写边搜索。
    /// 只用来搜索、不写回绑定（写回会打断输入法）；上屏后绑定更新，`updateSearchText` 再接着用上屏的文字。
    private func 更新输入中文本(_ field: UITextField?) {
        guard showsSearchField, 页面可见, let field = field as? UISearchTextField, field.isFirstResponder,
              field.placeholder == searchPrompt else { return }
        let 显示文字 = field.text ?? ""
        let 原查询 = searchInput.查询
        searchInput.输入中文本 = 显示文字 == searchInput.text ? nil : 显示文字
        查询已改变(原查询: 原查询)
    }

    private func 查询已改变(原查询: String) {
        let newValue = searchInput.查询
        guard newValue != 原查询 else { return }
        作品组平铺选择 = [:]

        let previouslyHadText = hasSearchTextState
        let hasText = !newValue.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
        if hasSearchTextState != hasText {
            hasSearchTextState = hasText
        }
        // 清空搜索框后回到“全部”（和 Mac 相同）
        if !hasText, 结果范围选择 != .all { 结果范围选择 = .all }

        let activeSortChanged: Bool
        if hasText, !previouslyHadText {
            activeSortChanged = useRelevanceSortsForSearch()
        } else if !hasText, previouslyHadText {
            activeSortChanged = resetRelevanceSortsForEmptySearch()
        } else {
            activeSortChanged = false
        }
        if !activeSortChanged {
            submitSearch()
        }
    }

    /// 返回是否改动了排序（排序改动会触发搜索，调用方就不用再搜索一次）。
    /// 筛选作品以外的对象时有搜索词也是单一对象列表，那些对象的排序同样切换到相关程度。
    @discardableResult
    private func useRelevanceSortsForSearch() -> Bool {
        var changed = selectedSort.sort != .relevance
        selectedSort = .init(sort: .relevance)
        for scope in 搜索范围.allCases {
            guard let sort = extendedSortBinding(for: scope),
                  sort.wrappedValue.sort != .relevance else { continue }
            sort.wrappedValue = .init(sort: .relevance)
            changed = true
        }
        return changed
    }

    @discardableResult
    private func resetRelevanceSortsForEmptySearch() -> Bool {
        var changed = false
        if selectedSort.sort == .relevance {
            selectedSort = .init(sort: .released)
            changed = true
        }
        for scope in 搜索范围.allCases {
            guard let sort = extendedSortBinding(for: scope),
                  sort.wrappedValue.sort == .relevance else { continue }
            sort.wrappedValue = .init(sort: scope == .release ? .released : .added)
            changed = true
        }
        return changed
    }

    private func searchLoadingSection(for scope: 搜索范围) -> some View {
        Section {
            ForEach(0..<5, id: \.self) { _ in
                searchLoadingRow(for: scope)
            }
            .accessibilityHidden(true)
        } header: {
            HStack(spacing: 8) {
                平台持续加载指示器()
                Text("正在加载…")
            }
            .textCase(nil)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func searchLoadingRow(for scope: 搜索范围) -> some View {
        if scope == .visualNovel {
            搜索视觉小说加载占位行()
        } else if scope == .character {
            搜索角色加载占位行()
        } else {
            搜索扩展加载占位行()
        }
    }

    private func visualNovelRow(_ item: 视觉小说搜索结果) -> some View {
        作品列表行(
            场景: .search,
            内容: 作品列表行内容(item, 主标题: visualNovelDisplayTitle(for: item), 标题: 标题偏好)
        ) {
            resultImage(
                id: "vn-\(item.id)",
                url: item.image?.url ?? item.image?.thumbnail,
                sexual: item.image?.sexual,
                violence: item.image?.violence
            )
        }
    }

    /// 动画、漫画与轻小说的结果行。排版和字体与视觉小说的结果行一致。
    private func 动画漫画Row(_ item: 作品搜索结果) -> some View {
        作品列表行(场景: .search, 内容: 作品列表行内容(item, 标题: 标题偏好)) {
            resultImage(id: "work-\(item.id)", url: item.封面, sexual: item.成人内容 ? 2 : nil, violence: nil)
        }
    }

    private func visualNovelDisplayTitle(
        for item: 视觉小说搜索结果
    ) -> 标题工具.标题结果 {
        libraryDisplayTitle(for: 搜索资料库作品(item))
    }

    private func libraryDisplayTitle(
        for work: 搜索资料库作品
    ) -> 标题工具.标题结果 {
        标题工具.获取主标题(
            titles: work.titles,
            defaultTitle: work.title,
            偏好: preferredTitleLang,
            回退: fallbackTitleLang,
            允许非官方: allowUnofficialTitles
        )
    }

    @ViewBuilder
    private func visualNovelLibraryActionButton(
        for item: 视觉小说搜索结果
    ) -> some View {
        Button {
            performVisualNovelLibraryAction(for: item)
        } label: {
            Label(
                libraryActionTitle(for: item),
                systemImage: libraryItemsByID[item.id] == nil
                    ? "plus"
                : "square.and.pencil"
            )
        }
        .tint(.blue)
        .disabled(isPerformingLibraryAction)
    }

    @ViewBuilder
    private func visualNovelContextMenu(
        for item: 视觉小说搜索结果
    ) -> some View {
        visualNovelContextMenuLibraryActionButton(for: item)
        if !parentalControls.policy.blocksUntrustedExternalLinks,
           let url = shareURL(for: .visualNovel, id: item.id) {
            ShareLink(item: url) {
                Label("共享", systemImage: "square.and.arrow.up")
            }
        }
        if libraryItemsByID[item.id] != nil {
            Divider()
            visualNovelDeleteActionButton(for: item)
        }
    }

    private func visualNovelContextMenuLibraryActionButton(
        for item: 视觉小说搜索结果
    ) -> some View {
        Button {
            performVisualNovelLibraryAction(for: item)
        } label: {
            Label(
                libraryActionTitle(for: item),
                systemImage: libraryItemsByID[item.id] == nil
                    ? "plus"
                : "square.and.pencil"
            )
        }
        .disabled(isPerformingLibraryAction)
    }

    @ViewBuilder
    private func visualNovelDeleteActionButton(
        for item: 视觉小说搜索结果,
        title: String = "从资料库删除"
    ) -> some View {
        libraryDeleteActionButton(
            for: 搜索资料库作品(item),
            title: title
        )
    }

    private func libraryDeleteActionButton(
        for work: 搜索资料库作品,
        title: String = "从资料库删除"
    ) -> some View {
        Button(role: .destructive) {
            requestLibraryDeletion(for: work)
        } label: {
            Label(title, systemImage: "trash")
        }
        .disabled(isPerformingLibraryAction)
    }

    private func librarySwipeRemoveButton(
        for work: 搜索资料库作品,
        title: String
    ) -> some View {
        Button {
            requestLibraryDeletion(for: work)
        } label: {
            Label(title, systemImage: "trash")
        }
        .tint(.red)
        .disabled(isPerformingLibraryAction)
    }

    private func releaseWorks(
        for item: 探索发行版本
    ) -> [搜索资料库作品] {
        (item.visualNovels ?? []).map(搜索资料库作品.init)
    }

    private func releaseLibraryActionButton(
        for work: 搜索资料库作品,
        releaseID: String
    ) -> some View {
        Button {
            performLibraryAction(
                for: work,
                selectedReleaseID: releaseID
            )
        } label: {
            Label(
                libraryActionTitle(for: work.id),
                systemImage: libraryItemsByID[work.id] == nil
                    ? "plus"
                    : "square.and.pencil"
            )
        }
        .tint(.blue)
        .disabled(isPerformingLibraryAction)
    }

    @ViewBuilder
    private func releaseContextMenu(
        for item: 探索发行版本,
        works: [搜索资料库作品]
    ) -> some View {
        if !parentalControls.policy.blocksUntrustedExternalLinks,
           let url = shareURL(for: .release, id: item.id) {
            ShareLink(item: url) {
                Label("共享", systemImage: "square.and.arrow.up")
            }
        }

        if !works.isEmpty {
            Divider()

            if works.count == 1, let work = works.first {
                releaseLibraryActionButton(
                    for: work,
                    releaseID: item.id
                )
            } else {
                Menu {
                    ForEach(works) { work in
                        Button {
                            performLibraryAction(
                                for: work,
                                selectedReleaseID: item.id
                            )
                        } label: {
                            Label(
                                libraryDisplayTitle(for: work).text,
                                systemImage: libraryItemsByID[work.id] == nil
                                    ? "plus"
                                    : "square.and.pencil"
                            )
                        }
                        .disabled(isPerformingLibraryAction)
                    }
                } label: {
                    Label("添加到资料库", systemImage: "plus")
                }
            }

            if let work = works.first,
               libraryItemsByID[work.id] != nil {
                libraryDeleteActionButton(for: work)
            }
        }
    }

    @ViewBuilder
    private func shareContextMenu(
        for scope: 搜索范围,
        id: String
    ) -> some View {
        if !parentalControls.policy.blocksUntrustedExternalLinks,
           let url = shareURL(for: scope, id: id) {
            ShareLink(item: url) {
                Label("共享", systemImage: "square.and.arrow.up")
            }
        }
    }

    private func shareURL(for scope: 搜索范围, id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        guard scope == .visualNovel
            || scope == .character
            || scope == .release
            || scope == .staff
            || scope == .producer else { return nil }
        return URL(string: "https://vndb.org/\(id)")
    }

    private func libraryActionTitle(for item: 视觉小说搜索结果) -> String {
        libraryActionTitle(for: item.id)
    }

    private func libraryActionTitle(for vnID: String) -> String {
        libraryItemsByID[vnID] == nil
            ? String(localized: "添加到资料库")
            : String(localized: "编辑")
    }

    private func performVisualNovelLibraryAction(
        for item: 视觉小说搜索结果
    ) {
        performLibraryAction(for: 搜索资料库作品(item))
    }

    private func performLibraryAction(
        for work: 搜索资料库作品,
        selectedReleaseID: String? = nil
    ) {
        guard !isPerformingLibraryAction else { return }
        guard auth.可使用资料库 else {
            showLoginRequiredAlert = true
            return
        }

        isPerformingLibraryAction = true
        libraryActionError = nil
        Task { @MainActor in
            defer { isPerformingLibraryAction = false }

            do {
                let currentItem = try await resolveLibraryItem(for: work.id)
                if let currentItem {
                    libraryItemsByID[work.id] = currentItem
                    libraryEditorTarget = 搜索资料库编辑目标(
                        work: work,
                        currentItem: currentItem,
                        initialReleaseID:
                            currentItem.releases?.first?.id == nil
                                ? selectedReleaseID
                                : nil
                    )
                    return
                }

                try await VNDB服务.shared.updateUserStatus(
                    token: auth.token,
                    vnID: work.id,
                    status: .planning,
                    existingLabels: []
                )
                if let selectedReleaseID {
                    try await VNDB服务.shared.updateReleaseSelection(
                        token: auth.token,
                        existingReleaseIDs: [],
                        selectedReleaseID: selectedReleaseID
                    )
                }
                libraryMutationGeneration += 1
                libraryItemsByID[work.id] = provisionalLibraryItem(for: work)
                资料库加入时间记录.record(
                    userID: auth.userID,
                    vnID: work.id
                )
                isPerformingLibraryAction = false
                finishAddingToLibrary(work)
                系列补全结果 = await 系列补全.检查(vnID: work.id)
            } catch is CancellationError {
                return
            } catch {
                libraryActionError = error.localizedDescription
            }
        }
    }

    private func provisionalLibraryItem(
        for work: 搜索资料库作品
    ) -> 用户列表项目 {
        用户列表项目(
            id: work.id,
            added: Int(Date.now.timeIntervalSince1970),
            vote: nil,
            started: nil,
            finished: nil,
            notes: nil,
            labels: [
                .init(
                    id: 用户列表筛选.planning.labelID ?? 5,
                    label: 用户列表筛选.planning.localizedString
                )
            ],
            releases: nil,
            vn: .init(
                title: work.title,
                titles: work.titles,
                image: work.image,
                rating: work.rating,
                votecount: work.voteCount,
                released: work.released
            )
        )
    }

    private func finishAddingToLibrary(
        _ work: 搜索资料库作品
    ) {
        Task { @MainActor in
            if PaperVNSync中心.已启用, bangumiAccount.isLoggedIn {
                do {
                    try await bangumiAccount.synchronize(
                        vndbID: work.id,
                        status: .planning,
                        rating: nil
                    )
                } catch is CancellationError {
                    return
                } catch {
                    libraryActionError = error.localizedDescription
                }
            }

            await refreshLibraryItem(
                for: work.id,
                preservesExistingOnMissing: true
            )
        }
    }

    private func requestLibraryDeletion(
        for work: 搜索资料库作品
    ) {
        guard libraryItemsByID[work.id] != nil else { return }
        guard auth.可使用资料库 else {
            showLoginRequiredAlert = true
            return
        }
        libraryDeleteTarget = 搜索资料库删除目标(work: work)
    }

    private func libraryDeleteConfirmationMessage(
        for work: 搜索资料库作品
    ) -> String {
        let title = libraryDisplayTitle(for: work)
        return String(
            format: String(localized: "要从资料库删除“%@”吗？"),
            title.text
        )
    }

    private func deleteFromLibrary(_ work: 搜索资料库作品) {
        guard !isPerformingLibraryAction else { return }
        guard auth.可使用资料库 else {
            libraryDeleteTarget = nil
            showLoginRequiredAlert = true
            return
        }

        libraryDeleteTarget = nil
        isPerformingLibraryAction = true
        libraryActionError = nil
        Task { @MainActor in
            defer { isPerformingLibraryAction = false }
            do {
                try await VNDB服务.shared.deleteUserListEntry(
                    token: auth.token,
                    vnID: work.id
                )
                libraryMutationGeneration += 1
                var transaction = Transaction()
                transaction.animation = nil
                _ = withTransaction(transaction) {
                    libraryItemsByID.removeValue(forKey: work.id)
                }
            } catch is CancellationError {
                return
            } catch {
                libraryActionError = error.localizedDescription
            }
        }
    }

    private func resolveLibraryItem(for vnID: String) async throws -> 用户列表项目? {
        if let cached = libraryItemsByID[vnID] {
            return cached
        }
        if libraryListLoadedForUserID == auth.userID {
            return nil
        }
        return try await VNDB服务.shared.fetchUserListItem(
            token: auth.token,
            userID: auth.userID,
            vnID: vnID
        )
    }

    private func loadLibraryItems() async {
        let token = auth.token
        let userID = auth.userID
        let mutationGeneration = libraryMutationGeneration
        guard !token.isEmpty, !userID.isEmpty else {
            libraryItemsByID = [:]
            libraryListLoadedForUserID = nil
            return
        }

        libraryItemsByID = [:]
        libraryListLoadedForUserID = nil
        do {
            let items = try await VNDB服务.shared.fetchAllUserList(
                token: token,
                userID: userID
            )
            guard token == auth.token,
                  userID == auth.userID,
                  mutationGeneration == libraryMutationGeneration else {
                return
            }
            libraryItemsByID = Dictionary(
                uniqueKeysWithValues: items.map { ($0.id, $0) }
            )
            libraryListLoadedForUserID = userID
        } catch is CancellationError {
            return
        } catch {
        }
    }

    private func refreshLibraryItem(
        for vnID: String,
        preservesExistingOnMissing: Bool = false
    ) async {
        guard auth.可使用资料库 else { return }
        do {
            let item = try await VNDB服务.shared.fetchUserListItem(
                token: auth.token,
                userID: auth.userID,
                vnID: vnID,
                forceRefresh: true
            )
            if let item {
                libraryItemsByID[vnID] = item
            } else if !preservesExistingOnMissing {
                libraryItemsByID.removeValue(forKey: vnID)
            }
        } catch {
            return
        }
    }

    private func characterRow(_ item: 角色搜索结果) -> some View {
        HStack(spacing: 12) {
            resultImage(
                id: "character-\(item.id)",
                url: item.image?.url,
                sexual: item.image?.sexual,
                violence: item.image?.violence
            )

            VStack(alignment: .leading, spacing: 6) {
                多语言列表文本(
                    文本: 人物名称工具.显示名称(
                        name: item.name,
                        original: item.original,
                        偏好: staffNameLang
                    ),
                    isJapanese: staffNameLang == .original,
                    层级: .主标题,
                    语言来源已知: false,
                    空格视为日语: true
                )
                .lineLimit(2)
            }
        }
        .contentShape(Rectangle())
    }

    private func searchStaffRow(_ item: 探索制作人员) -> some View {
        searchNamedEntityRow(
            title: 人物名称工具.显示名称(
                name: item.name,
                original: item.original,
                偏好: staffNameLang
            ),
            subtitle: 人物名称工具.备用名称(
                name: item.name,
                original: item.original,
                偏好: staffNameLang
            ),
            language: item.language,
            placeholder: "person.text.rectangle"
        )
    }

    private func searchProducerRow(_ item: 探索会社) -> some View {
        let placeholder = switch item.type {
        case "in": "person"
        case "ng": "person.3"
        default: "building.2"
        }
        return searchNamedEntityRow(
            title: 人物名称工具.显示名称(
                name: item.name,
                original: item.original,
                偏好: staffNameLang
            ),
            subtitle: 人物名称工具.备用名称(
                name: item.name,
                original: item.original,
                偏好: staffNameLang
            ),
            language: item.language,
            placeholder: placeholder
        )
    }

    private func searchNamedEntityRow(
        title: String,
        subtitle: String?,
        language: String?,
        placeholder: String
    ) -> some View {
        HStack(spacing: 12) {
            searchPlaceholderCover(systemImage: placeholder)

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                多语言列表文本(
                    文本: title,
                    isJapanese: staffNameLang == .original,
                    层级: .主标题,
                    语言来源已知: false,
                    空格视为日语: true
                )
                .lineLimit(2)

                if let subtitle {
                    多语言列表文本(
                        文本: subtitle,
                        isJapanese: staffNameLang != .original,
                        层级: .副标题,
                        语言来源已知: false,
                        空格视为日语: true
                    )
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                if let language {
                    metadata(
                        icon: "character.bubble",
                        text: VNDB显示工具.语言名称(language)
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private func searchPlaceholderCover(systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.title2)
            .foregroundStyle(.secondary)
            .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)
            .background(Color.secondary.opacity(0.1))
            .clipShape(
                RoundedRectangle(
                    cornerRadius: 列表封面布局.圆角(
                        horizontalSizeClass: horizontalSizeClass
                    ),
                    style: .continuous
                )
            )
    }

    private func resultImage(
        id: String,
        url: String?,
        sexual: Double?,
        violence: Double?,
        width: CGFloat = 列表封面布局.宽度,
        height: CGFloat = 列表封面布局.高度
    ) -> some View {
        // 小封面按宽度等比缩小圆角
        let cornerRadius = 列表封面布局.圆角(
            horizontalSizeClass: horizontalSizeClass
        ) * width / 列表封面布局.宽度
        let needsRestriction = shouldBlurImage(
            sexual: sexual,
            violence: violence
        )
        let isRevealed = revealedImageIDs.contains(id)
        let isRestricted = needsRestriction && (
            contentRestrictionMethod == .hidden || !isRevealed
        )

        return ZStack {
            CachedAsyncImage(
                url: URL(string: url ?? ""),
                contentMode: .fill,
                targetMaxPixelSize: ceil(max(width, height) * 3)
            )
                .frame(width: width, height: height)
                .clipped()
                .应用不安全内容限制(
                    isRestricted,
                    method: contentRestrictionMethod,
                    blurRadius: 16
                )

            if isRestricted,
               contentRestrictionMethod == .blurred,
               内容安全限制判定.图片允许手动解除模糊(
                    sexual: sexual,
                    enabled: contentFilterEnabled,
                    sexualThreshold: sexualThreshold,
                    mode: filterMode
               ) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        blurRevealConfirmation.request(id: id) {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                let _ = revealedImageIDs.insert(id)
                            }
                        }
                    }
                    .accessibilityLabel("连按两次以解除模糊")
            }
        }
        .frame(width: width, height: height)
        .background(Color.secondary.opacity(0.1))
        .clipShape(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    private func metadata(icon: String, text: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: icon)
                .font(.caption2)
            Text(verbatim: text)
        }
    }

    private var 可见视觉小说结果: [视觉小说搜索结果] {
        guard contentFilterEnabled, contentRestrictionMethod == .hidden else {
            return viewModel.视觉小说结果
        }
        return viewModel.视觉小说结果.filter {
            !内容安全限制判定.视觉小说需要限制(
                $0,
                enabled: contentFilterEnabled,
                sexualThreshold: sexualThreshold,
                violenceThreshold: violenceThreshold,
                mode: filterMode
            )
        }
    }

    private var 可见角色结果: [角色搜索结果] {
        guard contentFilterEnabled, contentRestrictionMethod == .hidden else {
            return viewModel.角色结果
        }
        return viewModel.角色结果.filter {
            !shouldBlurImage(
                sexual: $0.image?.sexual,
                violence: $0.image?.violence
            )
        }
    }

    // MARK: 浏览（没有搜索词）

    /// 筛选条件只作用于一种对象（见综合搜索筛选页面）；没有筛选时为 nil。
    private var 筛选对象: 搜索范围? {
        搜索范围.allCases.first { !浏览筛选为空(for: $0) }
    }

    /// 有搜索词、且没有筛选或筛选的是作品时，用综合搜索的卡片页；筛选其他对象时只列出那种对象。
    private var 使用综合搜索: Bool {
        hasSearchText && (筛选对象 == nil || 筛选对象 == .visualNovel)
    }

    private var 已启用类型: Set<作品类型> {
        // 标签浏览只列出标签所属的那种作品（从详情页进来，不看设置里的显示类型）
        switch 固定标签浏览?.对象 {
        case .视觉小说, .角色: return [.visualNovel]
        case let .作品(type): return [type]
        case nil: break
        }
        var types: Set<作品类型> = []
        if animeEnabled { types.insert(.anime) }
        if mangaEnabled { types.insert(.manga) }
        if lightNovelEnabled { types.insert(.lightNovel) }
        if visualNovelEnabled { types.insert(.visualNovel) }
        // 隐藏延迟免费功能时搜不到动画、漫画、轻小说
        if senkou.隐藏延迟免费功能 { types.subtract([.anime, .manga, .lightNovel]) }
        return types
    }

    /// 第一层：视觉小说、动画、漫画、轻小说（设置里打开的）。设置了筛选条件时只有视觉小说（筛选的都是 VNDB 的对象）。
    private var 可选大类: [作品类型] {
        if case let .作品(type) = 固定标签浏览?.对象 { return [type] }
        if let 类别 = 固定浏览类别 {
            // 跨类型的类别：设置里打开的、这一类支持的作品类型，在筛选菜单里选
            if 类别.跨类型 {
                let types = 类别.可选作品类型(已启用: 已启用类型)
                return types.isEmpty ? [.visualNovel] : types
            }
            return [类别.作品类型值 ?? .visualNovel]
        }
        if 筛选对象 != nil { return [.visualNovel] }
        let types = 已启用类型
        let result = [作品类型.visualNovel, .anime, .manga, .lightNovel].filter(types.contains)
        return result.isEmpty ? [.visualNovel] : result
    }

    private var 当前大类: 作品类型 {
        let 可选 = 可选大类
        let selected = browseWorkType ?? .visualNovel
        return 可选.contains(selected) ? selected : 可选[0]
    }

    /// 第二层（只在视觉小说下）：作品、角色、发行版本、制作人员、会社，都来自 VNDB。
    /// 设置了筛选条件时只有筛选的那一种对象。
    private var 可选视觉小说范围: [搜索范围] {
        if let 浏览 = 固定标签浏览 { return [浏览.对象 == .角色 ? .character : .visualNovel] }
        if let scope = 固定浏览类别?.搜索范围值 { return [scope] }
        if let 对象 = 筛选对象 { return [对象] }
        return [.visualNovel, .character, .release, .staff, .producer]
    }

    private var 当前浏览作品类型: 作品类型? {
        当前大类 == .visualNovel ? nil : 当前大类
    }

    /// 当前的 VNDB 分类；选中动画、漫画或轻小说时为视觉小说（不会载入）。
    private var 浏览范围: 搜索范围 {
        guard 当前大类 == .visualNovel else { return .visualNovel }
        let 可选 = 可选视觉小说范围
        return 可选.contains(browseScope) ? browseScope : 可选[0]
    }

    private var 显示大类选择器: Bool { 可选大类.count > 1 }

    /// 没有搜索词、选中视觉小说时，标题变成菜单，选择作品、角色、发行版本、制作人员或会社。
    private var 显示视觉小说范围选择器: Bool {
        // 搜索首页和从首页进入的类别页不显示（类别已经分开，标题是“搜索”或类别名）
        !hasSearchText && !显示首页 && 固定浏览类别 == nil
            && 当前大类 == .visualNovel && 可选视觉小说范围.count > 1
    }

    private var 显示浏览范围选择器: Bool {
        !hasSearchText && 显示大类选择器 && !显示首页 && 固定浏览类别 == nil
    }

    /// 和 Mac 相同：没有搜索词、没有筛选、不是固定的一类或标签浏览时，显示搜索首页（最近搜索、浏览类别等）
    private var 显示首页: Bool {
        !hasSearchText && 固定标签浏览 == nil && 固定浏览类别 == nil && 筛选对象 == nil
    }

    /// 搜索首页列出的类别：设置里打开的作品类型，以及跨类型的角色、制作人员、会社与标签
    private var 首页类别: [搜索浏览类别] {
        搜索浏览类别.首页类别(已启用: 已启用类型)
    }

    private func 浏览筛选为空(for scope: 搜索范围) -> Bool {
        switch scope {
        case .visualNovel: return 浏览作品筛选.isEmpty
        case .character: return characterFilters.isEmpty
        case .release: return filters.发行版本规则.isEmpty
        case .staff: return staffFilters.isEmpty
        case .producer: return producerFilters.isEmpty
        }
    }

    /// 发行版本条件属于“发行版本”对象，不用来筛选作品。
    private var 浏览作品筛选: 视觉小说搜索筛选 {
        var 筛选 = filters
        筛选.发行版本规则 = .init()
        return 筛选
    }

    /// 与资料库共用原生分段栏：视觉小说、动画、漫画、轻小说。视觉小说下的其他对象在筛选的“筛选对象”里选。
    private var 浏览范围选择器: some View {
        let 大类 = 可选大类
        return 可滚动分段控件(
            titles: 大类.map(Self.大类标题),
            selectedIndex: Binding(
                get: { 大类.firstIndex(of: 当前大类) ?? 0 },
                set: { index in
                    guard 大类.indices.contains(index) else { return }
                    browseWorkType = 大类[index] == .visualNovel ? nil : 大类[index]
                }
            ),
            // 切换分类时下面换成了另一个列表，Picker要改为跟随新列表
            列表标识: "\(当前大类.rawValue)|\(当前作品范围)|\(浏览范围)"
        )
        .frame(maxWidth: .infinity)
        .accessibilityLabel("搜索类型")
        .accessibilityIdentifier("search.type")
    }

    /// iPhone 每段很窄，用短名称；iPad 空间足够，用完整的类型名称
    private static func 大类标题(_ type: 作品类型) -> String {
        if UIDevice.current.userInterfaceIdiom == .pad { return type.localizedTitle }
        return switch type {
        case .visualNovel: 搜索范围.visualNovel.短标题
        case .anime: String(localized: "搜索分类.动画", defaultValue: "动画", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        case .manga: String(localized: "搜索分类.漫画", defaultValue: "漫画", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        case .lightNovel: String(localized: "搜索分类.轻小说", defaultValue: "轻小说", comment: "搜索页顶部分段选择器，每段很窄，请用尽量短的词")
        }
    }


    private func extendedSortBinding(for scope: 搜索范围) -> Binding<搜索扩展排序选择>? {
        switch scope {
        case .character: return $characterSort
        case .release: return $releaseSort
        case .staff: return $staffSort
        case .producer: return $producerSort
        case .visualNovel: return nil
        }
    }

    private func extendedViewModel(for scope: 搜索范围) -> 扩展搜索视图模型 {
        switch scope {
        case .release: return releaseSearchViewModel
        case .producer: return producerSearchViewModel
        default: return staffSearchViewModel
        }
    }

    private func 浏览页面状态(for scope: 搜索范围) -> 搜索视图模型.页面状态 {
        switch scope {
        case .visualNovel: return viewModel.视觉小说状态
        case .character: return viewModel.角色状态
        case .release, .staff, .producer: return extendedViewModel(for: scope).当前状态
        }
    }

    @ViewBuilder
    private func 浏览内容(for scope: 搜索范围) -> some View {
        switch 浏览页面状态(for: scope) {
        case .idle, .empty:
            EmptyView()
        case .loading:
            searchLoadingSection(for: scope)
        case let .failed(message):
            探索加载失败页面(message: message) {
                if scope.is扩展搜索范围 {
                    extendedViewModel(for: scope).重试()
                } else {
                    viewModel.重试(范围: scope)
                }
            }
        case .loaded:
            switch scope {
            case .visualNovel:
                if 可见视觉小说结果.isEmpty {
                    受限隐藏空状态(范围: .visualNovel)
                } else {
                    visualNovelResults
                }
                paginationFooter(for: .visualNovel)
            case .character:
                if 可见角色结果.isEmpty {
                    受限隐藏空状态(范围: .character)
                } else {
                    characterResults
                }
                paginationFooter(for: .character)
            case .release:
                releaseResults
                extendedPaginationFooter(for: .release)
            case .staff:
                staffResults
                extendedPaginationFooter(for: .staff)
            case .producer:
                producerResults
                extendedPaginationFooter(for: .producer)
            }
        }
    }

    /// 动画、漫画或轻小说分类：AniList 上按热度排列。成人作品不在列表里。
    @ViewBuilder
    private func 作品浏览内容(for type: 作品类型) -> some View {
        switch workBrowseModel.页面状态(type) {
        case .idle, .empty:
            EmptyView()
        case .loading:
            searchLoadingSection(for: .visualNovel)
        case let .failed(message):
            探索加载失败页面(message: message) {
                workBrowseModel.加载首页(type, 强制: true)
            }
        case .loaded:
            let items = workBrowseModel.结果[type] ?? []
            Section {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Senkou导航链接 {
                        resultDestinationView(.动画漫画(item))
                    } label: {
                        动画漫画Row(item)
                    }
                    .onAppear {
                        guard index >= max(items.count - 平台列表分页.预取余量, 0) else { return }
                        workBrowseModel.加载下一页(type)
                    }
                }
            }
            if workBrowseModel.正在加载下一页.contains(type) {
                Section {
                    ForEach(0..<2, id: \.self) { _ in
                        searchLoadingRow(for: .visualNovel)
                    }
                    .accessibilityHidden(true)
                }
            } else if let error = workBrowseModel.下一页错误[type] {
                Section {
                    探索加载失败页面(message: error) {
                        workBrowseModel.加载下一页(type)
                    }
                }
            }
        }
    }

    /// 动画、漫画与轻小说的角色、制作人员与动画公司（AniList）。
    @ViewBuilder
    private func 人物浏览内容(_ key: AniList人物浏览视图模型.键) -> some View {
        switch personBrowseModel.页面状态(key) {
        case .idle, .empty:
            EmptyView()
        case .loading:
            searchLoadingSection(for: key.scope == .角色 ? .character : .staff)
        case let .failed(message):
            探索加载失败页面(message: message) {
                personBrowseModel.加载首页(key, 强制: true)
            }
        case .loaded:
            let items = personBrowseModel.结果[key] ?? []
            Section {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Senkou导航链接 {
                        AniList人物详情(人物: item)
                    } label: {
                        AniList人物Row(item)
                    }
                    .onAppear {
                        guard index >= max(items.count - 平台列表分页.预取余量, 0) else { return }
                        personBrowseModel.加载下一页(key)
                    }
                }
            }
            if personBrowseModel.正在加载下一页.contains(key) {
                Section {
                    ForEach(0..<2, id: \.self) { _ in
                        searchLoadingRow(for: .character)
                    }
                    .accessibilityHidden(true)
                }
            } else if let error = personBrowseModel.下一页错误[key] {
                Section {
                    探索加载失败页面(message: error) {
                        personBrowseModel.加载下一页(key)
                    }
                }
            }
        }
    }

    /// 和视觉小说的角色、制作人员行一样：图片（动画公司用图标）、名字，下面是出自哪部作品。
    private func AniList人物Row(_ item: AniList人物) -> some View {
        HStack(spacing: 12) {
            if item.种类 == .会社 {
                searchPlaceholderCover(systemImage: "building.2")
            } else {
                resultImage(id: item.id, url: item.图片, sexual: nil, violence: nil)
            }

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                多语言列表文本(
                    文本: 人物名称工具.显示名称(name: item.名字, original: item.原名, 偏好: staffNameLang),
                    isJapanese: staffNameLang == .original,
                    层级: .主标题,
                    语言来源已知: false,
                    空格视为日语: true
                )
                .lineLimit(2)

                if let work = item.作品 {
                    let title = 标题工具.获取主标题(
                        titles: work.多语言标题,
                        defaultTitle: work.标题,
                        偏好: preferredTitleLang,
                        回退: fallbackTitleLang,
                        允许非官方: allowUnofficialTitles
                    )
                    探索元数据(systemImage: work.类型.symbolName, text: title.text)
                }
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func 受限隐藏空状态(范围: 搜索范围) -> some View {
        Section {
            if viewModel.是否还有更多(for: 范围) {
                ForEach(0..<2, id: \.self) { _ in
                    searchLoadingRow(for: 范围)
                }
                .accessibilityHidden(true)
                .onAppear {
                    viewModel.加载下一页(范围: 范围)
                }
            } else {
                平台内容不可用视图(
                    "内容已隐藏",
                    systemImage: "eye.slash",
                    description: Text("符合条件的结果已按安全限制隐藏。")
                )
            }
        }
    }

    private var visualNovelResults: some View {
        Section {
            ForEach(
                Array(可见视觉小说结果.enumerated()),
                id: \.element.id
            ) { index, item in
                NavigationLink {
                    resultDestinationView(.作品(item))
                } label: {
                    visualNovelRow(item)
                }
                .onAppear {
                    guard viewModel.是否还有更多(for: .visualNovel),
                          index >= max(
                        可见视觉小说结果.count - 平台列表分页.预取余量,
                        0
                    ) else { return }
                    viewModel.加载下一页(范围: .visualNovel)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    visualNovelLibraryActionButton(for: item)
                }
                .contextMenu {
                    visualNovelContextMenu(for: item)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if libraryItemsByID[item.id] != nil {
                        librarySwipeRemoveButton(
                            for: 搜索资料库作品(item),
                            title: "删除"
                        )
                    }
                }
            }
        }
    }

    private var characterResults: some View {
        Section {
            ForEach(
                Array(可见角色结果.enumerated()),
                id: \.element.id
            ) { index, item in
                characterResultLink(item)
                    .onAppear {
                        guard viewModel.是否还有更多(for: .character),
                              index >= max(
                            可见角色结果.count - 平台列表分页.预取余量,
                            0
                        ) else { return }
                        viewModel.加载下一页(范围: .character)
                    }
                    .contextMenu {
                        shareContextMenu(for: .character, id: item.id)
                    }
            }
        }
    }

    private var releaseResults: some View {
        Section {
            ForEach(Array(releaseSearchViewModel.发行版本结果.enumerated()), id: \.element.id) { index, item in
                let works = releaseWorks(for: item)
                NavigationLink {
                    resultDestinationView(.发行版本(item))
                } label: {
                    探索发行版本行(
                        item: item,
                        confirmation: blurRevealConfirmation,
                        verticalAlignment: .center
                    )
                }
                .onAppear {
                    if index >= max(releaseSearchViewModel.发行版本结果.count - 平台列表分页.预取余量, 0) {
                        releaseSearchViewModel.加载下一页()
                    }
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    if let work = works.first {
                        releaseLibraryActionButton(
                            for: work,
                            releaseID: item.id
                        )
                    }
                }
                .contextMenu {
                    releaseContextMenu(for: item, works: works)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if let work = works.first,
                       libraryItemsByID[work.id] != nil {
                        librarySwipeRemoveButton(
                            for: work,
                            title: "删除"
                        )
                    }
                }
            }
        }
    }

    private var staffResults: some View {
        Section {
            ForEach(Array(staffSearchViewModel.制作人员结果.enumerated()), id: \.element.id) { index, item in
                NavigationLink {
                    resultDestinationView(.制作人员(item))
                } label: {
                    searchStaffRow(item)
                }
                .onAppear {
                    if index >= max(staffSearchViewModel.制作人员结果.count - 平台列表分页.预取余量, 0) {
                        staffSearchViewModel.加载下一页()
                    }
                }
                .contextMenu {
                    shareContextMenu(for: .staff, id: item.id)
                }
            }
        }
    }

    private var producerResults: some View {
        Section {
            ForEach(Array(producerSearchViewModel.会社结果.enumerated()), id: \.element.id) { index, item in
                NavigationLink {
                    resultDestinationView(.会社(item))
                } label: {
                    searchProducerRow(item)
                }
                .onAppear {
                    if index >= max(producerSearchViewModel.会社结果.count - 平台列表分页.预取余量, 0) {
                        producerSearchViewModel.加载下一页()
                    }
                }
                .contextMenu {
                    shareContextMenu(for: .producer, id: item.id)
                }
            }
        }
    }

    @ViewBuilder
    private func characterResultLink(_ item: 角色搜索结果) -> some View {
        NavigationLink {
            resultDestinationView(.角色(item))
        } label: {
            characterRow(item)
        }
    }

    @ViewBuilder
    private func paginationFooter(for scope: 搜索范围) -> some View {
        if viewModel.是否正在加载下一页(for: scope) {
            Section {
                ForEach(0..<2, id: \.self) { _ in
                    searchLoadingRow(for: scope)
                }
                .accessibilityHidden(true)
            }
            .id("search-pagination-section-\(scope)-\(viewModel.分页加载代次)")
        } else if let error = viewModel.加载下一页错误(for: scope) {
            Section {
                探索加载失败页面(message: error) {
                    viewModel.加载下一页(范围: scope)
                }
            }
        }
    }

    @ViewBuilder
    private func extendedPaginationFooter(for scope: 搜索范围) -> some View {
        let model = extendedViewModel(for: scope)
        if model.正在加载下一页 {
            Section {
                ForEach(0..<2, id: \.self) { _ in
                    searchLoadingRow(for: scope)
                }
                .accessibilityHidden(true)
            }
            .id("extended-search-pagination-\(scope)-\(model.分页加载代次)")
        } else if let error = model.下一页错误 {
            Section {
                探索加载失败页面(message: error) {
                    model.加载下一页()
                }
            }
        }
    }

    // MARK: 综合搜索

    private var 当前智能搜索筛选: 智能搜索视图模型.筛选条件 {
        .init(作品: filters, 角色: characterFilters, 制作人员: staffFilters, 会社: producerFilters)
    }

    private func updateSmartSearch() {
        smartSearch.更新(
            关键词: searchText,
            可用: smartSearchModelState.isModelAvailable,
            筛选: 当前智能搜索筛选
        )
    }

    /// 按相关程度排序时完全按设备端智能搜索的顺序排列。
    private var 按相关程度排序: Bool {
        hasSearchText && selectedSort.sort == .relevance
    }

    private func 内容可见(_ 作品: 视觉小说搜索结果) -> Bool {
        guard contentFilterEnabled, contentRestrictionMethod == .hidden else { return true }
        return !内容安全限制判定.视觉小说需要限制(
            作品,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            violenceThreshold: violenceThreshold,
            mode: filterMode
        )
    }

    private func 内容可见(_ 角色: 角色搜索结果) -> Bool {
        guard contentFilterEnabled, contentRestrictionMethod == .hidden else { return true }
        return !shouldBlurImage(sexual: 角色.image?.sexual, violence: 角色.image?.violence)
    }

    private var 综合搜索条目列表: [综合搜索条目] {
        var 输入 = 综合搜索合并.输入()
        输入.按相关程度 = 按相关程度排序
        输入.查询 = searchText
        // 搜索完全在设备上进行（名称库），结果都来自智能搜索
        let 命中 = smartSearch.结果集.命中
        输入.制作人员 = smartSearch.制作人员
        输入.会社 = smartSearch.会社
        for 项 in 命中 {
            if let 所属 = 项.所属作品 { 输入.角色所属[项.编号] = 所属 }
        }
        if 输入.按相关程度 {
            输入.智能搜索命中 = 命中
        }
        // 角色的所属作品（即使不按相关程度排序也要用它们把角色挂在作品下）
        for (编号, 作品) in smartSearch.作品 where 内容可见(作品) {
            输入.作品[编号] = 作品
        }
        for (编号, 角色) in smartSearch.角色 where 内容可见(角色) {
            输入.角色[编号] = 角色
        }
        if !输入.按相关程度 {
            // 其他排序方式：智能搜索找到的视觉小说按所选字段排列，角色、会社和制作人员按相关程度接在后面
            let 作品 = 命中.filter { $0.类型 == .视觉小说 }.compactMap { 输入.作品[$0.编号] }
            输入.VNDB作品顺序 = 综合搜索合并.本地排序(作品, 排序: selectedSort.sort, 降序: selectedSort.isDescending).map(\.id)
            输入.在线作品顺序 = 命中.filter { [.动画, .漫画, .轻小说].contains($0.类型) }.map(\.编号)
            输入.VNDB角色顺序 = 命中.filter { $0.类型 == .角色 && 输入.角色[$0.编号] != nil }.map(\.编号)
            输入.VNDB制作人员顺序 = 命中.filter { $0.类型 == .制作人员 }.map(\.编号)
            输入.VNDB会社顺序 = 命中.filter { $0.类型 == .会社 }.map(\.编号)
        }
        for 作品 in 可见视觉小说结果 {
            输入.作品[作品.id] = 作品
            输入.VNDB作品顺序.append(作品.id)
        }
        for 角色 in 可见角色结果 {
            if 输入.角色[角色.id] == nil { 输入.角色[角色.id] = 角色 }
            输入.VNDB角色顺序.append(角色.id)
        }
        for item in staffSearchViewModel.制作人员结果 {
            if 输入.制作人员[item.id] == nil { 输入.制作人员[item.id] = item }
            输入.VNDB制作人员顺序.append(item.id)
        }
        for item in producerSearchViewModel.会社结果 {
            if 输入.会社[item.id] == nil { 输入.会社[item.id] = item }
            输入.VNDB会社顺序.append(item.id)
        }
        // 动画、漫画与轻小说：智能搜索模型找到的，以及各平台搜到的。平台标明的成人作品和视觉小说一样处理：
        // 限制方式为“隐藏”时不显示，否则模糊封面
        for (编号, 作品) in smartSearch.动画漫画
        where !(contentFilterEnabled && contentRestrictionMethod == .hidden && 作品.成人内容) {
            输入.动画漫画[编号] = 作品
        }
        输入.作品系列 = smartSearch.作品系列
        输入.偏好 = smartSearch.偏好
        输入.企划 = smartSearch.企划
        输入.企划补充 = smartSearch.企划补充
        let types = 已启用类型
        // 设置里关闭的作品类型不显示；角色、会社、制作人员都来自 VNDB，随视觉小说开关
        let 条目 = 综合搜索合并.合并(输入).compactMap { item -> 综合搜索条目? in
            switch item {
            case var .动画漫画(组):
                guard types.contains(组.作品.类型) else { return nil }
                组.同系列 = 组.同系列.filter { types.contains($0.类型) }
                return .动画漫画(组)
            default:
                return types.contains(.visualNovel) ? item : nil
            }
        }
        // 筛选作品时只显示作品（挂在作品下的角色保留），不显示单独的角色、会社和制作人员
        guard 筛选对象 == .visualNovel else { return 条目 }
        return 条目.filter {
            if case .作品 = $0 { return true }
            return false
        }
    }

    /// 智能搜索的第一个结果概率达到“有把握”，并且合并后的第一条就是它（和 Mac 相同）。
    /// 按其他字段排序或设了筛选时不显示（这时第一条不一定是最像的）
    private func 综合搜索有最佳结果(_ 条目: [综合搜索条目]) -> Bool {
        guard 按相关程度排序, 筛选对象 == nil,
              let 首 = smartSearch.结果集.命中.first, 首.概率 >= 综合搜索合并.有把握概率 else { return false }
        return 条目.first?.包含(首.编号) == true
    }

    /// 智能搜索（含系列）完成后才显示结果，避免结果出来后又重新排列。搜索在设备上完成，通常不到一瞬间。
    /// 只在这次搜索还没出过结果时显示载入占位；之后改关键词时保留上一次的结果，新结果出来后直接替换。
    private var 综合搜索正在载入: Bool {
        guard !smartSearch.已显示过结果 else { return false }
        return smartSearch.正在搜索
            || smartSearch.系列待补充(smartSearch.结果集.命中.filter { $0.类型 == .视觉小说 }.map(\.编号))
    }

    private var 综合搜索失败: Bool {
        if case .failed = viewModel.视觉小说状态 { return true }
        return false
    }

    private var 综合搜索正在加载下一页: Bool {
        viewModel.是否正在加载下一页(for: .visualNovel)
            || viewModel.是否正在加载下一页(for: .character)
            || staffSearchViewModel.正在加载下一页
            || producerSearchViewModel.正在加载下一页
    }

    private func 加载更多() {
        if viewModel.是否还有更多(for: .visualNovel) {
            viewModel.加载下一页(范围: .visualNovel)
        }
        if viewModel.是否还有更多(for: .character) {
            viewModel.加载下一页(范围: .character)
        }
        if staffSearchViewModel.还有更多 {
            staffSearchViewModel.加载下一页()
        }
        if producerSearchViewModel.还有更多 {
            producerSearchViewModel.加载下一页()
        }
    }

    /// 有搜索词时的结果页：一张张圆角卡片。不用 List，卡片堆的展开收起才能做连贯的动画，
    /// 长按时也只浮起按住的那张卡片。
    /// iPad（常规宽度、且足够宽）时结果分两列显示；iPhone 和窄分屏保持单列。
    private var 综合搜索列数: Int {
        horizontalSizeClass == .regular && 综合搜索区域尺寸.width >= 700 ? 2 : 1
    }

    /// 有搜索词时的结果页：一张张圆角卡片。不用 List，卡片堆的展开收起才能做连贯的动画，
    /// 长按时也只浮起按住的那张卡片。两列时结果左右交替排列，两列各自往下排，
    /// 一列里的卡片堆展开时不会在另一列留下空白。
    private var 综合搜索滚动页面: some View {
        let 列数 = 综合搜索列数
        return ScrollView {
            Group {
                if 综合搜索正在载入 {
                    VStack(spacing: 20) {
                        // 第一次启动时搜索要等智能搜索整理完作品资料，说明一下为什么还没有结果
                        if smartSearchModelState.正在首次准备 {
                            智能搜索准备提示()
                        }
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(0..<列数, id: \.self) { _ in
                                VStack(spacing: 12) {
                                    ForEach(0..<5, id: \.self) { _ in
                                        搜索视觉小说加载占位行()
                                            .padding(综合行内边距)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(Color.平台次级分组背景, in: 综合卡片形状(下属: false))
                                    }
                                }
                            }
                        }
                        .accessibilityHidden(true)
                    }
                } else if case let .failed(message) = viewModel.视觉小说状态 {
                    探索加载失败页面(message: message) {
                        submitSearch(immediately: true)
                    }
                    // 在滚动视图里也垂直居中（减去上下各 12 点的内边距）
                    .containerRelativeFrame(.vertical) { 高度, _ in max(高度 - 24, 0) }
                } else {
                    // 第一个结果有把握就是要找的内容时，单独放在最上面的“最佳结果”里（和 Mac、“音乐”App 相同）；
                    // 只在“全部”里显示
                    let 全部条目 = 范围内综合搜索条目
                    let 最佳 = 当前结果范围 == .all && 综合搜索有最佳结果(全部条目) ? 全部条目.first : nil
                    let 条目 = Array((最佳 == nil ? 全部条目 : Array(全部条目.dropFirst())).enumerated())
                    VStack(alignment: .leading, spacing: 12) {
                        if let 最佳 {
                            Text("最佳结果")
                                .font(.title3.weight(.semibold))
                                .padding(.horizontal, 4)
                            综合搜索条目视图(最佳)
                                // 两列时只占一列的宽度，和下面的卡片一样宽
                                .frame(maxWidth: 列数 == 1 ? .infinity : max((综合搜索区域尺寸.width - 32 - 16) / 2, 0), alignment: .leading)
                                .zIndex(Double(条目.count + 1))
                            if !条目.isEmpty {
                                Text("其他")
                                    .font(.title3.weight(.semibold))
                                    .padding(.horizontal, 4)
                                    .padding(.top, 8)
                            }
                        }
                        if 列数 == 2 {
                            // iPhone Duo 横向半折叠时两列分到折叠线两侧，没有折叠时与平分两列相同
                            沉浸详情等高双栏布局(
                                spacing: 16,
                                divisionFrame: 综合搜索折叠区域
                            ) {
                                ForEach(0..<列数, id: \.self) { 列 in
                                    综合搜索结果列(列, 列数: 列数, 条目: 条目)
                                }
                            }
                            .沉浸详情折叠区域(读取到: $综合搜索折叠区域)
                        } else {
                            HStack(alignment: .top, spacing: 16) {
                                ForEach(0..<列数, id: \.self) { 列 in
                                    综合搜索结果列(列, 列数: 列数, 条目: 条目)
                                }
                            }
                        }
                        if 综合搜索正在加载下一页 {
                            ProgressView()
                                .padding()
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .frame(maxWidth: 列数 == 1 ? 720 : 1480)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { 综合搜索区域尺寸 = $0 }
        .scrollDismissesKeyboard(.immediately)
        .平台柔和滚动边缘(for: .top)
        // 换了范围回到顶部。不能用 .id 重建滚动视图：顶部的范围栏也会跟着重建，液态玻璃的动画被切断
        .scrollPosition($综合搜索滚动位置)
        .onChange(of: 当前结果范围) { _, _ in
            综合搜索滚动位置.scrollTo(edge: .top)
        }
        .平台安全区域栏(edge: .top, spacing: 0) {
            if 显示结果范围 {
                搜索结束时隐藏(查询: searchText) {
                    搜索结果范围栏(范围: 可选结果范围, 选择: $结果范围选择)
                }
            }
        }
    }

    // MARK: 结果范围

    /// 和 Mac 相同：全部、视觉小说、角色（随视觉小说开关），再加设置里打开的动画、漫画、轻小说
    private var 可选结果范围: [搜索结果范围] {
        var 范围: [搜索结果范围] = [.all]
        let types = 已启用类型
        if types.contains(.visualNovel) { 范围 += [.visualNovel, .character] }
        范围 += [作品类型.anime, .manga, .lightNovel].filter(types.contains).map { .work($0) }
        return 范围
    }

    /// 只有一类可选时（“全部”和它一样）不显示；用筛选只看一种对象时也不显示
    private var 显示结果范围: Bool {
        使用综合搜索 && 筛选对象 == nil && 固定浏览类别 == nil && 固定标签浏览 == nil && 可选结果范围.count > 2
    }

    private var 当前结果范围: 搜索结果范围 {
        显示结果范围 && 可选结果范围.contains(结果范围选择) ? 结果范围选择 : .all
    }

    /// 当前范围里的条目：都来自同一份综合结果，顺序不变
    private var 范围内综合搜索条目: [综合搜索条目] {
        let 全部 = 综合搜索条目列表
        switch 当前结果范围 {
        case .all:
            return 全部
        case .visualNovel:
            return 全部.filter {
                if case .作品 = $0 { return true }
                return false
            }
        case .character:
            // 挂在所属作品下的角色也单独列出
            var 已有: Set<String> = []
            var 角色们: [综合搜索条目] = []
            for item in 全部 {
                let 这些: [角色搜索结果]
                switch item {
                case let .角色(角色): 这些 = [角色]
                case let .作品(组): 这些 = 组.角色
                default: 这些 = []
                }
                for 角色 in 这些 where 已有.insert(角色.id).inserted {
                    角色们.append(.角色(角色))
                }
            }
            return 角色们
        case let .work(type):
            return 全部.filter {
                if case let .动画漫画(组) = $0 { return 组.作品.类型 == type }
                return false
            }
        }
    }

    private func 综合搜索结果列(
        _ 列: Int,
        列数: Int,
        条目: [(offset: Int, element: 综合搜索条目)]
    ) -> some View {
        LazyVStack(spacing: 12) {
            ForEach(条目.filter { $0.offset % 列数 == 列 }, id: \.element.id) { 序号, item in
                综合搜索条目视图(item)
                    // 前面的结果盖在后面的上面：卡片收回时下面的结果往上移，不会挡住正在收回的卡片
                    .zIndex(Double(条目.count - 序号))
                    // 卡片收回时原本在屏幕外的结果被懒加载出来，不要淡入，直接垫在正在收回的卡片下面
                    .transition(.identity)
                    .onAppear {
                        if 序号 >= 条目.count - 平台列表分页.预取余量 * 列数 {
                            加载更多()
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func 综合搜索条目视图(_ item: 综合搜索条目) -> some View {
        switch item {
        case let .作品(组):
            作品组卡片堆(组)
        case let .角色(角色):
            综合搜索卡片(action: { openCharacter(角色) }) {
                characterRow(角色)
            }
            .contextMenu {
                shareContextMenu(for: .character, id: 角色.id)
            }
        case let .制作人员(人员):
            综合搜索卡片(action: { resultDestination = .制作人员(人员) }) {
                searchStaffRow(人员)
            }
            .contextMenu {
                shareContextMenu(for: .staff, id: 人员.id)
            }
        case let .会社(会社):
            综合搜索卡片(action: { resultDestination = .会社(会社) }) {
                searchProducerRow(会社)
            }
            .contextMenu {
                shareContextMenu(for: .producer, id: 会社.id)
            }
        case let .动画漫画(组):
            if 组.同系列.isEmpty {
                综合搜索卡片(action: { 打开动画漫画(组.作品) }) {
                    动画漫画Row(组.作品)
                }
            } else {
                动画漫画组卡片堆(组)
            }
        }
    }

    // MARK: 作品组卡片堆

    /// 名字和搜索词对得上的条目：VNDB 按关键词搜到的，或智能搜索判断名字匹配的。
    /// 只因为是角色的所属作品而补进来的作品不算。
    private var 与搜索词相关的编号: Set<String> {
        var 编号 = Set(viewModel.视觉小说结果.map(\.id))
        编号.formUnion(viewModel.角色结果.map(\.id))
        for 命中 in smartSearch.结果集.命中 where 命中.名称匹配 {
            编号.insert(命中.编号)
        }
        return 编号
    }

    /// 要突出显示的下属条目：和搜索词相关，并且比上面的作品更像用户要找的——
    /// 作品本身和搜索词无关（只是角色的所属作品），或者这个条目在智能搜索里排在作品前面。
    /// 搜“steins”时系列作品虽然也相关，但作品本身排第一，不突出它们。
    private func 作品组突出编号(_ 组: 综合作品组, 相关: Set<String>, 名次: [String: Int]) -> Set<String> {
        let 下属 = 组.角色.map(\.id) + 组.同系列.map(\.id)
        let 作品相关 = 相关.contains(组.作品.id)
        let 作品名次 = 名次[组.作品.id] ?? .max
        return Set(下属.filter { 编号 in
            相关.contains(编号) && (!作品相关 || (名次[编号] ?? .max) < 作品名次)
        })
    }

    private var 智能搜索名次: [String: Int] {
        var 名次: [String: Int] = [:]
        for (序号, 命中) in smartSearch.结果集.命中.enumerated() where 名次[命中.编号] == nil {
            名次[命中.编号] = 序号
        }
        return 名次
    }

    /// 平铺开的下属卡片张数：有要突出显示的下属条目时默认全部平铺，否则叠成一摞；用户点按后以用户的选择为准。
    private func 作品组平铺数量(_ 组: 综合作品组, 下属数量: Int, 突出: Set<String>) -> Int {
        min(作品组平铺选择[组.id] ?? (突出.isEmpty ? 0 : 下属数量), 下属数量)
    }

    /// 一张接一张地弹出或收回：展开时从第一张往后，收起时从最后一张往前，每张错开一点时间。
    private func 切换作品组(_ 组: some Identifiable<String>, 当前: Int, 总数: Int) {
        let 目标 = 当前 > 0 ? 0 : 总数
        let 代次 = (作品组动画代次[组.id] ?? 0) + 1
        作品组动画代次[组.id] = 代次
        let 步骤 = 目标 > 当前 ? Array((当前 + 1)...目标) : Array((目标..<当前).reversed())
        Task { @MainActor in
            for (序号, 数量) in 步骤.enumerated() {
                if 序号 > 0 {
                    try? await Task.sleep(for: .milliseconds(目标 > 当前 ? 55 : 40))
                }
                guard 作品组动画代次[组.id] == 代次 else { return }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                    作品组平铺选择[组.id] = 数量
                }
            }
        }
    }

    private enum 作品组下属: Identifiable {
        case 角色(角色搜索结果)
        case 作品(视觉小说搜索结果)
        case 动画漫画(作品搜索结果)

        var id: String {
            switch self {
            case let .角色(item): return item.id
            case let .作品(item): return item.id
            case let .动画漫画(item): return item.id
            }
        }
    }

    /// 作品组下面的一类内容：所有角色合在一张卡片里，所有系列作品合在一张卡片里。
    private struct 作品组分类: Identifiable {
        let id: String
        let 条目: [作品组下属]
    }

    private func 作品组分类列表(_ 组: 综合作品组) -> [作品组分类] {
        var 分类: [作品组分类] = []
        if !组.角色.isEmpty {
            分类.append(.init(
                id: "characters",
                条目: 组.角色.map(作品组下属.角色)
            ))
        }
        if !组.同系列.isEmpty {
            分类.append(.init(
                id: "series",
                条目: 组.同系列.map(作品组下属.作品)
            ))
        }
        return 分类
    }

    /// 一部作品和挂在它下面的角色、系列作品。收起时“角色”“系列”两张卡片真的叠在作品卡片后面，只露出边缘；
    /// 点按作品卡片下面的胶囊，两张卡片一张张弹出来平铺，整组用一个灰色大框框起来；再点按一张张收回去。
    private func 作品组卡片堆(_ 组: 综合作品组) -> some View {
        let 突出编号 = 作品组突出编号(组, 相关: 与搜索词相关的编号, 名次: 智能搜索名次)
        let 分类 = 作品组分类列表(组)
        let 平铺数量 = 作品组平铺数量(组, 下属数量: 分类.count, 突出: 突出编号)
        let 已展开 = 平铺数量 > 0
        let 切换 = { 切换作品组(组, 当前: 平铺数量, 总数: 分类.count) }
        let 框内边距 = 作品组框内边距

        return 卡片堆叠布局(平铺数量: 平铺数量, 露出: 9, 内缩: 0, 胶囊间距: 22, 外框边距: 框内边距) {
            综合搜索卡片(action: { resultDestination = .作品(组.作品) }) {
                visualNovelRow(组.作品)
                    // 更大字体时卡片内容更高，下面的胶囊会压住最后一行，留出胶囊的位置
                    .padding(.bottom, !分类.isEmpty && dynamicTypeSize.isAccessibilitySize ? 22 : 0)
                    // 展开时外面多一圈灰框，卡片窄了两侧的框内边距；收起时先把这段宽度留在文字右侧，
                    // 展开动画里文字区域的宽度始终不变，长标题不会在动画中重新换行
                    .padding(.trailing, !分类.isEmpty && !已展开 ? 框内边距 * 2 : 0)
            }
            .contextMenu {
                visualNovelContextMenu(for: 组.作品)
            }
            .overlay(alignment: .bottom) {
                if !分类.isEmpty {
                    作品组摘要胶囊(组, 已展开: 已展开, 切换: 切换)
                        .offset(y: 11)
                }
            }
            // 叠起来时作品卡片投下一点阴影，和后面的卡片边缘分开
            .shadow(color: .black.opacity(!分类.isEmpty && !已展开 ? 0.1 : 0), radius: 3, y: 1)
            .zIndex(Double(分类.count + 1))

            ForEach(Array(分类.enumerated()), id: \.element.id) { 序号, 类 in
                作品组分类卡片(
                    类,
                    已展开: 序号 < 平铺数量,
                    深度: 序号 - 平铺数量 + 1,
                    外框已显示: 已展开,
                    展开: 切换
                )
                .zIndex(Double(分类.count - 序号))
            }
        }
        .padding(已展开 ? 框内边距 : 0)
        .background {
            if 已展开 {
                RoundedRectangle(
                    cornerRadius: 综合卡片形状(下属: false).cornerSize.width + 框内边距,
                    style: .continuous
                )
                .fill(Color(uiColor: .systemGray5))
                .transition(.opacity)
            }
        }
    }

    private func 作品组摘要胶囊(_ 组: 综合作品组, 已展开: Bool, 切换: @escaping () -> Void) -> some View {
        Button(action: 切换) {
            HStack(spacing: 4) {
                Image(systemName: "square.stack")
                Text(verbatim: 作品组摘要(组))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(已展开 ? 180 : 0))
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(uiColor: 已展开 ? .systemGray5 : .systemGroupedBackground), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(已展开 ? "已展开" : "已收起"))
    }

    private func 作品组摘要(_ 组: 综合作品组) -> String {
        var 部分: [String] = []
        if !组.角色.isEmpty {
            部分.append(String(localized: "角色\(组.角色.count)"))
        }
        if !组.同系列.isEmpty {
            部分.append(String(localized: "系列\(组.同系列.count)"))
        }
        return 部分.joined(separator: " · ")
    }

    /// “角色”或“系列”卡片：一行行条目，类别和数量只写在作品卡片下面的胶囊上。收起时只是作品卡片后面的一层卡片边缘（内容透明，点按展开整组）。
    private func 作品组分类卡片(
        _ 类: 作品组分类,
        已展开: Bool,
        深度: Int,
        外框已显示: Bool,
        展开: @escaping () -> Void
    ) -> some View {
        let 形状 = RoundedRectangle(cornerRadius: 作品组行圆角 + 4, style: .continuous)
        // 叠着的卡片按展开后的宽度排版（见 卡片堆叠布局），只把看得见的卡片背景两侧收窄。
        // 内容宽度在展开前后不变，长标题不会在展开过程中重新截断、跳到别的位置。
        // 外框还没出现时布局已经内缩了外框内边距，这里少收那一段
        let 收窄 = 已展开 ? 0 : max(0, 卡片堆叠布局.叠放收窄 * CGFloat(min(深度, 2)) - (外框已显示 ? 0 : 作品组框内边距))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(类.条目.enumerated()), id: \.element.id) { 序号, 条目 in
                if 序号 > 0 {
                    Divider()
                        .padding(.leading, 12 + 作品组下属封面宽度 + 10)
                }
                作品组下属行(条目)
            }
        }
        .padding(4)
        // 内容始终按完整高度排版：叠着时只是被裁成作品卡片的高度。否则叠着时各行被挤在一起（长标题的最后一个字会落到下一行），
        // 展开时各行再从挤压的位置各自移开，看起来像标题突然出现、没有跟着卡片一起移动
        .fixedSize(horizontal: false, vertical: true)
        .opacity(已展开 ? 1 : 0)
        .allowsHitTesting(已展开)
        // 叠着时高度跟随布局给的作品卡片高度，展开时恢复内容高度
        .frame(maxWidth: .infinity, minHeight: 已展开 ? nil : 0, maxHeight: 已展开 ? nil : .infinity, alignment: .topLeading)
        .background {
            ZStack {
                形状.fill(Color.平台次级分组背景)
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

    /// 分类卡片里的一行。
    private func 作品组下属行(_ 条目: 作品组下属) -> some View {
        let 行形状 = RoundedRectangle(cornerRadius: 作品组行圆角, style: .continuous)
        let 行 = Button {
            switch 条目 {
            case let .角色(角色): openCharacter(角色)
            case let .作品(作品): resultDestination = .作品(作品)
            case let .动画漫画(作品): 打开动画漫画(作品)
            }
        } label: {
            HStack(spacing: 8) {
                作品组下属内容(条目)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
            .padding(.trailing, 4)
            .contentShape(行形状)
        }
        .buttonStyle(综合搜索卡片按钮样式(形状: 行形状))
        .contentShape(.contextMenuPreview, 行形状)

        return Group {
            switch 条目 {
            case let .角色(角色):
                行.contextMenu { shareContextMenu(for: .character, id: 角色.id) }
            case let .作品(作品):
                行.contextMenu { visualNovelContextMenu(for: 作品) }
            case .动画漫画:
                行
            }
        }
    }

    @ViewBuilder
    private func 作品组下属内容(_ 条目: 作品组下属) -> some View {
        switch 条目 {
        case let .动画漫画(作品):
            动画漫画下属内容(作品)
        case let .角色(角色):
            HStack(spacing: 10) {
                作品组下属封面(编号: "character-\(角色.id)", 图片: 角色.image?.url, sexual: 角色.image?.sexual, violence: 角色.image?.violence)
                // 和角色结果行相同的字体规则，只是层级小一号
                多语言列表文本(
                    文本: 人物名称工具.显示名称(
                        name: 角色.name,
                        original: 角色.original,
                        偏好: staffNameLang
                    ),
                    isJapanese: staffNameLang == .original,
                    层级: .下属标题,
                    语言来源已知: false,
                    空格视为日语: true
                )
                .lineLimit(1)
            }
        case let .作品(作品):
            HStack(spacing: 10) {
                作品组下属封面(编号: "vn-\(作品.id)", 图片: 作品.image?.thumbnail ?? 作品.image?.url, sexual: 作品.image?.sexual, violence: 作品.image?.violence)
                VStack(alignment: .leading, spacing: 3) {
                    多语言列表文本(visualNovelDisplayTitle(for: 作品), 层级: .下属标题)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                    元数据流式布局(间距: 8) {
                        if let released = 作品.released {
                            metadata(icon: "calendar", text: released)
                        }
                        视觉小说统一评分标签(
                            vndbID: 作品.id,
                            vndbRating: 作品.rating,
                            vndbVoteCount: 作品.votecount
                        )
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 系列卡片里的一部动画：封面、标题、类型与年份，字体规则同结果行。
    private func 动画漫画下属内容(_ 作品: 作品搜索结果) -> some View {
        HStack(spacing: 10) {
            作品组下属封面(编号: "work-\(作品.id)", 图片: 作品.封面, sexual: 作品.成人内容 ? 2 : nil, violence: nil)
            VStack(alignment: .leading, spacing: 3) {
                多语言列表文本(
                    标题工具.获取主标题(
                        titles: 作品.多语言标题,
                        defaultTitle: 作品.标题,
                        偏好: preferredTitleLang,
                        回退: fallbackTitleLang,
                        允许非官方: allowUnofficialTitles
                    ),
                    层级: .下属标题
                )
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                元数据流式布局(间距: 8) {
                    // 动画各季的格式（TV、剧场版）有区别；漫画、轻小说显示类型，和主卡片一致
                    // （Bangumi 一卷一个条目的书，格式是平台原文“小说”“漫画”，不随界面语言）
                    if 作品.类型 != .anime {
                        metadata(icon: 作品.类型.symbolName, text: 作品.类型.localizedTitle)
                    } else if let 格式 = 作品.格式 {
                        metadata(icon: 作品.类型.symbolName, text: 格式)
                    }
                    if let 年份 = 作品.年份 {
                        metadata(icon: "calendar", text: String(年份))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    /// 一部动画和同系列的其他各季，叠法、展开方式与视觉小说的作品组相同。
    private func 动画漫画组卡片堆(_ 组: 动画漫画组) -> some View {
        let 分类 = [作品组分类(id: "series", 条目: 组.同系列.map(作品组下属.动画漫画))]
        let 平铺数量 = min(作品组平铺选择[组.id] ?? 0, 分类.count)
        let 已展开 = 平铺数量 > 0
        let 切换 = { 切换作品组(组, 当前: 平铺数量, 总数: 分类.count) }
        let 框内边距 = 作品组框内边距

        return 卡片堆叠布局(平铺数量: 平铺数量, 露出: 9, 内缩: 0, 胶囊间距: 22, 外框边距: 框内边距) {
            综合搜索卡片(action: { 打开动画漫画(组.作品) }) {
                动画漫画Row(组.作品)
                    .padding(.bottom, dynamicTypeSize.isAccessibilitySize ? 22 : 0)
                    // 同视觉小说的作品组：展开时文字区域宽度不变，长标题不会重新换行
                    .padding(.trailing, 已展开 ? 0 : 框内边距 * 2)
            }
            .overlay(alignment: .bottom) {
                系列摘要胶囊(数量: 组.同系列.count, 已展开: 已展开, 切换: 切换)
                    .offset(y: 11)
            }
            .shadow(color: .black.opacity(已展开 ? 0 : 0.1), radius: 3, y: 1)
            .zIndex(2)

            ForEach(Array(分类.enumerated()), id: \.element.id) { 序号, 类 in
                作品组分类卡片(类, 已展开: 序号 < 平铺数量, 深度: 序号 - 平铺数量 + 1, 外框已显示: 已展开, 展开: 切换)
                    .zIndex(Double(分类.count - 序号))
            }
        }
        .padding(已展开 ? 框内边距 : 0)
        .background {
            if 已展开 {
                RoundedRectangle(
                    cornerRadius: 综合卡片形状(下属: false).cornerSize.width + 框内边距,
                    style: .continuous
                )
                .fill(Color(uiColor: .systemGray5))
                .transition(.opacity)
            }
        }
    }

    private func 系列摘要胶囊(数量: Int, 已展开: Bool, 切换: @escaping () -> Void) -> some View {
        Button(action: 切换) {
            HStack(spacing: 4) {
                Image(systemName: "square.stack")
                Text(verbatim: String(localized: "系列\(数量)"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(已展开 ? 180 : 0))
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(uiColor: 已展开 ? .systemGray5 : .systemGroupedBackground), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(已展开 ? "已展开" : "已收起"))
    }

    private func 作品组下属封面(编号: String, 图片: String?, sexual: Double?, violence: Double?) -> some View {
        resultImage(
            id: 编号,
            url: 图片,
            sexual: sexual,
            violence: violence,
            width: 作品组下属封面宽度,
            height: 作品组下属封面宽度 * 列表封面布局.高度 / 列表封面布局.宽度
        )
    }

    /// 分类卡片里每一行的圆角：小封面圆角 + 封面到行边缘的距离，同心；分类卡片再大 4。
    /// 作品组展开时外面灰框的内边距。
    private let 作品组框内边距: CGFloat = 8

    private var 作品组行圆角: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass) * 作品组下属封面宽度 / 列表封面布局.宽度 + 8
    }

    private var 作品组下属封面宽度: CGFloat { 44 }

    private func 综合卡片形状(下属: Bool) -> RoundedRectangle {
        let 内边距 = 下属 ? 8 : 综合行内边距
        let 封面圆角 = 列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
            * (下属 ? 作品组下属封面宽度 / 列表封面布局.宽度 : 1)
        return RoundedRectangle(cornerRadius: 封面圆角 + 内边距, style: .continuous)
    }

    /// 搜索结果的一张卡片：卡片圆角 = 封面圆角 + 封面到卡片边缘的距离，两者同心。
    private func 综合搜索卡片<Label: View>(
        下属: Bool = false,
        内容可见: Bool = true,
        叠层深度: Int = 0,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        let 形状 = 综合卡片形状(下属: 下属)
        return Button(action: action) {
            HStack(spacing: 8) {
                label()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(下属 ? 8 : 综合行内边距)
            .padding(.trailing, 6)
            .opacity(内容可见 ? 1 : 0)
            .background {
                形状.fill(Color.平台次级分组背景)
                // 叠在后面的卡片越靠后越暗
                形状.fill(Color.primary.opacity(叠层深度 == 0 ? 0 : 0.05 * Double(叠层深度)))
            }
            .contentShape(形状)
        }
        .buttonStyle(综合搜索卡片按钮样式(形状: 形状))
        .contentShape(.contextMenuPreview, 形状)
    }

    /// 封面到卡片边缘的距离：卡片圆角减去封面圆角，封面和卡片的圆角成为同心圆。
    /// 封面圆角与资料库一致（iOS 26 起 16pt，单元格约 26pt）。
    private var 综合行内边距: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass) * 10 / 16
    }

    private func openCharacter(_ item: 角色搜索结果) {
        resultDestination = .角色(item)
    }

    @ViewBuilder
    private func resultDestinationView(_ target: 综合搜索导航目标) -> some View {
        switch target {
        case let .作品(work):
            视觉小说详情(
                vnID: work.id,
                auth: auth,
                initialTitle: work.title,
                initialTitles: work.titles,
                initialImageURL: work.image?.url,
                initialImageSexual: work.image?.sexual,
                initialImageViolence: work.image?.violence,
                initialImageDimensions: work.image?.dims
            )
        case let .角色(character):
            角色详情(
                characterID: character.id,
                auth: auth,
                initialName: character.name,
                initialOriginal: character.original,
                initialAliases: character.aliases,
                initialImage: character.image
            )
        case let .制作人员(staff):
            制作人员详情(item: staff)
        case let .会社(producer):
            会社详情(item: producer)
        case let .动画漫画(work):
            作品详情(目标: work.详情目标)
        case let .发行版本(release):
            发行版本详情(item: release, auth: auth)
        }
    }

    private func shouldBlurImage(
        sexual: Double?,
        violence: Double?
    ) -> Bool {
        内容安全限制判定.图片需要限制(
            sexual: sexual,
            violence: violence,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            violenceThreshold: violenceThreshold,
            mode: filterMode
        )
    }

    private func submitSearch(immediately: Bool = false) {
        // 搜索首页的各个分区自己载入，这里不载入浏览列表
        if 显示首页 {
            updateSmartSearch()
            return
        }
        if !使用综合搜索, let type = 当前浏览作品类型 {
            if 当前作品范围 == .作品 {
                workBrowseModel.加载首页(type)
            } else {
                personBrowseModel.加载首页(.init(type: type, scope: 当前作品范围))
            }
            updateSmartSearch()
            return
        }
        if 使用综合搜索 && !visualNovelEnabled {
            // 视觉小说关闭时不向 VNDB 搜索（角色、会社、制作人员也来自 VNDB）
            updateSmartSearch()
            return
        }
        if 使用综合搜索 {
            // 有搜索词：所有分类一起在设备上搜索（名称库），结果合并显示（筛选作品时只显示作品）；不向各平台搜索
            viewModel.清空关键词搜索()
            staffSearchViewModel.清空()
            producerSearchViewModel.清空()
        } else {
            // 没有搜索词，或筛选的是作品以外的对象：只载入这一种对象
            let 关键词 = hasSearchText ? searchText : ""
            switch 浏览范围 {
            case .visualNovel:
                viewModel.更新搜索(
                    关键词: 关键词, 范围: .visualNovel, 筛选: 浏览作品筛选,
                    排序: selectedSort.sort, 降序: selectedSort.isDescending,
                    允许空搜索: true, 立即: immediately
                )
            case .character:
                viewModel.更新搜索(
                    关键词: 关键词, 范围: .character, 筛选: 浏览作品筛选,
                    扩展筛选: characterFilters,
                    扩展排序: characterSort.sort, 扩展降序: characterSort.isDescending,
                    允许空搜索: true, 立即: immediately
                )
            case .release:
                releaseSearchViewModel.更新搜索(
                    关键词: 关键词, 范围: .release, 筛选: filters.发行版本规则,
                    排序: releaseSort.sort, 降序: releaseSort.isDescending, 立即: immediately
                )
            case .staff:
                staffSearchViewModel.更新搜索(
                    关键词: 关键词, 范围: .staff, 筛选: staffFilters,
                    排序: staffSort.sort, 降序: staffSort.isDescending, 立即: immediately
                )
            case .producer:
                producerSearchViewModel.更新搜索(
                    关键词: 关键词, 范围: .producer, 筛选: producerFilters,
                    排序: producerSort.sort, 降序: producerSort.isDescending, 立即: immediately
                )
            }
        }
        updateSmartSearch()
    }

    private func syncExternalSearchTextIfNeeded() {
        // 只同步上屏的文字：外部的绑定会传回 `.searchable`，写入还没上屏的文字会打断输入法
        guard let externalSearchText,
              externalSearchText.wrappedValue != searchInput.text else {
            return
        }
        externalSearchText.wrappedValue = searchInput.text
    }

    private var 排序筛选位置: ToolbarItemPlacement {
        usesExplicitSearchToolbarItem ? .topBarLeading : .平台主操作
    }

    /// 角色、制作人员与动画公司（AniList）的列表没有排序与筛选；搜索首页没有列表
    /// 搜索结果（有搜索词）没有排序和筛选：按相关程度排列就够了（2026-11-16 用户决定删掉）。
    /// 类别页、标签浏览等列表照旧
    private var 显示排序按钮: Bool {
        if 显示首页 || hasSearchText { return false }
        if 当前浏览作品类型 != nil, !使用综合搜索 { return 当前作品范围 == .作品 }
        guard visualNovelEnabled else { return false }
        return 使用综合搜索 || 浏览范围 == .visualNovel || extendedSortBinding(for: 浏览范围) != nil
    }

    private var 显示筛选按钮: Bool {
        if let 类别 = 固定浏览类别, 类别.跨类型, !hasSearchText { return true }
        if 显示首页 || hasSearchText { return false }
        if 当前浏览作品类型 != nil, !使用综合搜索 { return 当前作品范围 == .作品 }
        return visualNovelEnabled && (使用综合搜索 || 当前浏览作品类型 == nil)
    }

    @ViewBuilder
    private var 排序按钮: some View {
        if !显示排序按钮 {
            EmptyView()
        } else if let type = 当前浏览作品类型, !使用综合搜索 {
            // 动画、漫画与轻小说：AniList 的排序，每种作品各自记住
            作品浏览排序菜单(selection: workBrowseModel.排序(type)) { value in
                workBrowseModel.设置排序(value, for: type)
            }
            .accessibilityIdentifier("search.sort")
        } else if 使用综合搜索 || 浏览范围 == .visualNovel {
            搜索排序菜单(selection: $selectedSort, hasSearchText: hasSearchText)
                .accessibilityIdentifier("search.sort")
        } else if let sortBinding = extendedSortBinding(for: 浏览范围) {
            搜索扩展排序菜单(selection: sortBinding, scope: 浏览范围, hasSearchText: hasSearchText)
                .accessibilityIdentifier("search.sort")
        }
    }

    @ViewBuilder
    private var 筛选按钮: some View {
        if !显示筛选按钮 {
            EmptyView()
        } else if let 类别 = 固定浏览类别, 类别.跨类型, !hasSearchText {
            类别筛选菜单(类别)
        } else if let type = 当前浏览作品类型, !使用综合搜索 {
            Button {
                workFilterType = type
            } label: {
                Label(
                    "筛选",
                    systemImage: workBrowseModel.筛选(type).isEmpty
                        ? "line.3.horizontal.decrease"
                        : "line.3.horizontal.decrease.circle.fill"
                )
            }
            .accessibilityIdentifier("search.filter")
            .matchedTransitionSource(id: "SearchFilterSheet", in: namespace)
        } else {
            // 视觉小说的筛选条件都是 VNDB 的（作品、角色、会社等）
            Button {
                presentFilters()
            } label: {
                Label(
                    "筛选",
                    systemImage: 当前筛选为空
                        ? "line.3.horizontal.decrease"
                        : "line.3.horizontal.decrease.circle.fill"
                )
            }
            .accessibilityIdentifier("search.filter")
            .matchedTransitionSource(id: "SearchFilterSheet", in: namespace)
        }
    }

    /// 跨类型的类别（角色、制作人员、会社）的筛选菜单：先选作品类型；视觉小说还可以打开 VNDB 的筛选条件，角色还可以按特征浏览。
    private func 类别筛选菜单(_ 类别: 搜索浏览类别) -> some View {
        let 可选 = 可选大类
        let 已筛选 = 当前大类 == .visualNovel && !当前筛选为空
        return Menu {
            if 可选.count > 1 {
                Section("作品类型") {
                    Picker("作品类型", selection: Binding(
                        get: { 当前大类 },
                        set: { type in browseWorkType = type == .visualNovel ? nil : type }
                    )) {
                        ForEach(可选, id: \.self) { type in
                            Label(type.localizedTitle, systemImage: type.symbolName).tag(type)
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
            if 当前大类 == .visualNovel {
                Section {
                    if 类别 == .character {
                        Button {
                            显示特征列表 = true
                        } label: {
                            Label("按特征浏览", systemImage: 搜索浏览类别.trait.symbolName)
                        }
                    }
                    Button {
                        presentFilters()
                    } label: {
                        Label("更多筛选条件…", systemImage: "slider.horizontal.3")
                    }
                }
            }
        } label: {
            Label(
                "筛选",
                systemImage: 已筛选 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
            )
        }
        .accessibilityIdentifier("search.filter")
        .matchedTransitionSource(id: "SearchFilterSheet", in: namespace)
    }

    private func presentFilters() {
        draftFilters = filters
        draftCharacterFilters = characterFilters
        draftStaffFilters = staffFilters
        draftProducerFilters = producerFilters
        showsFilters = true
    }
}

/// 搜索页标题的菜单：视觉小说下面的作品、角色、发行版本、制作人员、会社。
private struct iPad搜索工具栏项配置: ViewModifier {
    let usesExplicitSearchItem: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if usesExplicitSearchItem, #available(iOS 26.0, *) {
            content.toolbar(removing: .search)
        } else {
            content
        }
    }
}

private struct 搜索提交处理器: ViewModifier {
    @Environment(\.dismissSearch) private var dismissSearch

    let submit: () -> Void

    func body(content: Content) -> some View {
        content.onSubmit(of: .search) {
            submit()
            dismissSearch()
        }
    }
}

private struct 搜索排序菜单: View {
    @Binding var selection: 视觉小说搜索排序选择
    let hasSearchText: Bool

    var body: some View {
        Menu {
            Picker("排序方式", selection: sortBinding) {
                ForEach(视觉小说搜索排序.available(hasSearchText: hasSearchText)) { sort in
                    Label {
                        Text(verbatim: sort.localizedTitle)
                    } icon: {
                        Image(systemName: sort.symbolName)
                    }
                    .tag(sort)
                }
            }
            .pickerStyle(.inline)

            Divider()

            Picker("排序方向", selection: $selection.isDescending) {
                Label("升序", systemImage: "arrow.up")
                    .tag(false)
                Label("降序", systemImage: "arrow.down")
                    .tag(true)
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("排序")
        .accessibilityValue(
            Text(
                verbatim: "\(selection.sort.localizedTitle)，\(directionTitle)"
            )
        )
    }

    private var directionTitle: String {
        selection.isDescending
            ? String(localized: "降序")
            : String(localized: "升序")
    }

    private var sortBinding: Binding<视觉小说搜索排序> {
        Binding(
            get: { selection.sort },
            set: { selection = .init(sort: $0) }
        )
    }
}

private struct 搜索扩展排序菜单: View {
    @Binding var selection: 搜索扩展排序选择
    let scope: 搜索范围
    let hasSearchText: Bool

    var body: some View {
        Menu {
            Picker("排序方式", selection: sortBinding) {
                ForEach(
                    搜索扩展排序.available(
                        for: scope,
                        hasSearchText: hasSearchText
                    )
                ) { sort in
                    Label {
                        Text(verbatim: sort.localizedTitle)
                    } icon: {
                        Image(systemName: sort.symbolName)
                    }
                    .tag(sort)
                }
            }
            .pickerStyle(.inline)

            Divider()

            Picker("排序方向", selection: $selection.isDescending) {
                Label("升序", systemImage: "arrow.up").tag(false)
                Label("降序", systemImage: "arrow.down").tag(true)
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("排序")
        .accessibilityValue(
            Text(verbatim: "\(selection.sort.localizedTitle)，\(directionTitle)")
        )
    }

    private var sortBinding: Binding<搜索扩展排序> {
        Binding(
            get: { selection.sort },
            set: { selection = .init(sort: $0) }
        )
    }

    private var directionTitle: String {
        selection.isDescending
            ? String(localized: "降序")
            : String(localized: "升序")
    }
}

struct 评分范围滑块: View {
    private enum Thumb {
        case minimum
        case maximum
    }

    @Binding var value: ClosedRange<Int>
    @State private var activeThumb: Thumb?

    private let bounds = 10...100
    private let thumbHitSize: CGFloat = 44
    private let thumbSize: CGFloat = 24

    var body: some View {
        GeometryReader { geometry in
            let trackWidth = max(geometry.size.width - thumbHitSize, 1)
            let minimumX = xPosition(for: value.lowerBound, trackWidth: trackWidth)
            let maximumX = xPosition(for: value.upperBound, trackWidth: trackWidth)

            ZStack {
                Capsule()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: trackWidth, height: 4)

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(maximumX - minimumX, 4), height: 4)
                    .position(
                        x: (minimumX + maximumX) / 2,
                        y: thumbHitSize / 2
                    )

                thumb(
                    label: String(localized: "最低评分"),
                    rating: value.lowerBound
                )
                .position(x: minimumX, y: thumbHitSize / 2)

                thumb(
                    label: String(localized: "最高评分"),
                    rating: value.upperBound
                )
                .position(x: maximumX, y: thumbHitSize / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                dragGesture(
                    minimumX: minimumX,
                    maximumX: maximumX,
                    trackWidth: trackWidth
                )
            )
        }
        .frame(height: thumbHitSize)
    }

    private func thumb(label: String, rating: Int) -> some View {
        Circle()
            .fill(Color.clear)
            .frame(width: thumbHitSize, height: thumbHitSize)
            .overlay {
                Circle()
                    .fill(.background)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay {
                        Circle()
                            .stroke(Color.accentColor, lineWidth: 2.5)
                    }
                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
            }
            .contentShape(Circle())
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(
                Text(verbatim: String(format: "%.1f", Double(rating) / 10))
            )
            .accessibilityAdjustableAction { direction in
                adjust(rating: rating, direction: direction, label: label)
            }
            .accessibilityIdentifier(
                label == String(localized: "最低评分")
                    ? "search.filter.rating.minimum"
                    : "search.filter.rating.maximum"
            )
    }

    private func xPosition(for rating: Int, trackWidth: CGFloat) -> CGFloat {
        let progress = CGFloat(rating - bounds.lowerBound)
            / CGFloat(bounds.upperBound - bounds.lowerBound)
        return thumbHitSize / 2 + progress * trackWidth
    }

    private func dragGesture(
        minimumX: CGFloat,
        maximumX: CGFloat,
        trackWidth: CGFloat
    ) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if activeThumb == nil {
                    if value.lowerBound == value.upperBound {
                        if value.lowerBound == bounds.lowerBound {
                            activeThumb = .maximum
                        } else if value.upperBound == bounds.upperBound {
                            activeThumb = .minimum
                        } else {
                            activeThumb = gesture.startLocation.x < minimumX
                                ? .minimum
                                : .maximum
                        }
                    } else {
                        let minimumDistance = abs(
                            gesture.startLocation.x - minimumX
                        )
                        let maximumDistance = abs(
                            gesture.startLocation.x - maximumX
                        )
                        activeThumb = minimumDistance <= maximumDistance
                            ? .minimum
                            : .maximum
                    }
                }

                let progress = min(
                    max(
                        (gesture.location.x - thumbHitSize / 2) / trackWidth,
                        0
                    ),
                    1
                )
                let rating = bounds.lowerBound + Int(
                    (progress * CGFloat(bounds.upperBound - bounds.lowerBound))
                        .rounded()
                )

                switch activeThumb {
                case .minimum:
                    updateMinimum(rating)
                case .maximum:
                    updateMaximum(rating)
                case nil:
                    break
                }
            }
            .onEnded { _ in
                activeThumb = nil
            }
    }

    private func updateMinimum(_ rating: Int) {
        let minimum = min(
            max(rating, bounds.lowerBound),
            value.upperBound
        )
        value = minimum...value.upperBound
    }

    private func updateMaximum(_ rating: Int) {
        let maximum = max(
            min(rating, bounds.upperBound),
            value.lowerBound
        )
        value = value.lowerBound...maximum
    }

    private func adjust(
        rating: Int,
        direction: AccessibilityAdjustmentDirection,
        label: String
    ) {
        let delta: Int
        switch direction {
        case .increment: delta = 1
        case .decrement: delta = -1
        @unknown default: return
        }

        if label == String(localized: "最低评分") {
            updateMinimum(rating + delta)
        } else {
            updateMaximum(rating + delta)
        }
    }
}

private func 搜索占位线(
    width: CGFloat,
    height: CGFloat,
    opacity: Double = 0.1
) -> some View {
    RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        .fill(Color.secondary.opacity(opacity))
        .frame(width: width, height: height)
}

/// 第一次启动、智能搜索还在整理作品资料时（搜索要等它完成）显示在搜索结果的位置。
private struct 智能搜索准备提示: View {
    var body: some View {
        VStack(spacing: 8) {
            ProgressView()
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

private struct 搜索视觉小说加载占位行: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(
                cornerRadius: 列表封面布局.圆角(
                    horizontalSizeClass: horizontalSizeClass
                ),
                style: .continuous
            )
            .fill(Color.secondary.opacity(0.14))
            .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                搜索占位线(width: 184, height: 16, opacity: 0.14)
                搜索占位线(width: 132, height: 12)
                搜索占位线(width: 156, height: 10, opacity: 0.08)
                搜索占位线(width: 104, height: 10, opacity: 0.08)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct 搜索角色加载占位行: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(
                cornerRadius: 列表封面布局.圆角(
                    horizontalSizeClass: horizontalSizeClass
                ),
                style: .continuous
            )
            .fill(Color.secondary.opacity(0.14))
            .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)

            VStack(alignment: .leading, spacing: 5) {
                搜索占位线(width: 176, height: 16, opacity: 0.14)
                搜索占位线(width: 126, height: 14, opacity: 0.1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct 搜索扩展加载占位行: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(
                cornerRadius: 列表封面布局.圆角(
                    horizontalSizeClass: horizontalSizeClass
                ),
                style: .continuous
            )
            .fill(Color.secondary.opacity(0.14))
            .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)

            VStack(alignment: .leading, spacing: 6) {
                搜索占位线(width: 184, height: 16, opacity: 0.14)
                搜索占位线(width: 132, height: 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack {
        搜索()
    }
    .environmentObject(用户登录(previewing: true))
    .environmentObject(Bangumi账户(previewing: true))
    .environmentObject(MyAnimeList账户(previewing: true))
    .environmentObject(家长控制中心.shared)
}

enum 综合搜索导航目标: Hashable, Identifiable {
    case 作品(视觉小说搜索结果)
    case 角色(角色搜索结果)
    case 制作人员(探索制作人员)
    case 会社(探索会社)
    case 发行版本(探索发行版本)
    case 动画漫画(作品搜索结果)

    var id: String {
        switch self {
        case let .动画漫画(item): return item.id
        case let .作品(item): return item.id
        case let .角色(item): return item.id
        case let .制作人员(item): return item.id
        case let .会社(item): return item.id
        case let .发行版本(item): return item.id
        }
    }
}

#if DEBUG
// MARK: - PaperVN 2 预览

// 综合搜索使用设备上的智能搜索模型和VNDB、MyAnimeList、AniList的实时结果，预览需要联网。

private struct 综合搜索预览: View {
    @State var 搜索词: String

    var body: some View {
        NavigationStack {
            搜索(searchText: $搜索词)
        }
    }
}

#Preview("综合搜索") {
    预览状态切换([
        .init("动画各季叠放") { 综合搜索预览(搜索词: "フリーレン") },
        .init("视觉小说系列叠放") { 综合搜索预览(搜索词: "Summer Pockets") },
        .init("拼错也能找到") { 综合搜索预览(搜索词: "芙利莲") },
        .init("漫画与轻小说") { 综合搜索预览(搜索词: "狼と香辛料") },
        .init("无结果") { 综合搜索预览(搜索词: "qzxvjwk") },
    ])
    .预览环境()
}
#endif

extension View {
    /// 跨类型的类别页（角色、制作人员、会社）在标题下面写当前的作品类型；iOS 26 之前没有副标题
    @ViewBuilder
    func 搜索类别副标题(_ text: String?) -> some View {
        if #available(iOS 26.0, *), let text {
            navigationSubtitle(Text(verbatim: text))
        } else {
            self
        }
    }
}

/// 有搜索词时顶部的结果范围（和 Mac 的搜索范围相同）
enum 搜索结果范围: Hashable {
    case all, visualNovel, character, work(作品类型)

    var 标题: String {
        switch self {
        case .all: String(localized: "全部")
        case .visualNovel: 作品类型.visualNovel.localizedTitle
        case .character: String(localized: "角色")
        case let .work(type): type.localizedTitle
        }
    }
}

/// 搜索结果顶部的范围：横向排列的胶囊按钮，放不下时可以横向滚动（和“音乐”App 的搜索结果相同）
private struct 搜索结果范围栏: View {
    let 范围: [搜索结果范围]
    @Binding var 选择: 搜索结果范围
    var 左右边距: CGFloat = 16

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(范围, id: \.self) { item in
                        Button {
                            选择 = item
                        } label: {
                            Text(verbatim: item.标题)
                                .padding(.horizontal, 4)
                        }
                        .modifier(搜索结果范围按钮样式(选中: item == 选择))
                        .accessibilityAddTraits(item == 选择 ? .isSelected : [])
                        .id(item)
                    }
                }
                .padding(.horizontal, 左右边距)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            // 选中被挡住一半的范围时把它整个滚进来
            .onChange(of: 选择) { _, item in
                withAnimation { proxy.scrollTo(item, anchor: .center) }
            }
        }
    }
}

/// 选中与否用同一块液态玻璃，只改色调：换按钮样式（.glass ↔ .glassProminent）会重建按钮，玻璃的动画会被切断
private struct 搜索结果范围按钮样式: ViewModifier {
    let 选中: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.plain)
                .font(.body.weight(.medium))
                .foregroundStyle(选中 ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(.capsule)
                .glassEffect(.regular.tint(选中 ? Color.accentColor : nil).interactive(), in: .capsule)
                .animation(.smooth, value: 选中)
        } else if 选中 {
            content.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        } else {
            content.buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
    }
}

/// 轻点“取消”退出搜索时，系统先结束搜索、展开标题那一排，搜索词稍后才清空。
/// 范围栏要等搜索词清空才消失，中间会和展开的标题短暂重叠，所以搜索一结束就先藏起来。
/// 之后搜索词变了（重新搜索）再显示
private struct 搜索结束时隐藏<Content: View>: View {
    let 查询: String
    @ViewBuilder let content: () -> Content

    @Environment(\.isSearching) private var isSearching
    @State private var 已结束 = false

    var body: some View {
        Group {
            if !已结束 {
                content()
            }
        }
        .onChange(of: isSearching) { 原来, 现在 in
            if 原来, !现在 { 已结束 = true }
        }
        .onChange(of: 查询) { _, _ in
            已结束 = false
        }
    }
}
