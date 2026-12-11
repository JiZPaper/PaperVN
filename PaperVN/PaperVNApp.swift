// iOS 的入口。Mac 版不编译这个文件（按 sdk 排除，入口是 Mac界面/PaperVNMacApp.swift）；
// 整个包进 #if os(iOS)，运行目标选 Mac 时 Xcode 编辑器不会再报“No such module 'UIKit'”。
#if os(iOS)
import CoreSpotlight
import SwiftUI
import UIKit

@main
struct PaperVNApp: App {
    /// iPhone 平时锁竖屏、运行视觉小说时切横屏（界面方向.swift）
    @UIApplicationDelegateAdaptor(PaperVNAppDelegate.self) private var appDelegate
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
    @StateObject private var emergencyAvoidance = 紧急回避中心.shared
    @StateObject private var feedbackUpdateNotifier = 反馈更新提醒中心.shared
    @StateObject private var urlRouter = PaperVNURLRouter()
    #if DEBUG
    /// 调试用：带 `-FeedbackDiagnosticsSample` 启动参数时直接打开错误报告编辑页，查看诊断信息（不需要登录）。
    @State private var showsFeedbackDiagnosticsSample = false
    /// 调试用：`-RunVisualNovelSample v7=/path/to/game` 把文件夹设为这部作品的文件夹并直接运行。
    @State private var 运行示例作品: String?
    /// 调试用：`-DataMaintenanceSubmittedSample report` 或 `music` 打开提交页并显示提交成功的提示。
    @State private var 数据维护已提交示例: 数据维护已提交预览?
    /// 调试用：`-DataMaintenanceDetailSample` 直接打开数据维护详情，看回复卡片。
    @State private var 显示数据维护详情示例 = false
    #endif

    init() {
        guard ProcessInfo.processInfo.environment[
            "XCODE_RUNNING_FOR_PREVIEWS"
        ] != "1" else {
            return
        }

        App生命周期共用.准备启动共用状态()
        Task.detached(priority: .userInitiated) { await 智能搜索引擎.shared.预热() }
        #if DEBUG
        液态玻璃26外观.应用()
        #endif
        悬浮Sidebar.应用()
        PaperVN设置迁移.应用沉浸详情透明默认迁移()
        PaperVN设置迁移.清除助手数据()
        紧急回避中心.shared.startMonitoring()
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

    /// 资料库属于谁：登录了 Paper Account 时是 Paper Account（完全随它同步）；否则是VNDB账户；
    /// 只登录了其他平台时是此设备上的资料库。所有者变化时，资料库跟着搬过去。
    private func 更新资料库所有者() {
        guard !App生命周期共用.需要等待会话恢复确定资料库所有者(auth: auth, paperAccount: paperAccount) else { return }
        defer {
            Spotlight索引.shared.资料库所有者已确定()
            小组件数据同步.shared.资料库所有者已确定()
            // 资料库读出来以后先算好搜索用的偏好分数，第一次搜索就不用等（启动时资料库所有者还没确定，
            // 在那时预热只会读到空资料库，什么也不做）
            Task {
                await 本地资料库.shared.等待载入()
                _ = await 作品推荐中心.shared.偏好分数(编号: ["v17"])
            }
        }
        #if DEBUG
        // 模拟器里不登录也能看资料库：换成示例条目
        if ProcessInfo.processInfo.arguments.contains("-LibrarySample") {
            var entries = 预览数据.资料库条目
            // 加上 MAL 上的音乐条目（Porter Robinson《Shelter》MV），看资料库检查能否认出并移除
            if ProcessInfo.processInfo.arguments.contains("-LibrarySampleMusic") {
                var music = 本地资料库条目(id: "mal-anime:34240", 类型: .anime, 平台ID: [.myAnimeList: "34240"], 标题: "Shelter", 加入时间: .now)
                music.状态 = .completed
                entries.append(music)
            }
            本地资料库.shared.预览载入(entries)
            if ProcessInfo.processInfo.arguments.contains("-LibrarySampleMusic") {
                PaperVNSync中心.shared.安排检查不可导入的条目()
            }
            return
        }
        #endif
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
        // 在任何页面出现之前把平台账户交给 PaperVN Sync。放在 onAppear 里太晚：
        // 资料库页面会先发起第一次同步，那时 PaperVN Sync 还不知道哪些平台已登录，这次同步就什么都不做。
        let _ = App生命周期共用.连接同步账户(
            myAnimeList: myAnimeListAccount,
            aniList: aniListAccount,
            annict: annictAccount,
            tmdb: tmdbAccount,
            bangumi: bangumiAccount
        )
        let rootContent = TabBar()
        .节日主题全局着色()
        .modifier(同步待处理弹出())
        .modifier(开屏介绍弹出())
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
        .平台柔和滚动边缘(for: .top)
        #if DEBUG
        .sheet(isPresented: $显示数据维护详情示例) {
            NavigationStack {
                数据维护详情页面(初始内容: 数据维护提交.示例[0]) {}
            }
            .environmentObject(auth)
            .平台近全屏弹窗()
        }
        .sheet(item: $数据维护已提交示例) { sample in
            数据维护提交页面(内容: sample.内容, 显示已提交示例: true)
                .平台近全屏弹窗()
        }
        .sheet(isPresented: $showsFeedbackDiagnosticsSample) {
            快速反馈页面(title: "诊断信息预览", description: "")
                .environmentObject(auth)
                .平台近全屏弹窗()
        }
        .fullScreenCover(isPresented: Binding(get: { 运行示例作品 != nil }, set: { if !$0 { 运行示例作品 = nil } })) {
            if let vnID = 运行示例作品 {
                视觉小说运行页面(vnID: vnID, 标题: vnID)
                    .onDisappear {
                        // 调试用：`-RunVisualNovelSampleNext v8=/path` 退出后接着运行另一部，测同一进程里换游戏
                        guard let value = UserDefaults.standard.string(forKey: "RunVisualNovelSampleNext"),
                              let separator = value.firstIndex(of: "="), vnID != String(value[..<separator]) else { return }
                        let next = String(value[..<separator])
                        let path = String(value[value.index(after: separator)...])
                        Task { @MainActor in
                            try? await 视觉小说文件夹中心.shared.设置(URL(fileURLWithPath: path), 作品: next)
                            try? await Task.sleep(for: .milliseconds(800))
                            运行示例作品 = next
                        }
                    }
            }
        }
        #endif
        .简介翻译更新提示()
        .为你推荐模型更新提示()
        .智能搜索模型更新提示()
        .environment(
            \.openURL,
            OpenURLAction { url in
                parentalControls.allowsExternalURL(url)
                    ? .systemAction(url)
                    : .discarded
            }
        )
        // 不限制最小窗口尺寸：窄窗口改用 iPhone 的 Tab 栏（见 TabBar）。也不要给根视图加最小 frame：
        // 台前调度里根视图被撑得比窗口大时，底部会超出窗口被切掉。
        .onAppear {
            emergencyAvoidance.startMonitoring()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                emergencyAvoidance.startMonitoring()
            }
            #if DEBUG
            // 看不能导入的条目的提示：-UnsupportedEntriesNoticeSample 0 是第一次读到，大于 0 是资料库里移除了几个
            if let value = UserDefaults.standard.string(forKey: "UnsupportedEntriesNoticeSample"), let removed = Int(value) {
                PaperVNSync中心.shared.不可导入提示 = .init(移除数: removed, 平台: [.myAnimeList, .aniList])
            }
            if let value = UserDefaults.standard.string(forKey: "RunVisualNovelSample"),
               let separator = value.firstIndex(of: "=") {
                let vnID = String(value[..<separator])
                let path = String(value[value.index(after: separator)...])
                Task { @MainActor in
                    try? await 视觉小说文件夹中心.shared.设置(URL(fileURLWithPath: path), 作品: vnID)
                    try? await Task.sleep(for: .milliseconds(800))
                    运行示例作品 = vnID
                }
            }
            if ProcessInfo.processInfo.arguments.contains("-DataMaintenanceDetailSample") {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    显示数据维护详情示例 = true
                }
            }
            if let value = UserDefaults.standard.string(forKey: "DataMaintenanceSubmittedSample") {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    数据维护已提交示例 = 数据维护已提交预览(id: value)
                }
            }
            if 快速反馈页面.调试预览 {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    showsFeedbackDiagnosticsSample = true
                }
            }
            #endif
        }
        .onOpenURL { url in
            _ = urlRouter.handle(url)
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
            Spotlight索引.shared.打开(标识符: id, router: urlRouter)
        }
        // 启动后马上从磁盘读出资料库，Today的为你推荐、今日更新等不必等打开资料库页面。
        // 登录任一账户都可以使用资料库，登录状态一变就重新决定资料库属于谁
        .onChange(of: 资料库身份键, initial: true) { _, _ in
            更新资料库所有者()
        }
        .modifier(App静默更新任务修饰器(auth: auth))
        .task {
            await parentalControls.synchronizeFamilyAuthorizationAtLaunch()
        }
        // 反馈以 Paper Account 识别提交者
        .task(id: paperAccount.资料?.id ?? "") {
            guard let accountID = paperAccount.资料?.id else {
                feedbackUpdateNotifier.清除()
                return
            }
            await feedbackUpdateNotifier.refresh(
                token: try? await paperAccount.访问令牌(),
                userID: accountID
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                emergencyAvoidance.startMonitoring()
            }
            if phase == .background,
               缓存策略.当前 == .less {
                Task {
                    await VNDB服务.shared.clearTransientDetailCache()
                }
            }
            guard phase == .active else { return }
            // 过了一天要往后补一天的生日与播出
            小组件数据同步.shared.安排同步()
            App生命周期共用.回到前台共用刷新(
                paperAccount: paperAccount,
                premiumStore: premiumStore,
                afterPremiumRefresh: {
                    if let accountID = paperAccount.资料?.id {
                        await feedbackUpdateNotifier.refresh(
                            token: try? await paperAccount.访问令牌(),
                            userID: accountID
                        )
                    }
                }
            )
        }

        Self.makeWindow(content: rootContent)
        .windowResizability(.contentMinSize)
        // App 不在前台时作品映射下载完成或中断，系统在后台唤醒 App 交付事件
        .backgroundTask(.urlSession(作品映射更新.会话标识)) {
            await 作品映射更新.shared.处理后台事件()
        }
    }

    nonisolated private static func makeWindow<Content: View>(
        content: Content
    ) -> WindowGroup<Content> {
        WindowGroup(makeContent: {
            content
        })
    }

}

enum PaperVN设置迁移 {
    static let 沉浸详情透明默认迁移键 =
        "PaperVN.didApplyImmersiveDetailTransparencyMigration.1.5.0.3"
    private static let 旧详情视图设置键 = "visualNovelDetailView"
    private static let 沉浸详情设置值 = "immersive"
    private static let 助手数据清除键 = "PaperVN.didRemoveAssistantData"
    private static let 助手本地数据键 = [
        "paperVNAssistantConversationsV1",
        "paperVNAssistantHonorific",
        "paperVNAssistantMemoryEnabledV1",
        "paperVNAssistantMemorySummaryV2",
        "paperVNAssistantMemoryClearedAtV1",
        "paperVNAssistantMemoryICloudSyncEnabledV1",
        "paperVNAssistantMemoriesV1",
        "com.jizpaper.PaperVN.paparu.remoteConfiguration",
    ]
    private static let 助手云端数据键 = [
        "paperVNAssistantMemorySummaryV2",
        "paperVNAssistantMemoryClearedAtV1",
    ]

    /// Paparu 对话功能已移除，清除它在本机和 iCloud 中留下的对话、称呼与记忆摘要。
    static func 清除助手数据(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: 助手数据清除键) else { return }
        for 键 in 助手本地数据键 {
            defaults.removeObject(forKey: 键)
        }
        let 云端 = NSUbiquitousKeyValueStore.default
        for 键 in 助手云端数据键 {
            云端.removeObject(forKey: 键)
        }
        云端.synchronize()
        defaults.set(true, forKey: 助手数据清除键)
    }

    static func 应用沉浸详情透明默认迁移(
        defaults: UserDefaults = .standard
    ) {
        if defaults.string(forKey: 旧详情视图设置键) == "tiled" {
            defaults.set(
                沉浸详情设置值,
                forKey: 旧详情视图设置键
            )
        }

        guard !defaults.bool(forKey: 沉浸详情透明默认迁移键) else { return }

        defaults.set(
            沉浸详情设置值,
            forKey: 旧详情视图设置键
        )
        defaults.set(
            沉浸详情外观.clear.rawValue,
            forKey: 沉浸详情外观.设置键
        )
        defaults.set(true, forKey: 沉浸详情透明默认迁移键)
    }
}
#endif
