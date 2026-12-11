import SwiftUI
import UIKit

enum PaperVNRootTab: Hashable {
    case today
    /// iPad 的 Sidebar 按作品类型列出资料库；iPhone 只有一个资料库 Tab（nil）。
    case library(作品类型?)
    case search
}

private enum PaperVNRootTabAccessibilityIdentifier {
    static let search = "PaperVN.RootTab.Search"
}

private func paperVNRootSearchTabRole(
    isIndependent: Bool
) -> TabRole? {
    if #available(iOS 27.0, *) {
        // iPhone 上靠 平台搜索Tab分离 让它分离并展开为搜索框
        guard isIndependent else { return nil }
    }
    return .search
}

struct TabBar: View {
    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var urlRouter: PaperVNURLRouter
    @State private var selectedTab: PaperVNRootTab = .today
    @State private var rootSearchText = ""
    @State private var urlNavigationPath: [PaperVNURLRoute] = []
    @AppStorage(搜索设置偏好.独立搜索Tab设置键)
    private var isIndependentSearchTab = 搜索设置偏好.独立搜索Tab默认值
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var 场景宽度类别: UIUserInterfaceSizeClass?

    /// iPad 常规宽度用 Sidebar；窄窗口（台前调度、分屏、侧拉）和 iPhone 一样用 Tab 栏。
    /// 按窗口场景的宽度类别判断：Tab 栏布局会把窗口的界面类型覆盖成 iPhone
    /// （见 搜索Tab分离），那时窗口里读到的宽度类别一直是紧凑。
    private var usesSidebarLayout: Bool {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return false }
        if let 场景宽度类别 { return 场景宽度类别 != .compact }
        return horizontalSizeClass != .compact
    }

    var body: some View {
        rootContent
        .background {
            if UIDevice.current.userInterfaceIdiom == .pad {
                场景宽度类别读取 { 类别 in
                    if 类别 == .regular, #available(iOS 27.0, *) {
                        // 先还原界面类型，Sidebar 布局一出现读到的就是 iPad 的特征
                        搜索Tab分离.还原窗口界面类型()
                    }
                    if 场景宽度类别 != 类别 { 场景宽度类别 = 类别 }
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: usesSidebarLayout) { _, usesSidebar in
            convertLibrarySelection(usesSidebar: usesSidebar)
        }
        #if DEBUG
        // 调试用：`-RootTabSample search` 启动时打开搜索 Tab，`-RootSearchSample 命运石之门` 再填入搜索词
        .onAppear {
            if UserDefaults.standard.string(forKey: "RootTabSample") == "search" { selectedTab = .search }
            if let query = UserDefaults.standard.string(forKey: "RootSearchSample") { rootSearchText = query }
        }
        #endif
        .onChange(of: urlRouter.pendingRequest, initial: true) { _, request in
            guard let request else { return }
            selectedTab = .today
            // 小组件没有内容时点按只回到 Today
            urlNavigationPath = request.route == .today ? [] : [request.route]
            urlRouter.consume(request)
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        if usesSidebarLayout {
            iPadRootContent
        } else {
            iosRootContent
        }
    }

    /// Sidebar 里资料库按类型分成多个 Tab，Tab 栏只有一个资料库：切换布局时保留正在看的类型。
    private func convertLibrarySelection(usesSidebar: Bool) {
        guard case .library(let type) = selectedTab else { return }
        if usesSidebar {
            guard type == nil else { return }
            let stored = UserDefaults.standard.string(forKey: App设置键.libraryWorkType)
                .flatMap(作品类型.init(rawValue:)) ?? .visualNovel
            selectedTab = .library(stored)
        } else if let type {
            UserDefaults.standard.set(type.rawValue, forKey: App设置键.libraryWorkType)
            selectedTab = .library(nil)
        }
    }

    private var iosRootContent: some View {
        TabView(selection: $selectedTab) {
            Tab(value: .today) {
                NavigationStack(path: $urlNavigationPath) {
                    Today页面()
                        .navigationDestination(for: PaperVNURLRoute.self) { route in
                            PaperVNURLDestination(route, auth: auth)
                        }
                }
            } label: {
                Label("Today", systemImage: "doc.text.image")
                    .symbolVariant(.none)
            }
            .tabPlacement(.automatic)

            Tab(
                "资料库",
                systemImage: "square.stack.fill",
                value: .library(nil)
            ) {
                资料库()
            }
            .tabPlacement(.automatic)

            Tab(
                "搜索",
                systemImage: "magnifyingglass",
                value: .search,
                role: paperVNRootSearchTabRole(
                    isIndependent: isIndependentSearchTab
                )
            ) {
                NavigationStack {
                    搜索(
                        searchText: $rootSearchText,
                        showsSearchField: true
                    )
                }
            }
            .accessibilityIdentifier(
                PaperVNRootTabAccessibilityIdentifier.search
            )
        }
        .平台标签栏搜索自动激活()
        .平台搜索Tab分离(isIndependentSearchTab)
    }

    private var iPadRootContent: some View {
        iPadPaperVNRoot(
            selection: $selectedTab,
            searchText: $rootSearchText,
            urlNavigationPath: $urlNavigationPath
        )
    }


}

private struct iPadPaperVNRoot: View {
    @Binding var selection: PaperVNRootTab
    @Binding var searchText: String
    @Binding var urlNavigationPath: [PaperVNURLRoute]
    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var kunAccount: 鲲Galgame账户
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @State private var isAccountPresented = false
    /// 在 Sidebar 里选了动画、漫画或轻小说但没有 PaperVN Senkou：弹出订阅页面，记下想切换到的类型。
    @State private var Senkou订阅类型: 作品类型?

    /// 与 iPhone 资料库的类型按钮相同：没有 PaperVN Senkou 时选择动画、漫画、轻小说会弹出订阅页面，选择不变。
    private var 选择: Binding<PaperVNRootTab> {
        Binding {
            selection
        } set: { tab in
            if case .library(let type?) = tab, type != .visualNovel,
               senkou.已确认, !senkou.已解锁 {
                Senkou订阅类型 = type
            } else {
                selection = tab
            }
        }
    }

    /// 隐藏延迟免费功能时只能看视觉小说。
    private var 资料库类型: [作品类型] {
        senkou.隐藏延迟免费功能 ? [.visualNovel] : 作品类型.allCases
    }

    var body: some View {
        TabView(selection: 选择) {
            Tab(
                "搜索",
                systemImage: "magnifyingglass",
                value: .search,
                // Sidebar 布局不用搜索角色：收起展开时 SwiftUI 会重设所有 Tab，页面失去动画
                role: nil
            ) {
                NavigationStack {
                    搜索(
                        searchText: $searchText,
                        showsSearchField: true
                    )
                }
            }
            .customizationBehavior(.disabled, for: .sidebar)
            .tabPlacement(.automatic)

            Tab(value: .today) {
                NavigationStack(path: $urlNavigationPath) {
                    Today页面()
                        .navigationDestination(for: PaperVNURLRoute.self) { route in
                            PaperVNURLDestination(route, auth: auth)
                        }
                }
            } label: {
                Label("Today", systemImage: "doc.text.image")
                    .symbolVariant(.none)
            }
            .customizationBehavior(.disabled, for: .sidebar)

            TabSection {
                ForEach(资料库类型) { type in
                    libraryTab(type)
                }
            } header: {
                Label("资料库", systemImage: "square.stack")
            }
        }
        .平台标签栏搜索自动激活()
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(.sidebar)
        .tabViewSidebarBottomBar {
            accountButton
        }
        .sheet(isPresented: $isAccountPresented) {
            用户页面(
                auth: auth,
                isPresented: $isAccountPresented
            )
            .平台近全屏弹窗(dragIndicator: .hidden)
        }
        .Senkou订阅弹出(
            isPresented: Binding {
                Senkou订阅类型 != nil
            } set: { isPresented in
                if !isPresented { Senkou订阅类型 = nil }
            }
        ) {
            // 订阅或恢复成功后切换到选择的类型
            if let type = Senkou订阅类型 { selection = .library(type) }
        }
        // 订阅到期或隐藏延迟免费功能后回到视觉小说
        .onChange(of: senkou.已解锁, initial: true) { _, _ in 回到可用类型() }
        .onChange(of: senkou.已确认) { _, _ in 回到可用类型() }
        .onChange(of: senkou.隐藏延迟免费功能) { _, _ in 回到可用类型() }
    }

    private func 回到可用类型() {
        guard case .library(let type?) = selection, type != .visualNovel else { return }
        if senkou.隐藏延迟免费功能 || (senkou.已确认 && !senkou.已解锁) {
            selection = .library(.visualNovel)
        }
    }

    private var accountButton: some View {
        Sidebar账户按钮(
            profile: kunAccount.isLoggedIn ? kunAccount.profile : nil,
            title: accountTitle
        ) {
            isAccountPresented = true
        }
    }

    private var accountTitle: String {
        if kunAccount.isLoggedIn, let profile = kunAccount.profile {
            return profile.displayName
        }
        if auth.isLoggedIn {
            let username = auth.username.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if !username.isEmpty {
                return username
            }
        }
        return String(localized: "登录")
    }

    private func libraryTab(_ type: 作品类型) -> some TabContent<PaperVNRootTab> {
        Tab(
            type.localizedTitle,
            systemImage: type.symbolName,
            value: PaperVNRootTab.library(type)
        ) {
            资料库(sidebarType: type) { 选择.wrappedValue = .library($0) }
        }
        .customizationBehavior(.disabled, for: .sidebar)
    }
}

private struct TabBarPreviewHost: View {
    var body: some View {
        TabBar()
            .environmentObject(PaperVNPremiumStore(previewing: true))
            .environmentObject(用户登录(previewing: true))
            .environmentObject(鲲Galgame账户(previewing: true))
            .environmentObject(Bangumi账户(previewing: true))
            .environmentObject(MyAnimeList账户(previewing: true))
            .environmentObject(家长控制中心.shared)
            .environmentObject(PaperVNURLRouter())
    }
}

#Preview {
    TabBarPreviewHost()
}

/// Sidebar 底部的账户按钮。读到的角落位置存在这个视图自己的状态里：
/// 存在根视图里的话，Sidebar 收起时位置一变，整个 TabView 会重算并在无动画的情况下重设所有 Tab，
/// 内容页的安全区就直接跳到终点，没有展开、收起的动画。
private struct Sidebar账户按钮: View {
    let profile: 鲲用户资料?
    let title: String
    let action: () -> Void

    /// 头像直径
    private static let 账户头像直径: CGFloat = 20
    /// 账户按钮所在的底栏区域相对 Sidebar 左下角的位置和 Sidebar 的圆角半径
    @State private var 底栏角落 = Sidebar底栏角落()

    /// 头像与 Sidebar 左下角的圆角始终同心：圆心离左边和下边都等于圆角半径。
    /// 窗口大小（台前调度）改变时 Sidebar 的圆角和底栏位置都会变，所以每次从 UIKit 读取。
    /// 用 offset 移动而不是 padding：底栏会把内容垂直居中，改 padding 会让底栏位置跟着变、反复重新计算。
    var body: some View {
        let 角落 = 底栏角落
        // 不移动时头像在底栏区域的最左边、垂直居中
        let 横向移动 = 角落.圆角半径 - 角落.左 - Self.账户头像直径 / 2
        let 纵向移动 = 角落.下 + 角落.高 / 2 - 角落.圆角半径
        return Button(action: action) {
            HStack(spacing: 10) {
                鲲账户头像(profile: profile, size: Self.账户头像直径)
                Text(verbatim: title)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .offset(x: 横向移动, y: 纵向移动)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            Sidebar底栏角落读取 { 角落 in
                if 底栏角落 != 角落 { 底栏角落 = 角落 }
            }
            .allowsHitTesting(false)
        }
        .accessibilityLabel("用户与设置")
    }
}

/// 底栏区域左边、下边离 Sidebar 边缘的距离，以及 Sidebar 左下角的圆角半径
private nonisolated struct Sidebar底栏角落: Equatable, Sendable {
    var 左: CGFloat = 0
    var 下: CGFloat = 0
    var 高: CGFloat = 20
    /// 读到之前按 iPadOS 26 悬浮 Sidebar 的常见值
    var 圆角半径: CGFloat = 24
}

/// 从所在的 Sidebar 视图（`_UITabOutlineView`）读取位置和圆角。SwiftUI 拿不到这些。
private struct Sidebar底栏角落读取: UIViewRepresentable {
    let 变化: (Sidebar底栏角落) -> Void

    func makeUIView(context: Context) -> 读取视图 {
        let view = 读取视图()
        view.isUserInteractionEnabled = false
        view.变化 = 变化
        return view
    }

    func updateUIView(_ view: 读取视图, context: Context) {
        view.变化 = 变化
    }

    final class 读取视图: UIView {
        var 变化: ((Sidebar底栏角落) -> Void)?
        private var 上次: Sidebar底栏角落?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            读取()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            读取()
        }

        private func 读取() {
            guard window != nil, let sidebar = 所在Sidebar else { return }
            let 位置 = convert(bounds, to: sidebar)
            let 半径: CGFloat
            if #available(iOS 26.0, *) {
                半径 = sidebar.effectiveRadius(corner: .bottomLeft)
            } else {
                半径 = sidebar.layer.cornerRadius
            }
            let 角落 = Sidebar底栏角落(
                左: 位置.minX.rounded(),
                下: (sidebar.bounds.maxY - 位置.maxY).rounded(),
                高: 位置.height.rounded(),
                圆角半径: 半径
            )
            guard 角落 != 上次 else { return }
            上次 = 角落
            // 布局过程中不改 SwiftUI 状态
            DispatchQueue.main.async { [变化] in 变化?(角落) }
        }

        private var 所在Sidebar: UIView? {
            var view = superview
            while let current = view {
                if NSStringFromClass(type(of: current)) == "_UITabOutlineView" { return current }
                view = current.superview
            }
            return nil
        }
    }
}

/// 读取窗口场景（而不是窗口）的宽度类别
private struct 场景宽度类别读取: UIViewRepresentable {
    let 回调: (UIUserInterfaceSizeClass) -> Void

    func makeUIView(context: Context) -> 读取视图 {
        let 视图 = 读取视图()
        视图.isUserInteractionEnabled = false
        视图.回调 = 回调
        return 视图
    }

    func updateUIView(_ 视图: 读取视图, context: Context) {
        视图.回调 = 回调
    }

    final class 读取视图: UIView {
        var 回调: ((UIUserInterfaceSizeClass) -> Void)?
        private var 上次: UIUserInterfaceSizeClass?

        // 窗口场景的特征变化回调在改窗口大小时不会触发，所以在布局时读取；
        // 这个视图铺满根视图，窗口大小一变就会重新布局
        override func layoutSubviews() {
            super.layoutSubviews()
            检查()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            检查()
        }

        private func 检查() {
            guard let 类别 = window?.windowScene?.traitCollection.horizontalSizeClass,
                  类别 != .unspecified, 类别 != 上次
            else { return }
            上次 = 类别
            // 不在布局过程中改 SwiftUI 状态
            DispatchQueue.main.async { [weak self] in
                self?.回调?(类别)
            }
        }
    }
}
