import SwiftUI

/// 动画、漫画与轻小说属于 PaperVN Senkou：未解锁时显示订阅页面。
struct Mac作品详情门控: View {
    let target: 作品详情目标
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    var body: some View {
        if senkou.已解锁 {
            Mac作品详情(目标: target)
        } else if senkou.已确认 {
            MacSenkou订阅页面()
                .navigationTitle(target.标题)
        } else {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { _ = await senkou.确认解锁() }
        }
    }
}

/// 动画、漫画与轻小说的详情（沉浸，与视觉小说详情同一套样式）：封面铺在顶部并渐隐进整页的模糊底图，
/// 标题与简介放在压住封面底部的玻璃卡片上，文字颜色按封面取样，下面是角色、主题曲、制作人员、系列等玻璃卡片。
/// MAL 与 AniList 的数据合在一起，Bangumi 补上中文名与评分（作品详情服务）。
struct Mac作品详情: View {
    let 目标: 作品详情目标

    @EnvironmentObject private var myAnimeListAccount: MyAnimeList账户
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var library = 本地资料库.shared
    @StateObject private var 封面 = Mac沉浸封面()
    @StateObject private var 解除确认 = 模糊解除确认器()
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全
    @AppStorage(沉浸详情外观.设置键) private var 已存外观: 沉浸详情外观 = .clear

    @State private var detail: 作品详细信息?
    @State private var 正在载入 = false
    @State private var 错误: String?
    @State private var 正在保存 = false
    @State private var 资料库错误: String?
    @State private var 编辑限制: PaperVNSync中心.资料库编辑限制?
    @State private var 显示编辑 = false
    @State private var 显示全部标签 = false
    @State private var 显示完整简介 = false
    @State private var 简介被截断 = false
    @State private var 封面已解除 = false
    @State private var 取样框: [String: CGRect] = [:]
    @State private var 取样结果: [String: 沉浸玻璃文字取样结果] = [:]
    @State private var 安全区框 = CGRect.zero
    @State private var 显示信息 = false
    @State private var 相关推荐: [作品搜索结果] = []
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji
    @AppStorage(App设置键.descriptionTranslationLanguage) private var targetLanguage: 简介翻译语言 = .simplifiedChinese
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false

    init(目标: 作品详情目标) {
        self.目标 = 目标
        _detail = State(initialValue: 作品详情服务.shared.已缓存详情(目标: 目标))
    }

    private var entry: 本地资料库条目? {
        library.条目(id: 目标.作品键)
    }

    private var 类型: 作品类型 {
        detail?.类型 ?? entry?.类型 ?? 目标.类型 ?? (目标.kind == .anime ? .anime : .manga)
    }

    /// 与 iOS 相同：资料库和列表带来的标题优先，再按后台“作品标题”替换。
    private var 多语言标题: [用户多语言标题] {
        let merged = 作品多语言标题.合并([entry?.多语言标题 ?? [], 目标.多语言标题 ?? [], detail?.多语言标题 ?? []])
        return 作品标题覆盖.shared.应用(merged, 作品键: entry?.id ?? 目标.作品键, 类型: 类型) ?? merged
    }

    private var 默认标题: String { entry?.标题 ?? detail?.标题 ?? 目标.标题 }

    /// 与 iOS 相同：各语言的标题已经有了（详情读完，或者资料库、列表里带着）才显示标题，
    /// 免得先显示英文或罗马字标题、读完后又换掉
    private var 标题已确定: Bool {
        detail != nil || !(entry?.多语言标题 ?? []).isEmpty || !(目标.多语言标题 ?? []).isEmpty
    }
    private var 外观: 沉浸详情外观 { 已存外观.平台生效值 }
    /// 和 iOS 一样以列表里的封面为准：资料库、搜索结果里看到的是哪张图，详情页就显示哪张，不会读完详情后换成另一张。
    /// 列表里的是 MAL 的封面（太小，见 作品封面）时等详情读完，用详情里的封面。
    private var 封面地址: URL? {
        let list = 目标.封面 ?? entry?.封面地址
        let value: String? = if 作品封面.是MAL图片(list) {
            detail == nil && 错误 == nil ? nil : 作品封面.选择([detail?.封面, list])
        } else {
            list ?? detail?.封面
        }
        return value.flatMap(URL.init(string:))
    }

    /// 成人作品的封面按色情内容限制（这些平台的封面没有逐张评分）
    private var 封面需要限制: Bool {
        detail?.标签.contains(where: \.是成人) == true && 安全.色情标签需要限制(true)
    }
    private var 封面隐藏: Bool { 封面需要限制 && 安全.method == .hidden }
    private var 封面模糊: Bool { 封面需要限制 && !封面隐藏 && !封面已解除 }
    private var 当前简介文本: String? { detail?.简介文本信息(目标语言: targetLanguage.rawValue)?.文本 }
    private var 有简介: Bool { 当前简介文本?.isEmpty == false }

    /// 与 iOS 相同：类型标签在前，再是不剧透、非成人的标签，按显示名称去重
    private var 显示标签: [String] {
        guard let detail else { return [] }
        return Self.去重(detail.类型标签 + detail.标签.filter { !$0.是剧透 && !$0.是成人 }.map(\.名称))
    }

    private var 剧透标签: [String] {
        guard let detail else { return [] }
        let shown = Set(显示标签.map { $0.lowercased() })
        return Self.去重(detail.标签.filter { $0.是剧透 || ($0.是成人 && !安全.色情标签需要限制(true)) }.map(\.名称))
            .filter { !shown.contains($0.lowercased()) }
    }

    private var 内联标签: [String] { Array(显示标签.prefix(沉浸详情布局.常规内联标签上限)) }

    private static func 去重(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert(AniList标签.显示名称($0).lowercased()).inserted }
    }

    private func 文字样式(_ key: String) -> 沉浸详情文字样式 {
        沉浸详情文字样式(appearance: 外观, sample: 取样结果[key], fallbackColorScheme: colorScheme)
    }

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
        // 标题已经在页面里，窗口工具栏不再重复显示
        .navigationTitle(标题偏好.主标题(多语言标题, 默认: 默认标题).text)
        .toolbar(removing: .title)
        .toolbar {
            // 与 iOS 相同：资料库按钮，然后是“更多信息”。放在工具栏右边：这个页面不显示标题，
            // 不加弹性间隔时按钮会紧挨着返回按钮排在左边；两个按钮之间不另加间隔
            ToolbarSpacer(.flexible)
            ToolbarItem { 资料库按钮 }
            ToolbarItem {
                Button { 显示信息 = true } label: { Label("更多信息", systemImage: "info.circle") }
                    .buttonBorderShape(.circle)
                    .disabled(detail == nil)
            }
        }
        .sheet(isPresented: $显示信息) {
            if let detail { Mac作品更多信息(detail: detail, 类型: 类型) }
        }
        .task(id: 目标) { await 载入(强制: false) }
        .onChange(of: targetLanguage) { _, newLanguage in
            guard 类型 == .anime else { return }
            let needsAnnict = newLanguage == .japanese && detail?.各来源简介[.annict] == nil
            let needsTMDB = TMDB配置.isConfigured
                && detail?.TMDB路径 != nil
                && detail?.各来源简介[.tmdb]?.语言 != newLanguage.tmdbLanguageCode
            guard needsAnnict || needsTMDB else { return }
            Task { await 载入(强制: false) }
        }
        .task(id: 相关推荐编号) { await 载入相关推荐() }
        .task(id: 封面地址) { await 封面.载入(封面隐藏 ? nil : 封面地址) }
        .无法编辑资料库提示($编辑限制)
        .sheet(isPresented: $显示编辑) {
            if let entry { Mac作品资料库编辑(entry: entry, 标题: 标题偏好.主标题(多语言标题, 默认: 默认标题).text) }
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
            let width = proxy.size.width
            let 整页 = proxy.frame(in: .global)
            let 左留白 = max(0, 安全区框.minX - 整页.minX)
            let 右留白 = max(0, 整页.maxX - 安全区框.maxX)
            let 延伸 = 封面地址 == nil ? 0 : Mac沉浸布局.信息区延伸(有简介: detail == nil || 有简介, 有标签: detail == nil || !内联标签.isEmpty)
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
                            Color.clear
                                .frame(height: 1)
                                .overlay(alignment: .top) {
                                    Mac沉浸封面图层(
                                        图片: 封面.图片, 源图: 封面.源图, 图片键: 封面.图片键,
                                        宽高比: 封面.宽高比,
                                        宽度: width, 高度: 图层高度, 过渡起点: 过渡起点,
                                        限制: 封面模糊, 隐藏: 封面隐藏
                                    )
                                }
                            封面解除区域
                                .frame(height: 信息起点)
                            VStack(alignment: .leading, spacing: 沉浸详情布局.主要信息间距) {
                                主要信息
                                if !内联标签.isEmpty { 内联标签视图 }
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
                                .environment(\.Mac书架外延, EdgeInsets(top: 0, leading: Mac沉浸布局.页面边距 + 左留白, bottom: 0, trailing: Mac沉浸布局.页面边距 + 右留白))
                        }

                        let recommendations = 显示的相关推荐(detail)
                        if !recommendations.isEmpty {
                            Mac分区("相关") {
                                Mac横向书架 {
                                    ForEach(recommendations) { work in
                                        NavigationLink(value: work.Mac路由值) {
                                            Mac媒体卡片(
                                                图片: work.封面,
                                                标题: Mac媒体卡片.作品标题(标题偏好.主标题(作品标题覆盖.shared.应用(work.多语言标题, 作品键: work.作品键, 类型: work.类型), 默认: work.标题))
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.leading, Mac沉浸布局.页面边距 + 左留白)
                            .padding(.trailing, Mac沉浸布局.页面边距 + 右留白)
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

    @ViewBuilder
    private var 封面解除区域: some View {
        if 封面模糊, 安全.method == .blurred, 安全.允许手动解除(sexual: nil) {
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

    // MARK: 主要信息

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
                if let detail, !detail.制作.isEmpty || !detail.连载.isEmpty {
                    Text(verbatim: (detail.制作 + detail.连载).prefix(3).joined(separator: " · "))
                        .font(.system(size: 14))
                        .lineLimit(1)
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
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
            GridRow {
                统计项("metadata.rating", "chart.bar.xaxis", "评分", "8.50（999人评分）")
                统计项("metadata.length", "clock", "篇幅", "正在加载…")
            }
            GridRow {
                统计项("metadata.release", "calendar", 类型 == .anime ? "放送开始" : "连载开始", "正在加载…")
                统计项("metadata.status", "checkmark.circle", 类型 == .anime ? "放送状态" : "连载状态", "正在加载…")
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载…")
    }

    /// 与 iOS 相同：评分（按“评分来源”设置算人数，AniList 只有人气不计入）、篇幅、开始日期、状态
    private func 统计(_ detail: 作品详细信息) -> some View {
        let platforms = 评分设置.已选平台(detail.类型)
        let votes = [
            platforms.contains(.myAnimeList) && detail.MAL评分 != nil ? detail.MAL评分人数 : nil,
            platforms.contains(.bangumi) && detail.Bangumi评分 != nil ? detail.Bangumi评分人数 : nil,
            platforms.contains(.tmdb) && detail.TMDB评分 != nil ? detail.TMDB评分人数 : nil,
        ].compactMap { $0 }
        let voteText = votes.isEmpty ? nil : String(localized: "\(votes.reduce(0, +))人评分")
        let rating = detail.综合评分.map { score in
            let value = String(format: "%.2f", score.分数)
            return voteText.map { "\(value)（\($0)）" } ?? value
        }
        return Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
            GridRow {
                统计项("metadata.rating", "chart.bar.xaxis", "评分", rating ?? String(localized: "未知"))
                统计项("metadata.length", "clock", "篇幅", Self.篇幅(detail) ?? String(localized: "未知"))
            }
            GridRow {
                统计项("metadata.release", "calendar", detail.kind == .anime ? "放送开始" : "连载开始", detail.开始日期 ?? String(localized: "未知"))
                统计项("metadata.status", "checkmark.circle", detail.kind == .anime ? "放送状态" : "连载状态", detail.状态.flatMap(Self.发行状态) ?? String(localized: "未知"))
            }
        }
    }

    private func 统计项(_ key: String, _ icon: String, _ title: LocalizedStringKey, _ text: String) -> some View {
        let style = 文字样式(key)
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .frame(width: 15, height: 17)
                .Mac沉浸文字(style.secondary, style)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.caption2.weight(.medium))
                    .Mac沉浸文字(style.tertiary, style)
                Text(verbatim: text)
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .Mac沉浸文字(style.primary, style)
            }
        }
        .Mac沉浸取样框(key)
    }

    private static func 篇幅(_ detail: 作品详细信息) -> String? {
        if detail.kind == .anime {
            switch (detail.集数, detail.单集分钟) {
            case let (episodes?, minutes?): return String(localized: "\(episodes)话 × \(minutes)分钟")
            case let (episodes?, nil): return String(localized: "动画话数", defaultValue: "\(episodes)话")
            default: return nil
            }
        }
        let parts = [
            detail.卷数.map { String(localized: "\($0)卷") },
            detail.话数.map { String(localized: "\($0)话") },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func 发行状态(_ value: String) -> String? {
        switch value {
        case "finished_airing", "finished": String(localized: "已完结")
        case "currently_airing": String(localized: "放送中")
        case "currently_publishing": String(localized: "连载中")
        case "not_yet_aired", "not_yet_published": String(localized: "未开始")
        case "on_hiatus": String(localized: "休刊")
        case "discontinued": String(localized: "已中止")
        default: nil
        }
    }

    private var 简介卡片: some View {
        let style = 文字样式("description")
        let textStyle = 文字样式("description.text")
        let text = 当前简介文本 ?? ""
        return ZStack(alignment: .topLeading) {
            if !text.isEmpty {
                简介预览文本视图(text: text, lineLimit: 5, onTruncationChange: { 简介被截断 = $0 })
                    .font(.body)
                    .Mac沉浸文字(textStyle.primary, textStyle)
                    .contentShape(Rectangle())
                    .onTapGesture { 显示完整简介 = true }
                    .Mac沉浸取样框("description.text")
            } else {
                简介预览文本视图(text: String(repeating: "正在加载", count: 96), lineLimit: 5)
                    .font(.body)
                    .opacity(0)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomTrailing) {
            if !text.isEmpty, 简介被截断 {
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
            Mac完整简介(标题: 标题偏好.主标题(多语言标题, 默认: 默认标题).text, text: 简介预览文本处理.外部显示文本(text))
        }
    }

    // MARK: 内联标签（与 iOS 相同：提亮材质胶囊、最多两行，最后是“更多”）

    private var 内联标签视图: some View {
        let style = 文字样式("tags")
        let tags = 内联标签
        let hasMore = 显示标签.count > tags.count || !剧透标签.isEmpty
        return 沉浸标签两行(spacing: 8, forcePlaceMoreButton: hasMore) {
            ForEach(Array(tags.enumerated()), id: \.element) { index, tag in
                let itemStyle = 文字样式("tags.item.\(index)")
                Text(verbatim: AniList标签.显示名称(tag))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .Mac沉浸文字(itemStyle.capsule, itemStyle)
                    .Mac提亮材质背景(in: Capsule())
                    .Mac沉浸取样框("tags.item.\(index)")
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
            Mac作品全部标签(标签: 显示标签, 剧透标签: 剧透标签)
        }
    }

    // MARK: 资料库（工具栏，与视觉小说详情相同）

    @ViewBuilder
    private var 资料库按钮: some View {
        if let entry {
            // 不在 Menu 本身挂 .disabled（即使是 false，工具栏里菜单的文字也不再随背景深浅变色），停用菜单里的各项
            Menu {
                Picker("状态", selection: Binding(get: { entry.状态 }, set: { if let status = $0 { 修改(entry, status) } })) {
                    ForEach(资料库状态.allCases) { status in
                        Text(verbatim: status.localizedTitle(for: entry.类型)).tag(Optional(status))
                    }
                }
                .pickerStyle(.inline)
                .disabled(正在保存)
                Divider()
                Button("编辑资料库", systemImage: "square.and.pencil") {
                    编辑限制 = PaperVNSync中心.shared.需要登录才能编辑(类型)
                    if 编辑限制 == nil { 显示编辑 = true }
                }
                Button("从资料库中移除", systemImage: "trash", role: .destructive) { 移除(entry) }
                    .disabled(正在保存)
            } label: {
                if let status = entry.状态 {
                    Label(status.localizedTitle(for: entry.类型), systemImage: status.symbolName)
                        .labelStyle(.titleAndIcon)
                } else {
                    Label("资料库", systemImage: "square.stack")
                        .labelStyle(.titleAndIcon)
                }
            }
        } else if library.已载入 || library.所有者 == nil {
            // 不在资料库里时也是菜单：选一个状态加入资料库。
            Menu {
                if library.所有者 == nil {
                    Text("请先在“账户”中登录Paper账户或任意平台账户。")
                } else {
                    ForEach(资料库状态.allCases) { status in
                        Button(status.localizedTitle(for: 类型), systemImage: status.symbolName) { 加入(状态: status) }
                            .disabled(正在保存)
                    }
                }
            } label: {
                if 正在保存 {
                    ProgressView().controlSize(.small)
                } else {
                    Label("添加到资料库", systemImage: "plus")
                }
            }
            // 显示菜单的小箭头：只有图标的按钮会和右边的“更多信息”合成一个胶囊，带箭头的菜单系统会自动分开（间隔和其他按钮之间相同）
        }
    }

    private func 加入(状态 status: 资料库状态) {
        编辑限制 = PaperVNSync中心.shared.需要登录才能编辑(类型)
        guard 编辑限制 == nil else { return }
        正在保存 = true
        var entry = 本地资料库条目(id: 目标.作品键, 类型: 类型, 平台ID: 目标.平台ID, 标题: detail?.标题 ?? 目标.标题, 加入时间: .now)
        entry.状态 = status
        entry.封面地址 = 目标.封面 ?? detail?.封面
        entry.日文标题 = detail?.日文标题
        entry.多语言标题 = detail?.多语言标题
        entry.总数 = 类型 == .anime ? detail?.集数 : detail?.话数
        entry.总卷数 = 类型 == .anime ? nil : detail?.卷数
        Task {
            defer { 正在保存 = false }
            do { try await PaperVNSync中心.shared.添加(entry) } catch { 资料库错误 = error.localizedDescription }
        }
    }

    private func 修改(_ entry: 本地资料库条目, _ status: 资料库状态) {
        编辑限制 = PaperVNSync中心.shared.需要登录才能编辑(类型)
        guard 编辑限制 == nil else { return }
        Task {
            do { try await PaperVNSync中心.shared.修改(entry, 状态: status) } catch { 资料库错误 = error.localizedDescription }
        }
    }

    private func 移除(_ entry: 本地资料库条目) {
        编辑限制 = PaperVNSync中心.shared.需要登录才能编辑(类型)
        guard 编辑限制 == nil else { return }
        Task {
            do { try await PaperVNSync中心.shared.删除(entry) } catch { 资料库错误 = error.localizedDescription }
        }
    }

    // MARK: 下方内容（与 iPad 相同：标题加书架，不放卡片；制作人员、信息和链接在“更多信息”里）

    @ViewBuilder
    private func 下方内容(_ detail: 作品详细信息) -> some View {
        if !detail.角色.isEmpty {
            Mac分区("角色") {
                Mac横向书架 {
                    ForEach(detail.角色) { character in
                        // 角色来自 AniList，点按打开角色详情（出场作品与声优，与 iOS 相同）
                        NavigationLink(value: Mac路由.AniList人物(AniList人物(
                            种类: .角色, anilistID: character.id, 名字: character.名字,
                            原名: character.原名, 图片: character.图片, 作品: nil
                        ))) {
                            Mac媒体卡片(
                                图片: character.图片,
                                标题: Mac媒体卡片.人名(character.名字, original: character.原名, 偏好: staffNameLang),
                                说明: character.声优.map { 人物名称工具.显示名称(name: $0, original: character.声优原名, 偏好: staffNameLang) }
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        if !detail.主题曲.isEmpty {
            Mac分区("主题曲") { Mac主题曲列表(主题曲: detail.主题曲) }
        }

        if !detail.相关.isEmpty {
            Mac分区("系列") {
                Mac横向书架 {
                    ForEach(detail.相关) { related in
                        let target = 作品详情目标(kind: related.kind, malID: related.malID, 标题: related.标题, 封面: related.封面, 多语言标题: related.多语言标题)
                        NavigationLink(value: Mac路由.作品(target)) {
                            Mac媒体卡片(
                                图片: related.封面,
                                标题: Mac媒体卡片.作品标题(标题偏好.主标题(related.多语言标题, 默认: related.标题)),
                                说明: related.关系
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// 与 iOS 相同：打开页面时即可从 `目标` 构造候选编号，无需等待完整详情返回。
    private var 相关推荐编号: [String] {
        let type = 类型
        let malID = 目标.malID > 0 ? 目标.malID : (detail?.malID ?? 0)
        var keys = malID > 0 ? 作品推荐模型.候选编号(条目ID: "", 类型: type, malID: malID) : []
        keys += 作品推荐模型.候选编号(条目ID: 目标.作品键, 类型: type, malID: nil)
        return keys
    }

    private func 载入相关推荐() async {
        let keys = 相关推荐编号
        guard !keys.isEmpty else { return }
        let items = await 作品推荐中心.shared.相关推荐(作品: keys, 类型: 类型, 包含成人内容: !contentFilterEnabled)
        guard !Task.isCancelled else { return }
        相关推荐 = items.compactMap { if case .作品(let work) = $0 { work } else { nil } }
    }

    private func 显示的相关推荐(_ detail: 作品详细信息?) -> [作品搜索结果] {
        let relatedIDs = Set((detail?.相关 ?? []).map(\.id))
        return 相关推荐.filter { $0.malID == 0 || !relatedIDs.contains("\($0.详情目标.kind.rawValue):\($0.malID)") }
    }

    // MARK: 取样与载入

    private func 取样请求(width: CGFloat, 图层高度: CGFloat, 过渡起点: CGFloat, 视口: CGSize) -> 沉浸封面文字取样请求? {
        guard 封面.可以取样, let url = 封面.url, !封面隐藏, width > 0 else { return nil }
        return 沉浸封面文字取样请求(
            url: url,
            layout: .visualNovel,
            background: colorScheme == .dark ? .dark : .light,
            gradient: .常规取样(transitionStart: 过渡起点),
            itemCounts: ["tags": 内联标签.count],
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
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let results = await 沉浸封面文字分析缓存.shared.textSamplesAsync(for: request)
        guard !Task.isCancelled, !results.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.28)) { 取样结果 = results }
    }

    private func 载入(强制: Bool) async {
        正在载入 = true
        错误 = nil
        defer { 正在载入 = false }
        let token = 目标.malID > 0 && myAnimeListAccount.isLoggedIn ? try? await myAnimeListAccount.validAccessToken() : nil
        do {
            detail = 目标.malID > 0
                ? try await 作品详情服务.shared.详情(kind: 目标.kind, malID: 目标.malID, accessToken: token, forceRefresh: 强制)
                : try await 作品详情服务.shared.详情(
                    kind: 目标.kind, aniListID: 目标.aniListID, bangumiID: 目标.bangumiID,
                    bangumiToken: try? await PaperVNSync中心.shared.bangumi?.validAccessToken(), forceRefresh: 强制
                )
        } catch is CancellationError {
        } catch {
            if detail == nil { 错误 = error.localizedDescription }
        }
    }
}

/// 全部标签：剧透与成人标签单独列出，默认模糊，点按“显示”后显示
private struct Mac作品全部标签: View {
    let 标签: [String]
    let 剧透标签: [String]
    @State private var 显示剧透 = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Mac流式布局 {
                        ForEach(标签, id: \.self) { Mac标签胶囊(text: AniList标签.显示名称($0)) }
                    }
                    if !剧透标签.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("剧透").font(.headline)
                                Spacer()
                                Toggle("显示剧透", isOn: $显示剧透).toggleStyle(.checkbox)
                            }
                            Mac流式布局 {
                                ForEach(剧透标签, id: \.self) { Mac标签胶囊(text: AniList标签.显示名称($0), 模糊: !显示剧透) }
                            }
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("标签")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .frame(minWidth: 520, minHeight: 420)
    }
}


/// 主题曲：曲名、演唱、类型，有 Apple Music 链接时可以打开。
/// 和 iOS 一样放在一张卡片里，歌曲之间有分隔线；卡片圆角和 Mac 版其他卡片一致。
/// 窗口宽（卡片宽于 720 点）并且不止一首时分成左右两列。
private struct Mac主题曲列表: View {
    let 主题曲: [动画主题曲]
    @State private var 宽度: CGFloat = 0

    private static let 图标宽度: CGFloat = 20
    private static let 内边距: CGFloat = 14
    private static let 双列最小宽度: CGFloat = 720

    private var 双列: Bool { 主题曲.count > 1 && 宽度 >= Self.双列最小宽度 }

    var body: some View {
        Group {
            if 双列 {
                let 左列数 = (主题曲.count + 1) / 2
                HStack(alignment: .top, spacing: 0) {
                    列(Array(主题曲.prefix(左列数)))
                        .padding(.trailing, Self.内边距)
                    Divider()
                    列(Array(主题曲.dropFirst(左列数)))
                        .padding(.leading, Self.内边距)
                }
            } else {
                列(主题曲)
            }
        }
        .padding(.horizontal, Self.内边距)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: Mac圆角.卡片形状)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { 宽度 = $0 }
    }

    private func 列(_ songs: [动画主题曲]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                行(song)
                if index < songs.count - 1 {
                    Divider().padding(.leading, Self.图标宽度 + 10)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func 行(_ song: 动画主题曲) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "music.note")
                .foregroundStyle(.secondary)
                .frame(width: Self.图标宽度)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: song.Mac曲名).font(.body.weight(.medium))
                if let artist = song.Mac演唱 { Text(verbatim: artist).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            if let url = song.Mac链接 {
                Link(destination: url) { Label("Apple Music", systemImage: "play.circle") }
                    .labelStyle(.iconOnly)
                    .font(.title3)
            }
        }
        .padding(.vertical, 10)
    }
}

extension 动画主题曲 {
    /// 服务器映射里对应的 Apple Music 歌曲（主题曲映射以服务器为准）。Mac 上不在本机重新匹配。
    fileprivate var Mac映射: AppleMusic主题曲匹配.候选? {
        if case .歌曲(let item)? = 主题曲映射.查找(id) { item } else { nil }
    }

    fileprivate var Mac曲名: String {
        let name = Mac映射.map { AppleMusic主题曲匹配.显示歌名($0.曲名) } ?? 原标题 ?? 标题
        let kind: String = switch self.种类 {
        case .片头曲: String(localized: "片头曲")
        case .片尾曲: String(localized: "片尾曲")
        case .插入曲: String(localized: "插入曲")
        }
        return "\(kind)\(序号 ?? "")：\(name)"
    }

    fileprivate var Mac演唱: String? {
        Mac映射?.歌手 ?? 歌手原名 ?? (歌手.isEmpty ? nil : 歌手)
    }

    fileprivate var Mac链接: URL? { Mac映射?.链接 }
}


/// “更多信息”（与 iOS 相同的内容）：信息、制作人员、外部链接。Mac 上是一张表单。
private struct Mac作品更多信息: View {
    let detail: 作品详细信息
    let 类型: 作品类型
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("信息") {
                    ForEach(信息行, id: \.0) { name, value in
                        LabeledContent(name) { Text(verbatim: value).textSelection(.enabled) }
                    }
                }
                if !detail.连载.isEmpty {
                    Section("连载") {
                        ForEach(detail.连载, id: \.self) { Text(verbatim: $0) }
                    }
                }
                if !detail.制作人员.isEmpty {
                    Section("制作人员") {
                        ForEach(detail.制作人员) { person in
                            LabeledContent {
                                Mac人名文本(name: person.名字, original: person.原名, 基础大小: 13)
                            } label: {
                                Text(verbatim: person.职责)
                            }
                        }
                    }
                }
                if !detail.外部链接.isEmpty || detail.malURL != nil || detail.bangumiURL != nil {
                    Section("外部链接") {
                        if let url = detail.malURL { 链接行("MyAnimeList", url) }
                        if let url = detail.bangumiURL { 链接行(String(localized: "Bangumi番组计划"), url) }
                        ForEach(detail.外部链接) { link in
                            if let url = URL(string: link.地址) { 链接行(link.站点, url) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 520, height: 600)
    }

    private func 链接行(_ name: String, _ url: URL) -> some View {
        Link(destination: url) {
            HStack {
                Text(verbatim: name)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var 信息行: [(String, String)] {
        var rows: [(String, String)] = [(String(localized: "类别"), 类型.localizedTitle)]
        if let type = detail.媒体类型 { rows.append((String(localized: "类型"), type)) }
        if !detail.制作.isEmpty { rows.append((String(localized: "制作"), detail.制作.joined(separator: "、"))) }
        if let season = detail.季度 { rows.append((String(localized: "季度"), season)) }
        if let start = detail.开始日期 { rows.append((String(localized: "开始日期"), start)) }
        if let end = detail.结束日期 { rows.append((String(localized: "结束日期"), end)) }
        if let source = detail.原作 { rows.append((String(localized: "原作"), source)) }
        if let rating = detail.年龄分级 { rows.append((String(localized: "年龄分级"), rating)) }
        if let mal = detail.MAL评分 { rows.append(("MyAnimeList", String(format: "%.2f", mal))) }
        if let anilist = detail.AniList评分 { rows.append(("AniList", "\(anilist)%")) }
        if let bangumi = detail.Bangumi评分 { rows.append((String(localized: "Bangumi番组计划"), String(format: "%.1f", bangumi))) }
        return rows
    }
}
