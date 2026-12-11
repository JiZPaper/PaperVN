import Combine
import Foundation

/// PaperVN Sync：资料库适配服务。
///
/// 本地资料库是事实来源，PaperVN Sync为每个作品找到它在各平台的ID，再通过各平台的API同步资料库。
/// 视觉小说从VNDB导入，并推送到Bangumi；动画、漫画与轻小说在MyAnimeList、AniList与Annict之间双向同步，
/// 合并规则见 `同步合并`。
@MainActor
final class PaperVNSync中心: ObservableObject {
    static let shared = PaperVNSync中心()

    enum 任务状态: Equatable {
        case 等待
        case 进行中(已完成: Int, 总数: Int?)
        case 完成(Date)
        case 失败(String)
        /// 有冲突或需要确认的情况，等待用户处理。
        case 需要处理
    }

    struct 同步任务: Identifiable, Equatable {
        let 平台: 资料库平台
        let 标题: String
        var 状态: 任务状态

        var id: 资料库平台 { 平台 }
    }

    struct 不可导入条目提示: Equatable {
        /// 资料库里原来就有、这次移除的条目数；0 表示只是这次读到了，没有导入。
        let 移除数: Int
        /// 这些条目所在的平台。
        let 平台: [资料库平台]

        var 标题: String {
            移除数 > 0 ? String(localized: "已从资料库删除\(移除数)个条目") : String(localized: "部分条目不会导入")
        }

        var 说明: String {
            let names = ListFormatter.localizedString(byJoining: 平台.map(\.localizedTitle))
            if 移除数 == 0 {
                return String(localized: "你在\(names)上的资料库包含音乐等不支持导入的条目。这些条目将保留在原平台上，不会导入到PaperVN。")
            }
            // 在 PaperVN 中加入、没有同步到任何平台的条目
            return 平台.isEmpty
                ? String(localized: "PaperVN不支持导入音乐等条目。这些条目已从资料库删除。")
                : String(localized: "PaperVN不支持导入音乐等条目。这些条目已从资料库删除，仍保留在\(names)上。")
        }
    }

    @Published private(set) var 任务: [资料库平台: 同步任务] = [:]
    /// 正在把 Bangumi 游戏收藏中的视觉小说导入资料库（不写入 `任务`，单独暴露供资料库保持加载占位）。
    @Published private(set) var 正在导入Bangumi视觉小说 = false
    /// 正在执行动画、漫画与轻小说同步（覆盖确认 Senkou、重载映射与等待磁盘载入阶段，避免任务建立前闪现空状态）。
    @Published private(set) var 正在同步动画漫画 = false
    /// 各平台最近一次同步完成的时间，保存在本机。
    @Published private(set) var 最近同步时间: [资料库平台: Date] = 读取最近同步时间()

    /// 等待用户处理的同步。用户关闭处理页面后仍然保留，可以在同步任务页面继续处理。
    @Published private(set) var 待处理: 同步会话?
    @Published var 显示待处理 = false
    /// 这次同步中前几步停下时的会话，按顺序保存，用来返回上一步重新选择。
    @Published private(set) var 上一步: [同步会话] = []
    /// 能弹出处理页面的位置（App 根视图、“账户与设置”），后出现的在上层。
    /// 已经有弹出页面时，从根视图再弹出会被系统静默忽略，所以处理页面由最上层的位置弹出。
    @Published private(set) var 弹出层级: [UUID] = []



    /// 不经过动画同步的平台（PotatoVN）更新自己的任务状态。
    func 更新任务(_ platform: 资料库平台, 状态: 任务状态?) {
        guard let 状态 else {
            任务[platform] = nil
            return
        }
        任务[platform] = 同步任务(平台: platform, 标题: String(localized: "同步\(platform.localizedTitle)"), 状态: 状态)
    }

    func 注册弹出层级(_ id: UUID) {
        if !弹出层级.contains(id) { 弹出层级.append(id) }
    }

    func 注销弹出层级(_ id: UUID) {
        弹出层级.removeAll { $0 == id }
    }
    /// 各平台找不到对应作品、没有同步过去的作品，可以手动匹配。
    @Published private(set) var 未匹配作品: [资料库平台: [未匹配作品]] = [:]
    /// PotatoVN 中对应不到视觉小说的游戏。只在本机按 PotatoVN 的缓存计算，不写进同步状态存储，见 `同步PotatoVN`。
    @Published var PotatoVN缺失: [未匹配作品] = []
    /// PotatoVN 中有、资料库中没有的视觉小说，等用户选择是否添加。
    @Published var PotatoVN可添加: [系列补全.作品] = []
    /// 同步状态存储里的缺失作品加上 PotatoVN 的。
    var 全部未匹配作品: [资料库平台: [未匹配作品]] {
        var value = 未匹配作品
        value[.potatoVN] = PotatoVN缺失.isEmpty ? nil : PotatoVN缺失
        return value
    }
    var 未匹配数: [资料库平台: Int] { 全部未匹配作品.mapValues(\.count) }
    /// 最近一次同步时读取失败的平台与原因。
    @Published private(set) var 读取失败: [资料库平台: String] = [:]
    /// 分别保留时在资料库中隐藏的作品数。
    @Published private(set) var 隐藏数 = 0
    /// 资料库中有音乐（MV）、广告等不能导入的条目时的提示，见 `同步合并.去掉不可导入的条目`。
    @Published var 不可导入提示: 不可导入条目提示?
    /// VNDB账户里可以作为标签的标签，见 `读取VNDB标签`。
    @Published private(set) var VNDB标签: [用户列表标签信息] = []
    /// 用户在资料库顶部忽略过的缺失作品（“平台|编号”）。发现新的缺失作品时再次提示。
    @Published private(set) var 已忽略缺失: Set<String> = Set(UserDefaults.standard.stringArray(forKey: 已忽略缺失键) ?? [])
    private static let 已忽略缺失键 = "paperVNSyncDismissedUnmatched"

    nonisolated static let 启用设置键 = "paperVNSyncEnabled"
    private static let 最近同步时间键 = "paperVNSyncLastSynchronized"

    /// 资料库的内容都来自PaperVN Sync，所以默认开启；关闭后资料库不可用。
    nonisolated static let 默认启用 = true

    /// PaperVN Sync开启后，已登录的平台都会同步；没有单独的平台开关。
    nonisolated static var 已启用: Bool {
        _ = 旧开关已迁移
        return UserDefaults.standard.object(forKey: 启用设置键) as? Bool ?? 默认启用
    }

    nonisolated private static let 旧开关已迁移: Void = 迁移旧开关()

    static func 记录同步完成(_ platform: 资料库平台, at date: Date = .now) {
        shared.最近同步时间[platform] = date
        let values = Dictionary(
            uniqueKeysWithValues: shared.最近同步时间.map { ($0.key.rawValue, $0.value.timeIntervalSince1970) }
        )
        UserDefaults.standard.set(values, forKey: 最近同步时间键)
    }

    private static func 读取最近同步时间() -> [资料库平台: Date] {
        let stored = UserDefaults.standard.dictionary(forKey: 最近同步时间键) as? [String: Double] ?? [:]
        return Dictionary(uniqueKeysWithValues: stored.compactMap { key, value in
            资料库平台(rawValue: key).map { ($0, Date(timeIntervalSince1970: value)) }
        })
    }

    /// 旧版本Bangumi有单独的“资料库同步”开关，现在统一由PaperVN Sync控制。
    nonisolated private static func 迁移旧开关() {
        let legacyKey = "bangumiCollectionSyncEnabled"
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: legacyKey) != nil else { return }
        // 默认已经开启，旧开关只需要清理
        defaults.removeObject(forKey: legacyKey)
    }

    var 正在同步: Bool {
        任务.values.contains {
            if case .进行中 = $0.状态 { return true }
            return false
        }
    }

    /// 当前处于 `.进行中` 状态的同步平台集合。
    nonisolated static func 同步中平台(_ tasks: [资料库平台: 同步任务]) -> Set<资料库平台> {
        Set(tasks.compactMap { platform, task in
            if case .进行中 = task.状态 { return platform }
            return nil
        })
    }

    /// 判断某个作品类型此刻是否正在被任一同步路径填充（供 iOS 与 macOS 资料库保持加载占位）。
    func 正在同步(类型: 作品类型, 同步中平台 activePlatforms: Set<资料库平台>? = nil) -> Bool {
        let active = activePlatforms ?? Self.同步中平台(任务)
        if 类型 == .visualNovel {
            return active.contains(.vndb) || 正在导入Bangumi视觉小说
        }
        return 正在同步动画漫画 || !active.isDisjoint(with: 资料库平台.动画漫画平台)
    }

    private var bangumi视觉小说导入计数 = 0
    private var 动画漫画同步计数 = 0

    func 开始导入Bangumi视觉小说占位() {
        bangumi视觉小说导入计数 += 1
        if !正在导入Bangumi视觉小说 { 正在导入Bangumi视觉小说 = true }
    }

    func 结束导入Bangumi视觉小说占位() {
        bangumi视觉小说导入计数 = max(0, bangumi视觉小说导入计数 - 1)
        if bangumi视觉小说导入计数 == 0, 正在导入Bangumi视觉小说 { 正在导入Bangumi视觉小说 = false }
    }

    /// 由App在启动时设置。
    weak var myAnimeList: MyAnimeList账户?
    weak var aniList: AniList账户?
    weak var annict: Annict账户?
    weak var tmdb: TMDB账户?
    weak var bangumi: Bangumi账户?

    func 连接账户(myAnimeList: MyAnimeList账户, aniList: AniList账户, annict: Annict账户, tmdb: TMDB账户, bangumi: Bangumi账户) {
        if self.myAnimeList !== myAnimeList { self.myAnimeList = myAnimeList }
        if self.aniList !== aniList { self.aniList = aniList }
        if self.annict !== annict { self.annict = annict }
        if self.tmdb !== tmdb { self.tmdb = tmdb }
        if self.bangumi !== bangumi { self.bangumi = bangumi }
    }
    private var 动画同步: Task<Void, Never>?
    /// 同步读取资料库之后在 App 里修改过的作品。同步会话里存的还是修改前的资料库，写回时这些作品保持用户修改后的样子，
    /// 也不把会话里的旧值推送到平台，否则平台上已经是新值、资料库却退回旧值，下次同步又要用户确认。
    private var 同步期间修改: Set<String> = []
    /// 静默下载了新的作品映射，但当时有同步正在进行或等着用户处理，等下一次同步开始时再换上。
    private var 作品映射待重新载入 = false

    /// 作品映射的新文件已经替换好（`作品映射更新`）。没有同步在进行时马上换用，否则留到下一次同步开始。
    func 作品映射已更新() async {
        guard 动画同步 == nil, 待处理 == nil else {
            作品映射待重新载入 = true
            return
        }
        await 作品映射.重新载入()
    }

    private var vndb导入: Task<Void, Never>?
    private var vndb导入标识: UUID?
    private var 资料库变化监听: AnyCancellable?

    private init() {
        // 编辑页与详情页直接写入VNDB后会发出这个通知，此时重新导入
        资料库变化监听 = NotificationCenter.default
            .publisher(for: .paperVNLibraryDidChange)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.重新导入VNDB() }
            }
    }

    private var 上次凭据: (token: String, userID: String)?

    // MARK: 视觉小说

    /// 从VNDB导入视觉小说。`forceRefresh` 为假时允许使用VNDB服务的短期缓存。
    func 从VNDB导入(token: String, userID: String, forceRefresh: Bool) async {
        // 资料库的所有者由 资料库身份 决定（Paper Account、VNDB 或本机），这里只导入
        guard Self.已启用, !token.isEmpty, !userID.isEmpty, let owner = 本地资料库.shared.所有者 else { return }
        if 上次凭据?.userID != userID { VNDB标签 = [] }
        上次凭据 = (token, userID)

        let 标识 = UUID()
        vndb导入标识 = 标识
        vndb导入?.cancel()
        任务[.vndb] = 同步任务(
            平台: .vndb,
            标题: String(localized: "从VNDB导入视觉小说"),
            状态: .进行中(已完成: 0, 总数: nil)
        )
        let task = 资料库同步请求.任务 { [self] in
            // 先等资料库从磁盘读完，否则导入会把还没读出来的动画、漫画与轻小说覆盖掉
            await 本地资料库.shared.等待载入()
            do {
                // 没登录VNDB时在 PaperVN（或其他设备）中改过的视觉小说先写入VNDB，免得被导入覆盖
                try await 推送本地视觉小说(token: token, owner: owner)
                let items = try await VNDB服务.shared.fetchAllUserList(
                    token: token,
                    userID: userID,
                    forceRefresh: forceRefresh
                )
                guard vndb导入标识 == 标识 else { return }
                本地资料库.shared.导入VNDB(items, owner: owner)
                await 读取VNDB标签(token: token, userID: userID)
                guard vndb导入标识 == 标识 else { return }
                任务[.vndb]?.状态 = .完成(.now)
                Self.记录同步完成(.vndb)
            } catch is CancellationError {
                return
            } catch {
                guard vndb导入标识 == 标识 else { return }
                任务[.vndb]?.状态 = .失败(Self.错误说明(error))
            }
        }
        vndb导入 = task
        await task.value
    }

    /// 读取VNDB账户里的标签，用在资料库筛选与编辑页。读取失败时保留上次的结果，筛选菜单仍可用作品上的标签。
    func 读取VNDB标签(token: String, userID: String) async {
        guard let labels = try? await VNDB服务.shared.fetchUserListLabels(token: token, userID: userID),
              上次凭据?.userID == userID else { return }
        if VNDB标签 != labels { VNDB标签 = labels }
    }

    /// 待推送VNDB中的视觉小说：资料库里有的整条写入VNDB，删除了的从VNDB删除。
    private func 推送本地视觉小说(token: String, owner: String) async throws {
        let store = 同步状态存储.读取(owner: owner)
        guard !store.待推送VNDB.isEmpty else { return }
        let entries = Dictionary(本地资料库.shared.条目.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for key in store.待推送VNDB.sorted() {
            try Task.checkCancellation()
            guard 本地资料库.shared.所有者 == owner else { throw CancellationError() }
            let vnID = String(key.dropFirst(3))
            if let entry = entries[key], let item = entry.vndb {
                try await VNDB服务.shared.restoreUserListEntry(
                    token: token,
                    vnID: item.id,
                    labels: (item.labels ?? []).map(\.id).filter { $0 != 7 },
                    vote: item.vote,
                    started: item.started,
                    finished: item.finished,
                    notes: item.notes
                )
            } else if store.本地已删除.contains(key) {
                do {
                    try await VNDB服务.shared.deleteUserListEntry(token: token, vnID: vnID)
                } catch VNDB服务错误.请求失败(statusCode: 404, message: _) {
                    // 此前的删除可能已经成功，只是没有收到响应。
                }
            }
            try Task.checkCancellation()
            更改同步状态(owner: owner) { $0.待推送VNDB.remove(key) }
        }
    }

    private func 重新导入VNDB() {
        guard let 上次凭据 else { return }
        Task {
            await 从VNDB导入(
                token: 上次凭据.token,
                userID: 上次凭据.userID,
                forceRefresh: true
            )
        }
    }

    // MARK: 动画、漫画与轻小说

    /// 已登录、参与动画同步的平台。
    /// 由 资料库身份 在登录状态变化时更新。
    var VNDB已登录 = false

    var 已登录平台: [资料库平台] {
        资料库平台.动画漫画平台.filter { platform in
            switch platform {
            case .myAnimeList: myAnimeList?.isLoggedIn == true
            case .aniList: aniList?.isLoggedIn == true
            case .annict: annict?.isLoggedIn == true
            case .tmdb: tmdb?.isLoggedIn == true
            case .bangumi: bangumi?.isLoggedIn == true
            default: false
            }
        }
    }

    struct 资料库编辑限制: Equatable {
        /// 已登录、但无法同步这类作品的平台：Bangumi 只导入，Annict 只有动画，VNDB 只有视觉小说。
        let 无法同步: [资料库平台]
        /// 登录其中之一就能编辑。
        let 可登录: [资料库平台]
    }

    /// 已登录的平台都无法同步这类作品时（只登录了 VNDB 或 Bangumi，或编辑漫画、轻小说时只登录了 Annict）不能编辑，
    /// 否则修改只留在本机、平台上的记录又会在同步时盖回来。可以编辑时返回 nil。
    func 需要登录才能编辑(_ type: 作品类型) -> 资料库编辑限制? {
        // 登录了 Paper Account 时资料库随它同步，所有类型都可以编辑
        if PaperAccount账户.shared.isLoggedIn { return nil }
        var platforms = 已登录平台
        if platforms.isEmpty, VNDB已登录 { platforms = [.vndb] }
        guard !platforms.isEmpty,
              !platforms.contains(where: { $0.同步能力.支持写入 && $0.同步能力.支持的类型.contains(type) }) else { return nil }
        return 资料库编辑限制(
            无法同步: platforms,
            可登录: 资料库平台.动画漫画平台.filter { $0.同步能力.支持写入 && $0.同步能力.支持的类型.contains(type) }
        )
    }

    /// 参与同步的平台：已登录、同步方式不是“无”的。
    private var 同步平台: [资料库平台] { 已登录平台.filter { $0.同步方向 != .无 } }

    private func 账户信息(_ platform: 资料库平台) -> (id: String, name: String)? {
        switch platform {
        case .myAnimeList: myAnimeList?.profile.map { (String($0.id), $0.name) }
        case .aniList: aniList?.profile.map { (String($0.id), $0.name) }
        case .annict: annict?.profile.map { (String($0.annictId), $0.username) }
        case .tmdb: tmdb?.profile.map { (String($0.id), $0.username) }
        case .bangumi: bangumi?.profile.map { (String($0.id), $0.displayName) }
        default: nil
        }
    }

    /// 已登录平台上的名字，Today的问候语使用。
    var 账户名称: [(平台: 资料库平台, 名字: String)] {
        已登录平台.compactMap { platform in
            guard let name = 账户信息(platform)?.name.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return nil }
            return (platform, name)
        }
    }

    /// 读取所有已登录平台的资料库并合并。遇到需要用户决定的情况时停下，等用户在处理页面里选择。
    func 同步动画漫画() async {
        guard Self.已启用, let owner = 本地资料库.shared.所有者 else { return }
        // 上一次的冲突还没处理完时不重新开始，避免用户的选择被覆盖
        guard 待处理 == nil, 动画同步 == nil else {
            await 动画同步?.value
            return
        }
        let platforms = 同步平台
        guard !platforms.isEmpty else { return }
        动画漫画同步计数 += 1
        if !正在同步动画漫画 { 正在同步动画漫画 = true }
        defer {
            动画漫画同步计数 = max(0, 动画漫画同步计数 - 1)
            if 动画漫画同步计数 == 0, 正在同步动画漫画 { 正在同步动画漫画 = false }
        }
        // 动画、漫画、轻小说的同步需要 PaperVN Senkou
        guard await PaperVNSenkou中心.shared.确认解锁() else { return }
        guard 待处理 == nil, 动画同步 == nil else {
            await 动画同步?.value
            return
        }
        // 下载好的新映射在同步开始前换上，同步过程中作品的编号不变
        if 作品映射待重新载入 {
            作品映射待重新载入 = false
            await 作品映射.重新载入()
        }
        // 资料库从磁盘读完、读取成功之后才同步；否则会把还没读出来的资料库当成空的
        await 本地资料库.shared.等待载入()
        guard 本地资料库.shared.可写入, 本地资料库.shared.所有者 == owner else { return }

        let task = 资料库同步请求.任务 { [self] in
            // 无论在哪一步结束（读取失败、账户信息缺失、取消），都不能让平台一直显示“正在同步”
            defer {
                for platform in platforms {
                    if case .进行中 = 任务[platform]?.状态 { 任务[platform]?.状态 = .等待 }
                }
            }
            同步期间修改 = []
            for platform in platforms {
                任务[platform] = 同步任务(
                    平台: platform,
                    标题: String(localized: "同步\(platform.localizedTitle)"),
                    状态: .进行中(已完成: 0, 总数: nil)
                )
            }
            var libraries: [资料库平台: 平台资料库] = [:]
            var failures: [资料库平台: String] = [:]
            // 作品映射和各平台的资料库同时读取；顺便检查映射有没有更新（后台审核的对应直接写在映射里，下载好后下次同步使用）
            async let mapUpdate: Void = 作品映射更新.shared.检查更新(间隔: 60)
            async let workMap: Void = 作品映射.预载()
            async let mal = 读取结果(.myAnimeList, in: platforms)
            async let ani = 读取结果(.aniList, in: platforms)
            async let ann = 读取结果(.annict, in: platforms)
            async let bgm = 读取结果(.bangumi, in: platforms)
            async let tmd = 读取结果(.tmdb, in: platforms)
            // 新增平台时这里也要加上，否则该平台会被跳过，既不报错也不同步（曾经漏掉过 Bangumi）
            let results = await [mal, ani, ann, bgm, tmd].compactMap { $0 }
            await mapUpdate
            await workMap
            guard !Task.isCancelled, 本地资料库.shared.所有者 == owner else { return }
            assert(Set(results.map(\.0)) == Set(platforms), "有已登录的平台没有被读取")
            for (platform, result) in results {
                switch result {
                case let .success(records):
                    guard let account = 账户信息(platform) else {
                        let message = String(localized: "无法读取账户信息，请重新登录。")
                        failures[platform] = message
                        任务[platform]?.状态 = .失败(message)
                        continue
                    }
                    libraries[platform] = 平台资料库(
                        平台: platform,
                        账户ID: account.id,
                        账户名称: account.name,
                        记录: records
                    )
                case let .failure(error):
                    // 读取失败的平台不参与这次同步，不能当成“资料库是空的”
                    let message = Self.错误说明(error)
                    failures[platform] = message
                    任务[platform]?.状态 = .失败(message)
                }
            }
            读取失败 = failures
            guard !Task.isCancelled, !libraries.isEmpty, 本地资料库.shared.所有者 == owner else { return }

            var store = 同步状态存储.读取(owner: owner)
            var local = 本地资料库.shared.动画漫画条目
            // 读取平台期间在 App 里改过的作品已经在 local 里了，之后改的另外记
            let editedWhileReading = 同步期间修改
            同步期间修改 = []
            未匹配作品 = store.未匹配作品
            // MAL 把几部作品记成一个条目的，按集数拆成这几部作品的记录
            var malSplitOriginals: [Int: 同步快照] = [:]
            if var malLibrary = libraries[.myAnimeList] {
                let base = store.基线[.myAnimeList]?.快照 ?? [:]
                var records: [平台资料库记录] = []
                for record in Array(malLibrary.记录.values) + malLibrary.附属记录 {
                    let parts = MAL拆分条目.拆开(record, 基线: base)
                    if parts != [record], let malID = Int(record.平台ID) { malSplitOriginals[malID] = record.快照 }
                    records += parts
                }
                (malLibrary.记录, malLibrary.附属记录) = 同步合并.每部作品一条(records)
                libraries[.myAnimeList] = malLibrary
            }
            // 作品映射里已经有对应的作品（包括后台审核过的），以映射为准：去掉用户自己的手动匹配，撤回当初按手动匹配写错的记录（不提示用户）
            let withdrawals = Self.跟随校准(store: &store, libraries: &libraries, local: &local)
            // 各平台的条目按对应关系归到作品：手动匹配 → 作品映射 → 以前在 MAL 上找到的对应。
            // 同步时不按标题现场匹配；对不上的作品可以在同步任务里手动匹配
            for platform in Array(libraries.keys) {
                guard var platformLibrary = libraries[platform] else { continue }
                var records: [平台资料库记录] = []
                for var record in Array(platformLibrary.记录.values) + platformLibrary.附属记录 {
                    Self.对应作品(&record, store: store)
                    records.append(record)
                }
                (platformLibrary.记录, platformLibrary.附属记录) = 同步合并.每部作品一条(records)
                libraries[platform] = platformLibrary
            }
            // 一次性清理：之前的版本会把“覆盖”后 Bangumi 删不掉的作品从 Bangumi 恢复回资料库。
            // 只在不能删除的平台（Bangumi）上有、也没有等着推送的作品，从资料库移除并记为已删除
            if !store.已清理误恢复的作品 {
                for (key, _) in local where !key.hasPrefix("mal-") && store.待推送[key] == nil {
                    let holders = libraries.values.filter { $0.记录[key] != nil }.map(\.平台)
                    guard !holders.isEmpty, holders.allSatisfy({ !$0.同步能力.支持删除 }) else { continue }
                    local[key] = nil
                    store.本地已删除.insert(key)
                }
                store.已清理误恢复的作品 = true
            }
            // 刚对上 MAL ID 的作品以前是按平台 ID 编号的（例如“bangumi-anime:537409”），
            // 资料库、基线、待推送里的旧编号都改成新编号，否则会被当成平台上删除了一部作品
            Self.核对已有对应(&libraries, local: &local, store: &store)
            // 附属条目以前单独成为一部作品，也改成它所属作品的编号（资料库里已经有那部作品时，旧的记录直接去掉）。
            // 旧编号不只“平台-类型:ID”一种：以前的对应表、旧版本的映射可能给过别的编号，所以按资料库条目自己记着的平台 ID 找
            var newKeyOfPlatformID: [String: String] = [:]
            for (platform, platformLibrary) in libraries {
                for record in Array(platformLibrary.记录.values) + platformLibrary.附属记录 {
                    newKeyOfPlatformID["\(platform.rawValue)|\(record.平台ID)"] = record.键
                }
            }
            var renames: [(old: String, new: String)] = []
            for entry in local.values {
                let targets = Set(entry.平台ID.compactMap { newKeyOfPlatformID["\($0.key.rawValue)|\($0.value)"] })
                if targets.count == 1, let target = targets.first, target != entry.id {
                    renames.append((entry.id, target))
                }
            }
            for (platform, platformLibrary) in libraries {
                for record in Array(platformLibrary.记录.values) + platformLibrary.附属记录 {
                    renames.append((同步合并.键(类型: record.类型, malID: nil, 平台: platform, 平台ID: record.平台ID), record.键))
                }
            }
            do {
                for (oldKey, newKey) in renames {
                    guard oldKey != newKey else { continue }
                    if var entry = local.removeValue(forKey: oldKey) {
                        if local[newKey] == nil {
                            entry.id = newKey
                            local[newKey] = entry
                        }
                    }
                    for basePlatform in Array(store.基线.keys) {
                        if let value = store.基线[basePlatform]?.快照.removeValue(forKey: oldKey),
                           store.基线[basePlatform]?.快照[newKey] == nil {
                            store.基线[basePlatform]?.快照[newKey] = value
                        }
                    }
                    if let pendingPlatforms = store.待推送.removeValue(forKey: oldKey) {
                        store.待推送[newKey, default: []].formUnion(pendingPlatforms)
                    }
                }
            }
            // 音乐（MV）、广告等不是作品的条目不导入。以前的版本导入资料库的直接移除，平台上保留：
            // 基线和待推送里也去掉，不会被当成在 PaperVN 中删除了，推送到平台
            let unsupported = 同步合并.去掉不可导入的条目(&libraries, 本地: &local, 已知: store.不可导入.union(不可导入条目判定.已知))
            store.不可导入 = unsupported.键
            if !unsupported.键.isEmpty {
                for key in unsupported.键 {
                    store.待推送[key] = nil
                    store.隐藏[key] = nil
                    store.隐藏条目[key] = nil
                }
                store.未匹配作品 = store.未匹配作品.compactMapValues { works in
                    let kept = works.filter { !unsupported.键.contains($0.键) }
                    return kept.isEmpty ? nil : kept
                }
                未匹配作品 = store.未匹配作品
                if !unsupported.移除的条目.isEmpty {
                    本地资料库.shared.移除不可导入的条目(unsupported, owner: owner)
                }
                // 第一次遇到时提示一次；资料库里移除了条目时总是提示
                let platforms = unsupported.平台.union(unsupported.移除的条目.flatMap(\.平台ID.keys))
                let names = 资料库平台.动画漫画平台.filter(platforms.contains)
                if !names.isEmpty, !unsupported.移除的条目.isEmpty || !store.已提示不可导入 {
                    store.已提示不可导入 = true
                    不可导入提示 = 不可导入条目提示(移除数: unsupported.移除的条目.count, 平台: names)
                }
            }
            // AniList 在 PaperVN 新建记录时自动填上的日期：资料库和这次读到的记录都改回应有的日期，推送时再改 AniList
            var aniListDateFixes: [String: 同步日期] = [:]
            for (key, record) in libraries[.aniList]?.记录 ?? [:] {
                guard let entry = local[key],
                      let fix = 同步合并.AniList自动填写的日期(
                          record,
                          本地: entry,
                          基线: store.基线[.aniList]?.快照[key],
                          其他记录: libraries.values.filter { $0.平台 != .aniList }.compactMap { $0.记录[key] }
                      ) else { continue }
                aniListDateFixes[key] = fix
                local[key]?.开始日期 = fix.开始
                local[key]?.完成日期 = fix.完成
                libraries[.aniList]?.记录[key]?.开始日期 = fix.开始
                libraries[.aniList]?.记录[key]?.完成日期 = fix.完成
            }
            // Annict 并在正篇话里的特别篇单独成为作品后，平台上原有的记录直接加入资料库（不当成平台上新增让用户确认）
            store.已加入拆出的特别篇.formUnion(同步合并.加入拆出的特别篇(
                本地: &local, 平台: libraries, 基线: &store.基线, 已删除: store.本地已删除, 已完成: store.已加入拆出的特别篇
            ))
            // 隐藏的作品后来又在 PaperVN 中加入资料库时，不再隐藏
            for key in store.隐藏.keys where local[key] != nil {
                store.隐藏[key] = nil
                store.隐藏条目[key] = nil
            }
            store.保存(owner: owner)
            隐藏数 = store.隐藏条目.count
            // 隐藏的作品不参与同步
            var bases = store.基线
            for key in store.隐藏.keys {
                for platform in libraries.keys {
                    libraries[platform]?.记录[key] = nil
                    bases[platform]?.快照[key] = nil
                }
            }
            for key in unsupported.键 {
                for platform in bases.keys { bases[platform]?.快照[key] = nil }
            }
            同步合并.去掉仍在平台上的基线(&bases, 平台: libraries, 本地: local)
            // 读取平台期间在 App 里改过的作品：读到的可能是推送之前的旧值，而基线已经按推送记成了新值，
            // 会被当成“在平台上修改”要用户确认。以资料库为准：平台读到的值当作没有变化，资料库的值再推送一次
            var pending = store.待推送.filter { store.隐藏[$0.key] == nil }
            for key in editedWhileReading where store.隐藏[key] == nil {
                for (platform, platformLibrary) in libraries where bases[platform]?.账户ID == platformLibrary.账户ID {
                    bases[platform]?.快照[key] = platformLibrary.记录[key]?.快照
                }
                pending[key, default: []].formUnion(libraries.keys.filter(\.可导出))
            }
            var session = 同步会话(
                本地: local,
                平台: libraries,
                基线: bases,
                待推送: pending
            )
            session.本地已删除 = store.本地已删除
            session.AniList日期修正 = aniListDateFixes
            session.MAL拆分原值 = malSplitOriginals
            session.撤回写入 = withdrawals
            session.仅导出 = Set(platforms.filter { $0.同步方向 == .仅导出 })
            session.仅导入 = Set(platforms.filter { !$0.可导出 })
            session.读取失败 = failures
            let loggedIn = Set(已登录平台)
            for platform in 资料库平台.动画漫画平台 where failures[platform] == nil {
                if !loggedIn.contains(platform) {
                    session.未参与[platform] = .未登录
                } else if platform.同步方向 == .无 {
                    session.未参与[platform] = .同步方式为无
                } else if platform.同步方向 == .仅导出 {
                    session.未参与[platform] = .仅导出
                } else if libraries[platform]?.记录.isEmpty ?? true {
                    session.未参与[platform] = .资料库为空
                }
            }
            同步合并.检查减少(&session)
            上一步 = []
            await 继续(session)
        }
        动画同步 = task
        await task.value
        if 动画同步 == task { 动画同步 = nil }
    }

    private var 不可导入检查: Task<Void, Never>?

    /// 资料库载入或更改后检查一次。依次执行：前一次还在读取时，这一次等它读完再看有没有新加入的作品。
    func 安排检查不可导入的条目() {
        let previous = 不可导入检查
        不可导入检查 = Task {
            await previous?.value
            await 检查不可导入的条目()
        }
    }

    /// 资料库里以前导入的音乐（MV）等条目：按公开接口读到的分类移除（见 `不可导入条目判定`），不依赖登录了哪个平台，也不用等同步。
    /// 编号记进同步状态：之后同步时平台上的这些条目不导入，基线也去掉，不会把删除推送到平台。
    private func 检查不可导入的条目() async {
        guard let owner = 本地资料库.shared.所有者, 本地资料库.shared.可写入 else { return }
        let anime = 本地资料库.shared.条目.filter { $0.类型 == .anime }
        guard !anime.isEmpty else { return }
        let keys = await 不可导入条目判定.读取(anime)
        guard !keys.isEmpty else { return }
        // 同步会话里还有这些条目，同步完成时会写回资料库：等同步结束；等用户处理时不动，处理完会再检查一次
        await 动画同步?.value
        guard 待处理 == nil, 动画同步 == nil, 本地资料库.shared.所有者 == owner, 本地资料库.shared.可写入 else { return }
        let removed = 本地资料库.shared.条目.filter { $0.类型 == .anime && keys.contains($0.id) }
        guard !removed.isEmpty else { return }
        var store = 同步状态存储.读取(owner: owner)
        store.不可导入.formUnion(keys)
        store.已提示不可导入 = true
        for key in keys {
            store.待推送[key] = nil
        }
        store.保存(owner: owner)
        本地资料库.shared.移除不可导入的条目(不可导入的条目(键: keys), owner: owner)
        let platforms = Set(removed.flatMap(\.平台ID.keys))
        不可导入提示 = 不可导入条目提示(移除数: removed.count, 平台: 资料库平台.动画漫画平台.filter(platforms.contains))
    }

    private func 读取结果(
        _ platform: 资料库平台,
        in platforms: [资料库平台]
    ) async -> (资料库平台, Result<[平台资料库记录], Error>)? {
        guard platforms.contains(platform) else { return nil }
        do {
            return (platform, .success(try await 读取(platform)))
        } catch {
            return (platform, .failure(error))
        }
    }

    private func 读取(_ platform: 资料库平台) async throws -> [平台资料库记录] {
        switch platform {
        case .myAnimeList:
            guard let account = myAnimeList else { return [] }
            async let anime = account.animeList()
            async let manga = account.mangaList()
            return try await (anime + manga).compactMap(\.平台记录)
        case .aniList:
            return try await aniList?.读取资料库() ?? []
        case .annict:
            return try await annict?.读取资料库() ?? []
        case .tmdb:
            return try await tmdb?.读取资料库() ?? []
        case .bangumi:
            return try await bangumi?.读取动画漫画资料库() ?? []
        default:
            return []
        }
    }

    /// 按顺序推进：资料库减少 → 导入方式 → 逐项冲突 → 确认推送 → 推送。缺用户的选择就停下。
    private func 继续(_ session: 同步会话) async {
        var session = session

        if session.减少提示.contains(where: { session.减少处理[$0.平台] == nil }) {
            等待用户(session)
            return
        }
        if !session.已应用减少处理 {
            同步合并.忽略保留平台的删除(&session)
            session.已应用减少处理 = true
        }
        if !session.已检查导入方式 {
            同步合并.检查导入方式(&session)
            session.已检查导入方式 = true
        }
        if session.需要选择导入方式, session.导入方式 == nil {
            等待用户(session)
            return
        }
        if !session.冲突已生成 {
            同步合并.合并(&session)
        }
        if session.冲突.contains(where: { $0.选择 == nil }) {
            等待用户(session)
            return
        }
        同步合并.应用冲突选择(&session)
        同步合并.生成推送(&session)
        填入已查到的ID(&session)

        // 先让用户确认，再去平台上查找要添加的作品：查找可能要逐部搜索，作品多时要很久，不能让确认等着它
        if session.需要确认推送, !session.已确认推送 {
            等待用户(session)
            return
        }
        await 查找平台ID(&session)
        await 执行(session)
    }

    /// 等用户处理。不自动弹出处理页面：资料库顶部会显示提示，用户点按后再打开。
    private func 等待用户(_ session: 同步会话) {
        // 从上一步继续到这里：记下上一步停下时的会话，返回时恢复，之前做的选择也还在
        if let previous = 待处理 { 上一步.append(previous) }
        待处理 = session
        for platform in session.平台.keys {
            任务[platform]?.状态 = .需要处理
        }
    }

    /// 用户做出选择后继续同步。记在“动画同步”里，期间新的同步会等它结束，不会同时进行两次。
    private func 开始继续(_ session: 同步会话) {
        let platforms = Array(session.平台.keys)
        let task = 资料库同步请求.任务 { [self] in
            await 继续(session)
            // 中途退出时不能让平台一直显示“正在同步”
            for platform in platforms {
                if case .进行中 = 任务[platform]?.状态 { 任务[platform]?.状态 = .等待 }
            }
        }
        动画同步 = task
        Task {
            await task.value
            if 动画同步 == task { 动画同步 = nil }
        }
    }

    /// 资料库顶部提示的说明文字。
    static func 待处理说明(_ session: 同步会话?) -> String? {
        guard let session else { return nil }
        if session.减少提示.contains(where: { session.减少处理[$0.平台] == nil }) {
            let names = session.减少提示.map(\.平台.localizedTitle).joined(separator: "、")
            return String(localized: "\(names)上的作品比上次同步时少了很多。")
        }
        if session.需要选择导入方式, session.导入方式 == nil {
            return String(localized: "资料库内容不同，需要选择导入方式。")
        }
        if session.冲突已生成, !session.冲突.isEmpty {
            return String(localized: "有\(session.冲突.count)项更改需要确认。")
        }
        return String(localized: "确认以同步动画、漫画与轻小说。")
    }

    // MARK: 用户的选择

    func 选择减少处理(_ choice: 减少处理, for platform: 资料库平台) {
        待处理?.减少处理[platform] = choice
    }

    /// 资料库减少的提示都选好后继续。
    func 确认减少处理() {
        guard let session = 待处理 else { return }
        开始继续(session)
    }

    func 选择导入方式(_ method: 导入方式) {
        guard var session = 待处理 else { return }
        session.导入方式 = method
        开始继续(session)
    }

    func 选择冲突版本(_ source: 同步来源, for key: String) {
        guard let index = 待处理?.冲突.firstIndex(where: { $0.键 == key }) else { return }
        待处理?.冲突[index].选择 = source
    }

    /// 所有冲突都使用同一个来源；该来源没有的冲突保持不变。
    func 全部选择(_ source: 同步来源) {
        guard var session = 待处理 else { return }
        for index in session.冲突.indices where session.冲突[index].版本.contains(where: { $0.来源 == source }) {
            session.冲突[index].选择 = source
        }
        待处理 = session
    }

    func 确认冲突() {
        guard let session = 待处理, !session.冲突.contains(where: { $0.选择 == nil }) else { return }
        开始继续(session)
    }

    func 选择修改时间来源(_ platform: 资料库平台) {
        待处理?.修改时间来源 = platform
    }

    /// 回到上一步停下的地方。
    func 返回上一步() {
        guard 动画同步 == nil, let previous = 上一步.popLast() else { return }
        待处理 = previous
    }

    func 确认推送() {
        guard var session = 待处理,
              !session.需要选择修改时间来源 || session.修改时间来源 != nil else { return }
        session.已确认推送 = true
        // 确认后立即关闭处理页面，进度显示在资料库顶部和同步任务页面
        待处理 = nil
        上一步 = []
        显示待处理 = false
        // 已经确认：查找作品期间各平台显示正在同步，不再显示“需要确认”
        for platform in session.平台.keys {
            任务[platform]?.状态 = .进行中(已完成: 0, 总数: nil)
        }
        开始继续(session)
    }

    /// 重新读取所有平台。还没处理完的选择会被放弃，因为读到的数据可能已经不同。
    func 重试() {
        取消待处理()
        Task { await 同步动画漫画() }
    }

    /// 把隐藏的作品加入资料库，并推送到其他已登录的平台。
    func 显示隐藏的作品() {
        guard let owner = 本地资料库.shared.所有者 else { return }
        var store = 同步状态存储.读取(owner: owner)
        guard !store.隐藏条目.isEmpty else { return }
        let platforms = Set(已登录平台)
        for entry in store.隐藏条目.values {
            本地资料库.shared.添加(entry)
            // 记为在 PaperVN 中做的修改：缺少这部作品的平台会自动加入
            store.待推送[entry.id, default: []].formUnion(platforms.filter { $0.可导出 && $0.同步能力.支持的类型.contains(entry.类型) })
        }
        store.隐藏 = [:]
        store.隐藏条目 = [:]
        store.保存(owner: owner)
        隐藏数 = 0
        Task { await 同步动画漫画() }
    }

    /// 用户手动选出作品在平台上对应的作品：记下对应关系并匿名提交到后台，然后重新同步。
    /// `附属` 为真时，这部作品是所选作品的特别篇、单行本或其他版本：它在其他平台上的条目并入所选作品，不单独同步。
    func 手动匹配(_ work: 未匹配作品, 平台 platform: 资料库平台, 作品 match: 匹配候选, 附属: Bool = false) {
        guard let owner = 本地资料库.shared.所有者 else { return }
        var store = 同步状态存储.读取(owner: owner)
        if 附属 {
            store.手动匹配.append(作品对应组(
                类型: work.类型,
                ids: [platform: match.id],
                附属: work.已知ID.filter { $0.key != platform }.mapValues { [$0] }
            ))
        } else {
            var ids = work.已知ID
            ids[platform] = match.id
            store.手动匹配.append(作品对应组(类型: work.类型, ids: ids))
        }
        store.未匹配作品[platform]?.removeAll { $0.键 == work.键 }
        if store.未匹配作品[platform]?.isEmpty == true { store.未匹配作品[platform] = nil }
        store.保存(owner: owner)
        未匹配作品 = store.未匹配作品
        Task {
            _ = await 作品匹配校准.shared.提交([作品匹配校准.提交项(work, 平台: platform, 手动匹配: match, 附属: 附属)])
        }
        Task { await 同步动画漫画() }
    }

    /// 在平台上搜索作品，手动匹配时使用。
    func 搜索候选(_ platform: 资料库平台, 类型 type: 作品类型, 关键词 query: String) async throws -> [匹配候选] {
        switch platform {
        case .myAnimeList:
            guard let myAnimeList else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            return try await myAnimeList.搜索候选(类型: type, 关键词: query)
        case .aniList:
            guard let aniList else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            return try await aniList.搜索候选(类型: type, 关键词: query)
        case .annict:
            guard let annict else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            return try await annict.搜索候选(关键词: query)
        case .bangumi:
            guard let bangumi else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            return try await bangumi.搜索候选(类型: type, 关键词: query)
        case .tmdb:
            guard let tmdb else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            return try await tmdb.搜索候选(关键词: query)
        case .vndb, .potatoVN:
            return []
        }
    }

    /// 放弃这次同步，不修改资料库和任何平台。下次同步时会重新检查。
    func 取消待处理() {
        guard let session = 待处理 else { return }
        待处理 = nil
        上一步 = []
        显示待处理 = false
        for platform in session.平台.keys {
            任务[platform]?.状态 = .等待
        }
    }

    // MARK: 推送

    /// 新增作品时找出它在平台上的 ID：手动匹配、作品映射、MAL ID。
    /// 不按标题现场搜索；找不到的记为未匹配、不推送，可以在同步任务里手动匹配。
    private func 查找平台ID(_ session: inout 同步会话) async {
        let missing = session.推送.filter { $0.种类 == .新增 && $0.平台ID == nil }
        var found = session.查找到的ID
        var unmatched: [资料库平台: [String]] = [:]
        let manual = 本地资料库.shared.所有者.map { 同步状态存储.读取(owner: $0).手动匹配 } ?? []
        for operation in missing where found[operation.平台]?[operation.键] == nil {
            let id = (operation.平台 == .myAnimeList ? MAL拆分条目.拆分ID(operation.键, 类型: operation.类型) : nil)
                ?? 作品匹配校准.shared.平台ID(operation.平台, 类型: operation.类型, 已知: Self.已知ID(operation, session: session), 手动: manual)
                ?? 作品映射.平台ID(operation.键, 平台: operation.平台, 类型: operation.类型)
                ?? (operation.平台 == .myAnimeList ? operation.malID.map(String.init) : nil)
            if let id { found[operation.平台, default: [:]][operation.键] = id }
        }
        // 映射文件之后才在 AniList 上出现的作品：按 MAL ID 精确查询（不是按标题搜索）
        if let account = aniList {
            for type in [作品类型.anime, .manga] {
                let group = missing.filter { $0.平台 == .aniList && found[.aniList]?[$0.键] == nil && ($0.类型 == .anime) == (type == .anime) }
                let ids = group.compactMap(\.malID)
                guard !ids.isEmpty, let result = try? await account.查找(malIDs: ids, 类型: type) else { continue }
                for operation in group {
                    if let malID = operation.malID, let id = result[malID] {
                        found[.aniList, default: [:]][operation.键] = String(id)
                    }
                }
            }
        }
        session.查找到的ID = found
        填入已查到的ID(&session)
        // 查到的作品其实已经在该平台的资料库里（标题对应前被当成了另一部）：不要重新写入，免得改掉平台上的记录和更改时间
        session.推送.removeAll { operation in
            guard operation.种类 == .新增, let id = operation.平台ID, let library = session.平台[operation.平台] else { return false }
            return (Array(library.记录.values) + library.附属记录).contains { $0.平台ID == id }
        }
        // TMDB 把一部剧的各季算作一个条目，只写入第一季对应的作品；之后各季在 TMDB 上没有单独的条目，不算找不到
        // Annict 把 MAL 的部分特别篇并在正篇的话里，这些作品在 Annict 上同样没有单独的条目
        // 映射或手动匹配说明在某个平台上并在另一部作品里的（例如 Bangumi 把 OVA 算在 TV 版里），同样不写入
        let current = session
        session.推送.removeAll { operation in
            guard operation.种类 == .新增, operation.平台ID == nil else { return false }
            return (operation.平台 == .tmdb && 作品映射.TMDB季(operation.键) != nil)
                || (operation.平台 == .annict && 作品映射.Annict并入正篇(operation.键))
                || 作品映射.并入条目(operation.键, 平台: operation.平台, 类型: operation.类型) != nil
                || 作品匹配校准.shared.并入(operation.平台, 类型: operation.类型, 已知: Self.已知ID(operation, session: current), 手动: manual)
        }
        for operation in session.推送 where operation.种类 == .新增 && operation.平台ID == nil {
            unmatched[operation.平台, default: []].append(operation.键)
        }
        session.未匹配 = unmatched
    }

    /// 资料库里已经记着的对应关系（以前同步时对上的平台条目）和作品映射不一致时：
    /// - 映射只给出较弱的编号（没有 MAL ID，例如 AniList 上没有 MAL ID 的轻小说）：保留资料库里的对应；
    /// - 映射把这个平台条目对到了另一部有 MAL ID 的作品（以前对错了，例如把“虹ヶ咲 2期”对到了总集篇）：
    ///   这个平台条目不再属于这部作品，去掉对应和这个平台的基线，免得被当成“在平台上删除”。
    static func 核对已有对应(
        _ libraries: inout [资料库平台: 平台资料库],
        local: inout [String: 本地资料库条目],
        store: inout 同步状态存储
    ) {
        for (key, entry) in local where key.hasPrefix("mal-") {
            guard let colon = key.firstIndex(of: ":"), let malID = Int(key[key.index(after: colon)...]) else { continue }
            for (platform, platformID) in entry.平台ID where platform != .myAnimeList {
                guard var library = libraries[platform] else { continue }
                var records = Array(library.记录.values) + library.附属记录
                guard let index = records.firstIndex(where: { $0.平台ID == platformID }), records[index].键 != key else { continue }
                if records[index].键.hasPrefix("mal-") {
                    // 资料库里的记录是从这个对错的平台条目来的（和它的基线一样）：改回 MAL 上的记录，
                    // 否则会被当成在 PaperVN 中做的更改，写到 MAL 上（例如把“2期”的 13 集写到总集篇上）
                    if let wrong = store.基线[platform]?.快照[key], let current = local[key],
                       同步合并.快照(current) == wrong,
                       let mal = libraries[.myAnimeList]?.记录[key]?.快照, mal != wrong {
                        local[key]?.状态 = mal.状态
                        local[key]?.评分 = mal.评分
                        local[key]?.进度 = mal.进度
                        local[key]?.卷数 = mal.卷数
                    }
                    store.基线[platform]?.快照[key] = nil
                    local[key]?.平台ID[platform] = nil
                } else {
                    records[index].指定键 = key
                    records[index].附属 = nil
                    records[index].malID = malID
                    (library.记录, library.附属记录) = 同步合并.每部作品一条(records)
                    libraries[platform] = library
                }
            }
        }
    }

    /// 作品映射覆盖用户自己的手动匹配：某个平台上，映射（后台审核的对应直接写在映射里）已经说明了这部作品对应哪个条目
    /// （或者并在别的作品里），就去掉用户对这个平台的手动匹配，按映射同步，不提示用户。
    /// 手动匹配选的条目和映射不同时，当初已经按它写到了平台上：
    /// - 去掉这部作品在该平台的基线和资料库里记着的平台 ID，免得被当成“在平台上删除”，或者以后改到错的条目上；
    /// - 那个条目属于资料库里的另一部作品（例如整部剧的 TMDB 条目属于第一季）：留着，归给那部作品；
    /// - 否则，平台上的记录还是当初写进去的样子时从平台上删除。用户在平台上改过的不删。
    /// 整个过程不弹出任何确认：去掉的基线和记录一一对应，不会被当成平台上的删除或新增。
    static func 跟随校准(
        store: inout 同步状态存储,
        libraries: inout [资料库平台: 平台资料库],
        local: inout [String: 本地资料库条目]
    ) -> [撤回写入] {
        var withdrawals: [撤回写入] = []
        var kept: [作品对应组] = []
        for group in store.手动匹配 {
            let type: 作品类型 = group.type == "anime" ? .anime : .manga
            let ids = Dictionary(uniqueKeysWithValues: group.ids.compactMap { name, id in 资料库平台(rawValue: name).map { ($0, id) } })
            let attached = Dictionary(uniqueKeysWithValues: (group.attached ?? [:]).compactMap { name, values in
                资料库平台(rawValue: name).flatMap { platform in values.first.map { (platform, $0) } }
            })
            // 手动匹配为附属时，目标平台是主条目；否则每个平台都可能是当初手动选的
            let targets: [(平台: 资料库平台, 选的: String, 已知: [资料库平台: String], 附属: Bool)] = attached.isEmpty
                ? ids.map { platform, id in (platform, id, ids.filter { $0.key != platform }, false) }
                : ids.map { platform, id in (platform, id, attached, true) }
            var overridden = false
            for target in targets where !target.已知.isEmpty {
                let mappedKey = 作品映射.作品键(已知: target.已知, 类型: type)
                let calibratedID = mappedKey.flatMap { 作品映射.平台ID($0, 平台: target.平台, 类型: type) }
                let calibratedFold = mappedKey.map { 作品映射.并入条目($0, 平台: target.平台, 类型: type) != nil } ?? false
                guard calibratedID != nil || calibratedFold else { continue }
                overridden = true
                // 和映射一致，或者手动匹配本来就没写入（附属），没有要撤回的
                guard !target.附属, calibratedID != target.选的 else { continue }
                // 当初这条记录算到的作品：用手动选的平台以外的 ID 确定（选的条目本身可能属于别的作品）
                guard let wrongKey = 作品对应组(类型: type, ids: target.已知).键(类型: type) else { continue }
                let baseline = store.基线[target.平台]?.快照.removeValue(forKey: wrongKey)
                if local[wrongKey]?.平台ID[target.平台] == target.选的 { local[wrongKey]?.平台ID[target.平台] = nil }
                guard let baseline else { continue }
                let record = libraries[target.平台].flatMap { library in
                    (Array(library.记录.values) + library.附属记录).first { $0.平台ID == target.选的 }
                }
                // 选的是别的作品的条目（例如整部剧的 TMDB 条目属于第一季）：那部作品在资料库里时归给它，
                // 没有基线就用这次读到的值补上，免得被当成“平台上新增、修改”而弹出确认；不在资料库里时，这条记录只是当初写错的，撤回
                let owner = 作品映射.查找(target.平台, 平台ID: target.选的, 类型: type).flatMap { $0.附属 ? nil : $0.键 }
                if let owner, local[owner] != nil {
                    if let record, store.基线[target.平台]?.快照[owner] == nil { store.基线[target.平台]?.快照[owner] = record.快照 }
                    continue
                }
                guard target.平台.同步能力.支持删除 else { continue }
                // 平台上还是当初写进去的样子（或者读取时被过滤掉了，例如 TMDB 上的真人电影）才删
                guard record == nil || record?.快照 == baseline else { continue }
                if var library = libraries[target.平台] {
                    let records = (Array(library.记录.values) + library.附属记录).filter { $0.平台ID != target.选的 }
                    (library.记录, library.附属记录) = 同步合并.每部作品一条(records)
                    libraries[target.平台] = library
                }
                withdrawals.append(撤回写入(平台: target.平台, 平台ID: target.选的, 类型: type))
            }
            if !overridden { kept.append(group) }
        }
        store.手动匹配 = kept
        return withdrawals
    }

    /// 平台条目属于哪部作品。用户自己的手动匹配最优先，其次是作品映射。
    /// 手动匹配的“附属”只说明某个平台上没有这部作品自己的条目（例如 Bangumi 把 OVA 算在 TV 版里），
    /// 不能把预装映射里单独成为作品的条目（MAL、Annict 上单独的 OVA）降为附属：
    /// 否则它会从原来的作品里消失，被当成“在平台上删除”，资料库里的作品也可能在改编号时被并掉。
    private static func 对应作品(_ record: inout 平台资料库记录, store: 同步状态存储) {
        let platform = record.平台
        // 拆开的 MAL 条目（“55357#2”）拆开时已经按拆分定好了作品
        if platform == .myAnimeList, 作品映射.MAL拆分条目(record.平台ID) != nil { return }
        let preset = 作品映射.查找(platform, 平台ID: record.平台ID, 类型: record.类型)
        var calibrated = 作品匹配校准.shared.查找(platform, 平台ID: record.平台ID, 类型: record.类型, 手动: store.手动匹配)
        if calibrated?.附属 == true, let preset, !preset.附属 { calibrated = nil }
        if let mapped = calibrated ?? preset {
            record.指定键 = mapped.键
            record.附属 = mapped.附属 ? true : nil
            if let colon = mapped.键.firstIndex(of: ":"), mapped.键.hasPrefix("mal-"),
               let malID = Int(mapped.键[mapped.键.index(after: colon)...]) {
                record.malID = malID
            }
            return
        }
        if record.malID == nil, platform != .myAnimeList,
           let malID = store.已知MALID["\(platform.rawValue):\(record.平台ID)"] {
            record.malID = malID
        }
    }

    /// 作品在各平台上已经知道的 ID：资料库、各平台读到的记录、MAL ID 和编号本身。
    private static func 已知ID(_ operation: 推送操作, session: 同步会话) -> [资料库平台: String] {
        var ids = session.本地[operation.键]?.平台ID ?? [:]
        for (platform, library) in session.平台 {
            if let record = library.记录[operation.键] { ids[platform] = record.平台ID }
        }
        if let malID = operation.malID { ids[.myAnimeList] = String(malID) }
        // “bangumi-anime:123”这类编号本身就带着平台 ID
        if let colon = operation.键.firstIndex(of: ":") {
            let prefix = operation.键[..<colon]
            let id = String(operation.键[operation.键.index(after: colon)...])
            if let dash = prefix.firstIndex(of: "-") {
                let name = String(prefix[..<dash])
                if name == "mal" { ids[.myAnimeList] = ids[.myAnimeList] ?? id }
                else if let platform = 资料库平台(rawValue: name) { ids[platform] = ids[platform] ?? id }
            }
        }
        ids[.vndb] = nil
        ids[operation.平台] = nil
        return ids
    }

    private func 填入已查到的ID(_ session: inout 同步会话) {
        for index in session.推送.indices where session.推送[index].平台ID == nil {
            let operation = session.推送[index]
            session.推送[index].平台ID = session.查找到的ID[operation.平台]?[operation.键]
        }
    }

    private func 执行(_ session: 同步会话) async {
        guard let owner = 本地资料库.shared.所有者, 本地资料库.shared.可写入 else { return }
        待处理 = nil
        显示待处理 = false

        // 和别的作品共用 MAL 条目的作品写入拆分条目（资料库里可能还记着旧的整条 MAL ID）
        var session = session
        for index in session.推送.indices where session.推送[index].平台 == .myAnimeList && session.推送[index].平台ID != nil {
            let operation = session.推送[index]
            if let id = MAL拆分条目.拆分ID(operation.键, 类型: operation.类型) { session.推送[index].平台ID = id }
        }
        // 撤回按手动匹配写错的记录：失败了也不要紧（可能用户已经在平台上删掉了），基线已经去掉，不会再被当成这部作品
        for withdrawal in session.撤回写入 where session.可导出(withdrawal.平台) {
            try? await 写入(withdrawal.平台, platformID: withdrawal.平台ID, type: withdrawal.类型, target: nil)
        }
        let operations = session.推送.filter { $0.平台ID != nil }
        // 共用一个 MAL 条目的几部作品合成一次写入，按新的资料库算出整个条目的值
        let newLibrary = operations.contains { $0.平台 == .myAnimeList && 作品映射.MAL拆分条目($0.平台ID ?? "") != nil }
            ? 同步合并.新资料库(session) : [:]
        let malSplitOriginals = session.MAL拆分原值
        let malRecords = session.平台[.myAnimeList]?.记录 ?? [:]
        var failed: Set<String> = []
        var errors: [资料库平台: String] = [:]
        for platform in session.平台.keys {
            let total = operations.filter { $0.平台 == platform }.count
            // 没有要写入的平台直接显示完成，不用等其他平台写完
            任务[platform]?.状态 = total > 0 ? .进行中(已完成: 0, 总数: total) : .完成(.now)
        }

        // 各平台同时写入；同一平台内按顺序写，避免触发平台的请求频率限制
        let byPlatform = Dictionary(grouping: operations, by: \.平台)
        let workers = byPlatform.map { platform, platformOperations in
            Task {
                var platformFailed: Set<String> = []
                var firstError: String?
                var malSplitResults: [Int: Result<Void, Error>] = [:]
                for (index, operation) in platformOperations.enumerated() {
                    guard !Task.isCancelled, 本地资料库.shared.所有者 == owner else { break }
                    // 同步期间在 App 里改过的作品，会话里的值已经过时：不写入，按失败处理，基线和待推送最后保持 App 里修改后的
                    if self.同步期间修改.contains(operation.键) {
                        platformFailed.insert(operation.id)
                        continue
                    }
                    do {
                        if platform == .myAnimeList, let malID = 作品映射.MAL拆分条目(operation.平台ID ?? "") {
                            // 同一个 MAL 条目只写一次，几部作品共用写入的结果
                            if malSplitResults[malID] == nil {
                                do {
                                    try await self.写入MAL拆分条目(malID, 类型: operation.类型, 原值: malSplitOriginals[malID]) { part in
                                        // 共用条目的其他几部在同步期间改过的，用资料库里现在的值
                                        let entry = self.同步期间修改.contains(part.键)
                                            ? 本地资料库.shared.动画漫画条目[part.键] : newLibrary[part.键]
                                        return entry.map {
                                            同步合并.写入目标($0, 现有: malRecords[part.键]?.快照, ability: platform.同步能力)
                                        }
                                    }
                                    malSplitResults[malID] = .success(())
                                } catch {
                                    malSplitResults[malID] = .failure(error)
                                }
                            }
                            try malSplitResults[malID]?.get()
                        } else {
                            try await self.写入(operation)
                        }
                    } catch {
                        platformFailed.insert(operation.id)
                        firstError = firstError ?? Self.错误说明(error)
                    }
                    if case let .进行中(_, total) = self.任务[platform]?.状态 {
                        self.任务[platform]?.状态 = .进行中(已完成: index + 1, 总数: total)
                    }
                }
                return (platform, platformFailed, firstError)
            }
        }
        await withTaskCancellationHandler {
            for worker in workers {
                let (platform, platformFailed, firstError) = await worker.value
                failed.formUnion(platformFailed)
                if let firstError { errors[platform] = firstError }
            }
        } onCancel: {
            for worker in workers { worker.cancel() }
        }
        guard !Task.isCancelled, 本地资料库.shared.所有者 == owner else { return }
        // 改回 AniList 自动填写的日期。失败了也不要紧：下次同步还会认出来再改
        if let account = aniList, account.isLoggedIn {
            for (key, fix) in session.AniList日期修正 where !同步期间修改.contains(key) {
                guard let value = session.平台[.aniList]?.记录[key]?.平台ID, let mediaID = Int(value) else { continue }
                try? await account.修改日期(mediaID: mediaID, 日期: fix)
            }
        }

        // 新的资料库：没有推送成功的新增，平台 ID 不写进去
        session.推送 = session.推送.map { operation in
            var operation = operation
            if failed.contains(operation.id) { operation.平台ID = nil }
            return operation
        }
        var library = 同步合并.新资料库(session)
        for operation in session.推送 where operation.种类 == .新增 {
            if let id = operation.平台ID { library[operation.键]?.平台ID[operation.平台] = id }
        }

        // 在 MAL 上按标题搜到、成功添加的作品：资料库里的编号改成 MAL 的，并记住平台记录和 MAL ID 的对应，
        // 否则下次同步时 MAL 那边按 MAL ID 编号，又会被当成另一部作品
        var malAdded: [(operation: 推送操作, malID: Int, newKey: String)] = []
        for operation in session.推送 where operation.平台 == .myAnimeList && operation.种类 == .新增
            && !failed.contains(operation.id) && !operation.键.hasPrefix("mal-") {
            guard let value = operation.平台ID, let malID = Int(value) else { continue }
            let newKey = 同步合并.键(类型: operation.类型, malID: malID, 平台: .myAnimeList, 平台ID: value)
            malAdded.append((operation, malID, newKey))
            if var entry = library.removeValue(forKey: operation.键) {
                entry.id = newKey
                entry.平台ID[.myAnimeList] = value
                library[newKey] = entry
            }
        }
        // 中文名补全之后才写入资料库：资料库显示的是最终的标题，不会先显示一遍再变
        await Bangumi中文名补全.补全(&library)
        // 漫画还是轻小说以公开接口读到的分类为准，平台记录（尤其是 Bangumi 按标签猜的）只在读不到时使用
        let bookTypes = await 书籍类型判定.读取(Array(library.values), bangumiToken: try? await bangumi?.validAccessToken())
        for (key, type) in bookTypes { library[key]?.类型 = type }
        guard 本地资料库.shared.所有者 == owner else { return }

        // 以下读取、修改、保存同步状态和写入资料库之间不能有 await：期间在 App 里的修改也会读写同步状态，
        // 中间插进来的修改会被这里存的旧状态覆盖
        // 同步期间在 App 里修改过的作品保持修改后的样子，只补上这次查到的平台 ID
        let edited = 同步期间修改
        let current = 本地资料库.shared.动画漫画条目
        for key in edited {
            guard var entry = current[key] else {
                library[key] = nil
                continue
            }
            if let synced = library[key] { entry.平台ID.merge(synced.平台ID) { mine, _ in mine } }
            library[key] = entry
        }

        var store = 同步状态存储.读取(owner: owner)
        let previousBases = store.基线
        let previousPending = store.待推送
        store.基线.merge(同步合并.新基线(session, 失败: failed)) { _, new in new }
        // 以前隐藏的作品不在这次的数据里，保留它们原来的基线
        for key in store.隐藏.keys {
            for platform in session.平台.keys {
                if let value = previousBases[platform]?.快照[key] { store.基线[platform]?.快照[key] = value }
            }
        }
        for (key, platforms) in session.新隐藏 where !edited.contains(key) {
            store.隐藏[key, default: []].formUnion(platforms)
            if let entry = session.本地[key] ?? 同步合并.隐藏条目(key: key, session: session) {
                store.隐藏条目[key] = entry
            }
        }
        // 平台上的修改已经推送：成功的从待推送中移除，失败或没找到的留到下次
        var pending = session.待推送
        for key in Set(pending.keys) {
            for platform in session.平台.keys {
                let failedHere = failed.contains("\(platform.rawValue)|\(key)")
                    || session.未匹配[platform]?.contains(key) == true
                if !failedHere { pending[key]?.remove(platform) }
            }
            if pending[key]?.isEmpty == true { pending[key] = nil }
        }
        for operation in session.推送 where failed.contains(operation.id) {
            pending[operation.键, default: []].insert(operation.平台)
        }
        store.待推送 = pending
        // 这次同步决定删除的作品（覆盖、确认删除）记下来：不能删除的平台上还留着它，以后不能再恢复回来
        for (key, result) in session.结果 where result == .删除 && !edited.contains(key) {
            store.本地已删除.insert(key)
        }
        // 同步期间在 App 里修改过的作品：基线和待推送保持那次修改留下的（推送成功的基线已经是新值，没推送成功的留在待推送里）
        for key in edited {
            // 这次才有基线的账户（第一次同步、换了账户）没有那次修改留下的基线，用这次读到的
            for (platform, platformLibrary) in session.平台 where previousBases[platform]?.账户ID == platformLibrary.账户ID {
                store.基线[platform]?.快照[key] = previousBases[platform]?.快照[key]
            }
            store.待推送[key] = previousPending[key]
        }

        for (operation, malID, newKey) in malAdded {
            for (platform, platformLibrary) in session.平台 {
                if let record = platformLibrary.记录[operation.键] {
                    store.已知MALID["\(platform.rawValue):\(record.平台ID)"] = malID
                }
                if let baseValue = store.基线[platform]?.快照.removeValue(forKey: operation.键) {
                    store.基线[platform]?.快照[newKey] = baseValue
                }
            }
        }
        // 找不到的作品记下来，可以在同步任务里手动匹配；新出现的匿名提交到后台
        var newlyUnmatched: [(未匹配作品, 资料库平台)] = []
        for platform in session.平台.keys {
            let works = (session.未匹配[platform] ?? []).compactMap { key -> 未匹配作品? in
                guard let operation = session.推送.first(where: { $0.平台 == platform && $0.键 == key }) else { return nil }
                return PaperVN.未匹配作品(
                    键: key,
                    类型: operation.类型,
                    标题: operation.标题,
                    全部标题: (operation.全部标题 + [operation.日文标题].compactMap { $0 }).reduce(into: [String]()) { titles, title in
                        if title != operation.标题 && !titles.contains(title) { titles.append(title) }
                    },
                    年份: operation.年份,
                    已知ID: Self.已知ID(operation, session: session)
                )
            }
            store.未匹配作品[platform] = works.isEmpty ? nil : works
            for work in works where !store.已提交未匹配.contains("\(platform.rawValue)|\(work.键)") {
                newlyUnmatched.append((work, platform))
            }
        }
        本地资料库.shared.替换动画漫画(Array(library.values), owner: owner, 原因: 资料库更改原因(导入方式: session.导入方式))
        store.保存(owner: owner)
        if !newlyUnmatched.isEmpty {
            Task {
                let items = newlyUnmatched.map { 作品匹配校准.提交项($0.0, 平台: $0.1) }
                guard await 作品匹配校准.shared.提交(items), 本地资料库.shared.所有者 == owner else { return }
                var store = 同步状态存储.读取(owner: owner)
                store.已提交未匹配.formUnion(newlyUnmatched.map { "\($0.1.rawValue)|\($0.0.键)" })
                store.保存(owner: owner)
            }
        }

        未匹配作品 = store.未匹配作品
        隐藏数 = store.隐藏条目.count
        for platform in session.平台.keys {
            if let message = errors[platform] {
                任务[platform]?.状态 = .失败(message)
            } else {
                任务[platform]?.状态 = .完成(.now)
                Self.记录同步完成(platform)
            }
        }
    }

    private func 写入(_ operation: 推送操作) async throws {
        guard let platformID = operation.平台ID else { return }
        let 日期修正 = (原有: operation.平台原有日期, 期望: operation.资料库日期)
        do {
            try await 写入(operation.平台, platformID: platformID, type: operation.类型, target: operation.目标, 自动日期修正: 日期修正)
        } catch let 平台账户错误.rateLimited(_, retryAfter) {
            // AniList 每分钟限制请求次数，等一会儿再试一次
            try await Task.sleep(for: .seconds(min(retryAfter, 90)))
            try await 写入(operation.平台, platformID: platformID, type: operation.类型, target: operation.目标, 自动日期修正: 日期修正)
        }
    }

    /// 开始、完成日期（“2024-05-31”）。只在 App 里编辑日期时推送，同步合并不比较日期。
    struct 推送日期: Equatable {
        var 开始: String?
        var 完成: String?
    }

    /// `清除空值`：在编辑页存储时为真，没有评分表示清除评分；同步时为假，没有的评分保持平台上原样。
    /// 进度为空时任何情况下都不写入，不会把平台上的进度改成 0。
    private func 写入(
        _ platform: 资料库平台,
        platformID: String,
        type: 作品类型,
        target: 同步快照?,
        日期: 推送日期? = nil,
        清除空值: Bool = false,
        自动日期修正: (原有: 同步日期, 期望: 同步日期)? = nil
    ) async throws {
        switch platform {
        case .myAnimeList:
            // 账户不在或 ID 不对时必须报错：静默返回会被当成写入成功，并记进基线
            guard let account = myAnimeList, account.isLoggedIn else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            guard let id = Int(platformID) else { throw 平台账户错误.invalidResponse(platform.localizedTitle) }
            let kind: MyAnimeList列表项.种类 = type == .anime ? .anime : .manga
            if let target {
                try await account.updateListStatus(
                    kind: kind, id: id, status: target.状态,
                    score: target.评分 ?? (清除空值 ? 0 : nil),
                    progress: target.进度,
                    volumes: target.卷数,
                    dates: 日期.map { ($0.开始, $0.完成) }
                )
            } else {
                try await account.deleteListItem(kind: kind, id: id)
            }
        case .aniList:
            guard let account = aniList, account.isLoggedIn else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            guard let id = Int(platformID) else { throw 平台账户错误.invalidResponse(platform.localizedTitle) }
            if let target {
                try await account.保存(
                    mediaID: id, 快照: target, 日期: 日期.map { ($0.开始, $0.完成) }, 清除空值: 清除空值, 自动日期修正: 自动日期修正
                )
            } else {
                try await account.删除(mediaID: id)
            }
        case .annict:
            guard let account = annict, account.isLoggedIn else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            try await account.设置状态(workID: platformID, 状态: target?.状态)
        case .tmdb:
            guard let account = tmdb, account.isLoggedIn else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            try await account.写入(平台ID: platformID, 快照: target)
        case .bangumi:
            // Bangumi 没有删除收藏的接口，删除不会推送
            guard let target else { return }
            guard let account = bangumi, account.isLoggedIn else { throw 平台账户错误.notLoggedIn(platform.localizedTitle) }
            guard let id = Int(platformID) else { throw 平台账户错误.invalidResponse(platform.localizedTitle) }
            try await account.保存收藏(subjectID: id, 类型: type, 快照: target, 清除空值: 清除空值)
        default:
            return
        }
    }

    /// 几部作品共用的 MAL 条目：把各部的值合成一个写入。都不在资料库里时从 MAL 删除；
    /// `原值` 是 MAL 上现在的值，合成的值和它一样时不写，免得改掉 MAL 上的更改时间。
    private func 写入MAL拆分条目(
        _ malID: Int,
        类型 type: 作品类型,
        原值 current: 同步快照?,
        值 value: (作品映射.拆分部分) -> 同步快照?
    ) async throws {
        guard let (_, combined) = MAL拆分条目.写回值(malID, 类型: type, 值: value) else { return }
        guard let account = myAnimeList, account.isLoggedIn else { throw 平台账户错误.notLoggedIn(资料库平台.myAnimeList.localizedTitle) }
        let kind: MyAnimeList列表项.种类 = type == .anime ? .anime : .manga
        guard let combined else {
            try await account.deleteListItem(kind: kind, id: malID)
            return
        }
        if let current, MAL拆分条目.相符(combined, current) { return }
        // 评分为 nil 时（各部分数不同）不改 MAL 上的评分
        try await account.updateListStatus(kind: kind, id: malID, status: combined.状态, score: combined.评分, progress: combined.进度)
    }

    // MARK: 在 App 里修改

    /// 先改本地资料库，再推送到各平台。推送失败的平台记进待推送，下次同步时再推送，本地的修改不会丢。
    /// 改状态时与编辑页一样按“填充日期”设置自动填写开始、结束日期。
    func 修改(_ entry: 本地资料库条目, 状态 newStatus: 资料库状态? = nil, 进度 newProgress: Int? = nil) async throws {
        var updated = entry
        var datesChanged = false
        if let newStatus, newStatus != entry.状态 {
            updated.状态 = newStatus
            let defaults = UserDefaults.standard
            let today = Self.日期格式.string(from: Date())
            if defaults.object(forKey: App设置键.autoFillStartDate) as? Bool ?? true,
               newStatus == .inProgress || newStatus == .completed,
               updated.开始日期 == nil {
                updated.开始日期 = today
                datesChanged = true
            }
            if defaults.object(forKey: App设置键.autoFillFinishDate) as? Bool ?? true,
               newStatus == .completed,
               updated.完成日期 == nil {
                updated.完成日期 = today
                datesChanged = true
            }
        }
        if let newProgress { updated.进度 = max(0, newProgress) }
        本地资料库.shared.更新(updated)
        try await 推送单项(
            updated,
            目标: 同步合并.快照(updated),
            日期: datesChanged ? 推送日期(开始: updated.开始日期, 完成: updated.完成日期) : nil
        )
    }

    private static let 日期格式: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// 编辑页存储：本地先存，再推送状态、评分、进度；日期改过时一起推送到支持日期的平台（MAL、AniList）。
    func 存储(_ entry: 本地资料库条目, 推送日期 pushDates: Bool) async throws {
        本地资料库.shared.更新(entry)
        try await 推送单项(
            entry,
            目标: 同步合并.快照(entry),
            日期: pushDates ? 推送日期(开始: entry.开始日期, 完成: entry.完成日期) : nil,
            清除空值: true
        )
    }

    /// 加入资料库（例如在详情页加入计划）。
    func 添加(_ entry: 本地资料库条目) async throws {
        本地资料库.shared.添加(entry)
        try await 推送单项(entry, 目标: 同步合并.快照(entry))
    }

    /// 从资料库和所有已登录的平台删除。
    func 删除(_ entry: 本地资料库条目) async throws {
        本地资料库.shared.删除(id: entry.id)
        try await 推送单项(entry, 目标: nil)
    }

    /// `清除空值` 只在编辑页存储时为真：那里每一项都是用户明确设置的。
    /// 快捷修改状态、进度时为假，资料库里没有的评分、进度不会把平台上的值清空。
    private func 推送单项(
        _ entry: 本地资料库条目,
        目标 target: 同步快照?,
        日期: 推送日期? = nil,
        清除空值: Bool = false
    ) async throws {
        guard Self.已启用, let owner = 本地资料库.shared.所有者 else { return }
        if entry.类型 != .visualNovel { 同步期间修改.insert(entry.id) }
        // 只导入的平台（Bangumi）不写入
        let platforms = 已登录平台.filter { $0.可导出 && $0.同步能力.支持的类型.contains(entry.类型) }

        // 已看完而不知道集数时按总集数写，不留空
        var target = target
        if target?.状态 == .completed, target?.进度 == nil, let total = entry.总数 { target?.进度 = total }
        if target?.状态 == .completed, target?.卷数 == nil, let total = entry.总卷数 { target?.卷数 = total }

        更改同步状态(owner: owner) { store in
            store.待推送[entry.id, default: []].formUnion(platforms)
            // 记住在 PaperVN 中删除的作品：Bangumi 上还留着它，同步时不能再恢复回来。只登录了 Bangumi 时也要记
            if target == nil {
                store.本地已删除.insert(entry.id)
            } else {
                store.本地已删除.remove(entry.id)
            }
        }
        guard !platforms.isEmpty else { return }

        var firstError: Error?
        // 没有改日期时，平台上的日期按和资料库一致看待：AniList 自动填上的日期改回资料库里的
        let 本地日期 = 同步日期(开始: entry.开始日期, 完成: entry.完成日期)
        for platform in platforms {
            // 和别的作品共用 MAL 条目时，几部作品合成一个条目写入（其他几部用资料库里现在的值）
            if platform == .myAnimeList, let splitID = MAL拆分条目.拆分ID(entry.id, 类型: entry.类型),
               let malID = 作品映射.MAL拆分条目(splitID) {
                if target == nil && !platform.同步能力.支持删除 { continue }
                let library = 本地资料库.shared.动画漫画条目
                do {
                    try await 写入MAL拆分条目(malID, 类型: entry.类型, 原值: nil) { part in
                        part.键 == entry.id ? target : library[part.键].map(同步合并.快照)
                    }
                    更改同步状态(owner: owner) { store in
                        store.待推送[entry.id]?.remove(platform)
                        if store.基线[platform] != nil {
                            let existing = store.基线[platform]?.快照[entry.id]
                            store.基线[platform]?.快照[entry.id] = target.map {
                                同步合并.平台保存的值($0, 现有: existing, platform: platform, type: entry.类型)
                            }
                        }
                    }
                } catch {
                    firstError = firstError ?? error
                }
                continue
            }
            let platformID = entry.平台ID[platform]
                ?? (platform == .myAnimeList ? entry.malID.map(String.init) : nil)
                ?? 作品映射.平台ID(entry.id, 平台: platform, 类型: entry.类型)
            // 平台不支持删除（Bangumi）：不推送，需要用户在平台上手动删除
            if target == nil && !platform.同步能力.支持删除 {
                更改同步状态(owner: owner) { $0.待推送[entry.id]?.remove(platform) }
                continue
            }
            // 还不知道作品在该平台上的 ID：留在待推送里，完整同步时查找后再推送
            guard let platformID else { continue }
            do {
                try await 写入(
                    platform, platformID: platformID, type: entry.类型, target: target, 日期: 日期, 清除空值: 清除空值,
                    自动日期修正: 日期 == nil ? (原有: 本地日期, 期望: 本地日期) : nil
                )
                更改同步状态(owner: owner) { store in
                    store.待推送[entry.id]?.remove(platform)
                    if store.基线[platform] != nil {
                        let existing = store.基线[platform]?.快照[entry.id]
                        // TMDB 记录不了的值写入后作品会从 TMDB 上消失，基线里也去掉，免得下次被当成在 TMDB 上删除
                        store.基线[platform]?.快照[entry.id] = target.flatMap { value in
                            platform.同步能力.可记录(value)
                                ? 同步合并.平台保存的值(value, 现有: existing, platform: platform, type: entry.类型)
                                : nil
                        }
                    }
                }
            } catch {
                firstError = firstError ?? error
            }
        }
        更改同步状态(owner: owner) { store in
            if store.待推送[entry.id]?.isEmpty == true { store.待推送[entry.id] = nil }
        }
        if let firstError { throw firstError }
    }

    /// 每次都重新读取再保存：推送单项要等网络，期间同步可能已经保存了新的基线，拿着之前读到的状态保存会把它覆盖掉。
    private func 更改同步状态(owner: String, _ change: (inout 同步状态存储) -> Void) {
        var store = 同步状态存储.读取(owner: owner)
        change(&store)
        store.保存(owner: owner)
    }

    /// 退出登录时清空任务与当前资料库。
    func 重置() {
        vndb导入标识 = nil
        vndb导入?.cancel()
        vndb导入 = nil
        动画同步?.cancel()
        动画同步 = nil
        待处理 = nil
        上一步 = []
        显示待处理 = false
        上次凭据 = nil
        任务 = [:]
        未匹配作品 = [:]
        读取失败 = [:]
        隐藏数 = 0
        VNDB标签 = []
        最近同步时间 = [:]
        UserDefaults.standard.removeObject(forKey: Self.最近同步时间键)
        // 资料库是否保留由 资料库身份 决定：还登录着 Paper Account 或其他平台时资料库照常可用
    }

    private static func 错误说明(_ error: Error) -> String {
        if error as? VNDB服务错误 == .token无效
            || (error as? URLError)?.code == .userAuthenticationRequired {
            return String(localized: "资料库请求未通过登录验证，请稍后再试。")
        }
        return error.localizedDescription
    }
}

/// 各平台的基线与待推送的修改，按资料库所有者保存在应用支持目录中。
struct 同步状态存储: Codable {
    var 基线: [资料库平台: 平台基线] = [:]
    var 待推送: [String: Set<资料库平台>] = [:]
    /// 分别保留时隐藏的作品与它们所在的平台。
    var 隐藏: [String: Set<资料库平台>] = [:]
    /// 隐藏的作品在隐藏时的记录，重新显示时加回资料库。
    var 隐藏条目: [String: 本地资料库条目] = [:]
    /// 在 PaperVN 中删除的作品。
    var 本地已删除: Set<String> = []
    /// 在 MAL 上按标题搜到的对应关系：“平台:平台上的作品 ID” → MAL ID。
    var 已知MALID: [String: Int] = [:]
    var 已清理误恢复的作品 = false
    /// 各平台上找不到、没有同步过去的作品。
    var 未匹配作品: [资料库平台: [未匹配作品]] = [:]
    /// 已经提交到后台的未匹配作品（“平台|编号”），不重复提交。
    var 已提交未匹配: Set<String> = []
    /// 用户手动匹配的作品，优先于作品映射（映射有了对应以后由 `跟随校准` 去掉）。
    var 手动匹配: [作品对应组] = []
    /// 没登录VNDB时在 PaperVN 中更改的视觉小说，登录VNDB后先写入VNDB再导入。
    var 待推送VNDB: Set<String> = []
    /// 认出来的音乐（MV）、广告等不能导入的条目，见 `同步合并.去掉不可导入的条目`。
    var 不可导入: Set<String> = []
    /// 已经提示过资料库中有不能导入的条目。
    var 已提示不可导入 = false
    /// 已经加入拆出的特别篇的“平台|账户”，见 `同步合并.加入拆出的特别篇`。
    var 已加入拆出的特别篇: Set<String> = []

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        基线 = try container.decodeIfPresent([资料库平台: 平台基线].self, forKey: .基线) ?? [:]
        待推送 = try container.decodeIfPresent([String: Set<资料库平台>].self, forKey: .待推送) ?? [:]
        隐藏 = try container.decodeIfPresent([String: Set<资料库平台>].self, forKey: .隐藏) ?? [:]
        隐藏条目 = try container.decodeIfPresent([String: 本地资料库条目].self, forKey: .隐藏条目) ?? [:]
        本地已删除 = try container.decodeIfPresent(Set<String>.self, forKey: .本地已删除) ?? []
        已知MALID = try container.decodeIfPresent([String: Int].self, forKey: .已知MALID) ?? [:]
        已清理误恢复的作品 = try container.decodeIfPresent(Bool.self, forKey: .已清理误恢复的作品) ?? false
        未匹配作品 = try container.decodeIfPresent([资料库平台: [PaperVN.未匹配作品]].self, forKey: .未匹配作品) ?? [:]
        已提交未匹配 = try container.decodeIfPresent(Set<String>.self, forKey: .已提交未匹配) ?? []
        手动匹配 = try container.decodeIfPresent([作品对应组].self, forKey: .手动匹配) ?? []
        待推送VNDB = try container.decodeIfPresent(Set<String>.self, forKey: .待推送VNDB) ?? []
        不可导入 = try container.decodeIfPresent(Set<String>.self, forKey: .不可导入) ?? []
        已加入拆出的特别篇 = try container.decodeIfPresent(Set<String>.self, forKey: .已加入拆出的特别篇) ?? []
        已提示不可导入 = try container.decodeIfPresent(Bool.self, forKey: .已提示不可导入) ?? false
    }

    static func 读取(owner: String) -> 同步状态存储 {
        guard let value = try? 本地数据加密.读取(同步状态存储.self, 从: 文件地址(owner: owner)) else {
            return 同步状态存储()
        }
        return value
    }

    func 保存(owner: String) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        let url = Self.文件地址(owner: owner)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? 本地数据加密.写入(data, 到: url)
    }

    nonisolated static func 文件地址(owner: String) -> URL {
        let safeOwner = owner.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? owner
        return URL.applicationSupportDirectory
            .appending(path: "PaperVN Sync", directoryHint: .isDirectory)
            .appending(path: "\(safeOwner).json")
    }
}


#if DEBUG
extension PaperVNSync中心 {
    /// 预览用：直接设定同步状态，不读取平台、不写入磁盘。每个预览都完整设定一次，互不影响。
    func 预览设置(
        待处理 session: 同步会话? = nil,
        任务 tasks: [资料库平台: 任务状态] = [:],
        最近同步时间 times: [资料库平台: Date] = [:],
        上一步 previous: [同步会话] = [],
        未匹配作品 unmatched: [资料库平台: [未匹配作品]] = [:],
        读取失败 failures: [资料库平台: String] = [:],
        隐藏数 hidden: Int = 0
    ) {
        待处理 = session
        显示待处理 = false
        任务 = Dictionary(uniqueKeysWithValues: tasks.map { platform, state in
            (platform, 同步任务(平台: platform, 标题: platform.localizedTitle, 状态: state))
        })
        最近同步时间 = times
        上一步 = previous
        未匹配作品 = unmatched
        读取失败 = failures
        隐藏数 = hidden
    }
}
#endif
