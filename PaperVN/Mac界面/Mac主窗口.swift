import SwiftUI

/// Sidebar 里的项目
enum Mac侧栏项: Hashable, Codable {
    case today
    case search
    case library(作品类型)

    var 标题: String {
        switch self {
        case .today: "Today"
        case .search: String(localized: "搜索")
        case let .library(type): type.localizedTitle
        }
    }
}

/// 主窗口：左侧 Sidebar，右侧每个项目各有一条导航路径。可以开多个窗口，各自独立。
struct Mac主窗口: View {
    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var urlRouter: PaperVNURLRouter
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @ObservedObject private var paperAccount = PaperAccount账户.shared
    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private var 节日主题 = 节日主题中心.shared

    @SceneStorage("Mac.sidebarSelection") private var 已存选择 = "today"
    @State private var selection: Mac侧栏项? = .today
    @State private var paths: [Mac侧栏项: [Mac路由]] = [:]
    @State private var searchText = ""
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    /// 隐藏延迟免费功能时资料库只有视觉小说。
    private var 资料库类型: [作品类型] {
        senkou.隐藏延迟免费功能 ? [.visualNovel] : [.visualNovel, .anime, .manga, .lightNovel]
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        } detail: {
            detail
        }
        .onChange(of: selection) { _, value in
            已存选择 = Self.编码(value ?? .today)
        }
        .onAppear {
            selection = Self.解码(已存选择)
            #if DEBUG
            // 调试用：`-MacSidebarSample library.anime` 启动时打开 Sidebar 里的某一项
            if let sample = UserDefaults.standard.string(forKey: "MacSidebarSample") { selection = Self.解码(sample) }
            // `-MacSearchSample 命运石之门`：打开搜索并搜索这个关键词
            if let query = UserDefaults.standard.string(forKey: "MacSearchSample") {
                selection = .search
                searchText = query
            }
            // `-MacBrowseSample character`：打开搜索首页“浏览类别”里的这一类
            if let value = UserDefaults.standard.string(forKey: "MacBrowseSample"), let category = 搜索浏览类别(rawValue: value) {
                selection = .search
                paths[.search] = [.浏览(category)]
            }
            // `-MacAniListSample 角色:36309`：打开 AniList 的角色（制作人员、会社）详情
            if let value = UserDefaults.standard.string(forKey: "MacAniListSample") {
                let parts = value.split(separator: ":")
                if parts.count == 2, let kind = AniList人物.人物种类(rawValue: String(parts[0])), let id = Int(parts[1]) {
                    selection = .search
                    paths[.search, default: []].append(.AniList人物(AniList人物(种类: kind, anilistID: id, 名字: "", 原名: nil, 图片: nil, 作品: nil)))
                }
            }
            #endif
        }
        .onChange(of: urlRouter.pendingRequest, initial: true) { _, request in
            guard let request else { return }
            selection = .today
            paths[.today] = request.route == .today ? [] : [Mac路由(request.route)]
            urlRouter.consume(request)
        }
        .onChange(of: senkou.隐藏延迟免费功能) { _, hidden in
            if hidden, case .library(let type) = selection, type != .visualNovel {
                selection = .library(.visualNovel)
            }
        }
        .focusedSceneValue(\.Mac当前窗口, Mac窗口操作(
            选择: { selection = $0 },
            返回: {
                guard let key = selection, var path = paths[key], !path.isEmpty else { return }
                path.removeLast()
                paths[key] = path
            },
            搜索: { selection = .search }
        ))
    }

    private var sidebar: some View {
        // 不用 List 自带的选择：窗口在前台时选中的一整行会填满强调色。
        // 和“音乐”App 一样，选中的一行是浅灰色圆角底，只有图标和文字是强调色。
        List {
            // 和“音乐”App 一样，“搜索”在最上面
            侧栏行(.search, Text("搜索"), systemImage: "magnifyingglass")
            侧栏行(.today, Text(verbatim: "Today"), systemImage: "doc.text.image")

            Section("资料库") {
                ForEach(资料库类型) { type in
                    侧栏行(.library(type), Text(verbatim: type.localizedTitle), systemImage: type.symbolName)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Mac侧栏账户按钮 {
                openSettings()
                Mac设置窗口状态.shared.选择 = .account
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    private func 侧栏行(_ item: Mac侧栏项, _ title: Text, systemImage: String) -> some View {
        let selected = selection == item
        let selectedFill: AnyShapeStyle = if selected, 节日主题.当前.是圣诞 {
            AnyShapeStyle(
                暖金冬夜配色(colorScheme: colorScheme, contrast: colorSchemeContrast)
                    .主强调色.opacity(colorScheme == .dark ? 0.20 : 0.12)
            )
        } else if selected {
            AnyShapeStyle(.quaternary)
        } else {
            AnyShapeStyle(.clear)
        }
        return Button {
            selection = item
        } label: {
            Label {
                title
            } icon: {
                Image(systemName: systemImage)
                    .symbolVariant(.none)
            }
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selectedFill)
                .padding(.horizontal, 10)
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var detail: some View {
        let key = selection ?? .today
        NavigationStack(path: Binding(
            get: { paths[key] ?? [] },
            set: { paths[key] = $0 }
        )) {
            root(key)
                .navigationDestination(for: Mac路由.self) { route in
                    route.目标页面
                }
        }
        .id(key)
    }

    @ViewBuilder
    private func root(_ item: Mac侧栏项) -> some View {
        switch item {
        case .today:
            MacToday页面()
        case .search:
            Mac搜索页面(searchText: $searchText).equatable()
        case let .library(type):
            if type == .visualNovel || senkou.已解锁 {
                Mac资料库页面(类型: type)
            } else {
                Mac资料库Senkou门控(类型: type)
            }
        }
    }

    private static func 编码(_ item: Mac侧栏项) -> String {
        switch item {
        case .today: "today"
        case .search: "search"
        case let .library(type): "library." + type.rawValue
        }
    }

    private static func 解码(_ value: String) -> Mac侧栏项 {
        if value == "search" { return .search }
        if value.hasPrefix("library."), let type = 作品类型(rawValue: String(value.dropFirst(8))) {
            return .library(type)
        }
        return .today
    }
}

/// 未解锁 PaperVN Senkou 时，资料库里的动画、漫画、轻小说显示订阅页面（和 iPad 的 Sidebar 一样）。
private struct Mac资料库Senkou门控: View {
    let 类型: 作品类型
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    var body: some View {
        if senkou.已确认 {
            MacSenkou订阅页面()
                .navigationTitle(类型.localizedTitle)
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { _ = await senkou.确认解锁() }
        }
    }
}

/// Sidebar 底部：登录的账户，点按打开“设置”里的账户。
private struct Mac侧栏账户按钮: View {
    let action: () -> Void
    @EnvironmentObject private var auth: 用户登录
    @ObservedObject private var paperAccount = PaperAccount账户.shared

    private var 标题: String {
        if let profile = paperAccount.资料 {
            return profile.nickname?.isEmpty == false ? profile.nickname! : String(localized: "Paper账户")
        }
        if auth.isLoggedIn, !auth.username.trimmingCharacters(in: .whitespaces).isEmpty {
            return auth.username
        }
        return String(localized: "登录")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: paperAccount.isLoggedIn || auth.isLoggedIn ? "person.crop.circle.fill" : "person.crop.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(verbatim: 标题)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("账户")
    }
}

/// 菜单命令要操作的当前窗口
struct Mac窗口操作 {
    let 选择: (Mac侧栏项) -> Void
    let 返回: () -> Void
    let 搜索: () -> Void
}

extension FocusedValues {
    @Entry var Mac当前窗口: Mac窗口操作?
}
