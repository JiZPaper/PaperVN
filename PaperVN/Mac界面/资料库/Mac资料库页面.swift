import SwiftUI

/// 资料库里一种作品类型：封面网格或列表，按状态筛选，可以排序。右键可以改状态、移除。
struct Mac资料库页面: View {
    let 类型: 作品类型

    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var bangumiAccount: Bangumi账户
    @EnvironmentObject private var myAnimeListAccount: MyAnimeList账户
    @ObservedObject private var paperAccount = PaperAccount账户.shared
    @ObservedObject private var 同步 = Mac资料库同步.shared
    @ObservedObject private var sync = PaperVNSync中心.shared
    @ObservedObject private var library = 本地资料库.shared
    @作品列表标题偏好读取 private var 标题偏好
    @AppStorage(App设置键.librarySeparatesUnreleased) private var separatesUnreleased = false
    @AppStorage(特别篇合并显示.启用键) private var mergesSpecials = false
    @AppStorage(App设置键.macLibraryLayout) private var 布局: Mac显示方式 = .grid
    @AppStorage(App设置键.macLibrarySort) private var 排序: 用户列表排序 = .lastModified
    @AppStorage(App设置键.macLibraryDescending) private var 降序 = true
    @State private var 状态筛选: 资料库状态?
    /// 内容区宽度和分段控件需要的宽度：放不下时状态筛选换成弹出式菜单
    @State private var 内容宽度: CGFloat = 0
    @State private var 分段宽度: CGFloat = 0
    @State private var 筛选文本 = ""
    @State private var 错误: String?
    @State private var 待移除: 本地资料库条目?
    @State private var 选中: Set<String> = []
    @State private var 表格排序: [KeyPathComparator<Mac资料库表格行>] = []
    @State private var 打开: Mac路由?

    /// 特别篇与正篇合并显示（和 iOS 相同）：正篇的编号 → 收在它里面的特别篇。
    private func 计算特别篇分组() -> [String: [本地资料库条目]] {
        mergesSpecials && 类型 == .anime ? 特别篇合并显示.分组(library.条目) : [:]
    }

    private func 条目(groups: [String: [本地资料库条目]]) -> [本地资料库条目] {
        let merged = Set(groups.values.flatMap { $0.map(\.id) })
        let entries = library.条目.filter { entry in
            guard entry.类型 == 类型, !merged.contains(entry.id) else { return false }
            if let 状态筛选, entry.状态 != 状态筛选 { return false }
            return true
        }
        var sorted = 类型 == .visualNovel
            ? 视觉小说排序(entries, groups: groups)
            : 资料库排序.排序(entries, by: 排序, isDescending: 降序) { 主标题($0, groups: groups).text }
        let query = 筛选文本.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            func matches(_ entry: 本地资料库条目) -> Bool {
                主标题(entry, groups: groups).text.localizedCaseInsensitiveContains(query)
                    || entry.标题.localizedCaseInsensitiveContains(query)
                    || (entry.多语言标题 ?? []).contains { $0.title.localizedCaseInsensitiveContains(query) }
            }
            // 收在正篇里的特别篇按特别篇的标题也能搜到正篇
            sorted = sorted.filter { entry in matches(entry) || (groups[entry.id] ?? []).contains(where: matches) }
        }
        // 计划中的未发行作品放到最后
        if separatesUnreleased {
            let (released, unreleased) = sorted.reduce(into: ([本地资料库条目](), [本地资料库条目]())) { result, entry in
                if entry.状态 == .planning, 资料库排序.未发行(entry) { result.1.append(entry) } else { result.0.append(entry) }
            }
            sorted = released + unreleased
        }
        return sorted
    }

    /// 与 iOS 资料库相同的行内容：视觉小说用 VNDB 记录（标题、状态、评分），其他类型用资料库条目
    /// 视觉小说和 iOS 一样按 VNDB 记录排序（最近更改看 VNDB 的 lastmod，不看条目在本机写入的时间）；
    /// 没有 VNDB 记录的放在后面，按条目排序。
    private func 视觉小说排序(
        _ entries: [本地资料库条目],
        groups: [String: [本地资料库条目]]
    ) -> [本地资料库条目] {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = entries.compactMap(\.vndb)
        let sortedItems = 资料库排序.排序(items, by: 排序, isDescending: 降序) { 作品列表行内容($0, 标题: 标题偏好).主标题.text }
        let withRecord = sortedItems.compactMap { byID[本地资料库条目.视觉小说ID($0.id)] }
        let others = 资料库排序.排序(entries.filter { $0.vndb == nil }, by: 排序, isDescending: 降序) { 主标题($0, groups: groups).text }
        return withRecord + others
    }

    private func 行内容(
        _ entry: 本地资料库条目,
        groups: [String: [本地资料库条目]]
    ) -> 作品列表行内容 {
        if let item = entry.vndb { return 作品列表行内容(item, 标题: 标题偏好) }
        var 内容 = 作品列表行内容(entry, 标题: 标题偏好)
        内容.特别篇 = 特别篇合并显示.标记进度(groups[entry.id] ?? [])
        return 内容
    }

    private func 主标题(
        _ entry: 本地资料库条目,
        groups: [String: [本地资料库条目]] = [:]
    ) -> 标题工具.标题结果 {
        行内容(entry, groups: groups).主标题
    }

    private func 数量(_ status: 资料库状态?, groups: [String: [本地资料库条目]]) -> Int {
        let merged = Set(groups.values.flatMap { $0.map(\.id) })
        return library.条目.reduce(0) { $0 + ($1.类型 == 类型 && (status == nil || $1.状态 == status) && !merged.contains($1.id) ? 1 : 0) }
    }

    var body: some View {
        let groups = 计算特别篇分组()
        let items = 条目(groups: groups)
        let totalCount = 数量(nil, groups: groups)
        let 正在恢复会话 = auth.isRestoringSession || (bangumiAccount.isRestoringSession && !bangumiAccount.isLoggedIn)
        let 应有所有者 = library.所有者 != nil
            || paperAccount.isLoggedIn
            || (auth.isLoggedIn && !auth.userID.isEmpty)
            || myAnimeListAccount.isLoggedIn
            || bangumiAccount.isLoggedIn
            || !sync.已登录平台.isEmpty
        let 当前类型本地为空 = !library.条目.contains { $0.类型 == 类型 }
        let 等待首次同步 = library.所有者 != nil && 同步.已同步所有者 != library.所有者
        let showingPlaceholders = 资料库占位判定.应显示占位(
            有作品: !items.isEmpty,
            恢复会话中: 正在恢复会话,
            本地已载入: library.已载入,
            本地全部为空: library.条目.isEmpty,
            当前类型本地为空: 当前类型本地为空,
            正在自动载入: 同步.正在同步,
            待首次自动载入: 等待首次同步,
            当前类型正在同步: sync.正在同步(类型: 类型),
            云端正在同步: paperAccount.正在同步资料库,
            本地载入失败: library.载入失败
        )
        Group {
            if !应有所有者 && !正在恢复会话 {
                ContentUnavailableView {
                    Label("资料库", systemImage: "square.stack")
                } description: {
                    Text("请先在“账户”中登录Paper账户或任意平台账户。")
                } actions: {
                    SettingsLink { Text("打开设置") }
                }
            } else if showingPlaceholders {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty && library.载入失败 {
                ContentUnavailableView {
                    Label("无法载入", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("无法读取加密的本地资料库。请确认系统钥匙串可用后重试，原文件已保留。")
                } actions: {
                    Button("重试") {
                        library.切换所有者(library.所有者)
                        Task { await 同步.同步(auth: auth, forceRefresh: false) }
                    }
                }
            } else if items.isEmpty, let error = 同步.错误 {
                ContentUnavailableView {
                    Label("无法载入", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: error)
                } actions: {
                    Button("重试") { Task { await 同步.同步(auth: auth, forceRefresh: true) } }
                }
            } else if items.isEmpty {
                ContentUnavailableView(
                    筛选文本.isEmpty ? "没有作品" : "无结果",
                    systemImage: 类型.symbolName
                )
            } else if 布局 == .grid {
                网格(items, groups: groups)
            } else {
                列表(items, groups: groups)
            }
        }
        // PaperVN Sync 停下来等确认时，在顶部提示（与 iOS 资料库顶部的同步提示相同）
        .safeAreaInset(edge: .top, spacing: 0) {
            if let text = PaperVNSync中心.待处理说明(sync.待处理), !sync.显示待处理 {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.tint)
                    Text(verbatim: text)
                        .lineLimit(2)
                    Spacer()
                    Button("查看…") { sync.显示待处理 = true }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
                .overlay(alignment: .bottom) { Divider() }
            }
        }
        // 顶部和其他页面一样是柔和的滚动边缘（默认样式在这里会变成硬边）
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(类型.localizedTitle)
        // 同步进度显示在副标题：工具栏菜单按钮的标签里画不出进度圈（会变成一个空的圆）
        .navigationSubtitle(同步.正在同步 ? Text("正在同步…") : Text("\(totalCount)部作品"))
        .searchable(text: $筛选文本, placement: .toolbar, prompt: Text("搜索“\(状态筛选?.localizedTitle(for: 类型) ?? String(localized: "全部"))”"))
        .toolbar { toolbar }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { 内容宽度 = $0 }
        // 量出分段控件需要的宽度（不显示），用来决定工具栏里用分段控件还是弹出式菜单
        .background {
            状态选择.pickerStyle(.segmented).fixedSize()
                .hidden()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { 分段宽度 = $0 }
                .accessibilityHidden(true)
        }
        // 工具栏里没有刷新按钮，⌘R 刷新
        .background {
            Button("刷新", action: 刷新)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(同步.正在同步 || library.所有者 == nil)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .alert("无法更改", isPresented: Binding(get: { 错误 != nil }, set: { if !$0 { 错误 = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: 错误 ?? "")
        }
        .confirmationDialog(
            "要从资料库中移除吗？",
            isPresented: Binding(get: { 待移除 != nil }, set: { if !$0 { 待移除 = nil } }),
            presenting: 待移除
        ) { entry in
            Button("移除", role: .destructive) { 移除(entry) }
        } message: { entry in
            Text(verbatim: 主标题(entry).text)
        }
    }

    private var 状态选择: some View {
        Picker("状态", selection: $状态筛选) {
            Text("全部").tag(资料库状态?.none)
            ForEach(资料库状态.allCases) { status in
                Text(verbatim: status.localizedTitle(for: 类型)).tag(Optional(status))
            }
        }
    }

    /// 分段控件放在工具栏正中，右边只能用中线到边缘的一半。搜索框要一直展开（用户要求）：
    /// 右半边要放下显示方式（约 75）、排序（约 50）和展开的搜索框（实测最窄约 183），加间距约 355；
    /// 放不下时（右半边 1300 宽实测 314 点仍会把搜索收成放大镜）把状态筛选收成弹出菜单。只按窗口宽度判断。
    private static var 右半边所需宽度: CGFloat {
        #if DEBUG
        // 实测用：-MacLibraryRightHalf 0 强制显示分段控件
        if let value = UserDefaults.standard.object(forKey: "MacLibraryRightHalf") as? Double { return value }
        #endif
        return 355
    }
    private var 状态筛选用菜单: Bool {
        内容宽度 > 0 && 分段宽度 > 0 && (内容宽度 - 分段宽度) / 2 < Self.右半边所需宽度
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if 状态筛选用菜单 {
            // 收成弹出式菜单时不放在正中：正中的项目只能用中线右边那一半，和右边按钮之间会空出一大块。
            // 放在右边按钮的最前面，间距和其他按钮一样（访达窄窗口时也是这样）
            ToolbarItem(placement: .primaryAction) {
                // 弹出式 Picker 会按最长的选项定宽，选“全部”时右边空出一大块；
                // 用 Menu 包住同一个 Picker，按钮宽度就跟着当前选中的文字走
                Menu {
                    状态选择.pickerStyle(.inline).labelsHidden()
                } label: {
                    Text(verbatim: 状态筛选?.localizedTitle(for: 类型) ?? String(localized: "全部"))
                }
                .fixedSize()
                .help("状态")
            }
        } else {
            ToolbarItem(placement: .principal) {
                状态选择.pickerStyle(.segmented).fixedSize()
            }
        }
        操作按钮
    }

    @ToolbarContentBuilder
    private var 操作按钮: some ToolbarContent {
        // 显示方式（和访达一样的分段控件）和排序。列表视图按表头排序，排序按钮停用（不隐藏，免得工具栏跟着变样）。
        // 同步进度显示在副标题；刷新只保留 ⌘R
        ToolbarItem(placement: .primaryAction) {
            Mac显示方式选择(方式: $布局)
                .help("显示方式")
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("排序方式", selection: $排序) {
                    ForEach(用户列表排序.allCases) { Text(verbatim: $0.localizedTitle).tag($0) }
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
            .disabled(布局 != .grid)
            .help("排序方式")
        }
    }

    private func 刷新() {
        Task { await 同步.同步(auth: auth, forceRefresh: true) }
    }

    // MARK: 网格

    private func 网格(
        _ items: [本地资料库条目],
        groups: [String: [本地资料库条目]]
    ) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20, alignment: .top)], spacing: 26) {
                ForEach(items) { entry in
                    let content = 行内容(entry, groups: groups)
                    if let route = entry.Mac路由值(标题: content.主标题.text) {
                        NavigationLink(value: route) {
                            Mac资料库网格单元(entry: entry, 内容: content)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { 菜单(entry, groups: groups) }
                    } else {
                        Mac资料库网格单元(entry: entry, 内容: content)
                            .contextMenu { 菜单(entry, groups: groups) }
                    }
                }
            }
            .padding(24)
        }
    }

    // MARK: 列表（原生表格：点按表头排序，连按两次打开，右键菜单）

    private func 列表(
        _ items: [本地资料库条目],
        groups: [String: [本地资料库条目]]
    ) -> some View {
        let rows = items.map { Mac资料库表格行(entry: $0, 内容: 行内容($0, groups: groups)) }
        let sortedRows = 表格排序.isEmpty ? rows : rows.sorted(using: 表格排序)
        return Table(sortedRows, selection: $选中, sortOrder: $表格排序) {
            TableColumn("标题", value: \.标题排序) { row in
                HStack(spacing: 10) {
                    Mac封面(url: row.entry.Mac封面地址, sexual: row.entry.vndb?.vn.image?.sexual, violence: row.entry.vndb?.vn.image?.violence, 宽度: 30, 圆角: Mac圆角.小封面)
                    VStack(alignment: .leading, spacing: 1) {
                        Mac标题文本(row.内容.主标题, 基础大小: 13, 粗体: true)
                            .lineLimit(1)
                        if let subtitle = row.内容.副标题 {
                            Mac标题文本(subtitle, 基础大小: 11)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .width(min: 220, ideal: 360)
            TableColumn("状态", value: \.状态排序) { row in
                if let status = row.内容.状态 {
                    Label(status.title, systemImage: status.symbolName)
                        .foregroundStyle(.secondary)
                }
            }
            .width(min: 90, ideal: 120)
            TableColumn("进度", value: \.进度排序) { row in
                HStack(spacing: 6) {
                    Text(verbatim: row.进度文本 ?? "")
                        .monospacedDigit()
                    if let 特别篇 = row.内容.特别篇 {
                        特别篇标记(进度: 特别篇)
                    }
                }
                .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)
            .customizationID("progress")
            .defaultVisibility(类型 == .visualNovel ? .hidden : .visible)
            TableColumn("评分", value: \.评分排序) { row in
                Text(verbatim: row.内容.我的评分.map { String($0 / 10) } ?? "")
                    .monospacedDigit()
            }
            .width(min: 44, ideal: 56)
            TableColumn("平均评分", value: \.平均评分排序) { row in
                Text(verbatim: row.平均评分文本 ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 76)
            TableColumn("发行日期", value: \.发行排序) { row in
                Text(verbatim: row.内容.发行日期 ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 96)
            TableColumn("添加日期", value: \.添加排序) { row in
                Text(verbatim: row.内容.添加日期 ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 96)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds()
        // 列表（表格）的顶部边缘用硬边缘，和“访达”“音乐”的列表相同
        .scrollEdgeEffectStyle(.hard, for: .top)
        .contextMenu(forSelectionType: String.self) { ids in
            if ids.count == 1, let id = ids.first, let entry = items.first(where: { $0.id == id }) {
                菜单(entry, groups: groups)
            }
        } primaryAction: { ids in
            guard let id = ids.first, let entry = items.first(where: { $0.id == id }) else { return }
            打开 = entry.Mac路由值(标题: 主标题(entry, groups: groups).text)
        }
        .navigationDestination(item: $打开) { $0.目标页面 }
    }

    @ViewBuilder
    private func 菜单(
        _ entry: 本地资料库条目,
        groups: [String: [本地资料库条目]]
    ) -> some View {
        Menu("状态") {
            ForEach(资料库状态.allCases) { status in
                Button {
                    修改(entry, status)
                } label: {
                    if entry.状态 == status {
                        Label(status.localizedTitle(for: entry.类型), systemImage: "checkmark")
                    } else {
                        Text(verbatim: status.localizedTitle(for: entry.类型))
                    }
                }
            }
        }
        if entry.类型 != .visualNovel {
            Button("进度加一") {
                Task {
                    do { try await Mac资料库操作.修改进度(entry, 为: (entry.进度 ?? 0) + 1) } catch { 错误 = error.localizedDescription }
                }
            }
            .disabled(entry.总数.map { (entry.进度 ?? 0) >= $0 } ?? false)
        }
        // 收在这部作品里的特别篇（不单独列出），在这里改状态
        if let specials = groups[entry.id], !specials.isEmpty {
            Menu("特别篇.分组") {
                ForEach(specials) { special in
                    Menu {
                        ForEach(资料库状态.allCases) { status in
                            Button {
                                修改(special, status)
                            } label: {
                                if special.状态 == status {
                                    Label(status.localizedTitle(for: .anime), systemImage: "checkmark")
                                } else {
                                    Text(verbatim: status.localizedTitle(for: .anime))
                                }
                            }
                        }
                    } label: {
                        Text(verbatim: 主标题(special).text)
                    }
                }
            }
        }
        Divider()
        Button("从资料库中移除…", role: .destructive) { 待移除 = entry }
    }

    private func 修改(_ entry: 本地资料库条目, _ status: 资料库状态) {
        Task {
            do { try await Mac资料库操作.修改状态(entry, 为: status, token: auth.token) } catch { 错误 = error.localizedDescription }
        }
    }

    private func 移除(_ entry: 本地资料库条目) {
        Task {
            do { try await Mac资料库操作.删除(entry, token: auth.token) } catch { 错误 = error.localizedDescription }
        }
    }
}

/// 网格里的一个作品：封面、标题、状态与进度。
private struct Mac资料库网格单元: View {
    let entry: 本地资料库条目
    let 内容: 作品列表行内容
    private var 标题: 标题工具.标题结果 { 内容.主标题 }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Mac安全图片(
                entry.Mac封面地址,
                sexual: entry.vndb?.vn.image?.sexual,
                violence: entry.vndb?.vn.image?.violence,
                最大像素边长: 560
            )
                .aspectRatio(0.7, contentMode: .fit)
                .clipShape(Mac圆角.卡片形状)
                .overlay {
                    Mac圆角.卡片形状
                        .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.12), radius: 5, y: 3)
            Mac标题文本(标题, 基础大小: 14, 粗体: true, 日文字体: "HiraginoSans-W5")
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                if let status = 内容.状态 {
                    Image(systemName: status.symbolName)
                    Text(verbatim: status.title)
                }
                if let progress = 内容.进度 {
                    Text(verbatim: "· \(progress.text)")
                }
                if let 特别篇 = 内容.特别篇 {
                    特别篇标记(进度: 特别篇)
                }
                if let score = 内容.我的评分 {
                    Spacer(minLength: 0)
                    Image(systemName: "star.fill").imageScale(.small)
                    Text(verbatim: String(score / 10))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

/// 表格的一行：显示内容来自与 iOS 相同的 作品列表行内容，另外准备各列排序用的值
struct Mac资料库表格行: Identifiable {
    let entry: 本地资料库条目
    let 内容: 作品列表行内容

    var id: String { entry.id }
    var 标题排序: String { 内容.主标题.text }
    var 状态排序: Int { entry.状态.map { 资料库状态.allCases.firstIndex(of: $0) ?? 99 } ?? 99 }
    var 进度排序: Int { entry.进度 ?? 0 }
    var 评分排序: Int { 内容.我的评分 ?? 0 }
    var 平均评分排序: Double { 平均评分 ?? 0 }
    var 发行排序: String { 内容.发行日期 ?? "" }
    /// 视觉小说的添加日期在 VNDB 记录里
    var 添加排序: Date {
        if let added = entry.vndb?.added { return Date(timeIntervalSince1970: TimeInterval(added)) }
        return entry.加入时间 ?? .distantPast
    }

    /// 动画看到第几话、漫画轻小说读到第几话
    var 进度文本: String? { 内容.进度?.text }

    /// 10–100
    private var 平均评分: Double? {
        switch 内容.平均评分 {
        case let .视觉小说(_, rating, _)?: rating
        case let .数值(value)?: value
        case nil: nil
        }
    }

    var 平均评分文本: String? { 平均评分.map { String(format: "%.1f", $0 / 10) } }
}
