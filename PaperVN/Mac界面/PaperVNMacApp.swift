import AppKit
import CoreSpotlight
import SwiftUI

/// Mac 版入口。界面全部在 Mac界面/ 里单独实现，只与 iOS 共用数据、网络与同步代码。
/// 启动时做的事与 iOS 的 PaperVNApp 相同（资料库所有者、静默更新映射与模型、回到前台时同步）。
@main
struct PaperVNMacApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var premiumStore = PaperVNPremiumStore()
    @StateObject private var auth = 用户登录()
    @StateObject private var kunAccount = 鲲Galgame账户()
    @StateObject private var bangumiAccount = Bangumi账户()
    @StateObject private var myAnimeListAccount = MyAnimeList账户()
    @StateObject private var aniListAccount = AniList账户()
    @StateObject private var annictAccount = Annict账户()
    @StateObject private var tmdbAccount = TMDB账户()
    @StateObject private var paperAccount = PaperAccount账户.shared
    @StateObject private var parentalControls = 家长控制中心.shared
    @StateObject private var urlRouter = PaperVNURLRouter()

    init() {
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
        App生命周期共用.准备启动共用状态()
    }

    private var 资料库身份键: String {
        App生命周期共用.资料库身份键(
            auth: auth,
            paperAccount: paperAccount,
            myAnimeList: myAnimeListAccount,
            aniList: aniListAccount,
            annict: annictAccount,
            tmdb: tmdbAccount,
            bangumi: bangumiAccount
        )
    }

    /// 与 iOS 相同：登录 Paper Account 时资料库属于 Paper Account；否则是 VNDB 账户；只登录了其他平台时是此设备上的资料库。
    private func 更新资料库所有者() {
        guard !App生命周期共用.需要等待会话恢复确定资料库所有者(auth: auth, paperAccount: paperAccount) else { return }
        defer { Spotlight索引.shared.资料库所有者已确定() }
        App生命周期共用.更新资料库所有者(
            auth: auth,
            paperAccount: paperAccount,
            myAnimeList: myAnimeListAccount,
            aniList: aniListAccount,
            annict: annictAccount,
            tmdb: tmdbAccount,
            bangumi: bangumiAccount
        )
    }

    var body: some Scene {
        // 在任何页面出现之前把平台账户交给 PaperVN Sync（见 iOS 的 PaperVNApp）
        let _ = App生命周期共用.连接同步账户(
            myAnimeList: myAnimeListAccount,
            aniList: aniListAccount,
            annict: annictAccount,
            tmdb: tmdbAccount,
            bangumi: bangumiAccount
        )

        WindowGroup {
            环境(
                Mac主窗口()
                    .节日主题全局着色()
                    .modifier(Mac同步待处理弹出())
                    .modifier(开屏介绍弹出())
            )
                // 最小窗口和“音乐”App 一样：整个窗口约 980×598。
                // 这里限制的是工具栏以下的内容区域，工具栏约高 50，所以高度写 548
                .frame(minWidth: 980, minHeight: 548)
                .environment(\.openURL, OpenURLAction { url in
                    parentalControls.allowsExternalURL(url) ? .systemAction(url) : .discarded
                })
                .onOpenURL { url in
                    _ = urlRouter.handle(url)
                }
                // 打开 papervn:// 链接时交给已经打开的窗口，不另开新窗口
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
                    Spotlight索引.shared.打开(标识符: id, router: urlRouter)
                }
                .onChange(of: 资料库身份键, initial: true) { _, _ in
                    更新资料库所有者()
                }
                // 资料库所有者确定后同步一次（与 iOS 打开资料库时相同）：先确保所有者已更新，避免读到旧的 nil
                .task(id: 资料库身份键) {
                    更新资料库所有者()
                    await Mac资料库同步.shared.自动同步(auth: auth, 身份: 资料库身份键)
                }
                .modifier(App静默更新任务修饰器(auth: auth))
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    回到前台()
                }
                #if DEBUG
                .modifier(Mac调试运行示例(urlRouter: urlRouter))
                #endif
        }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 1180, height: 800)
        .windowToolbarStyle(.unified)
        .commands {
            Mac菜单命令()
        }

        // 运行视觉小说：每部作品一个窗口，可以全屏；重新打开 App 时不自动恢复（免得一启动就开始游戏）
        WindowGroup("运行视觉小说", id: Mac运行参数.窗口标识, for: Mac运行参数.self) { $参数 in
            if let 参数 {
                环境(Mac视觉小说运行窗口(参数: 参数))
            }
        }
        .defaultSize(width: 1280, height: 800)
        .windowToolbarStyle(.unifiedCompact)
        .restorationBehavior(.disabled)
        .handlesExternalEvents(matching: [])

        Settings {
            环境(Mac设置窗口().节日主题全局着色())
        }
        .windowResizability(.contentSize)
    }

    /// 和 iOS 回到前台时一样：重新连上 Connect，补上其他设备的更改，检查静默更新。
    private func 回到前台() {
        App生命周期共用.回到前台共用刷新(
            paperAccount: paperAccount,
            premiumStore: premiumStore
        )
    }

    /// 每个窗口（主窗口、设置窗口）都要的对象。
    private func 环境<Content: View>(_ content: Content) -> some View {
        content
            .environmentObject(premiumStore)
            .environmentObject(auth)
            .environmentObject(kunAccount)
            .environmentObject(bangumiAccount)
            .environmentObject(myAnimeListAccount)
            .environmentObject(aniListAccount)
            .environmentObject(annictAccount)
            .environmentObject(tmdbAccount)
            .environmentObject(parentalControls)
            .environmentObject(urlRouter)
    }
}

/// 菜单栏：“显示”里切换 Sidebar 项目，“前往”里返回。
struct Mac菜单命令: Commands {
    @FocusedValue(\.Mac当前窗口) private var window

    var body: some Commands {
        SidebarCommands()
        ToolbarCommands()

        CommandGroup(after: .sidebar) {
            Divider()
            Button("Today") { window?.选择(.today) }
                .keyboardShortcut("1", modifiers: .command)
            Button("搜索") { window?.搜索() }
                .keyboardShortcut("f", modifiers: .command)
            Button("视觉小说") { window?.选择(.library(.visualNovel)) }
                .keyboardShortcut("2", modifiers: .command)
            Button("动画") { window?.选择(.library(.anime)) }
                .keyboardShortcut("3", modifiers: .command)
            Button("漫画") { window?.选择(.library(.manga)) }
                .keyboardShortcut("4", modifiers: .command)
            Button("轻小说") { window?.选择(.library(.lightNovel)) }
                .keyboardShortcut("5", modifiers: .command)
        }

        CommandMenu("前往") {
            Button("返回") { window?.返回() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(window == nil)
        }
    }
}

#if DEBUG
/// 调试用：`-RunVisualNovelSample v7=/path/to/game` 把文件夹设为这部作品的文件夹并直接打开运行窗口（不检查 Senkou）；
/// `-OpenURLSample papervn://…` 启动后在主窗口打开链接。
private struct Mac调试运行示例: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    let urlRouter: PaperVNURLRouter

    func body(content: Content) -> some View {
        content.task {
            // `-MacWindowWidth 820`：把主窗口改成这个宽度，看窄窗口里的布局
            // `-MacWindowHeight 900`：同时改高度（和宽度一起用来截 App Store 截屏，窗口放在屏幕中间）
            let width = UserDefaults.standard.double(forKey: "MacWindowWidth")
            let height = UserDefaults.standard.double(forKey: "MacWindowHeight")
            if width > 0 || height > 0 {
                try? await Task.sleep(for: .seconds(1))
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) {
                    var frame = window.frame
                    if width > 0 { frame.size.width = width }
                    if height > 0 { frame.size.height = height }
                    if height > 0, let screen = window.screen?.visibleFrame {
                        frame.origin.x = (screen.midX - frame.width / 2).rounded()
                        frame.origin.y = (screen.midY - frame.height / 2).rounded()
                    }
                    window.setFrame(frame, display: true)
                }
            }
            // `-MacOpenSettings`：启动后打开设置窗口
            if UserDefaults.standard.bool(forKey: "MacOpenSettings") {
                // `-MacSettingsTab library`：打开设置窗口的某个标签页
                let tabs: [String: Mac设置窗口状态.页面] = [
                    "general": .general, "language": .language, "library": .library, "search": .search, "content": .content,
                    "network": .network, "intelligence": .intelligence, "storage": .storage, "account": .account, "senkou": .senkou,
                ]
                if let tab = UserDefaults.standard.string(forKey: "MacSettingsTab").flatMap({ tabs[$0] }) {
                    Mac设置窗口状态.shared.选择 = tab
                }
                try? await Task.sleep(for: .seconds(1))
                openSettings()
            }
            // `-OpenURLSample papervn://c3`：启动后在这个窗口里打开链接（不经过系统，不会另开窗口）
            if let link = UserDefaults.standard.string(forKey: "OpenURLSample"), let url = URL(string: link) {
                try? await Task.sleep(for: .seconds(1))
                _ = urlRouter.handle(url)
            }
            guard let value = UserDefaults.standard.string(forKey: "RunVisualNovelSample"),
                  let separator = value.firstIndex(of: "=") else { return }
            let vnID = String(value[..<separator])
            let path = String(value[value.index(after: separator)...])
            try? await 视觉小说文件夹中心.shared.设置(URL(fileURLWithPath: path), 作品: vnID)
            openWindow(id: Mac运行参数.窗口标识, value: Mac运行参数(vnID: vnID, 标题: vnID))
        }
    }
}
#endif
