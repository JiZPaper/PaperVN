import Foundation

/// 搜索页里的一部动画、漫画或轻小说。作品的划分和资料库一致（动画以 Annict 为准、漫画与轻小说以 MAL 为准），
/// 不同平台搜到的同一部作品合成一条。数据源是综合的：没有 MAL ID 的作品用 AniList 或 Bangumi 的 ID。
struct 作品搜索结果: Identifiable, Hashable, Sendable, Codable {
    /// 和智能搜索模型的条目编号一致：“a”“m”“n”加编号，例如“a10495”。编号是 MAL ID；
    /// 没有 MAL ID 时最高位标出来源：0x8000_0000 | AniList ID，0x4000_0000 | Bangumi ID。
    let id: String
    let 类型: 作品类型
    /// 没有 MAL ID 时为 0。
    let malID: Int
    var aniListID: Int? = nil
    var bangumiID: Int? = nil
    var 标题: String
    var 多语言标题: [用户多语言标题]
    var 封面: String?
    var 年份: Int?
    /// 平台标明的格式（TV、MOVIE、MANGA 等），只用来显示。
    var 格式: String?
    var 成人内容 = false

    var 详情目标: 作品详情目标 {
        作品详情目标(kind: 类型 == .anime ? .anime : .manga, malID: malID, 标题: 标题, 封面: 封面, aniListID: aniListID, bangumiID: bangumiID, 多语言标题: 多语言标题, 类型: 类型)
    }

    /// 资料库与作品映射里的编号，例如“mal-anime:10495”“aniList-manga:101444”。
    nonisolated var 作品键: String {
        let 分组 = 类型 == .anime ? "anime" : "manga"
        if malID > 0 { return "mal-\(分组):\(malID)" }
        if let aniListID { return "aniList-\(分组):\(aniListID)" }
        return "bangumi-\(分组):\(bangumiID ?? 0)"
    }

    /// 音乐（MV）、广告、宣传片不是作品，搜索结果中不显示（和 PaperVN Sync 不导入的条目一致）。
    /// 格式按 MAL（media_type 转成大写）与 AniList（format）的写法；Bangumi 等平台的分类不在此列。
    nonisolated static let 不可导入的格式: Set<String> = ["MUSIC", "CM", "PV"]

    /// 平台标明的格式能否导入资料库；没有标明或标明“未知”时为 nil。
    nonisolated static func 可导入(格式 format: String?) -> Bool? {
        guard let format = format?.uppercased(), !format.isEmpty, format != "UNKNOWN" else { return nil }
        return !不可导入的格式.contains(format)
    }

    nonisolated static let AniList标记: UInt32 = 0x8000_0000
    nonisolated static let Bangumi标记: UInt32 = 0x4000_0000

    nonisolated static func 编号(类型 type: 作品类型, malID: Int, aniListID: Int? = nil, bangumiID: Int? = nil) -> String {
        let 数字: UInt32
        if malID > 0 { 数字 = UInt32(malID) }
        else if let aniListID { 数字 = AniList标记 | UInt32(aniListID) }
        else { 数字 = Bangumi标记 | UInt32(bangumiID ?? 0) }
        switch type {
        case .anime: return "a\(数字)"
        case .lightNovel: return "n\(数字)"
        case .manga, .visualNovel: return "m\(数字)"
        }
    }

    /// 解开编号：（类型、MAL ID、AniList ID、Bangumi ID）。
    nonisolated static func 解析(_ id: String) -> (类型: 作品类型, malID: Int, aniListID: Int?, bangumiID: Int?)? {
        guard let 前缀 = id.first, let 数字 = UInt32(id.dropFirst()) else { return nil }
        let type: 作品类型
        switch 前缀 {
        case "a": type = .anime
        case "m": type = .manga
        case "n": type = .lightNovel
        default: return nil
        }
        if 数字 & AniList标记 != 0 { return (type, 0, Int(数字 & ~AniList标记), nil) }
        if 数字 & Bangumi标记 != 0 { return (type, 0, nil, Int(数字 & ~Bangumi标记)) }
        if 数字 & 0x2000_0000 != 0 { return nil }  // 只在 Annict 上的作品：没有可以打开的详情
        return (type, Int(数字), nil, nil)
    }
}

/// 动画、漫画与轻小说的搜索：
/// -智能搜索模型在设备上找到的作品，用 MAL ID 向 AniList 批量读取标题和封面；
/// - 同时在各平台（AniList、Bangumi，以及已登录的 MyAnimeList、Annict、TMDB）上按关键词搜索，
///   用预装的作品映射把各平台的条目归到同一部作品，多个平台都搜到的排在前面。
@MainActor
final class 作品聚合搜索 {
    static let shared = 作品聚合搜索()

    private struct 磁盘条目: Codable {
        let savedAt: Date
        let item: 作品搜索结果
    }

    private var 详情缓存: [String: 作品搜索结果] = [:]
    private var 已载入磁盘缓存 = false
    private var 磁盘缓存: [String: 磁盘条目] = [:]
    nonisolated private static let 等待秒数: Double = 4
    private static let 磁盘缓存有效期: TimeInterval = 30 * 86_400

    private static var 磁盘缓存地址: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "PaperVN", directoryHint: .isDirectory)
            .appending(path: "WorkSearchDetails.json")
    }

    private func 确保磁盘缓存已载入() {
        guard !已载入磁盘缓存 else { return }
        已载入磁盘缓存 = true
        guard let data = try? Data(contentsOf: Self.磁盘缓存地址),
              let decoded = try? JSONDecoder().decode([String: 磁盘条目].self, from: data) else { return }
        let now = Date()
        磁盘缓存 = decoded.filter { now.timeIntervalSince($0.value.savedAt) < Self.磁盘缓存有效期 }
        for (id, entry) in 磁盘缓存 {
            详情缓存[id] = entry.item
        }
    }

    private func 保存磁盘缓存(_ items: [作品搜索结果]) {
        guard !items.isEmpty else { return }
        let now = Date()
        for item in items {
            磁盘缓存[item.id] = 磁盘条目(savedAt: now, item: item)
        }
        // 控制磁盘缓存体积，保留最新 2000 条
        if 磁盘缓存.count > 2000 {
            let kept = 磁盘缓存.sorted { $0.value.savedAt > $1.value.savedAt }.prefix(2000)
            磁盘缓存 = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        let snapshot = 磁盘缓存
        let url = Self.磁盘缓存地址
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func 按当前封面设置(_ item: 作品搜索结果) -> 作品搜索结果 {
        var adjusted = item
        adjusted.封面 = 作品封面.按设置(
            item.封面,
            malID: item.malID > 0 ? item.malID : nil,
            bangumiID: item.bangumiID.map(String.init),
            类型: item.类型
        )
        return adjusted
    }

    /// 批量读取作品的标题和封面：
    /// 1. 优先读内存与 30 天磁盘缓存；
    /// 2. 未命中的优先读本地名称库（已含 AniList extraLarge 封面与多语言标题），大幅砍掉对 `graphql.anilist.co` 的请求；
    /// 3. 只有本地名称库未收录（或缺少封面）的作品才向 AniList / Bangumi 联网补齐。
    func 详情(_ 编号: [String]) async -> [String: 作品搜索结果] {
        确保磁盘缓存已载入()
        // 下面要在主线程上查作品映射，先确保它已在后台读好
        await 作品映射.预载()
        var 结果: [String: 作品搜索结果] = [:]
        var 未命中: [String] = []
        var 已去重: Set<String> = []
        for id in 编号 where 已去重.insert(id).inserted {
            if let cached = 详情缓存[id] {
                结果[id] = Self.按当前封面设置(cached)
            } else {
                未命中.append(id)
            }
        }
        // 先查本地名称库（零网络请求）
        if !未命中.isEmpty {
            let localData = await 智能搜索引擎.shared.详情(未命中)
            var 仍需联网: [String] = []
            for id in 未命中 {
                if let item = 智能搜索详情.作品(编号: id, localData[id]),
                   let cover = item.封面, !cover.isEmpty {
                    详情缓存[id] = item
                    结果[id] = Self.按当前封面设置(item)
                } else {
                    仍需联网.append(id)
                }
            }
            未命中 = 仍需联网
        }
        guard !未命中.isEmpty else { return 结果 }

        var 动画MAL: [Int] = [], 书籍MAL: [Int] = [], 动画AniList: [Int] = [], 书籍AniList: [Int] = []
        var Bangumi: [(String, 作品类型, Int)] = []
        for id in 未命中 {
            guard let parsed = 作品搜索结果.解析(id) else { continue }
            let 动画 = parsed.类型 == .anime
            if parsed.malID > 0 { 动画 ? 动画MAL.append(parsed.malID) : 书籍MAL.append(parsed.malID) }
            else if let ani = parsed.aniListID { 动画 ? 动画AniList.append(ani) : 书籍AniList.append(ani) }
            else if let bgm = parsed.bangumiID { Bangumi.append((id, parsed.类型, bgm)) }
        }
        var 新联网结果: [作品搜索结果] = []
        if !(动画MAL + 书籍MAL + 动画AniList + 书籍AniList).isEmpty {
            struct 响应: Decodable {
                struct 页: Decodable { let media: [AniList作品] }
                struct 数据: Decodable { let a: 页?; let b: 页?; let c: 页?; let d: 页? }
                let data: 数据
            }
            if let data = try? await 平台账户工具.graphQL(
                endpoint: AniListOAuth配置.endpoint,
                platform: "AniList",
                accessToken: nil,
                query: """
                query ($a: [Int], $b: [Int], $c: [Int], $d: [Int]) {
                  a: Page(perPage: 50) { media(idMal_in: $a, type: ANIME) { \(AniList作品.字段) } }
                  b: Page(perPage: 50) { media(idMal_in: $b, type: MANGA) { \(AniList作品.字段) } }
                  c: Page(perPage: 50) { media(id_in: $c, type: ANIME) { \(AniList作品.字段) } }
                  d: Page(perPage: 50) { media(id_in: $d, type: MANGA) { \(AniList作品.字段) } }
                }
                """,
                variables: ["a": Array(动画MAL.prefix(50)), "b": Array(书籍MAL.prefix(50)),
                            "c": Array(动画AniList.prefix(50)), "d": Array(书籍AniList.prefix(50))]
            ), let decoded = try? JSONDecoder().decode(响应.self, from: data) {
                let pages = [decoded.data.a, decoded.data.b, decoded.data.c, decoded.data.d]
                for media in pages.flatMap({ $0?.media ?? [] }) {
                    // 按 AniList ID 查到的作品用请求时的编号（AniList 后来补上了 MAL ID 也一样）
                    for item in media.结果(请求的编号: 未命中) {
                        详情缓存[item.id] = item
                        结果[item.id] = Self.按当前封面设置(item)
                        新联网结果.append(item)
                    }
                }
            }
        }
        // AniList 上没有的：用作品映射里的 Bangumi 条目
        for id in 未命中 where 结果[id] == nil {
            guard let parsed = 作品搜索结果.解析(id), parsed.bangumiID == nil else { continue }
            let 分组 = parsed.类型 == .anime ? "anime" : "manga"
            let key = parsed.malID > 0 ? "mal-\(分组):\(parsed.malID)" : "aniList-\(分组):\(parsed.aniListID ?? 0)"
            if let bgm = 作品映射.平台ID(key, 平台: .bangumi, 类型: parsed.类型).flatMap(Int.init) {
                Bangumi.append((id, parsed.类型, bgm))
            }
        }
        // Bangumi 不向未登录的请求返回成人条目，登录了 Bangumi 时带上令牌
        let token = Bangumi.isEmpty ? nil : try? await PaperVNSync中心.shared.bangumi?.validAccessToken()
        await withTaskGroup(of: (String, 作品搜索结果)?.self) { group in
            for (id, type, bgm) in Bangumi.prefix(20) {
                group.addTask { await Self.Bangumi条目(id: id, 类型: type, bangumiID: bgm, token: token) }
            }
            for await item in group {
                guard let (id, value) = item else { continue }
                详情缓存[id] = value
                结果[id] = Self.按当前封面设置(value)
                新联网结果.append(value)
            }
        }
        保存磁盘缓存(新联网结果)
        return 结果
    }

    /// 读取 Bangumi 条目的标题、封面和年份，作为搜索结果。编号保持请求时的写法。
    nonisolated private static func Bangumi条目(id: String, 类型 type: 作品类型, bangumiID: Int, token: String?) async -> (String, 作品搜索结果)? {
        struct 条目: Decodable {
            struct 图片: Decodable { let large: String?; let common: String? }
            let name: String
            let name_cn: String?
            let date: String?
            let platform: String?
            let nsfw: Bool?
            let images: 图片?
        }
        guard let parsed = 作品搜索结果.解析(id) else { return nil }
        var request = URLRequest(url: URL(string: "https://api.bgm.tv/v0/subjects/\(bangumiID)")!, timeoutInterval: 10)
        request.setValue("jizpaper/PaperVN (https://papervn.jizpaper.com)", forHTTPHeaderField: "User-Agent")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let subject = try? JSONDecoder().decode(条目.self, from: data) else { return nil }
        let chinese = subject.name_cn.flatMap { $0.isEmpty || $0 == subject.name ? nil : $0 }
        return (id, 作品搜索结果(
            id: id,
            类型: type,
            malID: parsed.malID,
            aniListID: parsed.aniListID,
            bangumiID: bangumiID,
            标题: subject.name,
            // Bangumi 的 name 没有标明语言；中文名由用户编辑，按非官方标题处理
            多语言标题: 作品多语言标题.生成(原名: subject.name, 罗马字: nil, 中文: chinese),
            封面: subject.images?.large ?? subject.images?.common,
            年份: subject.date.flatMap { Int($0.prefix(4)) },
            格式: subject.platform,
            成人内容: subject.nsfw ?? false
        ))
    }

    /// 搜索页没有搜索词时的列表：AniList 上的动画、漫画或轻小说（不含成人作品），默认按热度排列。
    /// 作品的划分和资料库一致：并入别的作品的条目（例如并入正篇的特别篇）不单独列出。
    func 热门(
        类型 type: 作品类型,
        页码 page: Int,
        每页 perPage: Int = 平台列表分页.每页,
        排序 sort: 作品浏览排序选择 = 作品浏览排序选择(),
        筛选 filter: 作品浏览筛选 = 作品浏览筛选(),
        有开始日期 hasStartDate: Bool? = nil
    ) async throws -> (结果: [作品搜索结果], 还有更多: Bool) {
        struct 响应: Decodable {
            struct 页信息: Decodable { let hasNextPage: Bool? }
            struct 页: Decodable { let pageInfo: 页信息?; let media: [AniList作品] }
            struct 数据: Decodable { let Page: 页 }
            let data: 数据
        }
        // 按开始日期排序时分两段：先有日期的，再是没定日期的（AniList 会把没有日期的排在最前面）
        let 日期条件 = switch hasStartDate {
        case true?: ", startDate_greater: 1"
        case false?: ", startDate_lesser: 1"
        case nil: ""
        }
        let 筛选条件 = filter.适用于(type).aniList参数(类型: type) + 日期条件
        // 同分时按 ID 排，翻页时顺序稳定
        let 排序条件 = "[\(sort.sort.aniList(降序: sort.isDescending)), ID]"
        let data = try await 平台账户工具.graphQL(
            endpoint: AniListOAuth配置.endpoint,
            platform: "AniList",
            accessToken: nil,
            query: """
            query ($page: Int, $perPage: Int) {
              Page(page: $page, perPage: $perPage) {
                pageInfo { hasNextPage }
                media(type: \(type == .anime ? "ANIME" : "MANGA"), sort: \(排序条件), isAdult: false\(筛选条件)) { \(AniList作品.字段) }
              }
            }
            """,
            variables: ["page": page, "perPage": min(50, perPage)]
        )
        let decoded = try JSONDecoder().decode(响应.self, from: data)
        let items = decoded.data.Page.media.compactMap { media -> 作品搜索结果? in
            let id = 作品搜索结果.编号(类型: type, malID: media.idMal ?? 0, aniListID: media.id)
            guard let item = media.结果(请求的编号: [id]).first else { return nil }
            if let mal = media.idMal, 作品映射.查找(.myAnimeList, 平台ID: String(mal), 类型: type)?.附属 == true {
                return nil
            }
            // 筛选条件里已经排除了音乐，这里再保险一次
            if 作品搜索结果.可导入(格式: media.format) == false { return nil }
            return item
        }
        for item in items { 详情缓存[item.id] = item }
        return (items, decoded.data.Page.pageInfo?.hasNextPage ?? !items.isEmpty)
    }

    /// 在各平台上按关键词搜索，按相关程度排好。没登录的平台、请求失败的平台跳过。
    func 在线搜索(_ 关键词: String) async -> [作品搜索结果] {
        let text = 关键词.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let sync = PaperVNSync中心.shared
        // 各平台的搜索请求：平台、搜索时用的类型（轻小说在各平台上都和漫画一起搜）
        let 请求: [(资料库平台, 作品类型)] = [
            (.aniList, .anime), (.aniList, .manga),
            (.bangumi, .anime), (.bangumi, .manga),
            (.myAnimeList, .anime), (.myAnimeList, .manga),
            (.annict, .anime), (.tmdb, .anime),
        ]
        // 搜索页等所有结果回来才显示，慢的平台最多等 4 秒，超时的不算
        let 各平台结果 = await withTaskGroup(of: (Int, [匹配候选])?.self) { group in
            for index in 请求.indices {
                let platform = 请求[index].0
                let type = 请求[index].1
                group.addTask {
                    let candidates = await Self.搜索(sync, platform, type, text)
                    return (index, candidates)
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(Self.等待秒数))
                return nil
            }
            var all: [Int: [匹配候选]] = [:]
            for await result in group {
                guard let result else { break }
                all[result.0] = result.1
                if all.count == 请求.count { break }
            }
            group.cancelAll()
            return all
        }

        var 得分: [String: Double] = [:]
        var 合并: [String: 作品搜索结果] = [:]
        var 标题来源: [String: [[用户多语言标题]]] = [:]
        // 和 PaperVN Sync 一样：MAL 或 AniList 标明是音乐等条目、又没有平台标明是作品的，不列出
        var 不可导入: Set<String> = [], 可导入: Set<String> = []
        for index in 请求.indices {
            let (platform, type) = 请求[index]
            for (rank, candidate) in (各平台结果[index] ?? []).enumerated() {
                guard let item = Self.结果(candidate, 平台: platform, 搜索类型: type) else { continue }
                if platform == .myAnimeList || platform == .aniList {
                    switch 作品搜索结果.可导入(格式: candidate.种类?.replacingOccurrences(of: " ", with: "_")) {
                    case false?: 不可导入.insert(item.id)
                    case true?: 可导入.insert(item.id)
                    case nil: break
                    }
                }
                // 多个平台都搜到、排得靠前的作品更可能是要找的
                得分[item.id, default: 0] += 1 / Double(rank + 2)
                标题来源[item.id, default: []].append(item.多语言标题)
                if var existing = 合并[item.id] {
                    // MAL 的封面只在别的平台都没有时用
                    existing.封面 = 作品封面.选择([existing.封面, item.封面]) ?? existing.封面
                    existing.年份 = existing.年份 ?? item.年份
                    existing.格式 = existing.格式 ?? item.格式
                    合并[item.id] = existing
                } else {
                    合并[item.id] = item
                }
            }
        }
        for (id, lists) in 标题来源 {
            合并[id]?.多语言标题 = 作品多语言标题.合并(lists)
        }
        for id in 不可导入.subtracting(可导入) { 合并[id] = nil }
        return 合并.values.sorted {
            let a = 得分[$0.id] ?? 0, b = 得分[$1.id] ?? 0
            return a != b ? a > b : $0.id < $1.id
        }
    }

    private static func 搜索(_ sync: PaperVNSync中心, _ platform: 资料库平台, _ type: 作品类型, _ text: String) async -> [匹配候选] {
        do {
            return try await sync.搜索候选(platform, 类型: type, 关键词: text)
        } catch {
            return []
        }
    }

    /// 平台的搜索结果归到作品。动画以 Annict 划分：并入正篇的特别篇归到正篇。
    private static func 结果(_ candidate: 匹配候选, 平台 platform: 资料库平台, 搜索类型 searchType: 作品类型) -> 作品搜索结果? {
        let 种类 = (candidate.种类 ?? "").uppercased()
        let type: 作品类型 = searchType == .anime ? .anime : (种类.contains("NOVEL") || 种类.contains("小说") ? .lightNovel : .manga)
        // Annict 的搜索结果编号就是 GraphQL 节点 ID，和映射里的一样
        let key = 作品映射.查找(platform, 平台ID: candidate.id, 类型: type)?.键
            ?? (platform == .myAnimeList ? "mal-\(type == .anime ? "anime" : "manga"):\(candidate.id)" : nil)
        // 映射里没有的条目：平台自己的 ID（AniList、Bangumi）也能打开详情
        let resolved = key ?? {
            let 分组 = type == .anime ? "anime" : "manga"
            switch platform {
            case .aniList: return "aniList-\(分组):\(candidate.id)"
            case .bangumi: return "bangumi-\(分组):\(candidate.id)"
            default: return nil
            }
        }()
        guard let resolved, let colon = resolved.firstIndex(of: ":"),
              let number = Int(resolved[resolved.index(after: colon)...]) else { return nil }
        let prefix = resolved[..<colon]
        let malID = prefix.hasPrefix("mal-") ? number : 0
        var aniListID = prefix.hasPrefix("aniList-") ? number : nil
        let bangumiID = prefix.hasPrefix("bangumi-") ? number : nil
        if malID == 0, aniListID == nil, bangumiID == nil { return nil }
        if platform == .aniList, malID == 0 { aniListID = Int(candidate.id) }
        var mainLanguage = candidate.标题语言 ?? "und"
        if mainLanguage == "ja", malID > 0, let language = 作品映射.原名语言(type, malID: malID) { mainLanguage = language }
        var titles = [用户多语言标题(lang: mainLanguage, title: candidate.标题, latin: nil, official: true, main: true)]
        if let other = candidate.其他标题 {
            titles.append(用户多语言标题(lang: candidate.其他标题语言 ?? "und", title: other, latin: nil, official: candidate.其他标题为官方, main: false))
        }
        return 作品搜索结果(
            id: 作品搜索结果.编号(类型: type, malID: malID, aniListID: aniListID, bangumiID: bangumiID),
            类型: type,
            malID: malID,
            aniListID: aniListID,
            bangumiID: bangumiID,
            标题: candidate.标题,
            多语言标题: titles,
            封面: candidate.封面?.absoluteString,
            年份: candidate.年份,
            格式: candidate.种类
        )
    }
}

/// AniList 按 MAL ID 批量读取时的一部作品。
struct AniList作品: Decodable {
    static let 字段 = "id idMal type format isAdult countryOfOrigin startDate { year } title { native romaji english } coverImage { extraLarge large medium }"

    struct 标题: Decodable { let native: String?; let romaji: String?; let english: String? }
    struct 日期: Decodable { let year: Int? }
    struct 封面: Decodable { let extraLarge: String?; let large: String?; let medium: String? }
    let id: Int
    let idMal: Int?
    let type: String?
    let format: String?
    let isAdult: Bool?
    let countryOfOrigin: String?
    let startDate: 日期?
    let title: 标题
    let coverImage: 封面?

    /// 按请求时用的编号返回（同一部作品可能以 MAL ID 或 AniList ID 请求）。
    func 结果(请求的编号 ids: [String]) -> [作品搜索结果] {
        let kind: 作品类型 = type == "ANIME" ? .anime : (format == "NOVEL" ? .lightNovel : .manga)
        // 漫画和轻小说在 AniList 上是同一种类型，编号前缀按请求时的
        let 候选 = [kind, .manga, .lightNovel].flatMap { type in
            [idMal.map { 作品搜索结果.编号(类型: type, malID: $0) },
             作品搜索结果.编号(类型: type, malID: 0, aniListID: id)].compactMap { $0 }
        }
        return 候选.filter(ids.contains).compactMap { requested in
            guard let parsed = 作品搜索结果.解析(requested) else { return nil }
            return 结果(编号: requested, 类型: parsed.类型 == .anime ? .anime : kind)
        }
    }

    func 结果(编号 requested: String, 类型 kind: 作品类型) -> 作品搜索结果 {
        let parsed = 作品搜索结果.解析(requested)
        let malID = parsed?.malID ?? 0
        return 作品搜索结果(
            id: requested,
            类型: kind,
            malID: malID > 0 ? malID : (idMal ?? 0),
            aniListID: id,
            标题: title.romaji ?? title.native ?? title.english ?? String(id),
            多语言标题: 作品多语言标题.生成(
                原名: title.native,
                原名语言: 作品多语言标题.语言(国家: countryOfOrigin),
                罗马字: title.romaji,
                英文: title.english
            ),
            // 列表也用完整大小的封面，和详情页是同一张图；“封面”设置选了 Bangumi番组计划时换成 Bangumi 的
            封面: 作品封面.按设置(coverImage?.extraLarge ?? coverImage?.large ?? coverImage?.medium, malID: idMal, 类型: kind),
            年份: startDate?.year,
            格式: format?.replacingOccurrences(of: "_", with: " "),
            成人内容: isAdult ?? false
        )
    }
}
