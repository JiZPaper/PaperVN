import Combine
import SwiftUI

// MARK: - 搜索首页

/// 没有搜索词时：最近搜索、浏览类别、本季新番、热门标签（从最近发行统计）、最近发行。
struct Mac搜索首页: View {
    /// 点按最近搜索的关键词
    let 搜索: (String) -> Void
    /// 可以浏览的类别（随“显示类型”与延迟免费设置）
    let 类别: [搜索浏览类别]

    @ObservedObject private var 最近 = 最近搜索记录.shared
    /// 最近发行（VNDB 按热度排的热门作品长期不变，换成最近发行）
    @StateObject private var 最近发行 = 探索分页视图模型(source: .visualNovel(.recent))
    /// 从最近发行的作品里统计的热门标签
    @State private var 热门标签: [探索标签] = []
    /// 内容限制为“模糊”时，点按两次后显示被模糊的色情标签
    @State private var 已解除色情标签 = false
    @State private var 等待确认解除 = false
    @State private var 确认任务: Task<Void, Never>?
    @StateObject private var 本季 = 作品浏览视图模型()
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全

    private var 显示本季新番: Bool { 类别.contains(.anime) }
    private var 显示视觉小说: Bool { 类别.contains(.visualNovel) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if !最近.关键词.isEmpty { 最近搜索 }
                浏览类别
                if 显示本季新番 { 本季新番 }
                if 显示视觉小说 {
                    热门标签区
                    最近发行区
                }
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            if 显示本季新番 {
                本季.设置排序(作品浏览排序选择(sort: .popularity), for: .anime)
                本季.设置筛选(作品浏览筛选.本季(), for: .anime)
                本季.加载首页(.anime)
            }
        }
        .task {
            guard 显示视觉小说 else { return }
            if 最近发行.itemsAreEmpty { await 最近发行.loadFirstPage() }
        }
        // 只用第一页统计：往下加载更多时标签不跟着跳
        .onChange(of: 最近发行.visualNovels.prefix(40).map(\.id), initial: true) { 更新热门标签() }
        .onChange(of: 安全.enabled) { 更新热门标签() }
        .onChange(of: 安全.mode) { 更新热门标签() }
        .onChange(of: 安全.method) { 更新热门标签() }
        .onDisappear { 确认任务?.cancel() }
    }

    private var 最近搜索: some View {
        Mac分区("最近搜索") {
            Button("清除") { 最近.清除() }
                .buttonStyle(.link)
        } content: {
            Mac流式布局(间距: 8, 行距: 8) {
                ForEach(最近.关键词, id: \.self) { text in
                    Button {
                        搜索(text)
                    } label: {
                        Label(text, systemImage: "clock.arrow.circlepath")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .contextMenu {
                        Button("删除", role: .destructive) { 最近.删除(text) }
                    }
                }
            }
        }
    }

    private var 浏览类别: some View {
        Mac分区("浏览类别") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 320), spacing: 14)], spacing: 14) {
                ForEach(类别) { item in
                    NavigationLink(value: Mac路由.浏览(item)) {
                        搜索类别卡片(类别: item)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var 本季新番: some View {
        let items = 本季.结果[.anime] ?? []
        return Mac分区(LocalizedStringKey(String(localized: "本季新番"))) {
            NavigationLink(value: Mac路由.浏览(.anime)) {
                Text("查看全部")
            }
            .buttonStyle(.link)
        } content: {
            switch 本季.页面状态(.anime) {
            case .idle, .loading:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 120)
            case .empty, .failed:
                Text("无结果").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            case .loaded:
                Mac横向书架 {
                    ForEach(items.prefix(20)) { item in
                        NavigationLink(value: item.Mac路由值) {
                            Mac作品卡片(
                                封面: item.封面, 额外限制: item.成人内容 && 安全.色情标签需要限制(true),
                                标题: 标题偏好.主标题(作品标题覆盖.shared.应用(item.多语言标题, 作品键: item.作品键, 类型: item.类型), 默认: item.标题),
                                说明: item.年份.map(String.init),
                                宽度: 142
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var 热门标签区: some View {
        Mac分区("热门标签") {
            NavigationLink(value: Mac路由.浏览(.tag)) {
                Text("查看全部")
            }
            .buttonStyle(.link)
        } content: {
            if 热门标签.isEmpty {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 40)
            } else {
                Mac流式布局(间距: 8, 行距: 8) {
                    ForEach(热门标签) { tag in
                        // 和 iOS 相同：内容限制为“模糊”时色情标签先模糊，点按两次显示（“隐藏”时统计里已经去掉）
                        if 安全.色情标签需要限制(tag.category == "ero"), !已解除色情标签 {
                            Button {
                                请求解除色情标签()
                            } label: {
                                Text(verbatim: Self.标签名(tag))
                                    .blur(radius: 4)
                                    .opacity(0.72)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .accessibilityLabel(Text("内容已隐藏"))
                        } else {
                            NavigationLink(value: Mac路由.视觉小说一览(.tag(id: tag.id, name: tag.name), 标题: Self.标签名(tag))) {
                                Text(verbatim: Self.标签名(tag))
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                        }
                    }
                }
                if 等待确认解除 {
                    Label("再次点按以解除模糊", systemImage: "hand.tap")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
        }
    }

    private func 更新热门标签() {
        let 安全 = 安全
        热门标签 = 最近发行热门标签.统计(Array(最近发行.visualNovels.prefix(40))) { tag in
            安全.method == .hidden && 安全.色情标签需要限制(tag.category == "ero")
        }
    }

    private func 请求解除色情标签() {
        guard 安全.method == .blurred,
              内容安全限制判定.允许手动解除模糊(色情限制: true),
              家长控制中心.shared.canRevealRestrictedContent else { return }
        if 等待确认解除 {
            确认任务?.cancel()
            withAnimation(.easeInOut(duration: 0.2)) {
                等待确认解除 = false
                已解除色情标签 = true
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.18)) { 等待确认解除 = true }
        确认任务?.cancel()
        确认任务 = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.18)) { 等待确认解除 = false }
        }
    }

    private var 最近发行区: some View {
        Mac分区("最近发行") {
            NavigationLink(value: Mac路由.视觉小说一览(.recent, 标题: String(localized: "最近发行"))) {
                Text("查看全部")
            }
            .buttonStyle(.link)
        } content: {
            LazyVGrid(columns: Mac网格.作品列, alignment: .leading, spacing: 22) {
                ForEach(最近发行.visualNovels) { item in
                    NavigationLink(value: Mac路由.视觉小说(item.Mac入口)) {
                        Mac作品卡片(
                            封面: item.image?.url, 色情: item.image?.sexual, 暴力: item.image?.violence,
                            标题: 标题偏好.主标题(item.详情多语言标题, 默认: item.title), 说明: item.Mac说明
                        )
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if item.id == 最近发行.visualNovels.last?.id, 最近发行.hasMore {
                            Task { await 最近发行.loadNextPage() }
                        }
                    }
                }
            }
            if 最近发行.isInitialLoading || 最近发行.isLoadingMore {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }

    static func 标签名(_ tag: 探索标签) -> String {
        let value = 视觉小说标签(id: tag.id, name: tag.name, rating: 0, spoiler: 0, lie: nil, category: tag.category)
        return VNDB标签人工翻译.界面译文(for: value) ?? tag.name
    }

}
