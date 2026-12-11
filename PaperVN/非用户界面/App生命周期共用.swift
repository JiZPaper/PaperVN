import Foundation
import SwiftUI

/// iOS 与 macOS 入口共用的启动准备、资料库所有者切换与前台静默同步逻辑。
/// 两端只需保留各自的平台特有初始化与修饰器，避免流程漂移。
enum App生命周期共用 {
    /// 启动时两端一致的基础准备工作（非预览环境调用）。
    static func 准备启动共用状态() {
        首次使用.准备()
        PaperVNConnect自动策略.准备初始状态()
        PaperVNConnect网络设置.预热连接()
        强制内容安全策略.应用到用户设置()
        为你推荐设置.移除设备限制()
        为你推荐设置.清除旧版数据()
        缓存策略.应用URLCache配置()
        // 未登录时也迁移之前账户留下的本地文件。
        Task.detached(priority: .utility) { try? 本地数据加密.迁移已有文件() }
        // 作品映射、外部 ID 对照表与推荐模型均有数 MB，一启动就在后台预读，
        // 免得首次进入资料库或详情页时才开始同步解码/解压。
        Task { await 作品映射.预载() }
        Task { await 视觉小说外部ID目录.预载() }
        Task { await 作品推荐中心.shared.预热() }
    }

    @MainActor
    static func 连接同步账户(
        myAnimeList: MyAnimeList账户,
        aniList: AniList账户,
        annict: Annict账户,
        tmdb: TMDB账户,
        bangumi: Bangumi账户
    ) {
        PaperVNSync中心.shared.连接账户(
            myAnimeList: myAnimeList,
            aniList: aniList,
            annict: annict,
            tmdb: tmdb,
            bangumi: bangumi
        )
    }

    @MainActor
    static func 资料库身份键(
        auth: 用户登录,
        paperAccount: PaperAccount账户,
        myAnimeList: MyAnimeList账户,
        aniList: AniList账户,
        annict: Annict账户,
        tmdb: TMDB账户,
        bangumi: Bangumi账户
    ) -> String {
        [
            String(auth.isRestoringSession), String(auth.isLoggedIn), auth.userID, paperAccount.资料?.id ?? "",
            String(myAnimeList.isLoggedIn), String(aniList.isLoggedIn), String(annict.isLoggedIn),
            String(tmdb.isLoggedIn), String(bangumi.isLoggedIn),
        ].joined(separator: "|")
    }

    /// VNDB 正在校验令牌且本地尚未缓存 userID，且未登录 Paper Account 时，先等校验结果再确定资料库所有者（避免误判为本机资料库）；
    /// 已登录 Paper Account、已有缓存 userID 或未登录 VNDB 时立即确定所有者并从磁盘读取本地资料库，不等待网络请求。
    nonisolated static func 需要等待会话恢复确定资料库所有者(
        恢复会话中: Bool,
        vndbUserID: String,
        paperAccountID: String? = nil
    ) -> Bool {
        if let paperAccountID, !paperAccountID.isEmpty { return false }
        return 恢复会话中 && vndbUserID.isEmpty
    }

    @MainActor
    static func 需要等待会话恢复确定资料库所有者(
        auth: 用户登录,
        paperAccount: PaperAccount账户 = .shared
    ) -> Bool {
        需要等待会话恢复确定资料库所有者(
            恢复会话中: auth.isRestoringSession,
            vndbUserID: auth.userID,
            paperAccountID: paperAccount.资料?.id
        )
    }

    /// 资料库属于谁：登录了 Paper Account 时是 Paper Account（完全随它同步）；否则是 VNDB 账户；
    /// 只登录了其他平台时是此设备上的资料库。所有者变化时，资料库跟着搬过去。
    @MainActor
    static func 更新资料库所有者(
        auth: 用户登录,
        paperAccount: PaperAccount账户,
        myAnimeList: MyAnimeList账户,
        aniList: AniList账户,
        annict: Annict账户,
        tmdb: TMDB账户,
        bangumi: Bangumi账户
    ) {
        let vndb = auth.isLoggedIn && !auth.userID.isEmpty ? auth.userID : nil
        let others = myAnimeList.isLoggedIn || aniList.isLoggedIn || annict.isLoggedIn
            || tmdb.isLoggedIn || bangumi.isLoggedIn
        let owner = paperAccount.资料.map { "pa-\($0.id)" } ?? vndb ?? (others ? 本地资料库.本机所有者 : nil)
        PaperVNSync中心.shared.VNDB已登录 = vndb != nil
        let previous = 本地资料库.shared.所有者
        本地资料库.shared.切换所有者(owner, 迁移来源: [previous, vndb, 本地资料库.本机所有者].compactMap { $0 })
        if owner != nil, owner != previous, paperAccount.isLoggedIn {
            Task { await paperAccount.同步资料库() }
        }
    }

    /// 回到前台时两端一致的连接预热、Spotlight、账户关联、资料库同步与静默更新检查。
    @MainActor
    static func 回到前台共用刷新(
        paperAccount: PaperAccount账户,
        premiumStore: PaperVNPremiumStore,
        afterPremiumRefresh: (@MainActor () async -> Void)? = nil
    ) {
        // 跨日回到前台时刷新节日主题状态
        节日主题中心.shared.刷新()
        // 在后台久了连接会被系统关掉，回到前台先重新连上 Connect
        PaperVNConnect网络设置.预热连接()
        // 后台设置的作品标题等不经过资料库的变化，回到前台时补上
        Spotlight索引.shared.安排同步()
        Task {
            await PaperAccount账户.shared.关联设备()
            await 敏感内容网页设置.同步()
        }
        // 首次解锁后重试本地解密，不能将钥匙串暂不可用当成空资料库。
        if 本地资料库.shared.载入失败 { 本地资料库.shared.切换所有者(本地资料库.shared.所有者) }
        // 回到前台时取回其他设备在 Paper Account 上的资料库更改
        Task { await paperAccount.同步资料库() }
        Task {
            await premiumStore.refreshForActiveScene()
            if let afterPremiumRefresh {
                await afterPremiumRefresh()
            }
        }
        Task { await 简介翻译下载状态.shared.checkForUpdate() }
        Task { await 推荐模型下载状态.shared.checkForUpdate() }
        Task { await 作品映射更新.shared.检查更新() }
        Task { await 作品标题覆盖.shared.检查更新() }
        Task { await 主题曲映射更新.shared.检查更新() }
    }
}

/// 启动后的静默数据/模型检查、VNDB 记录迁移与登出重置（iOS 与 macOS 共用）。
struct App静默更新任务修饰器: ViewModifier {
    @ObservedObject var auth: 用户登录

    func body(content: Content) -> some View {
        content
            .onChange(of: auth.userID, initial: true) { _, userID in
                guard auth.isLoggedIn, !userID.isEmpty else { return }
                // 已登录 Paper Account 时，把以前用这个VNDB账户提交的反馈、翻译与Today推荐转过去（每个组合只做一次）
                let token = auth.token
                Task { await PaperAccount账户.shared.迁移VNDB(token: token) }
            }
            .task { await 简介翻译下载状态.shared.checkForUpdate() }
            .task { await 推荐模型下载状态.shared.checkForUpdate() }
            .task { await 智能搜索模型下载状态.shared.checkForUpdate() }
            .task {
                // 作品映射静默更新：不显示任何界面，下载在后台会话里进行
                作品映射更新.shared.启动()
                await 作品映射更新.shared.检查更新()
            }
            .task {
                // 后台设置的作品标题，静默读取
                await 作品标题覆盖.shared.检查更新()
            }
            .task {
                // 主题曲与 Apple Music 的对应表，静默更新
                await 主题曲映射更新.shared.检查更新()
            }
            .onChange(of: auth.isLoggedIn) { wasLoggedIn, isLoggedIn in
                if wasLoggedIn && !isLoggedIn && !auth.isRestoringSession {
                    PaperVNSync中心.shared.重置()
                }
            }
    }
}

/// iOS 与 macOS 资料库共用的加载占位判定：
/// 避免在磁盘尚未读完、会话恢复中、首次自动载入尚未完成，或当前类型本地仍为空且正在同步（含 Paper Cloud / Bangumi / VNDB / 动画漫画）时
/// 先闪出“无作品 / 没有作品”；但本地已有当前类型作品时，切到空状态筛选或空搜索结果立即显示空状态。
enum 资料库占位判定 {
    nonisolated static func 应显示占位(
        有作品: Bool,
        恢复会话中: Bool,
        本地已载入: Bool,
        本地全部为空: Bool,
        当前类型本地为空: Bool,
        正在自动载入: Bool,
        待首次自动载入: Bool,
        当前类型正在同步: Bool,
        云端正在同步: Bool = false,
        本地载入失败: Bool = false
    ) -> Bool {
        guard !有作品 else { return false }
        if 恢复会话中 || !本地已载入 { return true }
        if 本地载入失败 { return false }
        if 当前类型本地为空, 正在自动载入 || 待首次自动载入 || 当前类型正在同步 || 云端正在同步 {
            return true
        }
        if 本地全部为空, 正在自动载入 || 待首次自动载入 || 云端正在同步 {
            return true
        }
        return false
    }
}
