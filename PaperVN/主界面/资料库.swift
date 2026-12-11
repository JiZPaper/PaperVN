import Combine
import Foundation
import SwiftUI

import UIKit

private enum 资料库删除来源: Equatable {
    case swipe
    case contextMenu
}

private struct 资料库删除请求: Identifiable {
    let item: 用户列表项目
    let source: 资料库删除来源

    var id: String { item.id }
}

struct 资料库排序选择: Equatable {
    var sort: 用户列表排序
    var isDescending: Bool

    init(
        sort: 用户列表排序 = .lastModified,
        isDescending: Bool? = nil
    ) {
        self.sort = sort
        self.isDescending = isDescending ?? sort.defaultIsDescending
    }
}

struct 资料库列表快照键: Equatable {
    let 修订号: Int
    let 类型: 作品类型
    let 状态: 资料库状态?
    let 标签IDs: Set<Int>
    let 仅未下载完: Bool
    let 合并特别篇: Bool
    let 分开未发行: Bool
    let 排序: 资料库排序选择
    let 偏好语言: 标题语言
    let 回退语言: 标题语言
    let 允许非官方标题: Bool
}

struct 资料库列表快照 {
    var listItems: [用户列表项目] = []
    var otherEntries: [本地资料库条目] = []
    var 特别篇分组: [String: [本地资料库条目]] = [:]
    var 未发行IDs: Set<String> = []
    var 标签作品数: [Int: Int] = [:]

    var 有作品: Bool {
        !listItems.isEmpty || !otherEntries.isEmpty
    }
}

/// 按输入键缓存资料库筛选与排序结果：
/// 首次渲染以及资料库修订号或筛选条件变化时在 `body` 内同步计算，避免依赖 `.onAppear`/`.onChange`
/// 延后一帧写入 `@State` 导致先闪出“无作品”再加载；无关重绘（弹窗、多选、搜索等）直接 O(1) 命中缓存。
final class 资料库列表缓存 {
    private var 已计算键: 资料库列表快照键?
    private var 快照 = 资料库列表快照()

    func 获取(键: 资料库列表快照键, 计算: () -> 资料库列表快照) -> 资料库列表快照 {
        if 已计算键 != 键 {
            快照 = 计算()
            已计算键 = 键
        }
        return 快照
    }
}

private struct 资料库自动加载标识: Equatable {
    let isSyncEnabled: Bool
    let token: String
    let userID: String
    let isLoggedIn: Bool
    let isRestoringSession: Bool
    /// 资料库所有者变化（登录或退出 Paper Account 等）时重新载入。
    let owner: String?
    /// 已登录的其他平台变化（如登录 Bangumi / MAL 后）时重新载入。
    let syncedPlatforms: [资料库平台]
    let bangumiRestoringWithoutProfile: Bool
    /// 本地解密失败后重试恢复时重新触发自动载入。
    let loadFailed: Bool
}

#if canImport(SwiftUI, _version: 8.0.85) // iOS 27.1 SDK（iPhone Duo API）
private extension View {
    @ViewBuilder
    func 读取纵向工具栏状态(isVertical: Binding<Bool>) -> some View {
        if #available(iOS 27.1, *) {
            modifier(纵向工具栏状态读取器(isVertical: isVertical))
        } else {
            self
        }
    }
}

@available(iOS 27.1, *)
private struct 纵向工具栏状态读取器: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var toolbarVerticalEdge
    @Binding var isVertical: Bool

    func body(content: Content) -> some View {
        content.onChange(of: toolbarVerticalEdge, initial: true) { _, edge in
            isVertical = edge != nil
        }
    }
}
#else
private extension View {
    @ViewBuilder
    func 读取纵向工具栏状态(isVertical: Binding<Bool>) -> some View {
        self
    }
}
#endif

/// 列表在顶部时隐藏顶部滚动边缘。是否在顶部只存在这个修饰器里：
/// 放在资料库的 @State 上的话，每次离开或回到顶部都会让整个资料库连同所有可见行重绘，开始滚动时会卡一下。
private struct 资料库顶部边缘隐藏: ViewModifier {
    let enabled: Bool
    @State private var isAtTop = true

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top <= 0.5
            } action: { _, newValue in
                isAtTop = newValue
            }
            .平台隐藏滚动边缘(enabled && isAtTop, for: .top)
    }
}

struct 资料库: View {
    @Namespace private var namespace
    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var kunAccount: 鲲Galgame账户
    @EnvironmentObject private var parentalControls: 家长控制中心
    @EnvironmentObject private var bangumiAccount: Bangumi账户
    @EnvironmentObject private var myAnimeListAccount: MyAnimeList账户
    /// 不直接观察全局 VNDB服务 单例：列表错误弹窗改用本页 `@State apiErrorMessage`，避免后台请求状态波动触发整个资料库重绘。
    private let apiService = VNDB服务.shared
    @State private var apiErrorMessage: String?
    @ObservedObject private var library = 本地资料库.shared
    /// 不直接观察 PaperVN Sync：同步进度变化很频繁，资料库只需要知道哪些平台正在同步（见 `同步中平台`）。
    private let sync = PaperVNSync中心.shared
    @State private var 同步中平台: Set<资料库平台>
    /// 同步状态布尔副本：只在开始/结束时变化，避免高频进度刷新重绘整个列表。
    @State private var 云端同步中: Bool
    @State private var bangumi导入中: Bool
    @State private var 动画漫画同步中: Bool
    /// 正在执行 `loadList` 的并发数（Paper Cloud 同步、VNDB / Bangumi / 动画漫画导入期间当前类型本地仍为空时保持加载占位）。
    @State private var 自动载入中计数 = 0
    /// 右上角同步任务按钮显示的同步状态：需要确认、正在同步、失败或有缺失的作品。
    @State private var 同步提示: 同步状态提示?
    @State private var 显示同步任务 = false
    /// 已经自动载入过的账户与设置。从详情页等推入的页面返回时 `.task` 会重新执行，同一账户不再重复载入与同步。
    @State private var 已自动载入: 资料库自动加载标识?
    @AppStorage(PaperVNSync中心.启用设置键)
    private var paperVNSyncEnabled = PaperVNSync中心.默认启用
    @StateObject private var blurRevealConfirmation = 模糊解除确认器()

    @AppStorage(App设置键.preferredTitleLang)
    private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang)
    private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.allowUnofficialTitles)
    private var allowUnofficialTitles = false

    @State private var selectedStatus: 资料库状态?
    /// `selectedStatus` / `selectedTagIDs` / `仅显示未下载完` 对应的作品类型；外部切换 `selectedType` 时
    /// 首帧先按新类型读取已存状态，避免延后到 `.onChange` 才重置筛选导致闪现“无作品”。
    @State private var 状态所属类型: 作品类型
    /// 选中的VNDB标签：作品带有任一选中的标签就显示。只用于视觉小说。
    @State private var selectedTagIDs: Set<Int> = []
    /// 赛博仓鼠模式：只显示还没下载完的动画。
    @State private var 仅显示未下载完 = false
    /// 多选：排序菜单里的“选择”、按住菜单里的“选择”或两指滑动进入。选中的是列表行的 ID（视觉小说为VNDB ID）。
    @State private var 编辑模式: EditMode = .inactive
    @State private var 已选择: Set<String> = []
    @State private var 批量编辑作品: 资料库批量编辑目标?
    @State private var 显示批量删除确认 = false
    private var 仓鼠模式 = 赛博仓鼠模式状态(.anime)
    /// VNDB账户里的标签（来自 PaperVN Sync）。
    @State private var vndb标签: [用户列表标签信息] = []
    /// 资料库一次只显示一种作品类型。iPad 的 Sidebar 按类型列出资料库，每个页面的类型固定，不读写这个设置。
    @AppStorage(App设置键.libraryWorkType) private var 存储类型: 作品类型 = .visualNovel
    private var selectedType: 作品类型 {
        get { sidebarType ?? 存储类型 }
        nonmutating set { if sidebarType == nil { 存储类型 = newValue } }
    }
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    /// 选择动画、漫画、轻小说但没有 PaperVN Senkou 时弹出订阅页面，记下想切换到的类型。
    @State private var Senkou订阅类型: 作品类型?
    /// 动画、漫画、轻小说的列表与同步需要 PaperVN Senkou。
    private var 类型选择: Binding<作品类型> {
        Binding {
            selectedType
        } set: { type in
            if sidebarType != nil, let 切换类型 {
                // iPad 收起 Sidebar 时换类型就是切换到 Sidebar 里那个类型的资料库（Senkou 拦截也在那里）
                切换类型(type)
            } else if type != .visualNovel, senkou.已确认, !senkou.已解锁 {
                Senkou订阅类型 = type
            } else {
                selectedType = type
                状态所属类型 = type
                selectedStatus = Self.已存状态(for: type)
                selectedTagIDs = []
                仅显示未下载完 = false
                编辑模式 = .inactive
            }
        }
    }
    @State private var selectedSort = 资料库排序选择()
    @State private var statusPickerHeight: CGFloat = 44
    /// iPad Sidebar 里按类型列出的资料库：类型固定，顶部分段控件左边不显示类型按钮。
    private let sidebarType: 作品类型?
    /// iPad：用顶部类型按钮切换到 Sidebar 里另一个类型的资料库。
    private let 切换类型: ((作品类型) -> Void)?
    /// iPad：Sidebar 收起时 Tab 栏里只有“资料库”，这时在分段控件左边显示类型按钮。
    @State private var sidebar已隐藏 = false

    init(sidebarType: 作品类型? = nil, 切换类型: ((作品类型) -> Void)? = nil) {
        self.sidebarType = sidebarType
        self.切换类型 = 切换类型
        let type = sidebarType ?? UserDefaults.standard.string(forKey: App设置键.libraryWorkType)
            .flatMap(作品类型.init(rawValue:)) ?? .visualNovel
        _状态所属类型 = State(initialValue: type)
        _selectedStatus = State(initialValue: Self.已存状态(for: type))
        _同步中平台 = State(initialValue: PaperVNSync中心.同步中平台(PaperVNSync中心.shared.任务))
        _云端同步中 = State(initialValue: PaperAccount账户.shared.正在同步资料库)
        _bangumi导入中 = State(initialValue: PaperVNSync中心.shared.正在导入Bangumi视觉小说)
        _动画漫画同步中 = State(initialValue: PaperVNSync中心.shared.正在同步动画漫画)
    }

    private var 有效状态: 资料库状态? {
        状态所属类型 == selectedType ? selectedStatus : Self.已存状态(for: selectedType)
    }

    private var 有效标签IDs: Set<Int> {
        状态所属类型 == selectedType ? selectedTagIDs : []
    }

    private var 有效仅显示未下载完: Bool {
        状态所属类型 == selectedType ? 仅显示未下载完 : false
    }

    /// 每种作品类型各自记住上次选择的状态，退出App或切换类型后回来仍保持。
    private static func 已存状态键(_ type: 作品类型) -> String {
        "libraryStatus.\(type.rawValue)"
    }

    private static func 已存状态(for type: 作品类型) -> 资料库状态? {
        UserDefaults.standard.string(forKey: 已存状态键(type))
            .flatMap(资料库状态.init(rawValue:))
    }
    /// 按类型、状态筛选并排序后的列表快照缓存（从本地资料库同步计算）。
    @State private var 列表缓存 = 资料库列表缓存()
    @AppStorage(App设置键.librarySeparatesUnreleased) private var separatesUnreleased = false
    @AppStorage(特别篇合并显示.启用键) private var mergesSpecials = false
    @State private var editorTarget: 资料库编辑目标?
    @State private var deleteRequest: 资料库删除请求?
    @State private var otherDeleteRequest: 本地资料库条目?
    /// 已登录的平台都无法同步这类作品时编辑资料库，提示需要登录的平台。
    @State private var 需要登录的平台: PaperVNSync中心.资料库编辑限制?
    @State private var otherEditorTarget: 本地资料库条目?
    @State private var isDeleting = false
    @State private var revealedRatingIDs: Set<String> = []
    @State private var revealedCoverIDs: Set<String> = []
    @State private var searchText = ""
    @State private var showAccountSheet = false
    @State private var hasVerticalToolbar = false
    @State private var 滚动条状态 = 资料库滚动条状态()
    /// 索引段只在列表、搜索或排序变化时重新计算（转写标题首字母比较耗时）
    @State private var 索引段缓存: [资料库索引段] = []
    @State private var 索引作品数 = 0

    var body: some View {
        NavigationStack {
            Group {
                if !paperVNSyncEnabled {
                    平台内容不可用视图(
                        "PaperVN Sync已关闭",
                        systemImage: "arrow.triangle.2.circlepath",
                        description: Text("启用PaperVN Sync以使用资料库。")
                    )
                } else if !应有所有者 && !正在恢复会话 {
                    平台内容不可用视图(
                        "需要登录",
                        systemImage: "person.crop.circle",
                        description: Text("登录Paper账户或任意平台账户以使用资料库。")
                    )
                } else {
                    let 快照 = 当前列表快照
                    let hasWorks = 快照.有作品
                    let showingPlaceholders = 是否显示占位(有作品: hasWorks)
                    let filteredVNs = 过滤视觉小说(快照.listItems)
                    let filteredOthers = 过滤其他作品(快照.otherEntries, 特别篇分组: 快照.特别篇分组)
                    let 未发行 = 快照.未发行IDs
                    let releasedVNs = 未发行.isEmpty
                        ? filteredVNs
                        : filteredVNs.filter { !未发行.contains($0.id) }
                    let unreleasedVNs = 未发行.isEmpty
                        ? []
                        : filteredVNs.filter { 未发行.contains($0.id) }
                    let releasedOthers = 未发行.isEmpty
                        ? filteredOthers
                        : filteredOthers.filter { !未发行.contains($0.id) }
                    let unreleasedOthers = 未发行.isEmpty
                        ? []
                        : filteredOthers.filter { 未发行.contains($0.id) }
                    平台可选择滚动页面(selection: $已选择) {
                        if showingPlaceholders {
                            Section {
                                ForEach(0..<5, id: \.self) { index in
                                    资料库列表占位行(index: index)
                                }
                            } header: {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text(
                                        auth.isRestoringSession
                                            ? "正在加载…"
                                            : "正在加载…"
                                    )
                                }
                                .textCase(nil)
                                .accessibilityElement(children: .combine)
                            }
                        } else {
                            Section {
                                ForEach(releasedVNs) { item in 视觉小说行(item) }
                            }

                            // 动画、漫画与轻小说（目前来自MyAnimeList）
                            Section {
                                ForEach(releasedOthers) { entry in 其他作品行(entry) }
                            }

                            // 计划分类里未发行/播出的作品单独放在底部，不加标题
                            if !unreleasedVNs.isEmpty {
                                Section {
                                    ForEach(unreleasedVNs) { item in 视觉小说行(item) }
                                }
                            }
                            if !unreleasedOthers.isEmpty {
                                Section {
                                    ForEach(unreleasedOthers) { entry in 其他作品行(entry) }
                                }
                            }
                        }
                    }
                    .平台分组列表样式()
                    .environment(\.editMode, $编辑模式)
                    // 有同步状态提示时，它和下面列表的间距与它上方的间距（分段控件下方的留白）一致。
                    // 分组间距取相邻两个分组中较大的值，只设在提示所在的分组上不起作用，所以设在整个列表上；
                    // 视觉小说和动画等的分组同一时间只有一个有内容，不影响列表本身。
                    // 固定预留Picker的位置，不让它参与大标题的安全区计算。
                    .contentMargins(.top, statusPickerHeight, for: .scrollContent)
                    // 顶部和下拉期间不绘制边缘效果；由SwiftUI决定，否则它会在更新时把UIKit里设的隐藏改回去。
                    .modifier(资料库顶部边缘隐藏(enabled: true))
                    .记住滚动位置(key: listPositionKey)
                    .background {
                        // 按住位置只写进 滚动条状态，页面本身不读它，拖动滚动条时不会重绘整个资料库
                        资料库滚动条拖动检测 { [滚动条状态] 位置 in
                            滚动条状态.按住位置 = 位置
                        }
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                    }
                    .overlay(alignment: .trailing) {
                        if 显示索引条 {
                            资料库滚动位置气泡(
                                段: 索引段缓存,
                                作品数: 索引作品数,
                                状态: 滚动条状态
                            )
                            .padding(.vertical, 24)
                        }
                    }
                    .onChange(of: 当前列表快照键, initial: true) { _, _ in 刷新索引段() }
                    .onChange(of: searchText) { _, _ in 刷新索引段() }
                    .onChange(of: selectedStatus) { _, status in
                        UserDefaults.standard.set(
                            status?.rawValue ?? "all",
                            forKey: Self.已存状态键(selectedType)
                        )
                    }
                    // 列表变了，选中的只留还显示着的
                    // 只在多选时比较：平时每次更新都要把整个资料库的 ID 建成集合，作品多时会卡
                    .onChange(of: 正在选择 ? 可选择的ID : []) { _, ids in
                        // 只在真的有变化时写回，避免反复触发更新
                        if !已选择.isSubset(of: ids) { 已选择.formIntersection(ids) }
                    }
                    .onChange(of: 编辑模式.isEditing) { _, editing in
                        if !editing { 已选择 = [] }
                    }
                    .onChange(of: separatesUnreleased) { _, _ in
                        // 刚打开时，没有日期的作品还没读过状态
                        library.安排检查未发行()
                    }
                    .onChange(of: selectedType) { _, type in
                        状态所属类型 = type
                        let savedStatus = Self.已存状态(for: type)
                        if selectedStatus != savedStatus { selectedStatus = savedStatus }
                        if !selectedTagIDs.isEmpty { selectedTagIDs = [] }
                        if 仅显示未下载完 { 仅显示未下载完 = false }
                        if 编辑模式 != .inactive { 编辑模式 = .inactive }
                    }
                    // 这几个 publisher 每次计算 body 都是新的，SwiftUI 会重新订阅，订阅时又会立刻收到当前值。
                    // 所以只在值真的变了时才写回：否则每次刷新都会引起下一次刷新。
                    .onReceive(sync.$VNDB标签) { labels in
                        guard labels != vndb标签 else { return }
                        vndb标签 = labels
                    }
                    .onReceive(
                        sync.$任务.map(PaperVNSync中心.同步中平台)
                    ) { value in
                        if 同步中平台 != value { 同步中平台 = value }
                    }
                    .onReceive(sync.$正在导入Bangumi视觉小说) { value in
                        if bangumi导入中 != value { bangumi导入中 = value }
                    }
                    .onReceive(sync.$正在同步动画漫画) { value in
                        if 动画漫画同步中 != value { 动画漫画同步中 = value }
                    }
                    .onReceive(PaperAccount账户.shared.$正在同步资料库) { value in
                        if 云端同步中 != value { 云端同步中 = value }
                    }
                    .onReceive(
                        sync.$待处理
                            .combineLatest(sync.$任务, sync.$未匹配作品, sync.$已忽略缺失)
                            .combineLatest(sync.$PotatoVN缺失, sync.$PotatoVN可添加.map(\.count))
                            .map { values, potatoMissing, addable in
                                var unmatched = values.2
                                if !potatoMissing.isEmpty { unmatched[.potatoVN] = potatoMissing }
                                return 同步状态提示.当前(
                                    待处理: values.0, 任务: values.1, 未匹配作品: unmatched,
                                    已忽略缺失: values.3, 可添加数: addable
                                )
                            }
                    ) { value in
                        guard 同步提示 != value else { return }
                        withAnimation(.smooth(duration: 0.3)) { 同步提示 = value }
                    }
                    .searchable(
                        text: $searchText,
                        placement: .navigationBarDrawer,
                        prompt: Text(
                            "搜索“\(selectedStatusTitle)”"
                        )
                    )
                    .overlay {
                        if !hasWorks && !showingPlaceholders && library.载入失败 {
                            平台内容不可用视图 {
                                Label("无法载入", systemImage: "exclamationmark.triangle")
                            } description: {
                                Text("无法读取加密的本地资料库。请确认系统钥匙串可用后重试，原文件已保留。")
                            } actions: {
                                Button("重试") {
                                    library.切换所有者(library.所有者)
                                }
                            }
                        } else if !hasWorks && !showingPlaceholders && 正在按下载筛选 {
                            平台内容不可用视图("无未下载的动画", systemImage: "internaldrive")
                        } else if !hasWorks && !showingPlaceholders && 正在按标签筛选 {
                            平台内容不可用视图(
                                "无作品",
                                systemImage: "tag",
                                description: Text("为视觉小说添加一个标签。")
                            )
                        } else if !hasWorks && !showingPlaceholders {
                            平台内容不可用视图(
                                "无作品",
                                systemImage: "tray",
                                description: Text("添加作品到资料库。")
                            )
                        } else if hasWorks && filteredVNs.isEmpty && filteredOthers.isEmpty {
                            平台内容不可用视图.search(text: searchText)
                        }
                    }
                    .refreshable {
                        await loadList(forceRefresh: true)
                    }
                    .task(id: automaticListLoadID) {
                        let targetID = automaticListLoadID
                        guard 已自动载入 != targetID else { return }
                        guard !正在恢复会话, library.所有者 != nil else { return }
                        resetRevealedRatings()
                        let completed = await loadList()
                        if completed, !Task.isCancelled {
                            已自动载入 = targetID
                        }
                    }
                    .navigationDestination(for: 作品详情目标.self) { target in
                        作品详情(目标: target)
                    }
                    .navigationDestination(for: 用户列表项目.self) { item in
                        视觉小说详情(
                            vnID: item.id,
                            auth: auth,
                            initialTitle: item.vn.title,
                            initialTitles: item.vn.titles,
                            initialImageURL: item.vn.image?.url,
                            initialImageSexual: item.vn.image?.sexual,
                            initialImageViolence: item.vn.image?.violence,
                            initialImageDimensions: item.vn.image?.dims
                        )
                    }
                    .onDisappear {
                        resetRevealedRatings()
                    }
                }
            }
            .overlay(alignment: .top) {
                if 显示分段控件 {
                    statusPicker
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            if height > 0, statusPickerHeight != height {
                                statusPickerHeight = height
                            }
                        }

                }
            }
            .navigationTitle(正在选择 ? String(localized: "已选择\(已选择.count)部作品") : navigationBarTitle)
            .平台柔和滚动边缘(for: .top)
            // 多选时底部换成“编辑”“删除”，Tab 栏暂时隐藏。
            // 只在多选时才放这个设置：平时一直设为 .visible 或 .automatic，切到资料库时会无限重绘
            .background {
                if 正在选择 {
                    Color.clear.toolbarVisibility(.hidden, for: .tabBar)
                }
            }
            .toolbar {
                if 正在选择 {
                    selectionToolbar
                } else {
                    normalToolbar
                }
            }
            .读取纵向工具栏状态(isVertical: $hasVerticalToolbar)
            .sheet(item: $批量编辑作品) { target in
                资料库批量编辑页面(entries: target.entries, 类型: target.类型, vndbToken: auth.token) {
                    withAnimation { 编辑模式 = .inactive }
                }
                .平台近全屏弹窗(dragIndicator: .visible)
                .弹窗缩放转场(
                    sourceID: "LibraryBatchEditSheet",
                    in: namespace
                )
            }
            // 需要确认时处理页面由资料库弹出，才能从右上角的按钮缩放展开
            .modifier(同步待处理弹出(缩放来源: ("LibrarySyncTaskSheet", namespace)))
            // 用弹出页面打开：推入页面再返回时资料库会重新出现，不应该因此重新载入。
            // 挂在列表外面，资料库还不能使用（未登录、PaperVN Sync已关闭）时右上角的按钮也能打开
            .sheet(isPresented: $显示同步任务) {
                NavigationStack {
                    同步任务页面(showsCloseButton: true)
                }
                // 在同步任务里点“检查更改”时，处理页面要从这个弹出页面上弹出
                .modifier(同步待处理弹出())
                .平台近全屏弹窗(dragIndicator: .visible)
                .弹窗缩放转场(
                    sourceID: "LibrarySyncTaskSheet",
                    in: namespace
                )
            }
            .sheet(isPresented: $showAccountSheet) {
                用户页面(
                    auth: auth,
                    isPresented: $showAccountSheet
                )
                .平台近全屏弹窗(dragIndicator: .hidden)
                .弹窗缩放转场(
                    sourceID: "LibraryAccountSheet",
                    in: namespace
                )
            }
            .sheet(item: $editorTarget) { target in
                let displayedTitle = displayTitle(for: target.item)

                资料库编辑页面(
                    vnID: target.item.id,
                    title: displayedTitle,
                    token: auth.token,
                    currentItem: target.item,
                    releases: [],
                    mode: target.mode,
                    loadsReleasesOnAppear: target.mode == .full
                ) {
                    await loadList(forceRefresh: true)
                }
                .平台近全屏弹窗(dragIndicator: .visible)
                .弹窗缩放转场(
                    sourceID: editorTransitionID(for: target.item),
                    in: namespace
                )
            }
            .sheet(item: $otherEditorTarget) { entry in
                作品资料库编辑页面(entry: entry, title: displayTitle(for: entry))
                    .平台近全屏弹窗(dragIndicator: .visible)
                    .弹窗缩放转场(
                        sourceID: otherEditorTransitionID(for: entry),
                        in: namespace
                    )
            }
            .无法编辑资料库提示($需要登录的平台)
            .Senkou订阅弹出(
                isPresented: Binding {
                    Senkou订阅类型 != nil
                } set: { isPresented in
                    if !isPresented { Senkou订阅类型 = nil }
                }
            ) {
                // 订阅或恢复成功后切换到选择的类型
                if let type = Senkou订阅类型 { selectedType = type }
            }
            // 订阅到期后回到视觉小说
            .onChange(of: senkou.已解锁, initial: true) { _, unlocked in
                if senkou.已确认, !unlocked, selectedType != .visualNovel {
                    selectedType = .visualNovel
                }
            }
            .onChange(of: senkou.已确认) { _, confirmed in
                if confirmed, !senkou.已解锁, selectedType != .visualNovel {
                    selectedType = .visualNovel
                }
            }
            // 用 isPresented 的写法：同一视图上还有别的提示，旧的 alert(item:) { Alert } 不会弹出
            .alert(
                "从资料库删除",
                isPresented: Binding {
                    otherDeleteRequest != nil
                } set: { isPresented in
                    if !isPresented { otherDeleteRequest = nil }
                },
                presenting: otherDeleteRequest
            ) { entry in
                Button("从资料库删除", role: .destructive) {
                    Task {
                        do {
                            try await sync.删除(entry)
                        } catch {
                            apiErrorMessage = error.localizedDescription
                        }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: { entry in
                Text(verbatim: String(
                    format: String(localized: "要从资料库删除“%@”吗？"),
                    displayTitle(for: entry).text
                ))
            }
            .alert(
                "从资料库删除",
                isPresented: Binding {
                    deleteRequest != nil
                } set: { isPresented in
                    if !isPresented { deleteRequest = nil }
                },
                presenting: deleteRequest
            ) { request in
                Button("从资料库删除", role: .destructive) {
                    Task {
                        await deleteFromLibrary(request.item)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: { request in
                Text(verbatim: deleteConfirmationText(for: request.item))
            }
            .alert("无法获取", isPresented: Binding(
                get: { apiErrorMessage != nil },
                set: { if !$0 { apiErrorMessage = nil } }
            )) {
                Button("好") {
                    apiErrorMessage = nil
                }
            } message: {
                Text(verbatim: apiErrorMessage ?? String(localized: "未知错误。"))
            }
            .overlay(alignment: .bottom) {
                模糊解除提示(
                    isPresented: blurRevealConfirmation.isPromptVisible
                )
                .padding(.bottom, 18)
            }
            .onDisappear {
                blurRevealConfirmation.cancel()
                resetRevealedRatings()
            }
            .background {
                if sidebarType != nil {
                    Sidebar隐藏检测 { hidden in
                        if sidebar已隐藏 != hidden { sidebar已隐藏 = hidden }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }

    private var accountToolbarButton: some View {
        Button {
            showAccountSheet = true
        } label: {
            鲲账户头像(
                profile: kunAccount.isLoggedIn
                    ? kunAccount.profile
                    : nil,
                size: 30
            )
        }
        .buttonStyle(.plain)
        .contentShape(Circle())
        .matchedTransitionSource(
            id: "LibraryAccountSheet",
            in: namespace
        )
        .accessibilityLabel("用户与设置")
    }

    /// 同步任务：需要确认时打开确认页面，其他情况打开同步任务页面。图标随同步状态变化。
    private var syncTaskButton: some View {
        Button {
            if case .需要确认 = 同步提示 {
                sync.显示待处理 = true
            } else {
                显示同步任务 = true
            }
        } label: {
            同步任务按钮图标(提示: 同步提示)
                .font(.body.weight(.semibold))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .matchedTransitionSource(
            id: "LibrarySyncTaskSheet",
            in: namespace
        )
        .accessibilityLabel("同步任务")
    }

    private var 正在恢复会话: Bool {
        auth.isRestoringSession || (bangumiAccount.isRestoringSession && !bangumiAccount.isLoggedIn)
    }

    /// 已从本地凭据读出任意账户登录信息时，即使 App 层的 `.onChange` 还没跑完 `更新资料库所有者`，也不应闪出“需要登录”。
    private var 应有所有者: Bool {
        library.所有者 != nil
            || PaperAccount账户.shared.isLoggedIn
            || (auth.isLoggedIn && !auth.userID.isEmpty)
            || myAnimeListAccount.isLoggedIn
            || bangumiAccount.isLoggedIn
            || !sync.已登录平台.isEmpty
    }

    private var 显示分段控件: Bool {
        paperVNSyncEnabled && (应有所有者 || 正在恢复会话)
    }

    /// 原生分段控件：放得下时占满整行，放不下时按文字的实际宽度排开并可以左右滑动，不用缩短状态名称。
    /// 最左边的圆形按钮选择作品类型。
    private var statusPicker: some View {
        可滚动分段控件(
            titles: statusOptions.map(statusTitle),
            selectedIndex: Binding(
                get: { statusOptions.firstIndex(of: 有效状态) ?? 0 },
                set: {
                    状态所属类型 = selectedType
                    selectedStatus = statusOptions[$0]
                }
            ),
            前导菜单: typeMenu
        )
        .frame(maxWidth: .infinity)
        .accessibilityLabel("状态")
    }

    /// 选择动画、漫画、轻小说时没有 PaperVN Senkou 会弹出订阅页面，选择不变。
    /// 隐藏延迟免费功能时只能看视觉小说，不显示类型按钮；iPad 在 Sidebar 里选类型，也不显示。
    private var typeMenu: 分段栏前导菜单? {
        guard !senkou.隐藏延迟免费功能, sidebarType == nil || sidebar已隐藏 else { return nil }
        let types = 作品类型.allCases
        let selection = 类型选择
        return 分段栏前导菜单(
            选项: types.map { .init(title: $0.localizedTitle, symbolName: $0.symbolName) },
            选中: types.firstIndex(of: selectedType) ?? 0,
            accessibilityLabel: String(localized: "类型")
        ) { selection.wrappedValue = types[$0] }
    }

    private var listPositionKey: String {
        "\(selectedType.rawValue)|\(有效状态?.rawValue ?? "all")"
    }

    private var statusOptions: [资料库状态?] {
        [nil] + 资料库状态.allCases.map(Optional.some)
    }

    private func statusTitle(_ option: 资料库状态?) -> String {
        option?.localizedTitle(for: selectedType) ?? String(localized: "全部")
    }

    /// 右上角的“更多”菜单：选择、排序和筛选。
    private var sortMenu: some View {
        Menu {
            Section {
                Button {
                    withAnimation { 编辑模式 = .active }
                } label: {
                    Label("选择", systemImage: "checkmark.circle")
                }
                .disabled(!有作品)
            }

            Picker("排序方式", selection: selectedSortBinding) {
                ForEach(用户列表排序.allCases) { sort in
                    Label {
                        Text(verbatim: sort.localizedTitle)
                    } icon: {
                        Image(systemName: sort.symbolName)
                    }
                    .tag(sort)
                }
            }
            .pickerStyle(.inline)

            Picker("排序方向", selection: $selectedSort.isDescending) {
                Label("升序", systemImage: "arrow.up")
                    .tag(false)
                Label("降序", systemImage: "arrow.down")
                    .tag(true)
            }
            .pickerStyle(.inline)

            if selectedType == .visualNovel, !可选标签.isEmpty {
                Section(String(localized: "资料库标签", defaultValue: "标签", comment: "VNDB用户列表的标签（labels），不是作品的内容标签（tags）")) {
                    ForEach(可选标签) { tag in
                        Toggle(isOn: tagBinding(tag.id)) {
                            if tag.private {
                                Label(tag.显示名称, systemImage: "lock")
                            } else {
                                Text(verbatim: tag.显示名称)
                            }
                            Text("\(标签作品数[tag.id] ?? 0)部作品")
                        }
                        // 可以连续选择多个标签
                        .menuActionDismissBehavior(.disabled)
                    }
                }
            }

            if selectedType == .anime, 仓鼠模式.已启用 {
                Section {
                    Toggle(isOn: $仅显示未下载完) {
                        Label("未下载", systemImage: "internaldrive")
                    }
                }
            }
        } label: {
            // 按标签或下载筛选时换成实心图标
            Image(systemName: 正在按标签筛选 || 正在按下载筛选 ? "ellipsis.circle.fill" : "ellipsis")
                .font(.body.weight(.semibold))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .accessibilityLabel("更多")
        .accessibilityValue(
            ListFormatter.localizedString(
                byJoining: [selectedSort.sort.localizedTitle, sortDirectionTitle] + 可选标签
                    .filter { selectedTagIDs.contains($0.id) }
                    .map(\.显示名称)
                    + (正在按下载筛选 ? [String(localized: "未下载")] : [])
            )
        )
    }

    private var 正在按下载筛选: Bool {
        selectedType == .anime && 仓鼠模式.已启用 && 有效仅显示未下载完
    }

    private var 正在按标签筛选: Bool {
        selectedType == .visualNovel && !有效标签IDs.isEmpty
    }

    /// VNDB账户里的标签；还没读到时用作品上已有的标签。
    private var 可选标签: [用户列表标签信息] {
        guard vndb标签.isEmpty else { return vndb标签 }
        var seen: Set<Int> = []
        return library.条目.lazy
            .compactMap(\.vndb?.labels)
            .joined()
            .filter { $0.可作为标签 && seen.insert($0.id).inserted }
            .map { 用户列表标签信息(id: $0.id, label: $0.label, private: false) }
            .sorted { $0.id < $1.id }
    }

    private func tagBinding(_ id: Int) -> Binding<Bool> {
        Binding(
            get: { selectedTagIDs.contains(id) },
            set: { isOn in
                if isOn { selectedTagIDs.insert(id) } else { selectedTagIDs.remove(id) }
            }
        )
    }

    private var selectedStatusTitle: String {
        有效状态?.localizedTitle(for: selectedType) ?? String(localized: "全部")
    }

    /// 平时的工具栏：账户、反馈、同步任务与“更多”菜单。
    @ToolbarContentBuilder
    private var normalToolbar: some ToolbarContent {
        if sidebarType == nil {
            ToolbarItem(placement: .平台前导操作) {
                if hasVerticalToolbar {
                    反馈与参与菜单()
                } else {
                    accountToolbarButton
                }
            }

            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .平台前导操作)
            }

            ToolbarItem(placement: .平台前导操作) {
                if hasVerticalToolbar {
                    accountToolbarButton
                } else {
                    反馈与参与菜单()
                }
            }
        }

        // iPad 在 Sidebar 里选类型，账户在 Sidebar 底部，前导位置只放反馈
        if sidebarType != nil {
            ToolbarItem(placement: .平台前导操作) {
                反馈与参与菜单()
            }
        }

        ToolbarItem(placement: .平台主操作) {
            syncTaskButton
        }
        .平台可见优先级(.高)

        // 同步任务与排序是两个独立的按钮
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .平台主操作)
        }

        ToolbarItem(placement: .平台主操作) {
            sortMenu
        }
        .平台可见优先级(.高)
    }

    /// 多选时的工具栏：全选、完成，底部是编辑和删除。
    @ToolbarContentBuilder
    private var selectionToolbar: some ToolbarContent {
        ToolbarItem(placement: .平台前导操作) {
            Button {
                已选择 = 已全选 ? [] : 可选择的ID
            } label: {
                if 已全选 { Text("取消全选") } else { Text("全选") }
            }
            .disabled(可选择的ID.isEmpty)
        }
        ToolbarItem(placement: .平台主操作) {
            Button {
                withAnimation { 编辑模式 = .inactive }
            } label: {
                Label("完成", systemImage: "checkmark")
            }
            .液态玻璃醒目按钮(in: Circle())
        }
        ToolbarItemGroup(placement: .bottomBar) {
            // 批量编辑页从这个按钮缩放展开
            Button {
                开始批量编辑()
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .matchedTransitionSource(
                id: "LibraryBatchEditSheet",
                in: namespace
            )
            .disabled(已选择.isEmpty)
            Spacer()
            // 确认挂在按钮上，提示直接从按钮展开；样式与文案照“照片”删除照片
            Button {
                if 可以批量编辑() { 显示批量删除确认 = true }
            } label: {
                Label("删除", systemImage: "trash")
            }
            .disabled(已选择.isEmpty)
            .confirmationDialog(
                批量删除按钮标题,
                isPresented: $显示批量删除确认,
                titleVisibility: .hidden
            ) {
                Button(role: .destructive) {
                    Task { await 批量删除() }
                } label: {
                    批量删除按钮标题
                }
                Button("取消", role: .cancel) {}
            } message: {
                if 已选择.count == 1 {
                    Text("此作品将从资料库和已登录的平台中删除。你可以在“最近更改”中撤销。")
                } else {
                    Text("这些作品将从资料库和已登录的平台中删除。你可以在“最近更改”中撤销。")
                }
            }
        }
    }

    /// “删除作品”“删除3部作品”，照“照片”的“删除2张照片”。
    private var 批量删除按钮标题: Text {
        已选择.count == 1 ? Text("删除作品") : Text("删除\(已选择.count)部作品")
    }

    private var 正在选择: Bool { 编辑模式.isEditing }

    /// 当前列表里显示着的作品（已经按状态、筛选和搜索过滤）。
    private var 可选择的ID: Set<String> {
        Set(searchedListItems.map(\.id) + searchedOtherEntries.map(\.id))
    }

    private var 已全选: Bool {
        !可选择的ID.isEmpty && 可选择的ID.isSubset(of: 已选择)
    }

    /// 选中的作品在资料库中的条目。视觉小说的行 ID 是VNDB ID，换成资料库的 ID。
    private var 选中的条目: [本地资料库条目] {
        let keys = Set(已选择.map { selectedType == .visualNovel ? 本地资料库条目.视觉小说ID($0) : $0 })
        return library.条目.filter { keys.contains($0.id) }
    }

    /// 从按住菜单进入多选，这一行默认选中。
    private func 开始选择(_ id: String) {
        withAnimation { 编辑模式 = .active }
        // 列表进入编辑模式时会清空选择，等它切换完再选中
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            已选择 = [id]
        }
    }

    /// 已登录的平台都无法同步这类作品时不能编辑，显示提示。
    private func 可以批量编辑() -> Bool {
        需要登录的平台 = sync.需要登录才能编辑(selectedType)
        return 需要登录的平台 == nil
    }

    private func 开始批量编辑() {
        guard 可以批量编辑() else { return }
        let entries = 选中的条目
        guard !entries.isEmpty else { return }
        批量编辑作品 = 资料库批量编辑目标(entries: entries, 类型: selectedType)
    }

    /// 和回退一样逐部删除：视觉小说从VNDB删除，其他作品由 PaperVN Sync 从已登录的平台删除。整批记为一条最近更改。
    @MainActor
    private func 批量删除() async {
        let targets = Dictionary(选中的条目.map { ($0.id, Optional<本地资料库条目>.none) }, uniquingKeysWith: { first, _ in first })
        guard !targets.isEmpty else { return }
        withAnimation { 编辑模式 = .inactive }
        let result = await 资料库更改记录.shared.应用(targets, 原因: .手动编辑, vndbToken: auth.token)
        if !result.失败.isEmpty {
            apiErrorMessage = result.失败.map { "\($0.标题)：\($0.原因)" }.joined(separator: "\n")
        }
    }

    /// iPad Sidebar 里按类型列出时，标题与 Sidebar 里的类型名称一致。
    private var navigationBarTitle: String {
        sidebarType?.localizedTitle ?? String(localized: "资料库")
    }

    private var sortDirectionTitle: String {
        selectedSort.isDescending
            ? String(localized: "降序")
            : String(localized: "升序")
    }

    private var selectedSortBinding: Binding<用户列表排序> {
        Binding(
            get: { selectedSort.sort },
            set: { selectedSort = 资料库排序选择(sort: $0) }
        )
    }

    /// 同步顺序：先从 Paper Cloud 取回其他设备的更改，再写入并导入VNDB，再读取 PotatoVN、同步其他平台，
    /// 最后把这次同步的结果与最近更改一起上传到 Paper Cloud。
    @discardableResult
    private func loadList(forceRefresh: Bool = false) async -> Bool {
        guard !auth.isRestoringSession, library.所有者 != nil else { return false }
        自动载入中计数 += 1
        defer { 自动载入中计数 -= 1 }
        apiErrorMessage = nil
        await library.等待载入()
        guard !library.载入失败 else { return false }
        await PaperAccount账户.shared.同步资料库()
        // Bangumi 的视觉小说先加进资料库，登录了VNDB时紧接着写入VNDB
        await sync.导入Bangumi视觉小说()
        if auth.isLoggedIn, !auth.token.isEmpty, !auth.userID.isEmpty {
            await sync.从VNDB导入(
                token: auth.token,
                userID: auth.userID,
                forceRefresh: forceRefresh
            )
            // 已有作品时，失败只在同步任务按钮上提示
            if case let .失败(message) = sync.任务[.vndb]?.状态,
               library.条目.isEmpty {
                apiErrorMessage = message
            }
        }
        // PotatoVN 只读取：游玩时长传入游玩路径，资料库中没有的作品等用户选择
        await sync.同步PotatoVN()
        await sync.同步动画漫画()
        await PaperAccount账户.shared.同步资料库()
        let items = library.条目.compactMap(\.vndb)
        apiService.prefetchRecentlyChanged(items)
        apiService.prefetchVisualNovelGraph(vnIDs: items.map(\.id))
        return !Task.isCancelled && !library.载入失败
    }

    private var automaticListLoadID: 资料库自动加载标识 {
        资料库自动加载标识(
            isSyncEnabled: paperVNSyncEnabled,
            token: auth.token,
            userID: auth.userID,
            isLoggedIn: auth.isLoggedIn,
            isRestoringSession: auth.isRestoringSession,
            owner: library.所有者,
            syncedPlatforms: sync.已登录平台,
            bangumiRestoringWithoutProfile: bangumiAccount.isRestoringSession && !bangumiAccount.isLoggedIn,
            loadFailed: library.载入失败
        )
    }

    private var 当前列表快照键: 资料库列表快照键 {
        资料库列表快照键(
            修订号: library.修订号,
            类型: selectedType,
            状态: 有效状态,
            标签IDs: 有效标签IDs,
            仅未下载完: 正在按下载筛选,
            合并特别篇: mergesSpecials,
            分开未发行: separatesUnreleased,
            排序: selectedSort,
            偏好语言: preferredTitleLang,
            回退语言: fallbackTitleLang,
            允许非官方标题: allowUnofficialTitles
        )
    }

    private var 当前列表快照: 资料库列表快照 {
        列表缓存.获取(键: 当前列表快照键) {
            计算列表快照()
        }
    }

    private var listItems: [用户列表项目] { 当前列表快照.listItems }
    private var otherEntries: [本地资料库条目] { 当前列表快照.otherEntries }
    private var 特别篇分组: [String: [本地资料库条目]] { 当前列表快照.特别篇分组 }
    private var 标签作品数: [Int: Int] { 当前列表快照.标签作品数 }

    /// 从本地资料库按类型、状态（视觉小说还有标签）筛选并排序。
    private func 计算列表快照() -> 资料库列表快照 {
        let statusFilter = 有效状态
        let tagFilter = 有效标签IDs
        var entries = library.条目.filter { entry in
            entry.类型 == selectedType
                && (statusFilter == nil || entry.状态 == statusFilter)
        }
        var tagCounts: [Int: Int] = [:]
        if selectedType == .visualNovel {
            for entry in entries {
                for id in entry.vndb?.标签ID ?? [] { tagCounts[id, default: 0] += 1 }
            }
        }
        // 特别篇与正篇合并显示：正篇也在资料库里的特别篇不单独列出（不论状态），收在正篇那一行
        var groups: [String: [本地资料库条目]] = [:]
        if mergesSpecials, selectedType == .anime {
            groups = 特别篇合并显示.分组(library.条目)
            let merged = Set(groups.values.flatMap { $0.map(\.id) })
            entries = entries.filter { !merged.contains($0.id) }
        }
        if 正在按下载筛选 {
            entries = entries.filter { entry in
                资源持有记录.未下载完(entry)
                    || (groups[entry.id] ?? []).contains(where: 资源持有记录.未下载完)
            }
        }
        if 正在按标签筛选 {
            entries = entries.filter { entry in
                entry.vndb.map { !$0.标签ID.isDisjoint(with: tagFilter) } ?? false
            }
        }
        var 视觉小说 = 资料库排序.排序(
            entries.compactMap(\.vndb),
            by: selectedSort.sort,
            isDescending: selectedSort.isDescending
        ) { displayTitle(for: $0).text }
        var 其他作品 = 资料库排序.排序(
            entries.filter { $0.vndb == nil },
            by: selectedSort.sort,
            isDescending: selectedSort.isDescending
        ) { displayTitle(for: $0).text }

        var 未发行: Set<String> = []
        if separatesUnreleased, statusFilter == .planning {
            let 未发行视觉小说 = 视觉小说.filter(资料库排序.未发行)
            let 未发行其他作品 = 其他作品.filter(资料库排序.未发行)
            未发行 = Set(未发行视觉小说.map(\.id) + 未发行其他作品.map(\.id))
            // 未发行的放到最后，索引条按这个顺序分段，与列表显示的顺序一致
            视觉小说 = 视觉小说.filter { !未发行.contains($0.id) } + 未发行视觉小说
            其他作品 = 其他作品.filter { !未发行.contains($0.id) } + 未发行其他作品
        }
        return 资料库列表快照(
            listItems: 视觉小说,
            otherEntries: 其他作品,
            特别篇分组: groups,
            未发行IDs: 未发行,
            标签作品数: tagCounts
        )
    }

    private func 视觉小说行(_ item: 用户列表项目) -> some View {
        NavigationLink(value: item) {
            资料库列表行(
                item: item,
                isCoverRevealed:
                    revealedCoverIDs.contains(item.id),
                isAverageRatingRevealed:
                    revealedRatingIDs.contains(item.id),
                revealCover: {
                blurRevealConfirmation.request(
                    id: "library-cover-\(item.id)"
                ) {
                    withAnimation(
                        .easeInOut(duration: 0.22)
                    ) {
                        let _ = revealedCoverIDs.insert(
                            item.id
                        )
                    }
                }
                },
                revealAverageRating: {
                blurRevealConfirmation.request(
                    id: "library-rating-\(item.id)"
                ) {
                    withAnimation(
                        .easeInOut(duration: 0.22)
                    ) {
                        let _ = revealedRatingIDs.insert(
                            item.id
                        )
                    }
                }
                }
            )
        }
        .matchedTransitionSource(
            id: editorTransitionID(for: item),
            in: namespace
        )
        .swipeActions(
            edge: .trailing,
            allowsFullSwipe: true
        ) {
            deleteButton(for: item, source: .swipe)
        }
        .swipeActions(
            edge: .leading,
            allowsFullSwipe: true
        ) {
            Button {
                presentEditor(for: item, mode: .full)
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .tint(.blue)
        }
        .contextMenu {
            Button {
                presentEditor(for: item, mode: .full)
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            Button {
                开始选择(item.id)
            } label: {
                Label("选择", systemImage: "checkmark.circle")
            }

            if !parentalControls.policy.blocksUntrustedExternalLinks {
                ShareLink(
                    item: URL(
                        string: "https://vndb.org/\(item.id)"
                    )!
                ) {
                    Label("共享", systemImage: "square.and.arrow.up")
                }

                Divider()
            }

            deleteButton(
                for: item,
                source: .contextMenu
            )
        }
    }

    private func 其他作品行(_ entry: 本地资料库条目) -> some View {
        Group {
            if let target = entry.详情目标(标题: displayTitle(for: entry).text) {
                NavigationLink(value: target) {
                    资料库作品行视图(for: entry)
                }
            } else {
                资料库作品行视图(for: entry)
            }
        }
        .matchedTransitionSource(
            id: otherEditorTransitionID(for: entry),
            in: namespace
        )
        .contextMenu { otherEntryMenu(entry) }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            // 不用 .destructive：它会让列表立刻移除这一行，而确认之前作品还在资料库里
            Button {
                if 可以编辑(entry) { otherDeleteRequest = entry }
            } label: {
                Label("删除", systemImage: "trash")
            }
            .tint(.red)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                if 可以编辑(entry) { otherEditorTarget = entry }
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .tint(.blue)
        }
    }

    private func 过滤其他作品(
        _ entries: [本地资料库条目],
        特别篇分组 groups: [String: [本地资料库条目]]
    ) -> [本地资料库条目] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        func matches(_ entry: 本地资料库条目) -> Bool {
            // 后台设置的标题也能搜到
            (entry.全部标题 + (entry.显示用多语言标题 ?? []).map(\.title)).contains { $0.localizedCaseInsensitiveContains(query) }
        }
        // 收在正篇里的特别篇按特别篇的标题也能搜到正篇
        return entries.filter { entry in matches(entry) || (groups[entry.id] ?? []).contains(where: matches) }
    }

    private var searchedOtherEntries: [本地资料库条目] {
        let 快照 = 当前列表快照
        return 过滤其他作品(快照.otherEntries, 特别篇分组: 快照.特别篇分组)
    }

    private var 有作品: Bool {
        当前列表快照.有作品
    }

    /// 已登录的平台都无法同步这类作品时不能编辑，显示提示。
    private func 可以编辑(_ entry: 本地资料库条目) -> Bool {
        需要登录的平台 = sync.需要登录才能编辑(entry.类型)
        return 需要登录的平台 == nil
    }

    /// 和视觉小说的按住菜单一致：编辑、共享、从资料库删除。
    @ViewBuilder
    private func otherEntryMenu(_ entry: 本地资料库条目) -> some View {
        Button {
            if 可以编辑(entry) { otherEditorTarget = entry }
        } label: {
            Label("编辑", systemImage: "square.and.pencil")
        }
        Button {
            开始选择(entry.id)
        } label: {
            Label("选择", systemImage: "checkmark.circle")
        }
        if let mal = entry.myAnimeList,
           !parentalControls.policy.blocksUntrustedExternalLinks,
           let url = URL(string: "https://myanimelist.net/\(mal.kind.rawValue)/\(mal.id)") {
            ShareLink(item: url) {
                Label("共享", systemImage: "square.and.arrow.up")
            }
            Divider()
        }
        Button(role: .destructive) {
            if 可以编辑(entry) { otherDeleteRequest = entry }
        } label: {
            Label("从资料库删除", systemImage: "trash")
        }
    }

    /// 作品较多时才显示滚动位置气泡。
    private var 显示索引条: Bool {
        !isShowingListPlaceholders && !索引段缓存.isEmpty
    }

    private func 刷新索引段() {
        let 作品 = searchedListItems
        索引作品数 = 作品.count
        索引段缓存 = 作品.count >= 20
            ? 资料库索引.分段(作品, 排序: selectedSort.sort) { displayTitle(for: $0).text }
            : []
    }

    private var 当前类型正在同步: Bool {
        let active = 同步中平台.union(PaperVNSync中心.同步中平台(sync.任务))
        if selectedType == .visualNovel {
            return active.contains(.vndb) || bangumi导入中 || sync.正在导入Bangumi视觉小说
        }
        return 动画漫画同步中 || sync.正在同步动画漫画 || !active.isDisjoint(with: 资料库平台.动画漫画平台)
    }

    private var 云端正在同步: Bool {
        云端同步中 || PaperAccount账户.shared.正在同步资料库
    }

    private func 是否显示占位(有作品: Bool) -> Bool {
        资料库占位判定.应显示占位(
            有作品: 有作品,
            恢复会话中: 正在恢复会话,
            本地已载入: library.已载入,
            本地全部为空: library.条目.isEmpty,
            当前类型本地为空: !library.条目.contains { $0.类型 == selectedType },
            正在自动载入: 自动载入中计数 > 0,
            待首次自动载入: 已自动载入 != automaticListLoadID,
            当前类型正在同步: 当前类型正在同步,
            云端正在同步: 云端正在同步,
            本地载入失败: library.载入失败
        )
    }

    private var isShowingListPlaceholders: Bool {
        是否显示占位(有作品: 有作品)
    }

    private func 过滤视觉小说(_ items: [用户列表项目]) -> [用户列表项目] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }

        return items.filter { item in
            if item.vn.title.localizedCaseInsensitiveContains(query) {
                return true
            }
            return item.vn.titles?.contains { title in
                title.title.localizedCaseInsensitiveContains(query)
                    || title.latin?.localizedCaseInsensitiveContains(query) == true
            } == true
        }
    }

    private var searchedListItems: [用户列表项目] {
        过滤视觉小说(listItems)
    }

    @ViewBuilder
    private func deleteButton(
        for item: 用户列表项目,
        source: 资料库删除来源
    ) -> some View {
        if source == .swipe {
            Button {
                deleteRequest = 资料库删除请求(
                    item: item,
                    source: source
                )
            } label: {
                Label("删除", systemImage: "trash")
            }
            .tint(.red)
            .disabled(isDeleting)
        } else {
            Button(role: .destructive) {
                deleteRequest = 资料库删除请求(
                    item: item,
                    source: source
                )
            } label: {
                Label("从资料库删除", systemImage: "trash")
            }
            .disabled(isDeleting)
        }
    }

    private func displayTitle(
        for item: 用户列表项目
    ) -> 标题工具.标题结果 {
        标题工具.获取主标题(
            titles: item.显示用多语言标题,
            defaultTitle: item.vn.title,
            偏好: preferredTitleLang,
            回退: fallbackTitleLang,
            允许非官方: allowUnofficialTitles
        )
    }

    private func displayTitle(for entry: 本地资料库条目) -> 标题工具.标题结果 {
        entry.显示标题(偏好: preferredTitleLang, 回退: fallbackTitleLang, 允许非官方: allowUnofficialTitles)
    }

    private func deleteConfirmationText(
        for item: 用户列表项目
    ) -> String {
        let title = displayTitle(for: item)
        return String(
            format: String(localized: "要从资料库删除“%@”吗？"),
            title.text
        )
    }

    /// 动画、漫画与轻小说的行。平均评分的模糊和视觉小说一样：第一次点按提示，再点按一次解除。
    private func 资料库作品行视图(for entry: 本地资料库条目) -> 资料库作品行 {
        资料库作品行(
            entry: entry,
            特别篇: 特别篇分组[entry.id] ?? [],
            isAverageRatingRevealed: revealedRatingIDs.contains(entry.id),
            revealAverageRating: {
                blurRevealConfirmation.request(id: "library-rating-\(entry.id)") {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        let _ = revealedRatingIDs.insert(entry.id)
                    }
                }
            }
        )
    }

    private func resetRevealedRatings() {
        revealedRatingIDs.removeAll()
        revealedCoverIDs.removeAll()
        blurRevealConfirmation.cancel()
    }

    @MainActor
    private func deleteFromLibrary(_ item: 用户列表项目) async {
        guard !isDeleting else { return }
        isDeleting = true
        deleteRequest = nil

        do {
            try await apiService.deleteUserListEntry(
                token: auth.token,
                vnID: item.id
            )
            library.删除(id: 本地资料库条目.视觉小说ID(item.id))
        } catch {
            apiErrorMessage = error.localizedDescription
        }

        isDeleting = false
    }

    private func presentEditor(
        for item: 用户列表项目,
        mode: 资料库编辑模式
    ) {
        editorTarget = 资料库编辑目标(item: item, mode: mode)
    }

    private func otherEditorTransitionID(for entry: 本地资料库条目) -> String {
        "LibraryEditorSheet-\(entry.id)"
    }

    private func editorTransitionID(for item: 用户列表项目) -> String {
        "LibraryEditorSheet-\(item.id)"
    }
}

private struct 资料库批量编辑目标: Identifiable {
    let id = UUID()
    let entries: [本地资料库条目]
    let 类型: 作品类型
}

private struct 资料库编辑目标: Identifiable {
    let item: 用户列表项目
    let mode: 资料库编辑模式

    var id: String {
        "\(item.id)-\(mode.rawValue)"
    }
}

struct 资料库列表占位行: View {
    let index: Int
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var coverCornerRadius: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
    }

    @ViewBuilder
    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: coverCornerRadius, style: .continuous)
                .fill(Color.secondary.opacity(0.14))
                .frame(width: 72, height: 100)

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                多语言列表文本(
                    文本: index.isMultiple(of: 2)
                        ? String(localized: "正在加载…")
                        : String(localized: "视觉小说标题"),
                    isJapanese: false,
                    层级: .主标题
                )
                    .lineLimit(1)

                多语言列表文本(
                    文本: "正在加载…",
                    isJapanese: false,
                    层级: .副标题
                )
                    .lineLimit(1)

                Text("游玩状态")
                    .font(.caption)

                HStack(spacing: 8) {
                    Text("0000-00-00")
                    Text("0")
                }
                .font(.caption2)
            }

            Spacer(minLength: 0)
        }
        .redacted(reason: .placeholder)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct 资料库列表行: View {
    let item: 用户列表项目
    let isCoverRevealed: Bool
    let isAverageRatingRevealed: Bool
    let revealCover: () -> Void
    let revealAverageRating: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @作品列表标题偏好读取 private var 标题偏好
    @AppStorage(App设置键.blurAverageRating) private var blurAverageRating = false
    @AppStorage(App设置键.contentFilterEnabled) private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold) private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold) private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode) private var filterMode: 内容过滤模式 = .both

    private var coverCornerRadius: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
    }

    var body: some View {
        var 内容 = 作品列表行内容(item, 标题: 标题偏好)
        内容.平均评分已模糊 = blurAverageRating && item.vote == nil && !isAverageRatingRevealed
        内容.显示平均评分 = revealAverageRating

        return 作品列表行(场景: .library, 内容: 内容) {
            cover
        }
    }

    private var cover: some View {
        let coverIsRestricted = shouldRestrictCover && !isCoverRevealed

        return ZStack {
            CachedAsyncImage(
                url: URL(
                    string: item.vn.image?.url
                        ?? item.vn.image?.thumbnail
                        ?? ""
                ),
                contentMode: .fill,
                targetMaxPixelSize: 300
            )
            .frame(width: 72, height: 100)
            .clipped()
            .应用不安全内容限制(
                coverIsRestricted,
                method: .blurred,
                blurRadius: 18
            )

            if coverIsRestricted && canRevealCover {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: revealCover)
                    .accessibilityLabel("连按两次以解除模糊")
            }
        }
        .frame(width: 72, height: 100)
        .background(Color.secondary.opacity(0.1))
        .clipShape(
            RoundedRectangle(
                cornerRadius: coverCornerRadius,
                style: .continuous
            )
        )
    }

    private var shouldRestrictCover: Bool {
        内容安全限制判定.图片需要限制(
            sexual: item.vn.image?.sexual,
            violence: item.vn.image?.violence,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            violenceThreshold: violenceThreshold,
            mode: filterMode
        )
    }

    private var canRevealCover: Bool {
        内容安全限制判定.图片允许手动解除模糊(
            sexual: item.vn.image?.sexual,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            mode: filterMode
        )
    }
}

#Preview {
    资料库()
        .environmentObject(PaperVNPremiumStore(previewing: true))
        .environmentObject(用户登录(previewing: true))
        .environmentObject(鲲Galgame账户(previewing: true))
        .environmentObject(Bangumi账户(previewing: true))
        .environmentObject(MyAnimeList账户(previewing: true))
        .environmentObject(家长控制中心.shared)
}

/// 可以横向滚动的原生分段控件。
///
/// 系统分段控件放进SwiftUI的ScrollView后，横向拖动会被控件接住、容易误切换。
/// 这里用UIScrollView包住UISegmentedControl，手指开始横向滑动时取消控件上的触摸，交给滚动。
struct 可滚动分段控件: UIViewRepresentable {
    let titles: [String]
    @Binding var selectedIndex: Int
    /// 最左边的圆形按钮，点按展开菜单，例如资料库的作品类型。
    var 前导菜单: 分段栏前导菜单? = nil
    /// 下面的列表会被整个换掉时（如搜索页切换分类），传入能区分列表的值；变了就重新找要跟随的列表。
    var 列表标识: AnyHashable? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> 资料库分段栏视图 {
        let view = 资料库分段栏视图()
        view.scrollView.delegate = context.coordinator
        view.scrollView.segmentedControl.addTarget(
            context.coordinator,
            action: #selector(Coordinator.selectionChanged(_:)),
            for: .valueChanged
        )
        return view
    }

    func updateUIView(_ view: 资料库分段栏视图, context: Context) {
        context.coordinator.parent = self
        view.setLeadingMenu(前导菜单)
        view.setListIdentity(列表标识)
        view.scrollView.setTitles(titles)
        if view.scrollView.segmentedControl.selectedSegmentIndex != selectedIndex {
            view.scrollView.segmentedControl.selectedSegmentIndex = selectedIndex
        }
    }

    /// 分段控件上下的留白。下边距也是它和下方第一个列表分组之间看起来的距离。
    static let 上边距: CGFloat = 4
    static let 下边距: CGFloat = 8

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: 资料库分段栏视图, context: Context) -> CGSize? {
        let controlHeight = uiView.scrollView.segmentedControl.intrinsicContentSize.height
        let height = controlHeight + Self.上边距 + Self.下边距
        let menuWidth = 前导菜单 == nil ? 0 : controlHeight + 资料库分段栏视图.菜单间距
        return CGSize(width: proposal.width ?? uiView.scrollView.contentWidth + menuWidth + 32, height: height)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: 可滚动分段控件

        init(_ parent: 可滚动分段控件) {
            self.parent = parent
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            (scrollView as? 分段滚动视图)?.updateEdgeMask()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            guard let view = scrollView as? 分段滚动视图 else { return }
            view.didScrollDuringTouch = true
            // 只有选中块真的被拖走时才恢复，重复设置同一个值也会播放一次选中动画
            if view.segmentedControl.selectedSegmentIndex != parent.selectedIndex {
                UIView.performWithoutAnimation {
                    view.segmentedControl.selectedSegmentIndex = parent.selectedIndex
                }
            }
        }

        /// 这次触摸里横向滚动过，就不是点按：撤销分段控件自己做的切换。
        @objc func selectionChanged(_ control: UISegmentedControl) {
            guard let view = control.superview as? 分段滚动视图 else { return }
            if view.didScrollDuringTouch || view.isDragging || view.isDecelerating {
                if control.selectedSegmentIndex != parent.selectedIndex {
                    UIView.performWithoutAnimation {
                        control.selectedSegmentIndex = parent.selectedIndex
                    }
                }
                return
            }
            parent.selectedIndex = control.selectedSegmentIndex
            view.scrollSegmentToVisible(control.selectedSegmentIndex)
        }
    }
}

/// 分段控件左边圆形按钮的菜单。
struct 分段栏前导菜单 {
    struct 选项 {
        let title: String
        let symbolName: String
    }

    let 选项: [选项]
    let 选中: Int
    let accessibilityLabel: String
    let 选择: (Int) -> Void
}

/// Picker覆盖在列表顶部，下拉时和原生滚动边缘使用同一个容器跟随列表。
final class 资料库分段栏视图: UIView {
    let scrollView = 分段滚动视图()
    /// 和分段控件放在同一个随列表移动的容器里，下拉时一起移动。
    private let menuButton = UIButton(type: .system)
    private var menuSignature: [String] = []
    private var menuSelection: ((Int) -> Void)?
    static let 菜单间距: CGFloat = 8

    private let movingContainer = UIView()
    /// iOS 26的UIScrollEdgeElementContainerInteraction；iOS 18没有滚动边缘效果，保持nil。
    private var edgeInteraction: UIInteraction?
    private weak var listScrollView: UIScrollView?
    private var offsetObservation: NSKeyValueObservation?
    private var insetObservation: NSKeyValueObservation?
    private var isUpdatingPullDown = false
    private var listIdentity: AnyHashable?
    /// 切换列表时正在移走的旧列表，重新查找时跳过。
    private weak var excludedListScrollView: UIScrollView?
    /// 只让最近一次切换的重新连接生效。
    private var reconnectGeneration = 0
    /// 已经照着复制过的列表位置动画，避免同一个动画重复叠加。
    private let followedListAnimations = NSHashTable<CAAnimation>.weakObjects()
    /// iPad：Picker 放进列表的滚动视图里、固定在可见区域顶部。展开、收起搜索框时列表位置的动画由系统在渲染进程里播放
    /// （查不到可以复制的动画键），这时主线程还会忙一阵，从外面逐帧跟随来不及；放在列表内容里就和内容一起移动。
    /// iPhone 仍放在列表外面，复制列表的位置动画（followListAnimation）。
    private let 放进列表 = UIDevice.current.userInterfaceIdiom == .pad

    override init(frame: CGRect) {
        super.init(frame: frame)

        clipsToBounds = false
        addSubview(movingContainer)
        movingContainer.addSubview(scrollView)
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
        }
        configuration.cornerStyle = .capsule
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium)
        configuration.contentInsets = .zero
        menuButton.configuration = configuration
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.isHidden = true
        movingContainer.addSubview(menuButton)
        // 让包含真实Picker的容器参与系统边缘效果，范围由控件决定。
        // 交互和Picker一起移动，避免在固定的外层容器内单独移动其边缘元素。
        if #available(iOS 26.0, *) {
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.edge = .top
            movingContainer.addInteraction(interaction)
            edgeInteraction = interaction
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setLeadingMenu(_ menu: 分段栏前导菜单?) {
        guard let menu, menu.选项.indices.contains(menu.选中) else {
            if !menuButton.isHidden {
                menuButton.isHidden = true
                menuSignature = []
                setNeedsLayout()
            }
            return
        }
        // 资料库每次重绘都会调用这里。选择闭包每次都会换，只记下最新的；
        // 菜单内容不变时不重建菜单和按钮配置，展开中的菜单也不会被替换
        menuSelection = menu.选择
        let signature = menu.选项.map { $0.title + $0.symbolName }
            + [String(menu.选中), menu.accessibilityLabel]
        guard menuButton.isHidden || signature != menuSignature else { return }
        menuSignature = signature
        menuButton.isHidden = false
        menuButton.accessibilityLabel = menu.accessibilityLabel
        menuButton.accessibilityValue = menu.选项[menu.选中].title
        menuButton.configuration?.image = UIImage(systemName: menu.选项[menu.选中].symbolName)
        menuButton.menu = UIMenu(options: .singleSelection, children: menu.选项.enumerated().map { index, item in
            UIAction(
                title: item.title,
                image: UIImage(systemName: item.symbolName),
                state: index == menu.选中 ? .on : .off
            ) { [weak self] _ in self?.menuSelection?(index) }
        })
        setNeedsLayout()
    }

    /// 列表换成新的滚动视图后还跟着旧的，Picker会停在旧列表的位置，和新列表的内容重叠。
    func setListIdentity(_ identity: AnyHashable?) {
        guard identity != listIdentity else { return }
        listIdentity = identity
        guard let previous = listScrollView else { return }
        // 切换时旧列表可能还没移出层级（两个列表一样大），重新查找时先跳过它，
        // 否则又会连回正在移走的旧列表。同一个列表只是换了内容时，找不到别的再连回它。
        excludedListScrollView = previous
        reconnectGeneration += 1
        let generation = reconnectGeneration
        DispatchQueue.main.async { [weak self] in
            self?.reconnectList(generation: generation, remainingAttempts: 8)
        }
    }

    private func disconnectList() {
        offsetObservation = nil
        insetObservation = nil
        if #available(iOS 26.0, *) {
            (edgeInteraction as? UIScrollEdgeElementContainerInteraction)?.scrollView = nil
        }
        listScrollView = nil
        for key in movingContainer.layer.animationKeys() ?? [] where key.hasPrefix("followListScroll.") {
            movingContainer.layer.removeAnimation(forKey: key)
        }
        movingContainer.transform = .identity
        if movingContainer.superview !== self {
            addSubview(movingContainer)
            movingContainer.layer.zPosition = 0
            setNeedsLayout()
        }
    }

    private func reconnectList(generation: Int, remainingAttempts: Int) {
        guard generation == reconnectGeneration else { return }
        disconnectList()
        connectListIfNeeded()
        guard listScrollView == nil, excludedListScrollView != nil else {
            excludedListScrollView = nil
            return
        }
        if remainingAttempts > 0, window != nil {
            // 新列表还没装进层级，下一轮再找。
            DispatchQueue.main.async { [weak self] in
                self?.reconnectList(generation: generation, remainingAttempts: remainingAttempts - 1)
            }
        } else {
            // 一直只有原来的列表：列表本身没换，只是内容变了，连回它。
            excludedListScrollView = nil
            connectListIfNeeded()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            disconnectList()
            return
        }
        // 等SwiftUI完成List层级安装，再连接真正的纵向滚动视图。
        DispatchQueue.main.async { [weak self] in
            self?.connectListIfNeeded()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let contentBounds = CGRect(origin: .zero, size: bounds.size)
        let contentCenter = CGPoint(x: bounds.midX, y: bounds.midY)
        if movingContainer.bounds != contentBounds {
            movingContainer.bounds = contentBounds
        }
        if movingContainer.superview === self, movingContainer.center != contentCenter {
            movingContainer.center = contentCenter
        }

        let controlHeight = max(0, bounds.height - 可滚动分段控件.上边距 - 可滚动分段控件.下边距)
        var leading: CGFloat = 16
        if !menuButton.isHidden {
            let buttonFrame = CGRect(x: leading, y: 可滚动分段控件.上边距, width: controlHeight, height: controlHeight)
            if menuButton.frame != buttonFrame {
                menuButton.frame = buttonFrame
            }
            leading += controlHeight + Self.菜单间距
        }
        let scrollFrame = CGRect(
            x: leading,
            y: 可滚动分段控件.上边距,
            width: max(0, bounds.width - leading - 16),
            height: controlHeight
        )
        if scrollView.frame != scrollFrame {
            scrollView.frame = scrollFrame
        }

        connectListIfNeeded()
        updatePullDown()
        // SwiftUI会把覆盖层直接放到新的安全区位置，列表却还在动画里。
        followListAnimation()
    }

    /// Picker 放进列表后，这里只剩一个占位，触摸交给下面的列表（Picker 就在列表里）
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return movingContainer.superview !== self && hit === self ? nil : hit
    }

    private func connectListIfNeeded() {
        // 跟随的列表已经离开窗口（被换掉了），断开后重新找。
        if let listScrollView, listScrollView.window == nil {
            disconnectList()
        }
        guard listScrollView == nil, let window else { return }
        let headerRect = convert(bounds, to: window)
        var ancestor = superview
        while let view = ancestor {
            var candidate: UIScrollView?
            func search(_ view: UIView) {
                guard view !== self, !view.isHidden, view.alpha > 0.01 else { return }
                if let scroll = view as? UIScrollView,
                   scroll !== excludedListScrollView,
                   scroll.bounds.height > bounds.height * 2,
                   scroll.convert(scroll.bounds, to: window).intersects(headerRect),
                   scroll.bounds.height > (candidate?.bounds.height ?? 0) {
                    candidate = scroll
                }
                view.subviews.forEach(search)
            }
            search(view)
            if let candidate {
                listScrollView = candidate
                excludedListScrollView = nil
                if 放进列表 {
                    movingContainer.transform = .identity
                    candidate.addSubview(movingContainer)
                    // 盖在列表行上面
                    movingContainer.layer.zPosition = 1000
                }
                if #available(iOS 26.0, *) {
                    candidate.topEdgeEffect.style = .soft
                    (edgeInteraction as? UIScrollEdgeElementContainerInteraction)?.scrollView = candidate
                }
                offsetObservation = candidate.observe(\.contentOffset, options: [.initial, .new]) { [weak self] _, _ in
                    MainActor.assumeIsolated {
                        self?.updatePullDown()
                        self?.followListAnimationIfNeeded()
                    }
                }
                insetObservation = candidate.observe(\.adjustedContentInset, options: [.new]) { [weak self] _, _ in
                    MainActor.assumeIsolated {
                        self?.updatePullDown()
                        self?.followListAnimationIfNeeded()
                    }
                    // SwiftUI移动的是外层容器，Picker自己收不到布局回调；等覆盖层挪到新位置后再对齐一次。
                    DispatchQueue.main.async { [weak self] in
                        self?.updatePullDown()
                    }
                }
                return
            }
            ancestor = view.superview
        }
    }

    private func updatePullDown() {
        guard !isUpdatingPullDown, let listScrollView else { return }
        // 跟随的列表已经被移走，按它算出来的位置不对；回到原位并重新找列表。
        guard listScrollView.window != nil else {
            disconnectList()
            DispatchQueue.main.async { [weak self] in
                self?.connectListIfNeeded()
            }
            return
        }
        let distanceFromTop = listScrollView.contentOffset.y
            + listScrollView.adjustedContentInset.top

        // Picker停在导航栏底部，下拉时跟着内容顶部往下走，两者都按Picker自己的坐标算。
        // 大标题展开收起、开始刷新时，列表的inset先变，SwiftUI晚一点（有时晚一帧）才把覆盖层挪到新的安全区；
        // 只按inset差值算的话，这段时间Picker会停在旧位置顿一下。
        let restingTop = listScrollView.convert(
            CGPoint(x: 0, y: listScrollView.bounds.minY + listScrollView.adjustedContentInset.top),
            to: self
        ).y
        let contentTop = listScrollView.convert(CGPoint.zero, to: self).y
        let offset = max(restingTop, contentTop)
        if movingContainer.superview === listScrollView {
            放在列表里(listScrollView, offset: offset, distanceFromTop: distanceFromTop)
            return
        }
        let shouldHideTopEdgeEffect = distanceFromTop <= 0.5
        // iOS 18没有滚动边缘效果，只需要跟随下拉。
        let needsEdgeVisibilityUpdate: Bool
        if #available(iOS 26.0, *) {
            needsEdgeVisibilityUpdate = listScrollView.topEdgeEffect.isHidden
                != shouldHideTopEdgeEffect
        } else {
            needsEdgeVisibilityUpdate = false
        }
        let transform = CGAffineTransform(translationX: 0, y: offset)
        let needsTransformUpdate = movingContainer.transform != transform
        guard needsTransformUpdate || needsEdgeVisibilityUpdate else { return }
        isUpdatingPullDown = true
        defer { isUpdatingPullDown = false }
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if needsEdgeVisibilityUpdate, #available(iOS 26.0, *) {
                // 顶部和下拉期间不绘制边缘遮罩，内容离开顶部后再启用。
                // 这里只让切换落在同一帧；真正保持隐藏靠列表上的 平台隐藏滚动边缘。
                listScrollView.topEdgeEffect.isHidden = shouldHideTopEdgeEffect
            }
            if needsTransformUpdate {
                movingContainer.transform = transform
                // 将当前待处理的边缘布局也放进同一次无动画更新；
                // 只禁止transform动画不能覆盖随后发生的滚动视图布局。
                // 只切换边缘效果时（手指刚离开顶部）不强制布局：这时正在滚动，同步布局整个列表会卡一下。
                movingContainer.layoutIfNeeded()
                listScrollView.layoutIfNeeded()
            }
            CATransaction.commit()
        }
    }

    /// 在列表内容坐标里摆放 Picker：平时贴在可见区域顶部（安全区下面），下拉时跟着内容顶部往下走。
    /// 用的是列表的终点位置，系统播放列表位置动画时 Picker 作为内容的一部分一起移动。
    /// offset 是 Picker 在占位视图里应有的位移（和放在列表外面时的算法相同），换算到列表内容坐标。
    private func 放在列表里(_ list: UIScrollView, offset: CGFloat, distanceFromTop: CGFloat) {
        let origin = convert(CGPoint(x: 0, y: offset), to: list)
        let frame = CGRect(origin: origin, size: bounds.size)
        let shouldHideTopEdgeEffect = distanceFromTop <= 0.5
        let needsEdgeVisibilityUpdate: Bool
        if #available(iOS 26.0, *) {
            needsEdgeVisibilityUpdate = list.topEdgeEffect.isHidden != shouldHideTopEdgeEffect
        } else {
            needsEdgeVisibilityUpdate = false
        }
        guard movingContainer.frame != frame || needsEdgeVisibilityUpdate else { return }
        isUpdatingPullDown = true
        defer { isUpdatingPullDown = false }
        // Sidebar 展开、收起等系统动画里宽度和横向位置变了：跟着这次动画变化，和列表一起移动；
        // 纵向位置只按滚动重新摆放，不能带动画
        let 横向变化 = movingContainer.frame.width != frame.width || movingContainer.frame.minX != frame.minX
        if 横向变化, UIView.inheritedAnimationDuration > 0 {
            movingContainer.frame = frame
            if needsEdgeVisibilityUpdate, #available(iOS 26.0, *) {
                list.topEdgeEffect.isHidden = shouldHideTopEdgeEffect
            }
            return
        }
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if needsEdgeVisibilityUpdate, #available(iOS 26.0, *) {
                list.topEdgeEffect.isHidden = shouldHideTopEdgeEffect
            }
            if movingContainer.frame != frame {
                movingContainer.frame = frame
            }
            CATransaction.commit()
        }
    }

    /// 导航栏收起或展开时（如点搜索框），系统用Core Animation移动列表，contentOffset直接是终点，
    /// SwiftUI也把Picker直接放到了终点。把列表的位置动画原样复制一份给Picker，
    /// 两者由同一套渲染时序驱动，才能逐帧对齐。
    private func followListAnimationIfNeeded() {
        // 只有系统动画块里的改变才会带动画；手指滚动不在动画块里，直接跳过。
        guard UIView.inheritedAnimationDuration > 0 else { return }
        followListAnimation()
        // 动画可能在这次回调之后才加到列表上。
        DispatchQueue.main.async { [weak self] in
            self?.followListAnimation()
        }
    }

    private func followListAnimation() {
        guard let listScrollView, movingContainer.superview !== listScrollView else { return }
        let listLayer = listScrollView.layer
        // 关闭搜索时系统会在相邻两帧各加一段（"bounds.origin"、"bounds.origin-2"），
        // 叠加起来才是完整位移，每一段都要跟。
        for key in listLayer.animationKeys() ?? [] where key.hasPrefix("bounds.origin") {
            guard let source = listLayer.animation(forKey: key) as? CABasicAnimation,
                  !followedListAnimations.contains(source),
                  let copy = source.copy() as? CABasicAnimation else { continue }
            followedListAnimations.add(source)
            // 列表内容显示在 终点 - (显示中的bounds.origin - 终点)，Picker要偏移同样的距离。
            func pickerOffset(_ value: Any?) -> NSValue? {
                guard let origin = (value as? NSValue)?.cgPointValue else { return nil }
                let delta = source.isAdditive ? origin.y : origin.y - listScrollView.bounds.origin.y
                return NSValue(cgPoint: CGPoint(x: 0, y: -delta))
            }
            copy.keyPath = "position"
            copy.isAdditive = true
            copy.fromValue = pickerOffset(source.fromValue ?? listLayer.presentation()?.bounds.origin)
            copy.toValue = pickerOffset(source.toValue ?? listScrollView.bounds.origin)
            copy.byValue = nil
            if copy.beginTime != 0 {
                copy.beginTime = movingContainer.layer.convertTime(source.beginTime, from: listLayer)
            }
            movingContainer.layer.add(copy, forKey: "followListScroll." + key)
        }
    }
}

/// 包着原生分段控件的横向滚动视图。分段控件保留自己的触摸处理（按下动画是系统的），
/// 一次触摸里如果发生了横向滚动，就撤销这次切换。
final class 分段滚动视图: UIScrollView {
    let segmentedControl = 可横向滚动的分段控件()
    /// 当前这次触摸里是否滚动过；每次新触摸开始时清零。
    var didScrollDuringTouch = false
    private var titles: [String] = []
    /// 各段按文字算出的自然宽度。
    private var naturalWidths: [CGFloat] = []
    private var appliedSegmentWidths: [CGFloat] = []
    /// 左右渐隐遮罩用视图而不是图层：宽度在 Sidebar 展开、收起等系统动画里变化时，跟着同一个动画变化，
    /// 不会先缩到终点把右边裁掉。
    private let edgeMaskView = 渐隐遮罩视图()
    private var edgeMask: CAGradientLayer { edgeMaskView.gradientLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        scrollsToTop = false
        // 这里只处理横向分段滚动，不参与列表的顶部安全区调整。
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = false
        if #available(iOS 26.0, *) {
            topEdgeEffect.isHidden = true
            bottomEdgeEffect.isHidden = true
        }
        // 内容放得下时不能拖动，也不回弹
        alwaysBounceHorizontal = false
        clipsToBounds = true
        edgeMask.startPoint = CGPoint(x: 0, y: 0.5)
        edgeMask.endPoint = CGPoint(x: 1, y: 0.5)
        mask = edgeMaskView
        // 保留默认的触摸延迟：手指一按下就开始滑动时，分段控件根本收不到这次触摸，
        // 不会出现按下又松开的选中动画；按住不动约0.15秒后才交给分段控件
        addSubview(segmentedControl)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let view = super.hitTest(point, with: event) else { return nil }
        // 还在滚动（惯性滑动）时按下，这次触摸只用来停住或继续滚动，不交给分段控件，
        // 否则选中块会先播放按下动画，再被滚动取消，看起来像原地又选了一次
        if isDragging || isDecelerating {
            return self
        }
        if event?.type == .touches {
            didScrollDuringTouch = false
        }
        return view
    }

    /// UIScrollView默认不取消UIControl上的触摸，横向滑动时让分段控件放弃这次触摸。
    override func touchesShouldCancel(in view: UIView) -> Bool {
        true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTitles(_ newTitles: [String]) {
        guard newTitles != titles else { return }
        titles = newTitles
        appliedSegmentWidths = []
        let selected = segmentedControl.selectedSegmentIndex
        segmentedControl.removeAllSegments()
        for (index, title) in newTitles.enumerated() {
            segmentedControl.insertSegment(withTitle: title, at: index, animated: false)
        }
        segmentedControl.selectedSegmentIndex = min(max(selected, 0), newTitles.count - 1)
        // 按选中时的粗体测量，保证切换选中后文字不会被截断
        let font = UIFont.systemFont(ofSize: UIFont.systemFontSize - 1, weight: .semibold)
        naturalWidths = newTitles.map {
            ceil(($0 as NSString).size(withAttributes: [.font: font]).width) + 28
        }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    var contentWidth: CGFloat {
        naturalWidths.reduce(0, +)
    }

    /// 平分后每段都放得下最长的标题时平分整行（iPad 等宽屏）；
    /// 否则放得下时各段按比例放大拉满整行，放不下时用自然宽度并可以滚动。
    private var segmentWidths: [CGFloat] {
        let total = contentWidth
        guard total > 0, bounds.width > total else { return naturalWidths }
        let 平分宽度 = bounds.width / CGFloat(naturalWidths.count)
        if let 最宽 = naturalWidths.max(), 平分宽度 >= 最宽 {
            return naturalWidths.map { _ in 平分宽度 }
        }
        return naturalWidths.map { $0 * bounds.width / total }
    }

    /// 点到半露在边缘的分段时，把它完整滚进来。
    func scrollSegmentToVisible(_ index: Int) {
        let widths = segmentWidths
        guard widths.indices.contains(index) else { return }
        let start = widths[..<index].reduce(0, +)
        let frame = CGRect(x: start, y: 0, width: widths[index], height: bounds.height)
        scrollRectToVisible(frame.insetBy(dx: -24, dy: 0), animated: true)
    }

    /// 左右渐隐只取决于横向内容，不通过页面状态更新，也不参与纵向回弹动画。
    func updateEdgeMask() {
        let hasLeading = contentOffset.x > 1
        let hasTrailing = contentOffset.x + bounds.width < contentSize.width - 1
        let fade = min(28 / max(bounds.width, 1), 0.5)
        if edgeMaskView.frame != bounds {
            if UIView.inheritedAnimationDuration > 0 {
                edgeMaskView.frame = bounds
            } else {
                UIView.performWithoutAnimation { edgeMaskView.frame = bounds }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edgeMask.colors = [
            (hasLeading ? UIColor.clear : .black).cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            (hasTrailing ? UIColor.clear : .black).cgColor
        ]
        edgeMask.locations = [0, NSNumber(value: Double(fade)), NSNumber(value: Double(1 - fade)), 1]
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let widths = segmentWidths
        // 平分时交给分段控件自己平分（宽度设为0）：控件宽度在动画里变化时各段跟着一起变；
        // 逐段指定的宽度不会跟随动画，展开 Sidebar 时各段会先缩到终点，右边空出一截
        let 平分 = widths.count > 1
            && widths.allSatisfy { abs($0 - widths[0]) < 0.5 }
            && abs(widths.reduce(0, +) - bounds.width) < 1
        let 设定宽度 = 平分 ? widths.map { _ in CGFloat(0) } : widths
        if appliedSegmentWidths != 设定宽度 {
            appliedSegmentWidths = 设定宽度
            for (index, width) in 设定宽度.enumerated() where index < segmentedControl.numberOfSegments {
                segmentedControl.setWidth(width, forSegmentAt: index)
            }
        }
        let width = max(widths.reduce(0, +), bounds.width)
        let controlFrame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        if segmentedControl.frame != controlFrame {
            segmentedControl.frame = controlFrame
        }
        if contentSize.width != width || contentSize.height != bounds.height {
            contentSize = CGSize(width: width, height: bounds.height)
        }
        updateEdgeMask()
    }
}

/// iOS 26 的分段控件会在 `gestureRecognizerShouldBegin` 里拦住父视图的滚动手势（为了拖动选中块），
/// 放进横向滚动视图后就滚不动。这里按手指的移动方向判断：横向为主时交给滚动，
/// 滚动开始后系统会取消分段控件这次的触摸，选中项不变；轻点仍由分段控件处理，保留系统动画。
final class 可横向滚动的分段控件: UISegmentedControl {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? UIPanGestureRecognizer,
           let scrollView = pan.view as? UIScrollView,
           scrollView === superview {
            let velocity = pan.velocity(in: scrollView)
            return abs(velocity.x) > abs(velocity.y)
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

/// 动画、漫画与轻小说的资料库行：封面、标题、状态与进度。
/// 资料库行里的状态胶囊，视觉小说与动画、漫画、轻小说共用。
struct 资料库状态标签: View {
    let symbolName: String
    let title: String
    /// 动画、漫画与轻小说看到或读到第几话，跟在状态后面。
    var 进度: String? = nil
    /// 赛博仓鼠模式：已有的资源，跟在进度后面。
    var 已有资源: String? = nil
    /// 特别篇与正篇合并显示：收在这部作品里的特别篇，跟在最后。
    var 特别篇: 特别篇合并显示.进度? = nil

    @ScaledMetric(relativeTo: .caption2) private var 图标框尺寸: CGFloat = 20

    /// 同时存在下载进度与特别篇时，拆成「观看 / 已下载」上下对齐的两行，在同一块进度卡里呈现正篇与特别篇。
    private var 使用双行进度块: Bool {
        已有资源 != nil && 特别篇 != nil
    }

    private var 容器圆角: CGFloat {
        图标框尺寸 / 2 + 4
    }

    var body: some View {
        Group {
            if 使用双行进度块 {
                ViewThatFits(in: .horizontal) {
                    双行网格
                    双行折行
                }
            } else if 已有资源 != nil || 特别篇 != nil {
                ViewThatFits(in: .horizontal) {
                    单行固定
                    双行网格
                    双行折行
                }
            } else {
                基础单行
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 9)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 容器圆角, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 容器圆角, style: .continuous)
                .stroke(Color.secondary.opacity(0.16), lineWidth: 0.5)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 仅有状态与进度时的单行显示；超宽辅助功能大字号下在圆形图标右侧折行。
    private var 基础单行: some View {
        HStack(spacing: 6) {
            圆形图标(symbolName)

            元数据流式布局(间距: 6, 行距: 2) {
                Text(verbatim: title)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let 进度 {
                    Text(verbatim: 进度)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    /// 只有「已有资源」或只有「特别篇」其中一项时，空间足够则保持单行胶囊。
    private var 单行固定: some View {
        HStack(spacing: 6) {
            圆形图标(symbolName)

            Text(verbatim: title)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let 进度 {
                Text(verbatim: 进度)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }

            if let 已有资源 {
                已有资源标记(text: 已有资源)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            if let 特别篇 {
                特别篇标记(进度: 特别篇)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    /// 同一块进度容器内按列对齐的两行：
    /// - 有下载进度时：第一行为观看（状态、正篇、特别篇），第二行为已下载（正篇、特别篇）。
    /// - 仅有特别篇且单行放不下时：第一行为正篇，第二行为特别篇。
    private var 双行网格: some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
            GridRow {
                圆形图标(symbolName)

                Text(verbatim: title)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let 进度 {
                    Text(verbatim: 进度)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .gridColumnAlignment(.trailing)
                } else if 已有资源 != nil, 特别篇 != nil {
                    Color.clear
                        .gridCellUnsizedAxes([.horizontal, .vertical])
                }

                if 已有资源 != nil, let 特别篇 {
                    特别篇标记(进度: 特别篇)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if let 已有资源 {
                GridRow {
                    辅助图标("internaldrive.fill")

                    Text("已下载")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(verbatim: 已有资源)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .gridColumnAlignment(.trailing)

                    if let 特别篇, let 已下载 = 特别篇.已下载 {
                        特别篇标记(已完成: 已下载, 总数: 特别篇.总数, 是下载: true)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.bottom, 2)
            } else if let 特别篇 {
                GridRow {
                    辅助图标("rectangle.stack.fill")

                    Text("特别篇")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(verbatim: "\(特别篇.已看完)/\(特别篇.总数)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .gridColumnAlignment(.trailing)
                }
                .padding(.bottom, 2)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    /// 极窄宽度或超大辅助功能字体下的保底布局：每一行仍在各自图标右侧折行。
    private var 双行折行: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                圆形图标(symbolName)

                元数据流式布局(间距: 6, 行距: 2) {
                    Text(verbatim: title)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let 进度 {
                        Text(verbatim: 进度)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }

                    if 已有资源 != nil, let 特别篇 {
                        特别篇标记(进度: 特别篇)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if let 已有资源 {
                HStack(spacing: 6) {
                    辅助图标("internaldrive.fill")

                    元数据流式布局(间距: 6, 行距: 2) {
                        Text("已下载")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(verbatim: 已有资源)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)

                        if let 特别篇, let 已下载 = 特别篇.已下载 {
                            特别篇标记(已完成: 已下载, 总数: 特别篇.总数, 是下载: true)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(.bottom, 2)
            } else if let 特别篇 {
                HStack(spacing: 6) {
                    辅助图标("rectangle.stack.fill")

                    元数据流式布局(间距: 6, 行距: 2) {
                        Text("特别篇")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(verbatim: "\(特别篇.已看完)/\(特别篇.总数)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.bottom, 2)
            }
        }
    }

    private func 圆形图标(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: 图标框尺寸, height: 图标框尺寸)
            .background(Color.secondary.opacity(0.14), in: Circle())
            .overlay {
                Circle()
                    .stroke(Color.secondary.opacity(0.18), lineWidth: 0.5)
            }
            .contentShape(Circle())
    }

    /// 第二行（已下载 / 特别篇）的辅助图标：不加圆形底，与第一行圆形图标中轴对齐，保持主次分明。
    private func 辅助图标(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.caption2.weight(.medium))
            .imageScale(.small)
            .foregroundStyle(.secondary)
            .frame(width: 图标框尺寸)
    }
}

/// 动画、漫画与轻小说的资料库行。排版与 `资料库列表行`（视觉小说）一致：
/// 封面尺寸和圆角相同、行没有额外的上下边距，封面圆角才能和列表单元格形成同心圆。
struct 资料库作品行: View {
    let entry: 本地资料库条目
    /// 与视觉小说的行一样，由资料库页面记住哪些作品已解除模糊，并且先提示、再点按一次才解除。
    let isAverageRatingRevealed: Bool
    let revealAverageRating: (() -> Void)?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @作品列表标题偏好读取 private var 标题偏好
    @AppStorage(App设置键.blurAverageRating) private var blurAverageRating = false
    @AppStorage private var ratingSources: String
    @AppStorage private var ratingMethod: String
    private let 评分快照 = 作品评分快照存储.shared
    private var 仓鼠模式: 赛博仓鼠模式状态
    /// “特别篇与正篇合并显示”时收在这部作品里的特别篇。
    let 特别篇: [本地资料库条目]

    init(entry: 本地资料库条目, 特别篇: [本地资料库条目] = [], isAverageRatingRevealed: Bool = false, revealAverageRating: (() -> Void)? = nil) {
        self.entry = entry
        self.特别篇 = 特别篇
        仓鼠模式 = 赛博仓鼠模式状态(entry.类型)
        self.isAverageRatingRevealed = isAverageRatingRevealed
        self.revealAverageRating = revealAverageRating
        // 读取“评分”设置只是为了设置改变时重新合成
        _ratingSources = AppStorage(wrappedValue: "", 评分设置.来源键(entry.类型))
        _ratingMethod = AppStorage(wrappedValue: "", 评分设置.方式键(entry.类型))
    }

    var body: some View {
        var 内容 = 作品列表行内容(entry, 标题: 标题偏好)
        let 有正篇下载 = 仓鼠模式.已启用 && entry.持有?.话?.isEmpty == false
        let 有特别篇下载 = 仓鼠模式.已启用 && 特别篇.contains { $0.持有?.话?.isEmpty == false }
        if 有正篇下载 {
            内容.已有资源 = entry.持有?.列表文本(总话数: entry.总数)
        } else if 有特别篇下载 {
            内容.已有资源 = entry.总数.map { "0/\($0)" } ?? "0"
        }
        内容.特别篇 = 特别篇合并显示.标记进度(
            特别篇,
            包含下载: 仓鼠模式.已启用 && (有正篇下载 || 有特别篇下载)
        )
        // 打开过详情页的作品，按详情页的各平台评分合成，和详情页显示的一致
        if let 快照 = 评分快照.快照(entry.id) {
            内容.平均评分 = 快照.综合评分.map { .数值($0.分数 * 10) }
        }
        内容.平均评分已模糊 = blurAverageRating && entry.评分 == nil && !isAverageRatingRevealed
        内容.显示平均评分 = revealAverageRating

        return 作品列表行(场景: .library, 内容: 内容) {
            CachedAsyncImage(
                url: entry.封面地址.flatMap(URL.init(string:)),
                contentMode: .fill,
                targetMaxPixelSize: ceil(max(列表封面布局.宽度, 列表封面布局.高度) * 3)
            )
                .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)
                .clipped()
                .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)
                .background(Color.secondary.opacity(0.1))
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: 列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass),
                        style: .continuous
                    )
                )
        }
    }
}

#if DEBUG
// MARK: - PaperVN 2 预览

#Preview("资料库：PaperVN 2组件") {
    预览状态切换([
        .init("同步状态提示") {
            // 需要确认的四种情况，以及正在同步、失败、缺失的作品
            let sessions = [
                预览数据.资料库减少会话,
                预览数据.导入方式会话(),
                预览数据.检查更改会话(),
                预览数据.确认会话(),
            ]
            let others: [同步状态提示] = [
                .正在同步(已完成: 37, 总数: 52, 平台: [.myAnimeList, .aniList]),
                .正在同步(已完成: 0, 总数: nil, 平台: [.annict]),
                .失败([.annict, .tmdb]),
                .缺失作品(4),
            ]
            List {
                ForEach(sessions.indices, id: \.self) { index in
                    if let text = PaperVNSync中心.待处理说明(sessions[index]) {
                        Section {
                            同步状态提示行(提示: .需要确认(text))
                        }
                    }
                }
                ForEach(others.indices, id: \.self) { index in
                    Section {
                        同步状态提示行(提示: others[index], 忽略: others[index] == .缺失作品(4) ? {} : nil)
                    }
                }
            }
        },
        .init("动画、漫画与轻小说的行") {
            NavigationStack {
                List(预览数据.资料库条目) { entry in
                    NavigationLink(value: entry.id) {
                        资料库作品行(entry: entry)
                    }
                }
                .navigationTitle("资料库")
            }
        },
        .init("状态标签") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(作品类型.allCases) { type in
                    HStack {
                        ForEach(资料库状态.allCases) { status in
                            资料库状态标签(symbolName: status.用户列表筛选.symbolName, title: status.localizedTitle(for: type))
                        }
                    }
                }
            }
            .padding()
        },
    ])
}

#Preview("资料库：PaperVN 2页面") {
    预览状态切换([
        .init("动画（有待确认的同步）", 准备: {
            本地资料库.shared.预览载入(预览数据.资料库条目)
            PaperVNSync中心.shared.预览设置(待处理: 预览数据.检查更改会话())
        }) {
            资料库()
                .defaultAppStorage(预览数据.设置("资料库动画", ["libraryWorkType": 作品类型.anime.rawValue]))
        },
        .init("漫画", 准备: {
            本地资料库.shared.预览载入(预览数据.资料库条目)
            PaperVNSync中心.shared.预览设置()
        }) {
            资料库()
                .defaultAppStorage(预览数据.设置("资料库漫画", ["libraryWorkType": 作品类型.manga.rawValue]))
        },
        .init("PaperVN Sync已关闭") {
            资料库()
                .defaultAppStorage(预览数据.设置("资料库同步关闭", [PaperVNSync中心.启用设置键: false]))
        },
        .init("需要登录") {
            资料库()
                .预览环境(已登录: false)
                .defaultAppStorage(预览数据.设置("资料库未登录"))
        },
    ])
    .预览环境()
}
#endif

/// 资料库右上角同步任务按钮的图标：正在同步时旋转，需要确认、失败时换成带感叹号的图标并着色。
private struct 同步任务按钮图标: View {
    let 提示: 同步状态提示?

    var body: some View {
        switch 提示 {
        case .需要确认:
            Image(systemName: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90")
                .foregroundStyle(.orange)
        case .正在同步:
            Image(systemName: "arrow.triangle.2.circlepath")
                .symbolEffect(.rotate, options: .repeat(.continuous))
        case .失败:
            Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                .foregroundStyle(.red)
        case .可添加作品:
            // 和需要确认一样提醒用户；点按后打开同步任务页面选择
            Image(systemName: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90")
                .foregroundStyle(.orange)
        case .缺失作品, nil:
            Image(systemName: "arrow.triangle.2.circlepath")
        }
    }
}

/// iPad：读取所在 UITabBarController 的 Sidebar 是否隐藏。SwiftUI 没有公开这个状态；
/// Sidebar 展开、收起时内容区的尺寸或安全区会变化，借这两个时机重新读取。
private struct Sidebar隐藏检测: UIViewRepresentable {
    let 变化: (Bool) -> Void

    func makeUIView(context: Context) -> 检测视图 {
        let view = 检测视图()
        view.isUserInteractionEnabled = false
        view.变化 = 变化
        return view
    }

    func updateUIView(_ view: 检测视图, context: Context) {
        view.变化 = 变化
    }

    final class 检测视图: UIView {
        var 变化: ((Bool) -> Void)?
        private var 上次: Bool?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            读取()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            读取()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            读取()
        }

        private func 读取() {
            guard window != nil, let tabBarController = 所在标签栏控制器 else { return }
            let hidden = tabBarController.sidebar.isHidden
            guard hidden != 上次 else { return }
            上次 = hidden
            // 布局过程中不改 SwiftUI 状态
            DispatchQueue.main.async { [变化] in 变化?(hidden) }
        }

        private var 所在标签栏控制器: UITabBarController? {
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController,
                   let tabBarController = controller.tabBarController ?? (controller as? UITabBarController) {
                    return tabBarController
                }
                responder = current.next
            }
            return nil
        }
    }
}

/// 分段栏左右渐隐的遮罩
private final class 渐隐遮罩视图: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradientLayer: CAGradientLayer { layer as! CAGradientLayer }
}
