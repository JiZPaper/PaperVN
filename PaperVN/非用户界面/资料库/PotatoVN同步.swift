import Foundation

/// 把 PotatoVN 的游戏分成三类：可以添加到资料库的视觉小说、对应不到视觉小说的游戏（缺失的作品），其余不用处理。
/// 不依赖界面和网络，方便测试。
nonisolated enum PotatoVN作品整理 {
    struct 可添加: Equatable, Sendable {
        let vnID: String
        let 状态: 资料库状态
        /// 10–100
        let 评分: Int?
        let 游戏ID: Int
        let 标题: String?
    }

    struct 结果: Equatable, Sendable {
        var 可添加: [可添加] = []
        var 缺失: [未匹配作品] = []
    }

    /// PlayType：1 在玩、2 玩过、3 搁置、4 抛弃、5 想玩。0（没有设状态）时，有游玩记录算“游玩中”，没有算“计划游玩”。
    static func 状态(PlayType type: Int?, 有游玩记录: Bool) -> 资料库状态 {
        switch type {
        case 1: .inProgress
        case 2: .completed
        case 3: .onHold
        case 4: .dropped
        case 5: .planning
        default: 有游玩记录 ? .inProgress : .planning
        }
    }

    /// PotatoVN 的评分和 Bangumi 一样是 1–10，换成 10–100；0 是没有评分。
    static func 评分(_ rate: Int?) -> Int? {
        guard let rate, rate > 0 else { return nil }
        return rate <= 10 ? rate * 10 : min(rate, 100)
    }

    static func 标题(_ game: PotatoVN连接.本地缓存.游戏记录) -> String? {
        let titles = [game.中文名, game.名称].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        return titles.first { !$0.isEmpty }
    }

    static func 缺失作品(游戏ID id: Int, _ game: PotatoVN连接.本地缓存.游戏记录) -> 未匹配作品 {
        var ids: [资料库平台: String] = [.potatoVN: String(id)]
        if let bgm = game.bgmId?.trimmingCharacters(in: .whitespaces), !bgm.isEmpty { ids[.bangumi] = bgm }
        let titles = [game.名称, game.中文名].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return 未匹配作品(
            键: "potatovn:\(id)",
            类型: .visualNovel,
            标题: 标题(game) ?? "PotatoVN \(id)",
            全部标题: titles.reduce(into: []) { result, title in if !result.contains(title) { result.append(title) } },
            年份: nil,
            已知ID: ids
        )
    }

    /// `已有` 是资料库里的作品编号；`已删除` 是在 PaperVN 中删除过的；`不添加` 是用户选择过不添加的。三者都不再提示添加。
    static func 分类(
        _ games: [Int: PotatoVN连接.本地缓存.游戏记录],
        已有: Set<String>,
        已删除: Set<String>,
        不添加: Set<String>,
        反查 lookup: (归属: [Int: String], 条目: [Int: [String]])
    ) -> 结果 {
        var result = 结果()
        var seen: Set<String> = []
        // 按游戏编号排序：同一部作品在 PotatoVN 里有几个游戏时，结果固定
        for (id, game) in games.sorted(by: { $0.key < $1.key }) {
            guard let vnID = PotatoVN连接.VNDB编号(vndbId: game.vndbId, bgmId: game.bgmId, 反查: lookup) else {
                result.缺失.append(缺失作品(游戏ID: id, game))
                continue
            }
            let key = 本地资料库条目.视觉小说ID(vnID)
            guard !已有.contains(key), !已删除.contains(key), !不添加.contains(key), seen.insert(key).inserted else { continue }
            result.可添加.append(可添加(
                vnID: vnID,
                状态: 状态(PlayType: game.状态, 有游玩记录: game.playTime.contains { $0.minute > 0 }),
                评分: 评分(game.评分),
                游戏ID: id,
                标题: 标题(game)
            ))
        }
        result.缺失.sort { $0.标题.localizedStandardCompare($1.标题) == .orderedAscending }
        return result
    }
}

extension PaperVNSync中心 {
    private static let PotatoVN不添加键 = "potatoVNDeclinedWorks"

    private static var PotatoVN不添加: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: PotatoVN不添加键) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: PotatoVN不添加键) }
    }

    /// 读取 PotatoVN：每天的游玩时长传入 Paper账户的游玩路径，再找出资料库中没有的视觉小说（由用户选择是否添加）
    /// 和对应不到视觉小说的游戏（列在同步任务的“缺失的作品”里）。
    ///
    /// 只读取，不写入 PotatoVN，也不改动资料库中已有的作品。和资料库同步一起进行；PotatoVN连接页面的“立即同步”、
    /// 打开游玩路径时（距上次超过 10 分钟）也会执行。
    func 同步PotatoVN() async {
        await 资料库同步请求.执行 { await 执行同步PotatoVN() }
    }

    private func 执行同步PotatoVN() async {
        let connection = PotatoVN连接.shared
        guard connection.已连接 else {
            更新任务(.potatoVN, 状态: nil)
            PotatoVN缺失 = []
            PotatoVN可添加 = []
            return
        }
        更新任务(.potatoVN, 状态: .进行中(已完成: 0, 总数: nil))
        await connection.同步()
        if connection.登录已过期 || connection.错误 != nil {
            更新任务(.potatoVN, 状态: .失败(connection.错误 ?? PotatoVN错误.登录已过期.localizedDescription))
            return
        }
        await 整理PotatoVN作品(connection.已读取的游戏() ?? [:])
        Self.记录同步完成(.potatoVN)
        更新任务(.potatoVN, 状态: .完成(.now))
    }

    private func 整理PotatoVN作品(_ games: [Int: PotatoVN连接.本地缓存.游戏记录]) async {
        guard Self.已启用, let owner = 本地资料库.shared.所有者 else {
            PotatoVN缺失 = []
            PotatoVN可添加 = []
            return
        }
        await 本地资料库.shared.等待载入()
        guard 本地资料库.shared.可写入, 本地资料库.shared.所有者 == owner else { return }
        let sorted = PotatoVN作品整理.分类(
            games,
            已有: Set(本地资料库.shared.条目.map(\.id)),
            已删除: 同步状态存储.读取(owner: owner).本地已删除,
            不添加: Self.PotatoVN不添加,
            反查: 作品映射.视觉小说Bangumi反查()
        )
        var missing = sorted.缺失
        var works: [系列补全.作品] = []
        if !sorted.可添加.isEmpty {
            // 读不到VNDB时保留上次的结果，下次同步再试
            guard let details = try? await VNDB服务.shared.fetchUserListDetails(vnIDs: sorted.可添加.map(\.vnID)) else {
                PotatoVN缺失 = missing
                return
            }
            for candidate in sorted.可添加 {
                guard let detail = details[candidate.vnID] else {
                    // 编号在VNDB上查不到（写错了，或者作品已被删除）：也算缺失
                    if let game = games[candidate.游戏ID] {
                        missing.append(PotatoVN作品整理.缺失作品(游戏ID: candidate.游戏ID, game))
                    }
                    continue
                }
                works.append(Self.可添加的作品(candidate, detail: detail))
            }
        }
        guard 本地资料库.shared.所有者 == owner else { return }
        PotatoVN缺失 = missing
        PotatoVN可添加 = works
    }

    private static func 可添加的作品(
        _ candidate: PotatoVN作品整理.可添加,
        detail: 用户列表项目.用户列表详细信息
    ) -> 系列补全.作品 {
        let now = Int(Date.now.timeIntervalSince1970)
        var labels: [用户列表项目.用户列表标签] = []
        if let labelID = candidate.状态.用户列表筛选.labelID {
            labels.append(.init(id: labelID, label: ""))
        }
        // 7 是“已投票”
        if candidate.评分 != nil { labels.append(.init(id: 7, label: "")) }
        let item = 用户列表项目(
            id: candidate.vnID, added: now, lastmod: now,
            vote: candidate.评分,
            started: nil, finished: nil, notes: nil,
            labels: labels,
            releases: nil,
            vn: detail
        )
        var entry = 本地资料库条目(vndb: item)
        entry.多语言标题 = detail.titles
        entry.封面地址 = detail.image?.url ?? detail.image?.thumbnail
        entry.发行日期 = detail.released
        return 系列补全.作品(
            条目: entry,
            封面色情程度: detail.image?.sexual,
            封面暴力程度: detail.image?.violence,
            日期: detail.released
        )
    }

    /// 把选中的作品加入资料库（登录VNDB时下一次同步会写入VNDB）；这次列出、但没有选中的作品以后不再提示。
    func 添加PotatoVN作品(_ selected: [系列补全.作品]) {
        let listed = Set(PotatoVN可添加.map(\.id))
        let chosen = Set(selected.map(\.id))
        Self.PotatoVN不添加.formUnion(listed.subtracting(chosen))
        PotatoVN可添加 = []
        guard let owner = 本地资料库.shared.所有者, !selected.isEmpty else { return }
        本地资料库.shared.导入视觉小说(selected.map(\.条目), owner: owner)
    }

    /// 这次列出的作品都不添加，以后不再提示。
    func 不添加PotatoVN作品() {
        Self.PotatoVN不添加.formUnion(PotatoVN可添加.map(\.id))
        PotatoVN可添加 = []
    }
}
