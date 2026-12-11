import SwiftUI
import UniformTypeIdentifiers

/// 视觉小说详情（沉浸）：封面铺在顶部并渐隐进整页的模糊底图，标题与简介放在压住封面底部的 Liquid Glass 卡片上，
/// 文字颜色按封面取样（与 iOS 共用取样逻辑），下面是截屏、角色、制作人员、相关作品等玻璃卡片。
/// 排版照 iPad 常规宽度；标题语言、内容安全（模糊或隐藏，露骨图片逐张点按）、剧透标签与 iOS 规则相同。
struct Mac视觉小说详情: View {
    let 入口: Mac视觉小说入口

    @EnvironmentObject private var auth: 用户登录
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var library = 本地资料库.shared
    @ObservedObject private var 文件夹中心 = 视觉小说文件夹中心.shared
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @Environment(\.openWindow) private var openWindow
    @StateObject private var 封面 = Mac沉浸封面()
    /// 与 iOS 相同：模糊的封面、简介、剧透标签都要连续点按两次才显示，第一次点按在底部提示
    @StateObject private var 解除确认 = 模糊解除确认器()
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全
    @AppStorage(App设置键.spoilerTagBlurLevel) private var spoilerTagBlurLevel = 剧透标签模糊设置.majorOnly.rawValue
    @AppStorage(App设置键.blurDescription) private var blurDescription = false
    @AppStorage(App设置键.descriptionTranslationLanguage) private var 翻译语言: 简介翻译语言 = .simplifiedChinese
    @AppStorage(VNDB简介翻译模式.设置键) private var 翻译模式: VNDB简介翻译模式 = .openSourceFetch
    @AppStorage(沉浸详情外观.设置键) private var 已存外观: 沉浸详情外观 = .clear

    @State private var detail: 视觉小说详细信息?
    @State private var 正在载入 = false

    init(入口: Mac视觉小说入口) {
        self.入口 = 入口
        _detail = State(initialValue: VNDB服务.shared.loadCachedVNDetail(vnID: 入口.id))
    }
    @State private var 错误: String?
    @State private var 译文: String?
    @State private var 显示原文 = false
    @State private var 简介已解除模糊 = false
    @State private var 显示全部标签 = false
    @State private var 已显示剧透 = false
    @State private var 资料库错误: String?
    @State private var 正在修改 = false
    @State private var 显示编辑 = false
    @State private var 查看截屏: 视觉小说截图?
    @State private var 取样框: [String: CGRect] = [:]
    @State private var 取样结果: [String: 沉浸玻璃文字取样结果] = [:]
    @State private var 视口 = CGSize.zero
    @State private var 封面已解除 = false
    /// 内容区（不含悬浮 Sidebar）在窗口里的位置，用来算 Sidebar 盖住的宽度
    @State private var 安全区框 = CGRect.zero
    @State private var 显示信息 = false
    /// 在“更多信息”里点按开发商、制作人员后，关闭弹出页面再打开
    @State private var 导航到: Mac路由?
    @State private var 显示完整简介 = false
    @State private var 相关推荐: [探索视觉小说] = []
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @State private var 显示文件夹选择 = false
    @State private var 文件夹错误: String?
    @State private var 显示运行订阅 = false
    @State private var 简介被截断 = false

    private var 外观: 沉浸详情外观 { 已存外观.平台生效值 }
    private var vnID: String { 入口.id }
    private var 资料库条目: 本地资料库条目? {
        library.视觉小说条目(vnID: vnID)
    }

    private var 多语言标题: [用户多语言标题]? {
        作品标题覆盖.shared.应用(detail?.titles ?? 入口.多语言标题, 作品键: 本地资料库条目.视觉小说ID(vnID), 类型: .visualNovel)
    }

    private var 默认标题: String { detail?.title ?? 入口.标题 ?? "" }

    /// 与 iOS 相同：各语言的标题已经有了（详情读完，或者打开页面的列表带着）才显示标题，
    /// 免得先显示罗马字或英文标题、读完后又换掉
    private var 标题已确定: Bool { detail != nil || !(入口.多语言标题 ?? []).isEmpty }
    private var 封面地址: URL? { (detail?.image?.url ?? 入口.封面).flatMap(URL.init(string:)) }
    private var 封面色情: Double? { detail?.image?.sexual ?? 入口.封面色情 }
    private var 封面暴力: Double? { detail?.image?.violence ?? 入口.封面暴力 }

    private var 封面需要限制: Bool {
        安全.图片需要限制(sexual: 封面色情, violence: 封面暴力)
            || 安全.色情标签需要限制(detail?.tags?.contains(where: \.isAdultContent) == true)
    }
    private var 封面隐藏: Bool { 封面需要限制 && 安全.method == .hidden }
    private var 封面模糊: Bool { 封面需要限制 && !封面隐藏 && !封面已解除 }

    private var 标签: [视觉小说标签] {
        Array(全部标签.prefix(沉浸详情布局.常规内联标签上限))
    }

    private var 有简介: Bool { detail?.cleanDescription?.isEmpty == false }

    private func 文字样式(_ key: String) -> 沉浸详情文字样式 {
        沉浸详情文字样式(appearance: 外观, sample: 取样结果[key], fallbackColorScheme: colorScheme)
    }

    /// 没有封面时“透明”玻璃加系统色调（与 iOS 相同）
    private var 系统色调: Color? {
        guard 外观 == .clear, 封面地址 == nil || 封面隐藏 else { return nil }
        return colorScheme == .dark ? .black : .white
    }

    var body: some View {
        Group {
            if detail == nil, let 错误 {
                Mac载入视图(正在载入: false, 错误: 错误, 重试: { Task { await 载入(强制: true) } }) { EmptyView() }
            } else {
                ZStack { 沉浸页面 }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { 安全区框 = $0 }
            }
        }
        .navigationTitle(标题偏好.主标题(多语言标题, 默认: 默认标题).text)
        .toolbar(removing: .title)
        .toolbar {
            // 与 iOS 相同：资料库按钮，然后是“更多信息”。放在工具栏右边：这个页面不显示标题，
            // 不加弹性间隔时按钮会紧挨着返回按钮排在左边；两个按钮之间不另加间隔
            ToolbarSpacer(.flexible)
            ToolbarItem { 资料库按钮 }
            ToolbarItem {
                Button { 显示信息 = true } label: {
                    Label("更多信息", systemImage: "info.circle")
                }
                .buttonBorderShape(.circle)
                .disabled(detail == nil)
                .sheet(isPresented: $显示信息) {
                    if let detail { 信息弹出(detail) }
                }
            }
        }
        .navigationDestination(item: $导航到) { $0.目标页面 }
        .task(id: vnID) {
            await 载入(强制: false)
        }
        .task(id: "\(vnID)|\(contentFilterEnabled)") {
            let items = await 作品推荐中心.shared.相关推荐(作品: [vnID.lowercased()], 类型: .visualNovel, 包含成人内容: !contentFilterEnabled)
            guard !Task.isCancelled else { return }
            相关推荐 = items.compactMap { if case .视觉小说(let vn) = $0 { vn } else { nil } }
        }
        .task(id: 封面地址) { await 封面.载入(封面隐藏 ? nil : 封面地址) }
        .task(id: "\(vnID)|\(翻译语言.rawValue)|\(翻译模式.rawValue)") {
            guard 翻译语言.需要翻译 else {
                译文 = nil
                return
            }
            译文 = await VNDB简介人工翻译.译文(for: vnID, type: .visualNovel, language: 翻译语言, mode: 翻译模式)
        }
        .sheet(item: $查看截屏) { shot in
            Mac截屏查看器(截屏们: detail?.screenshots ?? [], 当前: shot)
        }
        .sheet(isPresented: $显示编辑) {
            Mac视觉小说资料库编辑(vnID: vnID, 标题: 标题偏好.主标题(多语言标题, 默认: 默认标题).text)
        }
        .fileImporter(isPresented: $显示文件夹选择, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            Task {
                do {
                    try await 文件夹中心.设置(url, 作品: vnID)
                } catch {
                    文件夹错误 = error.localizedDescription
                }
            }
        }
        .alert("无法添加文件夹", isPresented: Binding(get: { 文件夹错误 != nil }, set: { if !$0 { 文件夹错误 = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: 文件夹错误 ?? "")
        }
        .sheet(isPresented: $显示运行订阅) {
            MacSenkou订阅页面()
                .frame(minWidth: 520, minHeight: 560)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { 显示运行订阅 = false }
                    }
                }
        }
        .onChange(of: senkou.已解锁) { _, unlocked in
            // 订阅或恢复成功后接着运行
            if unlocked, 显示运行订阅 {
                显示运行订阅 = false
                打开运行窗口()
            }
        }
        .alert("无法更改", isPresented: Binding(get: { 资料库错误 != nil }, set: { if !$0 { 资料库错误 = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: 资料库错误 ?? "")
        }
    }

    // MARK: 沉浸页面

    private var 沉浸页面: some View {
        GeometryReader { proxy in
            // 整页铺到悬浮 Sidebar 下面：封面和模糊底图画到 Sidebar 底下，卡片和文字按安全区留白避开它
            let width = proxy.size.width
            let 整页 = proxy.frame(in: .global)
            let 左留白 = max(0, 安全区框.minX - 整页.minX)
            let 右留白 = max(0, 整页.maxX - 安全区框.maxX)
            let 延伸 = Mac沉浸布局.信息区延伸(有简介: detail == nil || 有简介, 有标签: detail == nil || !标签.isEmpty)
            let 图层高度 = Mac沉浸布局.封面高度 + Mac沉浸布局.渐隐延伸 + 延伸
            let 信息起点 = Mac沉浸布局.封面高度 + 24 - Mac沉浸布局.重叠
            let 过渡起点 = min(max(信息起点 / 图层高度, 0), 1)
            ZStack(alignment: .top) {
                Mac沉浸背景(
                    图片: 封面隐藏 ? nil : 封面.图片,
                    源图: 封面隐藏 ? nil : 封面.源图,
                    图片键: 封面隐藏 ? nil : 封面.图片键
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        ZStack(alignment: .top) {
                            // 封面图层比这块区域高（渐隐到信息区下方），不参与排版，下面的内容紧接在标签后面
                            Color.clear
                                .frame(height: 1)
                                .overlay(alignment: .top) {
                                    Mac沉浸封面图层(
                                        图片: 封面.图片, 源图: 封面.源图, 图片键: 封面.图片键,
                                        宽高比: 封面.宽高比 ?? 封面比例(detail?.image?.dims),
                                        宽度: width, 高度: 图层高度, 过渡起点: 过渡起点,
                                        限制: 封面模糊, 隐藏: 封面隐藏
                                    )
                                }
                            封面解除区域
                                .frame(height: 信息起点)
                            VStack(alignment: .leading, spacing: 沉浸详情布局.主要信息间距) {
                                主要信息
                                if !标签.isEmpty { 内联标签 }
                            }
                            .padding(.leading, Mac沉浸布局.页面边距 + 左留白)
                            .padding(.trailing, Mac沉浸布局.页面边距 + 右留白)
                            .padding(.top, 信息起点)
                        }
                        .frame(maxWidth: .infinity, minHeight: Mac沉浸布局.封面高度, alignment: .top)
                        .coordinateSpace(name: "Mac沉浸封面")
                        .onPreferenceChange(Mac沉浸取样框Key.self) { frames in
                            取样框 = frames.mapValues { $0.integral }
                        }

                        if let detail {
                            下方内容(detail)
                                .padding(.leading, Mac沉浸布局.页面边距 + 左留白)
                                .padding(.trailing, Mac沉浸布局.页面边距 + 右留白)
                                // 书架一直画到窗口边缘（包括悬浮 Sidebar 下面）
                                .environment(\.Mac书架外延, EdgeInsets(top: 0, leading: Mac沉浸布局.页面边距 + 左留白, bottom: 0, trailing: Mac沉浸布局.页面边距 + 右留白))
                        }
                    }
                    .padding(.bottom, 40)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .ignoresSafeArea(.container, edges: .horizontal)
            }
            .task(id: 取样请求(width: width, 图层高度: 图层高度, 过渡起点: 过渡起点, 视口: proxy.size)) {
                await 取样(width: width, 图层高度: 图层高度, 过渡起点: 过渡起点, 视口: proxy.size)
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .horizontal])
        .overlay(alignment: .bottom) {
            if 解除确认.isPromptVisible {
                Label("再次点按以解除模糊", systemImage: "hand.tap")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        .onDisappear { 解除确认.cancel() }
    }

    private func 封面比例(_ dims: [Int]?) -> CGFloat? {
        guard let dims, dims.count == 2, dims[0] > 0, dims[1] > 0 else { return nil }
        return CGFloat(dims[0]) / CGFloat(dims[1])
    }

    /// 模糊的封面连续点按两次显示（露骨封面只有在网站上开启敏感内容后才能这样显示）
    @ViewBuilder
    private var 封面解除区域: some View {
        if 封面模糊, 安全.method == .blurred, 安全.允许手动解除(sexual: 封面色情) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    解除确认.request(id: "hero-image") {
                        withAnimation(.easeInOut(duration: 0.28)) { 封面已解除 = true }
                    }
                }
                .accessibilityLabel("连按两次以解除模糊")
        }
    }

    // MARK: 主要信息（标题与简介两栏，等高）

    private var 主要信息: some View {
        HStack(alignment: .top, spacing: 16) {
            信息卡片
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if 有简介 || detail == nil {
                简介卡片
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var 信息卡片: some View {
        let style = 文字样式("metadata")
        let titleStyle = 文字样式("metadata.title")
        let 主标题 = 标题偏好.主标题(多语言标题, 默认: 默认标题)
        let 副标题 = 标题偏好.副标题(多语言标题, 默认: 默认标题)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    Mac标题文本(主标题, 基础大小: 22, 粗体: true, 日文字体: "HiraginoSans-W6")
                        .lineLimit(2)
                        .Mac沉浸文字(titleStyle.primary, titleStyle)
                        .textSelection(.enabled)
                    if let 副标题 {
                        Mac标题文本(副标题, 基础大小: 15)
                            .lineLimit(2)
                            .Mac沉浸文字(titleStyle.secondary, titleStyle)
                    }
                }
                .opacity(标题已确定 ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: 标题已确定)
                if let developers = detail?.developers, !developers.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(Array(developers.prefix(3).enumerated()), id: \.offset) { index, developer in
                            if index > 0 { Text(verbatim: "·") }
                            NavigationLink(value: Mac路由.视觉小说一览(.producer(id: developer.id, name: developer.name), 标题: developer.name)) {
                                Mac人名文本(name: developer.name, original: developer.original, 基础大小: 14)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .Mac沉浸文字(titleStyle.secondary, titleStyle)
                }
            }
            .Mac沉浸取样框("metadata.title")

            Spacer(minLength: 16)

            ZStack(alignment: .topLeading) {
                if let detail {
                    统计(detail)
                } else {
                    加载统计占位
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .Mac沉浸玻璃背景(外观, sample: style.sample, fallbackTint: 系统色调, 提亮材质: true, in: Mac圆角.卡片形状)
        .Mac沉浸取样框("metadata")
    }

    private var 加载统计占位: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
            GridRow {
                统计项("metadata.rating", "star", "8.5", 说明: "999人评分")
                统计项("metadata.release", "calendar", "2020-01-01", 说明: nil)
            }
            GridRow {
                统计项("metadata.length", "clock", "正在加载…", 说明: nil)
                统计项("metadata.status", "hammer", "正在加载…", 说明: nil)
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载…")
    }

    private func 统计(_ detail: 视觉小说详细信息) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
            GridRow {
                统计项("metadata.rating", "star", detail.rating.map { String(format: "%.1f", $0 / 10) }, 说明: detail.votecount.map { String(localized: "\($0)人评分") })
                统计项("metadata.release", "calendar", detail.released, 说明: nil)
            }
            GridRow {
                统计项("metadata.length", "clock", detail.length != nil || detail.length_minutes != nil ? detail.displayLength : nil, 说明: nil)
                if detail.devstatus != 0 {
                    统计项("metadata.status", "hammer", detail.displayDevStatus, 说明: nil)
                }
            }
        }
    }

    @ViewBuilder
    private func 统计项(_ key: String, _ symbol: String, _ value: String?, 说明: String?) -> some View {
        let style = 文字样式(key)
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .Mac沉浸文字(style.tertiary, style)
            Text(verbatim: value ?? "–")
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .Mac沉浸文字(style.primary, style)
            if let 说明 {
                Text(verbatim: 说明)
                    .font(.caption)
                    .Mac沉浸文字(style.secondary, style)
            }
        }
        .lineLimit(1)
        .Mac沉浸取样框(key)
    }

    /// 不在资料库里时“加入计划游玩”；已在资料库里时是状态菜单（编辑、移除）。
    @ViewBuilder
    private var 资料库按钮: some View {
        if let current = 资料库条目?.vndb?.primaryStatus ?? (资料库条目 != nil ? 用户列表筛选.planning : nil) {
            // 不在 Menu 本身挂 .disabled（即使是 false，工具栏里菜单的文字也不再随背景深浅变色），停用菜单里的各项
            Menu {
                Picker("状态", selection: Binding(get: { current }, set: { 修改状态($0) })) {
                    ForEach(用户列表筛选.allCases.filter { $0 != .all }) { Text(verbatim: $0.localizedTitle).tag($0) }
                }
                .pickerStyle(.inline)
                .disabled(正在修改)
                Divider()
                Button("编辑资料库", systemImage: "square.and.pencil") { 显示编辑 = true }
                // 与 iOS 相同：已在资料库中时可以添加游戏文件夹、运行视觉小说
                if 文件夹中心.记录(作品: vnID) != nil {
                    Button("运行视觉小说", systemImage: "play") { 运行视觉小说() }
                    Button("更改文件夹…", systemImage: "folder") { 显示文件夹选择 = true }
                } else {
                    Button("添加文件夹…", systemImage: "folder.badge.plus") { 显示文件夹选择 = true }
                }
                Button("从资料库中移除", systemImage: "trash", role: .destructive) { 移除() }
                    .disabled(正在修改)
            } label: {
                Label(current.localizedTitle, systemImage: current.symbolName)
                    .labelStyle(.titleAndIcon)
            }
        } else if library.已载入 || library.所有者 == nil {
            // 不在资料库里时也是菜单：选一个状态加入资料库。
            Menu {
                if library.所有者 == nil {
                    Text("请先在“账户”中登录Paper账户或任意平台账户。")
                } else {
                    ForEach(用户列表筛选.allCases.filter { $0 != .all }) { status in
                        Button(status.localizedTitle, systemImage: status.symbolName) { 修改状态(status) }
                            .disabled(正在修改)
                    }
                }
            } label: {
                if 正在修改 {
                    ProgressView().controlSize(.small)
                } else {
                    Label("添加到资料库", systemImage: "plus")
                }
            }
            // 显示菜单的小箭头：只有图标的按钮会和右边的“更多信息”合成一个胶囊，带箭头的菜单系统会自动分开（间隔和其他按钮之间相同）
        }
    }

    /// 运行视觉小说属于 PaperVN Senkou 的延迟免费功能（与 iOS 相同）。
    private func 运行视觉小说() {
        if senkou.已解锁 {
            打开运行窗口()
        } else {
            显示运行订阅 = true
        }
    }

    private func 打开运行窗口() {
        openWindow(id: Mac运行参数.窗口标识, value: Mac运行参数(vnID: vnID, 标题: 标题偏好.主标题(多语言标题, 默认: 默认标题).text))
    }

    /// “更多信息”（与 iOS 相同）：信息、开发商、制作人员、链接，以及共享、在VNDB中打开。
    private func 信息弹出(_ detail: 视觉小说详细信息) -> some View {
        let url = URL(string: "https://vndb.org/\(vnID)")!
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    信息区(detail)
                    if let developers = detail.developers, !developers.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("开发商").font(.title3.weight(.semibold))
                            ForEach(developers, id: \.id) { developer in
                                Button {
                                    显示信息 = false
                                    导航到 = .视觉小说一览(.producer(id: developer.id, name: developer.name), 标题: developer.name)
                                } label: {
                                    Mac人名文本(name: developer.name, original: developer.original, 基础大小: 15)
                                }
                                .buttonStyle(.link)
                            }
                        }
                    }
                    if let staff = detail.staff, !staff.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("制作人员").font(.title3.weight(.semibold))
                            制作人员表(staff)
                        }
                    }
                    if let links = detail.extlinks, !links.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("外部链接").font(.title3.weight(.semibold))
                            ForEach(links, id: \.url) { link in
                                if let url = URL(string: link.url) {
                                    Link(destination: url) {
                                        HStack(spacing: 10) {
                                            Image(systemName: "safari").frame(width: 20)
                                            Text(verbatim: link.displayName)
                                            Spacer(minLength: 8)
                                            Image(systemName: "arrow.up.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.blue)
                                    .padding(.vertical, 3)
                                }
                            }
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                ShareLink(item: url) { Label("共享", systemImage: "square.and.arrow.up") }
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("在VNDB中打开", systemImage: "safari")
                }
                Spacer()
                Button("完成") { 显示信息 = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 600)
    }

    /// 与 iOS 相同：没有标题，最多 5 行（连续空行合并、去掉结尾来源），右边是翻译按钮；
    /// 点按文字打开完整简介。“模糊视觉小说简介”打开、且没有标记为已游玩或抛弃时先模糊，点按后显示。
    private var 简介卡片: some View {
        let style = 文字样式("description")
        let textStyle = 文字样式("description.text")
        let original = detail?.cleanDescription ?? ""
        let shown = (显示原文 ? nil : 译文) ?? original
        let status = 资料库条目?.vndb?.primaryStatus
        let hidden = blurDescription && status != .finished && status != .dropped && !简介已解除模糊
        return ZStack(alignment: .topLeading) {
            if !shown.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    // 与 iOS 共用：合并连续空行，空行落在最后一行时提前结束，不留空行
                    简介预览文本视图(text: shown, lineLimit: 5, onTruncationChange: { 简介被截断 = $0 })
                        .font(.body)
                        .blur(radius: hidden ? 7 : 0)
                        .Mac沉浸文字(textStyle.primary, textStyle)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if hidden {
                                解除确认.request(id: "description") {
                                    withAnimation(.easeInOut(duration: 0.22)) { 简介已解除模糊 = true }
                                }
                            } else {
                                显示完整简介 = true
                            }
                        }
                        .Mac沉浸取样框("description.text")
                    if 译文 != nil {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { 显示原文.toggle() }
                        } label: {
                            Image(systemName: "translate")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(显示原文 ? textStyle.secondary : Color.blue)
                        .help(显示原文 ? "翻译视觉小说简介" : "显示视觉小说简介原文")
                    }
                }
            } else {
                简介预览文本视图(text: String(repeating: "正在加载", count: 96), lineLimit: 5)
                    .font(.body)
                    .opacity(0)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) {
            if !shown.isEmpty, 简介被截断, !hidden {
                Button("更多") { 显示完整简介 = true }
                    .buttonStyle(.plain)
                    .font(.callout.weight(.semibold))
                    .Mac沉浸文字(textStyle.primary, textStyle)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .Mac沉浸玻璃背景(外观, sample: style.sample, fallbackTint: 系统色调, 提亮材质: true, in: Mac圆角.卡片形状)
        .Mac沉浸取样框("description")
        .sheet(isPresented: $显示完整简介) {
            Mac完整简介(标题: 标题偏好.主标题(多语言标题, 默认: 默认标题).text, text: 简介预览文本处理.外部显示文本(shown))
        }
    }

    // MARK: 内联标签（与 iOS 相同：提亮材质胶囊、类别图标、最多两行，最后是“更多”）

    private var 内联标签: some View {
        let all = 全部标签
        let shown = Array(all.prefix(沉浸详情布局.常规内联标签上限))
        let style = 文字样式("tags")
        return 沉浸标签两行(spacing: 8, forcePlaceMoreButton: all.count > shown.count) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, tag in
                标签胶囊(tag, key: "tags.item.\(index)")
            }
            Button { 显示全部标签 = true } label: {
                HStack(spacing: 6) {
                    Text("更多").font(.caption.weight(.semibold))
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .Mac提亮材质背景(in: Capsule())
                .Mac沉浸文字(style.capsule, style)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看更多标签")
        }
        .Mac沉浸取样框("tags")
        .sheet(isPresented: $显示全部标签) {
            Mac全部标签(标签: all, 已显示剧透: $已显示剧透)
        }
    }

    /// 内联标签：剧透标签与色情标签按设置模糊（色情标签受限时不显示）。
    private var 全部标签: [视觉小说标签] {
        (detail?.sortedTags ?? []).filter { $0.lie != true && $0.rating > 0 && !安全.色情标签需要限制($0.isAdultContent) }
    }

    private func 标签胶囊(_ tag: 视觉小说标签, key: String) -> some View {
        let style = 文字样式(key)
        let setting = 剧透标签模糊设置(rawValue: spoilerTagBlurLevel) ?? .majorOnly
        let blurred = setting.shouldBlur(spoilerLevel: tag.spoiler) && !已显示剧透
        let category = 视觉小说标签类别样式(category: tag.category)
        let name = VNDB标签人工翻译.界面译文(for: tag) ?? tag.name
        let capsule = HStack(spacing: 6) {
            Image(systemName: category.systemImage)
                .font(.caption2.weight(.bold))
                .foregroundStyle(category.color)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .Mac沉浸文字(style.capsule, style)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .Mac提亮材质背景(in: Capsule())
        .Mac沉浸取样框(key)
        .blur(radius: blurred ? 5 : 0)
        .contentShape(Capsule())
        return Group {
            if blurred {
                // 点按模糊的剧透标签显示全部剧透
                capsule.onTapGesture {
                    解除确认.request(id: "tags") {
                        withAnimation(.easeInOut(duration: 0.22)) { 已显示剧透 = true }
                    }
                }
            } else {
                NavigationLink(value: Mac路由.视觉小说一览(.tag(id: tag.id, name: name), 标题: name)) { capsule }
                    .buttonStyle(.plain)
            }
        }
    }

    // MARK: 下方内容

    @ViewBuilder
    private func 下方内容(_ detail: 视觉小说详细信息) -> some View {
        if let shots = detail.screenshots, !shots.isEmpty {
            Mac分区("截屏") {
                Mac横向书架 {
                    ForEach(shots) { shot in
                        Button { 查看截屏 = shot } label: {
                            Mac安全图片(
                                shot.url ?? shot.thumbnail,
                                sexual: shot.sexual,
                                violence: shot.violence,
                                按视觉小说截屏规则: true
                            )
                                .frame(width: 300, height: 184)
                                .clipShape(Mac圆角.卡片形状)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        // 与 iPad 相同：角色、系列、相关都是媒体卡片书架
        let groups = 视觉小说角色声优分组.合并(detail.va ?? [])
        if !groups.isEmpty {
            Mac分区("角色") {
                Mac横向书架 {
                    ForEach(groups) { group in
                        let character = group.primary.character
                        NavigationLink(value: Mac路由.角色(.init(id: character.id, 名字: character.name, 原名: character.original, 图片: character.image, 声优: group.relationships))) {
                            Mac媒体卡片(
                                图片: character.image?.url, 色情: character.image?.sexual, 暴力: character.image?.violence,
                                标题: Mac媒体卡片.人名(character.name, original: character.original, 偏好: staffNameLang),
                                说明: 人物名称工具.显示名称(name: group.primary.staff.name, original: group.primary.staff.original, 偏好: staffNameLang)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        let relations = (detail.relations ?? []).filter {
            !$0.id.isEmpty && $0.id != vnID && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if !relations.isEmpty {
            Mac分区("系列") {
                Mac横向书架 {
                    ForEach(relations, id: \.id) { relation in
                        NavigationLink(value: Mac路由.视觉小说(.init(
                            id: relation.id, 标题: relation.title, 多语言标题: relation.titles,
                            封面: relation.image?.url, 封面色情: relation.image?.sexual, 封面暴力: relation.image?.violence
                        ))) {
                            Mac媒体卡片(
                                图片: relation.image?.url, 色情: relation.image?.sexual, 暴力: relation.image?.violence,
                                标题: Mac媒体卡片.作品标题(标题偏好.主标题(relation.titles, 默认: relation.title)),
                                说明: relation.relationTitle
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        // 按这部作品推荐的视觉小说（作品推荐中心），已经在“系列”里的不重复显示
        let relationIDs = Set(relations.map(\.id))
        let recommendations = 相关推荐.filter { !relationIDs.contains($0.id) }
        if !recommendations.isEmpty {
            Mac分区("相关") {
                Mac横向书架 {
                    ForEach(recommendations) { vn in
                        NavigationLink(value: Mac路由.视觉小说(vn.Mac入口)) {
                            Mac媒体卡片(
                                图片: vn.image?.url, 色情: vn.image?.sexual, 暴力: vn.image?.violence,
                                标题: Mac媒体卡片.作品标题(标题偏好.主标题(vn.详情多语言标题, 默认: vn.title))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func 制作人员表(_ staff: [视觉小说制作人员]) -> some View {
        let groups = Dictionary(grouping: staff, by: \.roleGroupKey)
            .sorted { ($0.value.first?.roleSortOrder ?? 99) < ($1.value.first?.roleSortOrder ?? 99) }
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(groups, id: \.key) { _, members in
                GridRow {
                    Text(verbatim: members[0].roleTitle)
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    Mac流式布局(间距: 4, 行距: 4) {
                        ForEach(Array(members.enumerated()), id: \.offset) { index, member in
                            HStack(spacing: 0) {
                                Button {
                                    显示信息 = false
                                    导航到 = .视觉小说一览(.staff(id: member.id, name: member.name), 标题: member.name)
                                } label: {
                                    Mac人名文本(name: member.name, original: member.original, 基础大小: 15)
                                }
                                .buttonStyle(.link)
                                if index < members.count - 1 { Text(verbatim: "、").foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
        }
        .font(.callout)
    }

    private func 信息区(_ detail: 视觉小说详细信息) -> some View {
        var rows: [Mac信息表.行] = []
        if let languages = detail.languages, !languages.isEmpty {
            rows.append(.init(名称: String(localized: "语言"), 值: languages.map { VNDB显示工具.语言名称($0) }.joined(separator: "、")))
        }
        if let platforms = detail.platforms, !platforms.isEmpty {
            rows.append(.init(名称: String(localized: "平台"), 值: platforms.map { VNDB显示工具.平台名称($0) }.joined(separator: "、")))
        }
        if let aliases = detail.aliases, !aliases.isEmpty {
            rows.append(.init(名称: String(localized: "别名"), 值: aliases.joined(separator: "、")))
        }
        rows.append(.init(名称: "VNDB", 值: detail.id))
        return VStack(alignment: .leading, spacing: 12) {
            Text("信息").font(.title3.weight(.semibold))
            Mac信息表(行们: rows)
        }
    }

    // MARK: 资料库

    private func 修改状态(_ status: 用户列表筛选) {
        正在修改 = true
        Task {
            defer { 正在修改 = false }
            do {
                try await Mac资料库操作.修改视觉小说状态(vnID: vnID, 为: status, 现有标签: 资料库条目?.vndb?.labels ?? [], token: auth.token)
            } catch {
                资料库错误 = error.localizedDescription
            }
        }
    }

    private func 移除() {
        guard let entry = 资料库条目 else { return }
        正在修改 = true
        Task {
            defer { 正在修改 = false }
            do { try await Mac资料库操作.删除(entry, token: auth.token) } catch { 资料库错误 = error.localizedDescription }
        }
    }

    // MARK: 取样与载入

    private func 取样请求(width: CGFloat, 图层高度: CGFloat, 过渡起点: CGFloat, 视口: CGSize) -> 沉浸封面文字取样请求? {
        guard 封面.可以取样, let url = 封面.url, !封面隐藏, width > 0 else { return nil }
        return 沉浸封面文字取样请求(
            url: url,
            layout: .visualNovel,
            background: colorScheme == .dark ? .dark : .light,
            gradient: .常规取样(transitionStart: 过渡起点),
            itemCounts: ["tags": 标签.count],
            geometry: 沉浸封面文字取样几何(
                imageSize: CGSize(width: width, height: 图层高度),
                regions: 取样框,
                viewportSize: 视口,
                contentOffsetY: -60
            )
        )
    }

    private func 取样(width: CGFloat, 图层高度: CGFloat, 过渡起点: CGFloat, 视口: CGSize) async {
        guard let request = 取样请求(width: width, 图层高度: 图层高度, 过渡起点: 过渡起点, 视口: 视口) else {
            if 封面隐藏 || 封面地址 == nil { 取样结果 = [:] }
            return
        }
        // 排版稳定后再取样
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let results = await 沉浸封面文字分析缓存.shared.textSamplesAsync(for: request)
        guard !Task.isCancelled, !results.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.28)) { 取样结果 = results }
    }

    private func 载入(强制: Bool) async {
        if detail == nil { detail = VNDB服务.shared.loadCachedVNDetail(vnID: vnID) }
        guard 强制 || detail == nil || !正在载入 else { return }
        正在载入 = true
        错误 = nil
        defer { 正在载入 = false }
        do {
            detail = try await 探索自动重试 { try await VNDB服务.shared.fetchVNDetail(vnID: vnID, forceRefresh: 强制) }
        } catch is CancellationError {
        } catch {
            if detail == nil { 错误 = error.localizedDescription }
        }
    }
}


/// 全部标签：按类别分组，剧透标签模糊，点按打开这个标签的作品一览。
private struct Mac全部标签: View {
    let 标签: [视觉小说标签]
    @Binding var 已显示剧透: Bool
    @AppStorage(App设置键.spoilerTagBlurLevel) private var spoilerTagBlurLevel = 剧透标签模糊设置.majorOnly.rawValue
    @Environment(\.dismiss) private var dismiss

    /// 内容、技术、色情的顺序
    private var 分组: [(key: String, value: [视觉小说标签])] {
        func order(_ key: String) -> Int {
            switch key {
            case "cont": 0
            case "tech": 1
            default: 2
            }
        }
        let grouped = Dictionary(grouping: 标签) { (tag: 视觉小说标签) -> String in tag.category ?? "" }
        return grouped.sorted { order($0.key) < order($1.key) }
    }

    var body: some View {
        let setting = 剧透标签模糊设置(rawValue: spoilerTagBlurLevel) ?? .majorOnly
        let groups = 分组
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(groups, id: \.key) { key, tags in
                        let category = 视觉小说标签类别样式(category: key)
                        VStack(alignment: .leading, spacing: 10) {
                            Label(category.title, systemImage: category.systemImage)
                                .font(.headline)
                                .foregroundStyle(category.color)
                            Mac流式布局(间距: 6, 行距: 6) {
                                ForEach(tags, id: \.id) { tag in
                                    let name = VNDB标签人工翻译.界面译文(for: tag) ?? tag.name
                                    let blurred = setting.shouldBlur(spoilerLevel: tag.spoiler) && !已显示剧透
                                    Mac标签胶囊(text: name, 模糊: blurred)
                                        .onTapGesture { if blurred { 已显示剧透 = true } }
                                }
                            }
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                if 标签.contains(where: { setting.shouldBlur(spoilerLevel: $0.spoiler) }) {
                    Toggle("显示剧透", isOn: $已显示剧透)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 520)
    }
}

