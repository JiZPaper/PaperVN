import AuthenticationServices
import SwiftUI

// Mac“设置”窗口的各个标签页。照 Safari 的设置窗口：
// - 左边一列是右对齐、带冒号的标签，右边是勾选框、弹出菜单等控件，说明文字放在控件下面；
// - 每页宽度固定、高度按内容（.fixedSize），切换标签页时窗口高度跟着变，用户不能拖动大小；
// - 开关一律是勾选框（Mac 的 App 设置不用开关）。
// 设置项、设置键和默认值与 iPad 版的“设置”相同。

/// 设置页统一的宽度与样式。
private struct Mac设置页面样式: ViewModifier {
    func body(content: Content) -> some View {
        content
            .Mac设置表单样式()
            .frame(width: Mac设置布局.宽度)
            .fixedSize()
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
    }
}

enum Mac设置布局 {
    /// 10 个标签页要在工具栏里全部放下（日文标签最长），窗口约 860 宽
    static let 宽度: CGFloat = 796
    /// 右栏说明文字的最大宽度
    static let 说明宽度: CGFloat = 380
}

extension View {
    func Mac设置表单样式() -> some View {
        self.formStyle(.columns).toggleStyle(.checkbox)
    }

    func Mac设置页面() -> some View { modifier(Mac设置页面样式()) }
}

/// 左栏标签：照 Safari 加冒号（中文“：”，其他语言“:”）。
func Mac设置标签(_ title: LocalizedStringResource) -> Text {
    Mac设置标签(verbatim: String(localized: title))
}

func Mac设置标签(verbatim name: String) -> Text {
    Text("\(name)：")
}

/// 一行设置：左边是带冒号的标签，右边是控件；有说明时放在控件下面。
struct Mac设置项<Content: View>: View {
    let 标题: LocalizedStringResource
    var 说明: LocalizedStringResource? = nil
    @ViewBuilder let content: Content

    var body: some View {
        LabeledContent {
            VStack(alignment: .leading, spacing: 6) {
                content
                if let 说明 { Mac设置说明(说明) }
            }
        } label: {
            Mac设置标签(标题)
        }
    }
}

/// 控件下面的灰色说明文字。
struct Mac设置说明: View {
    let text: LocalizedStringResource
    init(_ text: LocalizedStringResource) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: Mac设置布局.说明宽度, alignment: .leading)
    }
}

/// 下载进度：进度条和百分比。
private struct Mac下载进度: View {
    let 标题: LocalizedStringResource
    let 进度: Double?
    var 百分比: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: 进度).frame(maxWidth: 240)
            HStack {
                Text(标题)
                if let 百分比 { Text(verbatim: "\(百分比)%").monospacedDigit() }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 通用

struct Today模块显示设置区: View {
    @EnvironmentObject private var auth: 用户登录
    /// 问候时的名字可以用 Paper账户的昵称：登录、改昵称后列表要更新
    @ObservedObject private var paperAccount = PaperAccount账户.shared
    @AppStorage(为你推荐设置.启用键) private var recommendationEnabled = true
    @AppStorage(Today问候名称.来源键) private var greetingNameSource = ""
    @State private var config = Today显示配置.load()
    @State private var 推荐模型 = 推荐模型下载状态.shared
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    var body: some View {
        Section {
            Mac设置项(标题: "Today") {
                Toggle("今日更新", isOn: $config.showUpdates)
                if !senkou.隐藏延迟免费功能 {
                    Toggle("放送表", isOn: $config.showAiringSchedule)
                }
                Toggle("为你推荐", isOn: $recommendationEnabled)
                if Today显示配置.显示最近活动板块 {
                    Toggle("最近活动", isOn: $config.showEvents)
                }
                Toggle("随机语录", isOn: $config.showQuotes)
                if 推荐模型.isDownloading {
                    Mac下载进度(标题: "下载“为你推荐”模型", 进度: 推荐模型.progress, 百分比: 推荐模型.progressPercent)
                }
            }
            // 问候语里用哪个账户的名字；没有登录任何账户时问候语不带名字，不显示
            let accounts = Today问候名称.账户列表(auth: auth)
            if !accounts.isEmpty {
                Picker(selection: Binding(
                    get: { Today问候名称.当前选择(auth: auth, 选择: greetingNameSource) ?? accounts[0].id },
                    set: {
                        Today问候名称.记下选择时的Paper账户()
                        greetingNameSource = $0
                    }
                )) {
                    ForEach(accounts) { account in
                        Text(verbatim: "\(account.名字) · \(account.平台)").tag(account.id)
                    }
                } label: {
                    Mac设置标签("问候时的名字")
                }
                .fixedSize()
            }
        }
        .onChange(of: config) { _, value in value.save() }
    }
}

struct Mac通用设置: View {
    @AppStorage(沉浸详情外观.设置键) private var immersiveDetailAppearance: 沉浸详情外观 = .clear
    @StateObject private var 偏好数据 = 偏好校准中心.shared

    var body: some View {
        Form {
            Section {
                Mac设置项(标题: "Liquid Glass外观", 说明: "选取喜欢的Liquid Glass外观。“透明”更通透，可显示下方内容。“色调”可增加不透明度，并添加更多对比度。") {
                    Picker(selection: $immersiveDetailAppearance) {
                        ForEach(沉浸详情外观.allCases) { Text(verbatim: $0.localizedTitle).tag($0) }
                    } label: { EmptyView() }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            Today模块显示设置区()

            Section {
                Mac设置项(标题: "iCloud", 说明: "在不同设备间同步你的偏好数据和Today功能开关设置。") {
                    Toggle("iCloud同步", isOn: Binding(
                        get: { 偏好数据.isICloudSyncEnabled },
                        set: { 偏好数据.setICloudSyncEnabled($0) }
                    ))
                }
            }
        }
        .Mac设置页面()
    }
}

// MARK: - 语言与地区

struct 作品标题设置区: View {
    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.subTitleLang) private var subTitleLang: 副标题语言 = .none
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false

    var body: some View {
        Section {
            Picker(selection: $preferredTitleLang) {
                ForEach(标题语言.allCases) { Text(verbatim: $0.localizedTitle).tag($0) }
            } label: { Mac设置标签("偏好语言") }
            .fixedSize()
            Picker(selection: $fallbackTitleLang) {
                ForEach(标题语言.allCases) { language in
                    Text(verbatim: language.localizedTitle)
                        .tag(language)
                        .disabled(preferredTitleLang != .original && language == preferredTitleLang)
                }
            } label: { Mac设置标签("备用语言") }
            .fixedSize()
            .disabled(preferredTitleLang == .original)
            Picker(selection: $subTitleLang) {
                ForEach(副标题语言.allCases) { language in
                    Text(verbatim: language.localizedTitle)
                        .tag(language)
                        .disabled(language != .none && language.对应的标题语言 == preferredTitleLang)
                }
            } label: { Mac设置标签("副标题语言") }
            .fixedSize()
            Mac设置项(标题: "标题", 说明: "PaperVN按照“偏好语言＞备用语言＞默认标题”的顺序获取标题。") {
                Toggle("非官方标题", isOn: $allowUnofficialTitles)
            }
        }
        .onChange(of: preferredTitleLang) { _, value in
            if value == .original { fallbackTitleLang = .original }
            else if fallbackTitleLang == value { fallbackTitleLang = .original }
            if subTitleLang != .none, subTitleLang.对应的标题语言 == value { subTitleLang = .none }
        }
    }
}

struct Mac语言与地区设置: View {
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.descriptionTranslationLanguage) private var descriptionTranslationLanguage: 简介翻译语言 = .simplifiedChinese
    @AppStorage(Steam评论语言.设置键) private var steamReviewLanguages = Steam评论语言.allCases.map(\.rawValue).joined(separator: ",")
    @AppStorage(活动地区偏好.设置键) private var activityRegionSelection = 活动地区偏好.默认值
    @State private var 选择地区 = false

    var body: some View {
        Form {
            作品标题设置区()

            Section("简介") {
                Picker(selection: $descriptionTranslationLanguage) {
                    ForEach(简介翻译语言.allCases) { Text(verbatim: $0.title).tag($0) }
                } label: { Mac设置标签("偏好语言") }
                .fixedSize()
                if descriptionTranslationLanguage.需要翻译 {
                    Mac简介翻译模式(language: descriptionTranslationLanguage)
                }
            }

            Section {
                Mac设置项(标题: "Steam评测") {
                    ForEach(Steam评论语言.allCases) { language in
                        Toggle(isOn: Binding(
                            get: { 已选Steam语言.contains(language) },
                            set: { on in
                                var values = 已选Steam语言
                                if on { values.insert(language) } else { values.remove(language) }
                                Steam评论语言.save(values)
                                steamReviewLanguages = Steam评论语言.allCases.filter(values.contains).map(\.rawValue).joined(separator: ",")
                            }
                        )) {
                            Text(verbatim: language.title)
                        }
                    }
                }
            }

            Section {
                Mac设置项(标题: "人名", 说明: "会社、制作人员、角色与声优的显示语言。") {
                    Picker(selection: $staffNameLang) {
                        ForEach(制作人员语言.allCases) { Text(verbatim: $0.localizedTitle).tag($0) }
                    } label: { EmptyView() }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            Section {
                Mac设置项(标题: "活动") {
                    HStack(spacing: 10) {
                        Text(verbatim: 活动地区摘要)
                            .foregroundStyle(.secondary)
                        Button("选取…") { 选择地区 = true }
                    }
                }
            }
        }
        .Mac设置页面()
        .sheet(isPresented: $选择地区) {
            Mac活动地区选择(selection: Binding(
                get: { Set(activityRegionSelection.split(separator: ",").map(String.init)).intersection(活动地区目录.allRegionIDs) },
                set: { activityRegionSelection = $0.sorted().joined(separator: ",") }
            ))
        }
    }

    private var 已选Steam语言: Set<Steam评论语言> {
        Set(steamReviewLanguages.split(separator: ",").compactMap { Steam评论语言(rawValue: String($0)) })
    }

    private var 活动地区摘要: String {
        let selected = Set(activityRegionSelection.split(separator: ",").map(String.init)).intersection(活动地区目录.allRegionIDs)
        if selected.isEmpty { return String(localized: "未选择") }
        if selected.count == 活动地区目录.allRegionIDs.count { return String(localized: "全部") }
        let countries = 活动地区目录.countries.filter { !$0.regionIDs.isDisjoint(with: selected) }.map(\.localizedName)
        return ListFormatter.localizedString(byJoining: countries)
    }
}

/// 视觉小说简介的翻译模式；“离线”要先下载完整翻译文件。与 iOS 的简介翻译下载设置区相同。
private struct Mac简介翻译模式: View {
    let language: 简介翻译语言

    @AppStorage(VNDB简介翻译模式.设置键) private var mode: VNDB简介翻译模式 = .openSourceFetch
    @State private var downloadState = 简介翻译下载状态.shared
    @State private var pendingMode: VNDB简介翻译模式?
    @State private var 确认下载 = false

    var body: some View {
        Mac设置项(
            标题: "翻译模式",
            说明: 简介翻译设置说明.文本(language: language)
        ) {
            Picker(selection: Binding(get: { mode }, set: { select($0) })) {
                ForEach(VNDB简介翻译模式.allCases) { Text(verbatim: $0.title).tag($0) }
            } label: { EmptyView() }
            .labelsHidden()
            .fixedSize()
            .disabled(downloadState.isDownloading)

            if downloadState.isDownloading {
                Mac下载进度(标题: LocalizedStringResource(stringLiteral: downloadState.statusText), 进度: downloadState.progress, 百分比: downloadState.progressPercent)
            } else if mode == .openSourceOffline {
                HStack(spacing: 10) {
                    Button(downloadState.downloadedAt == nil ? "下载翻译文件" : "检查更新") {
                        Task { await downloadState.download() }
                    }
                    if let downloadedAt = downloadState.downloadedAt {
                        Text(downloadedAt, format: .dateTime).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .alert("下载翻译文件", isPresented: $确认下载) {
            Button("取消", role: .cancel) { pendingMode = nil }
            Button("下载") {
                mode = pendingMode ?? .openSourceOffline
                pendingMode = nil
                Task { await downloadState.download() }
            }
        } message: {
            Text("使用“开源项目（离线）”模式需要下载完整翻译文件（约\(VNDB简介人工翻译.完整翻译文件大小文本)）。")
        }
        .alert("无法下载简介翻译", isPresented: Binding(get: { downloadState.downloadError != nil }, set: { if !$0 { downloadState.downloadError = nil } })) {
            Button("好") { downloadState.downloadError = nil }
        } message: {
            Text(verbatim: downloadState.downloadError ?? "")
        }
    }

    private func select(_ newMode: VNDB简介翻译模式) {
        guard newMode == .openSourceOffline, !VNDB简介人工翻译.已有完整下载 else {
            mode = newMode
            return
        }
        pendingMode = newMode
        确认下载 = true
    }
}

/// 活动的偏好地区：按国家分组的勾选列表，可以搜索。
private struct Mac活动地区选择: View {
    @Binding var selection: Set<String>
    @State private var 搜索文本 = ""
    @Environment(\.dismiss) private var dismiss

    private var 国家: [活动地区国家] {
        guard !搜索文本.isEmpty else { return 活动地区目录.countries }
        return 活动地区目录.countries.filter { country in
            country.searchNames.contains { $0.localizedCaseInsensitiveContains(搜索文本) }
                || country.regions.contains { region in region.searchNames.contains { $0.localizedCaseInsensitiveContains(搜索文本) } }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(国家) { country in
                    Section {
                        ForEach(country.regions) { region in
                            Toggle(isOn: Binding(
                                get: { selection.contains(region.identifier) },
                                set: { on in
                                    if on { selection.insert(region.identifier) } else { selection.remove(region.identifier) }
                                }
                            )) {
                                Text(verbatim: region.localizedName(locale: .autoupdatingCurrent))
                            }
                            .toggleStyle(.checkbox)
                        }
                    } header: {
                        Toggle(isOn: Binding(
                            get: { country.regionIDs.isSubset(of: selection) },
                            set: { on in
                                if on { selection.formUnion(country.regionIDs) } else { selection.subtract(country.regionIDs) }
                            }
                        )) {
                            Text(verbatim: country.localizedName)
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            .searchable(text: $搜索文本, placement: .toolbar, prompt: "搜索国家或地区")
            .navigationTitle("偏好地区")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu("选择") {
                        Button("全选") { selection.formUnion(活动地区目录.allRegionIDs) }
                        Button("取消全选") { selection.subtract(活动地区目录.allRegionIDs) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .frame(width: 460, height: 520)
    }
}

// MARK: - 资料库

struct Mac资料库设置: View {
    @AppStorage(App设置键.autoFillStartDate) private var autoFillStartDate = true
    @AppStorage(App设置键.autoFillFinishDate) private var autoFillFinishDate = true
    @AppStorage(App设置键.librarySeparatesUnreleased) private var separatesUnreleased = false
    @AppStorage(PaperVNSync中心.启用设置键) private var paperVNSyncEnabled = PaperVNSync中心.默认启用
    @AppStorage(赛博仓鼠模式.启用键) private var cyberHamsterEnabled = false
    @AppStorage(特别篇合并显示.启用键) private var mergesSpecials = false
    @AppStorage(评论数据来源.设置键) private var commentSource = 评论数据来源.combined.rawValue
    @ObservedObject private var paperAccount = PaperAccount账户.shared

    var body: some View {
        Form {
            Section {
                Mac设置项(标题: "同步", 说明: "通过PaperVN Sync同步资料库中的动画、漫画与轻小说。") {
                    Toggle("PaperVN Sync", isOn: $paperVNSyncEnabled)
                }
                Mac设置项(标题: "外观") {
                    Toggle("未发行或未播出作品的单独显示", isOn: $separatesUnreleased)
                    Mac设置说明("在“计划游玩/观看/阅读”中，将未发行或未播出的作品与其他作品分开，显示在列表底部。")
                    Toggle("特别篇与正篇合并显示", isOn: $mergesSpecials)
                    Mac设置说明("将特别篇、OVA和总集篇显示在所属作品中。它们在各平台上仍分别同步。")
                }
            }

            Section {
                ForEach([作品类型.visualNovel, .anime, .manga, .lightNovel]) { type in
                    Mac评分来源行(type: type)
                }
                Mac设置说明("各平台的评分口径不同，可以按作品类型分别选择。")
            }

            Section {
                Picker(selection: $commentSource) {
                    ForEach(评论数据来源.allCases) { Text(verbatim: $0.title).tag($0.rawValue) }
                } label: {
                    Mac设置标签("视觉小说评论")
                }
                .fixedSize()
                Mac设置说明("动画、漫画与轻小说的评论来自\(评论数据来源.bangumi.title)。")
            }

            Section {
                ForEach(封面来源.可选类型) { type in
                    Mac封面来源行(type: type)
                }
                Mac设置说明("选中的平台没有封面时，会使用其他平台的封面。MyAnimeList的封面分辨率较低，只在其他平台都没有封面时使用。")
            }

            Section {
                Mac设置项(标题: "填充日期", 说明: "更改状态时自动填写开始或结束日期。") {
                    Toggle("开始日期自动填充", isOn: $autoFillStartDate)
                    Toggle("结束日期自动填充", isOn: $autoFillFinishDate)
                }
                Mac设置项(
                    标题: "赛博仓鼠模式",
                    说明: paperAccount.isLoggedIn ? "在资料库中记录已下载的动画。" : "在资料库中记录已下载的动画。若要使用，请先登录Paper账户。"
                ) {
                    // 记录保存在 Paper账户中：没有登录时显示为关闭，原来的选择留着，登录后恢复
                    Toggle("赛博仓鼠模式", isOn: Binding(
                        get: { cyberHamsterEnabled && paperAccount.isLoggedIn },
                        set: { cyberHamsterEnabled = $0 }
                    ))
                    .disabled(!paperAccount.isLoggedIn)
                }
            }
        }
        .Mac设置页面()
        .onChange(of: paperVNSyncEnabled) { _, enabled in
            if enabled, 本地资料库.shared.所有者 != nil {
                PaperVNSync中心.shared.bangumi?.startLibrarySynchronization()
            } else if !enabled {
                PaperVNSync中心.shared.bangumi?.cancelLibrarySynchronization()
            }
        }
    }
}

/// 一种作品类型的评分来源：勾选平台（至少一个），选了多个时再选计算方式。
private struct Mac评分来源行: View {
    let type: 作品类型
    @AppStorage private var sources: String
    @AppStorage private var method: String

    init(type: 作品类型) {
        self.type = type
        _sources = AppStorage(wrappedValue: "", 评分设置.来源键(type))
        _method = AppStorage(wrappedValue: 评分计算方式.weighted.rawValue, 评分设置.方式键(type))
    }

    var body: some View {
        let selected = sources.isEmpty ? 评分设置.已选平台(type) : 评分设置.解析(sources)
        LabeledContent {
            HStack(spacing: 14) {
                HStack(spacing: 14) {
                    ForEach(评分平台.可选(type)) { platform in
                        Toggle(isOn: Binding(
                            get: { selected.contains(platform) },
                            set: { on in
                                var updated = selected
                                if on { updated.insert(platform) } else { updated.remove(platform) }
                                guard !updated.isEmpty else { return }
                                sources = 评分设置.编码(updated)
                            }
                        )) {
                            Text(verbatim: platform.title)
                        }
                        // 至少保留一个平台
                        .disabled(selected == [platform])
                    }
                }
                if selected.count > 1 {
                    Picker(selection: $method) {
                        ForEach(评分计算方式.allCases) { Text($0.title).tag($0.rawValue) }
                    } label: { EmptyView() }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        } label: {
            Mac设置标签(LocalizedStringResource(stringLiteral: String(localized: "\(type.localizedTitle)评分")))
        }
    }
}

private struct Mac封面来源行: View {
    let type: 作品类型
    @AppStorage private var source: String

    init(type: 作品类型) {
        self.type = type
        _source = AppStorage(wrappedValue: 封面来源.aniList.rawValue, 封面来源.设置键(type))
    }

    var body: some View {
        Picker(selection: $source) {
            ForEach(封面来源.allCases) { Text(verbatim: $0.title).tag($0.rawValue) }
        } label: {
            Mac设置标签(LocalizedStringResource(stringLiteral: String(localized: "\(type.localizedTitle)封面")))
        }
        .fixedSize()
        .onChange(of: source) { _, _ in
            本地资料库.shared.应用封面设置()
        }
    }
}

// MARK: - 搜索

struct 显示类型设置区: View {
    @AppStorage(作品类型显示设置.键(.anime)) private var animeEnabled = true
    @AppStorage(作品类型显示设置.键(.manga)) private var mangaEnabled = true
    @AppStorage(作品类型显示设置.键(.lightNovel)) private var lightNovelEnabled = true
    @AppStorage(作品类型显示设置.键(.visualNovel)) private var visualNovelEnabled = true

    private func binding(_ type: 作品类型) -> Binding<Bool> {
        switch type {
        case .anime: $animeEnabled
        case .manga: $mangaEnabled
        case .lightNovel: $lightNovelEnabled
        case .visualNovel: $visualNovelEnabled
        }
    }

    private var 显示的类型数: Int {
        [animeEnabled, mangaEnabled, lightNovelEnabled, visualNovelEnabled].filter { $0 }.count
    }

    var body: some View {
        Section {
            Mac设置项(标题: "显示类型", 说明: "在搜索结果中只显示选中的类型。") {
                ForEach([作品类型.visualNovel, .anime, .manga, .lightNovel]) { type in
                    let isOn = binding(type)
                    Toggle(isOn: isOn) {
                        Label(type.localizedTitle, systemImage: type.symbolName)
                    }
                    // 至少保留一种类型
                    .disabled(isOn.wrappedValue && 显示的类型数 == 1)
                }
            }
        }
    }
}

struct Mac搜索设置: View {
    @AppStorage(Spotlight索引.启用键) private var spotlightEnabled = true
    @State private var 智能搜索模型 = 智能搜索模型下载状态.shared

    var body: some View {
        Form {
            显示类型设置区()

            Section {
                Mac设置项(标题: "Spotlight", 说明: "在“聚焦”中搜索时显示资料库中的作品。") {
                    Toggle("在Spotlight中显示资料库", isOn: $spotlightEnabled)
                }
            }

            // 智能搜索始终使用，模型是内置的，只在下载更新或没有模型时显示
            if 智能搜索模型.isDownloading || !智能搜索模型.isModelAvailable {
                Section {
                    Mac设置项(标题: "智能搜索") {
                        if 智能搜索模型.isDownloading {
                            Mac下载进度(
                                标题: 智能搜索模型.isInstalling ? "正在安装智能搜索模型…" : "下载智能搜索模型",
                                进度: 智能搜索模型.isInstalling ? nil : 智能搜索模型.progress,
                                百分比: 智能搜索模型.isInstalling ? nil : 智能搜索模型.progressPercent
                            )
                        } else {
                            Button {
                                Task { await 智能搜索模型.download() }
                            } label: {
                                if let size = 智能搜索模型.serverFileSizeText {
                                    Text("下载智能搜索模型（\(size)）")
                                } else {
                                    Text("下载智能搜索模型")
                                }
                            }
                            if let error = 智能搜索模型.downloadError {
                                Text(verbatim: error).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .Mac设置页面()
        .task {
            智能搜索模型.refresh()
            if !智能搜索模型.isModelAvailable { await 智能搜索模型.refreshServerFileSize() }
        }
    }
}

// MARK: - 内容与安全

struct Mac内容安全设置: View {
    @EnvironmentObject private var parentalControls: 家长控制中心
    @AppStorage(敏感内容网页设置.已开启键) private var deviceExceptionEnabled = false
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold) private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold) private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var contentRestrictionMethod: 内容限制方式 = .blurred
    @AppStorage(App设置键.spoilerTagBlurLevel) private var spoilerTagBlurLevel = 剧透标签模糊设置.majorOnly.rawValue
    @AppStorage(App设置键.blurAverageRating) private var blurAverageRating = false
    @AppStorage(App设置键.blurDescription) private var blurDescription = false

    private var 已锁定: Bool { parentalControls.policy.isEnforced }

    private var 色情阈值上限: Double {
        deviceExceptionEnabled ? 强制内容安全策略.最大色情阈值 : 强制内容安全策略.色情阈值
    }

    var body: some View {
        Form {
            Section {
                Mac设置项(标题: "安全限制", 说明: "过滤不安全的视觉小说封面、角色、截屏与标签。安全阈值越高对相关内容的容忍度越高。") {
                    // 敏感内容只能在网站上为这台设备开启；没开启时安全限制始终打开
                    Toggle("安全限制", isOn: deviceExceptionEnabled ? $contentFilterEnabled : .constant(true))
                        .disabled(!deviceExceptionEnabled || 已锁定)
                }
                if contentFilterEnabled {
                    Picker(selection: $filterMode) {
                        ForEach(内容过滤模式.allCases) { Text(verbatim: $0.localizedTitle).tag($0) }
                    } label: { Mac设置标签("限制范围") }
                    .fixedSize()
                    .disabled(已锁定)
                    Picker(selection: $contentRestrictionMethod) {
                        ForEach(内容限制方式.allCases) { Text(verbatim: $0.localizedTitle).tag($0) }
                    } label: { Mac设置标签("限制模式") }
                    .fixedSize()
                    .disabled(已锁定)
                    if filterMode == .sexualOnly || filterMode == .both {
                        阈值("色情阈值", value: $sexualThreshold, 上限: 色情阈值上限)
                    }
                    if filterMode == .violenceOnly || filterMode == .both {
                        阈值("暴力阈值", value: $violenceThreshold, 上限: 2)
                    }
                }
            }

            Section {
                Picker(selection: Binding(
                    get: { 剧透标签模糊设置(rawValue: spoilerTagBlurLevel) ?? .majorOnly },
                    set: { spoilerTagBlurLevel = $0.rawValue }
                )) {
                    ForEach([剧透标签模糊设置.minorAndMajor, .majorOnly, .off]) { Text(verbatim: $0.localizedTitle).tag($0) }
                } label: { Mac设置标签("模糊剧透标签") }
                .fixedSize()
                Mac设置项(标题: "剧透内容", 说明: "在“已游玩”或“抛弃”前模糊可能导致剧透的内容。剧透标签的模糊等级越低，对剧透标签的容忍度越高。") {
                    Toggle("评分模糊处理", isOn: $blurAverageRating)
                    Toggle("视觉小说简介模糊处理", isOn: $blurDescription)
                }
            }

            Section {
                Mac设置项(标题: "适龄体验", 说明: "家长控制或年龄范围控制将覆盖当前用户设置。按照家长要求或共享年龄范围隐藏不安全的内容，并限制不受信任的外部链接。") {
                    Text(verbatim: parentalControls.statusSummary)
                }
            }
        }
        .Mac设置页面()
        .task {
            parentalControls.refresh()
            // 阈值不能超过当前允许的上限（敏感内容只能在网站上开启）
            强制内容安全策略.应用到用户设置()
            await 敏感内容网页设置.同步()
        }
    }

    private func 阈值(_ title: LocalizedStringResource, value: Binding<Double>, 上限: Double) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                Slider(value: value, in: 0...上限, step: 0.1) {
                    Text(title)
                } minimumValueLabel: {
                    Text("严格").font(.callout)
                } maximumValueLabel: {
                    Text("宽松").font(.callout)
                }
                .labelsHidden()
                .frame(width: 260)
                Text(verbatim: String(format: "%.1f", value.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } label: {
            Mac设置标签(title)
        }
        .disabled(已锁定)
    }
}

// MARK: - 网络

struct Mac网络设置: View {
    @EnvironmentObject private var kunAccount: 鲲Galgame账户
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @AppStorage(PaperVNConnect自动策略.自动转发状态键) private var requestForwardingEnabled = false
    @AppStorage(NextMoe内容设置.设置键) private var nextMoeContentEnabled = false
    @State private var 显示说明 = false
    @State private var 地区提示 = false
    @State private var 正在检查地区 = false

    var body: some View {
        Form {
            Section {
                Mac设置项(标题: "PaperVN Connect", 说明: "转发VNDB、Steam、Bangumi番组计划、Today与活动请求。") {
                    Toggle("PaperVN Connect", isOn: $requestForwardingEnabled)
                }
            }

            Section {
                Mac设置项(标题: "鲲Galgame", 说明: "通过鲲Galgame间接获取原数据来源的内容。这将有助于改善部分用户的加载体验，但会受到NextMoe API的速率限制。") {
                    HStack(spacing: 6) {
                        Toggle("鲲Galgame内容来源", isOn: Binding(
                            get: { nextMoeContentEnabled },
                            set: { on in
                                if on { Task { await 启用() } } else { nextMoeContentEnabled = false }
                            }
                        ))
                        .disabled(正在检查地区)
                        Button {
                            显示说明 = true
                        } label: {
                            Image(systemName: "questionmark.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("此功能是如何运作的？")
                        .popover(isPresented: $显示说明, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("此功能是如何运作的？").font(.headline)
                                Text("鲲Galgame提供的NextMoe API聚合了多个平台的相关数据。PaperVN将利用NextMoe API获取需要的所有可用内容，并减少向原数据来源站点发送请求。PaperVN Connect与此功能同时启用时，向NextMoe API发送的请求不会通过代理。仅建议居住在数据来源站点被封禁的国家或地区的用户启用。")
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(width: 340)
                            .padding(16)
                        }
                    }
                }
            }
        }
        .Mac设置页面()
        .alert("可能导致更慢的加载速度", isPresented: $地区提示) {
            Button("停用", role: .cancel) { nextMoeContentEnabled = false }
            Button("启用") {
                nextMoeContentEnabled = true
                请求访问权限()
            }
        } message: {
            Text("此功能仅建议居住在数据来源站点被封禁的国家或地区（如中国大陆）的用户启用。可能不适用你当前的网络环境。")
        }
        .task {
            if nextMoeContentEnabled { 请求访问权限() }
        }
    }

    private func 启用() async {
        guard !正在检查地区 else { return }
        正在检查地区 = true
        defer { 正在检查地区 = false }
        let countryCode = await NextMoe内容设置.用户IP国家代码()
        if countryCode == nil || countryCode == "CN" {
            nextMoeContentEnabled = true
            请求访问权限()
        } else {
            地区提示 = true
        }
    }

    private func 请求访问权限() {
        guard !kunAccount.isAuthenticating, !kunAccount.isRestoringSession else { return }
        if kunAccount.isLoggedIn, kunAccount.hasCatalogAccess { return }
        kunAccount.login(using: webAuthenticationSession)
    }
}

// MARK: - Paper智能

struct MacPaper智能设置: View {
    @State private var 推荐模型 = 推荐模型下载状态.shared
    @State private var 智能搜索模型 = 智能搜索模型下载状态.shared
    @Environment(\.locale) private var locale

    var body: some View {
        Form {
            Section {
                模型行("偏好分析模型", 标识: 推荐模型存储.当前URL.flatMap(作品推荐模型.标识(of:)), 正在下载: 推荐模型.isDownloading, 进度: 推荐模型.progress)
                模型行("智能搜索模型", 标识: 智能搜索模型存储.当前URL.flatMap(智能搜索模型存储.读取标识), 正在下载: 智能搜索模型.isDownloading, 进度: 智能搜索模型.isInstalling ? nil : 智能搜索模型.progress)
                Mac设置说明("所有模型均在设备端运行。")
            }

            Section {
                Mac设置项(标题: "Hiro API", 说明: "通过Hiro API在你的App中提供Paper智能。") {
                    Link("Hiro API文档", destination: URL(string: "https://papervn.jizpaper.com/hiro-api")!)
                    Link("在网页上体验智能搜索", destination: URL(string: "https://papervn.jizpaper.com/search")!)
                }
            }
        }
        .Mac设置页面()
        .task {
            推荐模型.refresh()
            智能搜索模型.refresh()
        }
    }

    @ViewBuilder
    private func 模型行(_ 名称: LocalizedStringResource, 标识: String?, 正在下载: Bool, 进度: Double?) -> some View {
        LabeledContent {
            if 正在下载 {
                ProgressView(value: 进度).frame(width: 200)
            } else {
                Text(verbatim: 版本文本(标识))
            }
        } label: {
            Mac设置标签(名称)
        }
    }

    private func 版本文本(_ 标识: String?) -> String {
        guard let 标识 else { return String(localized: "未知") }
        let 日期 = String(推荐模型存储.日期(标识))
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyyMMdd"
        guard let date = parser.date(from: 日期) else { return 日期 }
        return 中西文间距.去除空格(date.formatted(.dateTime.year().month().day().locale(locale)))
    }
}

// MARK: - 储存空间

private enum Mac储存空间删除项目: String, Identifiable {
    case cache, translations, recommendationModel, smartSearchModel, visualNovelRuntime
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .cache: "要删除缓存吗？"
        case .translations: "要删除翻译文件吗？"
        case .recommendationModel: "要删除“为你推荐”模型更新吗？"
        case .smartSearchModel: "要删除智能搜索模型更新吗？"
        case .visualNovelRuntime: "要删除视觉小说运行资源吗？"
        }
    }

    var message: LocalizedStringKey {
        switch self {
        case .cache: "删除缓存后，所有内容都将重新加载。通常情况下，缓存会在不必要时自动删除。如果你遇到了异常的缓存占用，请向开发者提交错误报告。"
        case .translations: "“开源项目（离线）”翻译模式依赖此翻译文件。删除后翻译模式将切换为“开源项目（获取）”。"
        case .recommendationModel: "删除后将恢复使用App内置的“为你推荐”模型。"
        case .smartSearchModel: "删除后将恢复使用App内置的智能搜索模型。"
        case .visualNovelRuntime: "运行需要这些资源的视觉小说时将重新下载。"
        }
    }
}

/// 缓存策略与删除下载的文件，与 iOS 的储存空间管理区相同。
struct Mac储存空间设置: View {
    @AppStorage(缓存策略.设置键) private var cacheStrategy: 缓存策略 = .balanced
    @AppStorage(VNDB简介翻译模式.设置键) private var translationMode: VNDB简介翻译模式 = .openSourceFetch
    @State private var 推荐模型 = 推荐模型下载状态.shared
    @State private var 智能搜索模型 = 智能搜索模型下载状态.shared
    @State private var 缓存大小: Int64 = 0
    @State private var 翻译大小: Int64 = 0
    @State private var 推荐模型大小: Int64 = 0
    @State private var 智能搜索模型大小: Int64 = 0
    @State private var 运行资源大小: Int64 = 0
    @State private var 有翻译文件 = false
    @State private var 有推荐模型更新 = false
    @State private var 有智能搜索模型更新 = false
    @State private var 正在处理: Mac储存空间删除项目?
    @State private var 待删除: Mac储存空间删除项目?
    @State private var 删除错误: String?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Slider(value: Binding(
                                get: { cacheStrategy.sliderPosition },
                                set: { cacheStrategy = 缓存策略(sliderPosition: $0) }
                            ), in: 0...2, step: 1) {
                                Text("缓存策略")
                            } minimumValueLabel: {
                                Text("更少").font(.callout)
                            } maximumValueLabel: {
                                Text(缓存策略.more.title).font(.callout)
                            }
                            .labelsHidden()
                            .frame(width: 260)
                            Text(verbatim: cacheStrategy.title).foregroundStyle(.secondary)
                        }
                        Mac设置说明("“更少”缓存策略可能让你频繁地看到加载页面；“更多”缓存策略将大幅增加缓存时间与范围，并提前加载你可能查看的内容。")
                    }
                } label: {
                    Mac设置标签("缓存策略")
                }
                删除行("缓存", 按钮: "删除缓存", 大小: 缓存大小, 项目: .cache)
            }

            if 有翻译文件 || 有推荐模型更新 || 有智能搜索模型更新 || 运行资源大小 > 0 {
                Section {
                    if 有翻译文件 { 删除行("简介翻译", 按钮: "删除简介翻译文件", 大小: 翻译大小, 项目: .translations) }
                    if 有推荐模型更新 { 删除行("为你推荐", 按钮: "删除“为你推荐”模型更新", 大小: 推荐模型大小, 项目: .recommendationModel) }
                    if 有智能搜索模型更新 { 删除行("智能搜索", 按钮: "删除智能搜索模型更新", 大小: 智能搜索模型大小, 项目: .smartSearchModel) }
                    if 运行资源大小 > 0 { 删除行("运行视觉小说", 按钮: "删除视觉小说运行资源", 大小: 运行资源大小, 项目: .visualNovelRuntime) }
                }
            }
        }
        .Mac设置页面()
        .task { 刷新大小() }
        .onChange(of: cacheStrategy) { _, _ in 缓存策略.应用URLCache配置() }
        .alert(item: $待删除) { item in
            Alert(
                title: Text(item.title),
                message: Text(item.message),
                primaryButton: .destructive(Text("删除")) { 删除(item) },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .alert("无法删除文件", isPresented: Binding(get: { 删除错误 != nil }, set: { if !$0 { 删除错误 = nil } })) {
            Button("好") { 删除错误 = nil }
        } message: {
            Text(verbatim: 删除错误 ?? "")
        }
    }

    private func 删除行(_ 标题: LocalizedStringResource, 按钮: LocalizedStringKey, 大小: Int64, 项目: Mac储存空间删除项目) -> some View {
        LabeledContent {
            HStack(spacing: 10) {
                Button(按钮, role: .destructive) { 待删除 = 项目 }
                    .disabled(正在处理 != nil)
                if 正在处理 == 项目 {
                    ProgressView().controlSize(.small)
                } else {
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: 大小, countStyle: .file))
                        .foregroundStyle(.secondary)
                }
            }
        } label: {
            Mac设置标签(标题)
        }
    }

    private func 刷新大小() {
        缓存大小 = VNDB服务.shared.cacheSizeInBytes()
            + VNDB探索服务.shared.cacheSizeInBytes()
            + 视觉小说外部数据服务.shared.cacheSizeInBytes()
            + VNDB简介人工翻译.译文缓存大小字节数
        有翻译文件 = VNDB简介人工翻译.已有完整下载
        翻译大小 = VNDB简介人工翻译.已下载文件大小字节数
        推荐模型.refresh()
        有推荐模型更新 = 推荐模型.hasDownloadedUpdate
        推荐模型大小 = 推荐模型.downloadedSize
        智能搜索模型.refresh()
        有智能搜索模型更新 = 智能搜索模型.hasDownloadedUpdate
        智能搜索模型大小 = 智能搜索模型.downloadedSize
        运行资源大小 = 视觉小说运行资源.已占用大小
    }

    private func 删除(_ item: Mac储存空间删除项目) {
        正在处理 = item
        Task { @MainActor in
            do {
                switch item {
                case .cache:
                    await VNDB服务.shared.clearCache()
                    await VNDB探索服务.shared.清除缓存()
                    视觉小说外部数据服务.shared.clearCache()
                    VNDB简介人工翻译.清除译文缓存()
                case .translations:
                    try VNDB简介人工翻译.删除完整翻译文件()
                    translationMode = .openSourceFetch
                    简介翻译下载状态.shared.downloadedAt = nil
                case .recommendationModel:
                    try 推荐模型.deleteModel()
                case .smartSearchModel:
                    try await 智能搜索模型.deleteModel()
                case .visualNovelRuntime:
                    try 视觉小说运行资源.全部删除()
                }
            } catch {
                删除错误 = error.localizedDescription
            }
            刷新大小()
            正在处理 = nil
        }
    }
}
