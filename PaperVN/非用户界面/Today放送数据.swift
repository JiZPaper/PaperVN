import Combine
import SwiftUI

/// AniList 放送表里一部动画的一次放送。
struct Today放送: Identifiable, Hashable, Codable {
    /// AniList 放送表条目的 ID。
    let id: Int
    var 作品: 作品搜索结果
    /// 作品映射里的编号（例如“mal-anime:5114”），用来和资料库对上。
    let 作品键: String
    let 话数: Int
    let 总话数: Int?
    let 放送时间: Date
    let 人气: Int
    let 出品国家: String?

    /// 播出表默认只列出有一定人气的作品（AniList 上有很多儿童向的短篇和网络动画）；资料库里的作品不受限制。
    var 默认显示: Bool {
        出品国家 == "JP" ? 人气 >= 200 : 人气 >= 2_000
    }
}

/// 这一周（周一到周日，本地时区）各部动画的放送。数据来自 AniList 的放送表，
/// 中文名来自 Bangumi 的每日放送（按作品映射对上 Bangumi 条目，对不上时按原名对）。
/// 不含成人作品与剧场版。
@MainActor
final class Today放送表模型: ObservableObject {
    static let shared = Today放送表模型()

    @Published private(set) var 放送: [Today放送] = []
    @Published private(set) var 正在载入 = false
    @Published private(set) var 已载入 = false
    @Published private(set) var 错误信息: String?

    private var 本周开始: Date?
    private var 载入时间: Date?
    private var 载入任务: Task<Void, Never>?

    private static let 有效期: TimeInterval = 3 * 60 * 60
    private static let 最多页数 = 10
    private static let 格式: Set<String> = ["TV", "TV_SHORT", "ONA"]

    static var 日历: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }

    static func 本周(_ now: Date = Date()) -> DateInterval {
        let calendar = 日历
        return calendar.dateInterval(of: .weekOfYear, for: now)
            ?? DateInterval(start: calendar.startOfDay(for: now), duration: 7 * 86_400)
    }

    /// 今天是本周的第几天（周一为 0）。
    static func 今天序号(_ now: Date = Date()) -> Int {
        let start = 本周(now).start
        return min(6, max(0, 日历.dateComponents([.day], from: start, to: 日历.startOfDay(for: now)).day ?? 0))
    }

    static func 日期(_ index: Int, 周开始 start: Date) -> Date {
        日历.date(byAdding: .day, value: index, to: start) ?? start
    }

    func 放送(第 index: Int) -> [Today放送] {
        guard let start = 本周开始 else { return [] }
        let day = Self.日期(index, 周开始: start)
        let next = Self.日期(index + 1, 周开始: start)
        return 放送
            .filter { $0.放送时间 >= day && $0.放送时间 < next }
            .sorted { $0.放送时间 < $1.放送时间 }
    }

    func 载入(强制刷新: Bool = false) async {
        let week = Self.本周()
        if !强制刷新, 本周开始 == week.start, let 载入时间,
           Date().timeIntervalSince(载入时间) < Self.有效期 {
            return
        }
        if let 载入任务 {
            await 载入任务.value
            return
        }
        let task = Task { await 执行载入(week) }
        载入任务 = task
        await task.value
        载入任务 = nil
    }

    private func 执行载入(_ week: DateInterval) async {
        if 本周开始 != week.start {
            // 换了一周：先清掉上一周的，再用这一周的缓存
            放送 = []
            if let cached = Self.读取缓存(), cached.周开始 == week.start {
                放送 = cached.放送
                本周开始 = week.start
                已载入 = true
                if Date().timeIntervalSince(cached.保存时间) < Self.有效期 {
                    载入时间 = cached.保存时间
                    return
                }
            }
        }

        正在载入 = true
        defer { 正在载入 = false }
        do {
            await 作品映射.预载()
            async let chinese = Self.Bangumi中文名()
            let items = try await Self.AniList放送(week)
            let names = await chinese
            let result = items.map { Self.补上中文名($0, names) }
            放送 = result
            本周开始 = week.start
            载入时间 = Date()
            错误信息 = nil
            Self.写入缓存(缓存(周开始: week.start, 保存时间: Date(), 放送: result))
        } catch {
            if 放送.isEmpty {
                错误信息 = error.localizedDescription
            }
        }
        已载入 = true
    }

    /// 任意一段时间的放送（已补上中文名），不经过这一周的缓存。小组件要写今天起的一周，会跨到下一周。
    static func 读取放送(_ interval: DateInterval) async throws -> [Today放送] {
        await 作品映射.预载()
        async let chinese = Bangumi中文名()
        let items = try await AniList放送(interval)
        let names = await chinese
        return items.map { 补上中文名($0, names) }
    }

    // MARK: AniList

    /// 放送表里的作品：作品本身的字段之外再带上人气和总话数。
    private struct 媒体: Decodable {
        let 作品: AniList作品
        let popularity: Int?
        let episodes: Int?

        private enum CodingKeys: String, CodingKey {
            case popularity, episodes
        }

        init(from decoder: Decoder) throws {
            作品 = try AniList作品(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            popularity = try container.decodeIfPresent(Int.self, forKey: .popularity)
            episodes = try container.decodeIfPresent(Int.self, forKey: .episodes)
        }
    }

    private static func AniList放送(_ week: DateInterval) async throws -> [Today放送] {
        struct 响应: Decodable {
            struct 页信息: Decodable { let hasNextPage: Bool? }
            struct 条目: Decodable { let id: Int; let episode: Int; let airingAt: Int; let media: 媒体? }
            struct 页: Decodable { let pageInfo: 页信息?; let airingSchedules: [条目] }
            struct 数据: Decodable { let Page: 页 }
            let data: 数据
        }
        var result: [Today放送] = []
        for page in 1...最多页数 {
            let data = try await 平台账户工具.graphQL(
                endpoint: AniListOAuth配置.endpoint,
                platform: "AniList",
                accessToken: nil,
                query: """
                query ($page: Int, $from: Int, $to: Int) {
                  Page(page: $page, perPage: 50) {
                    pageInfo { hasNextPage }
                    airingSchedules(airingAt_greater: $from, airingAt_lesser: $to, sort: [TIME]) {
                      id episode airingAt
                      media { \(AniList作品.字段) popularity episodes }
                    }
                  }
                }
                """,
                variables: [
                    "page": page,
                    "from": Int(week.start.timeIntervalSince1970) - 1,
                    "to": Int(week.end.timeIntervalSince1970),
                ]
            )
            let decoded = try JSONDecoder().decode(响应.self, from: data)
            result += decoded.data.Page.airingSchedules.compactMap { entry in
                guard let media = entry.media,
                      media.作品.isAdult != true,
                      let format = media.作品.format, 格式.contains(format) else { return nil }
                let work = media.作品
                let id = 作品搜索结果.编号(类型: .anime, malID: work.idMal ?? 0, aniListID: work.id)
                guard let item = work.结果(请求的编号: [id]).first else { return nil }
                let key = work.idMal.flatMap { 作品映射.查找(.myAnimeList, 平台ID: String($0), 类型: .anime)?.键 }
                    ?? 作品映射.查找(.aniList, 平台ID: String(work.id), 类型: .anime)?.键
                    ?? item.作品键
                return Today放送(
                    id: entry.id,
                    作品: item,
                    作品键: key,
                    话数: entry.episode,
                    总话数: media.episodes,
                    放送时间: Date(timeIntervalSince1970: TimeInterval(entry.airingAt)),
                    人气: media.popularity ?? 0,
                    出品国家: work.countryOfOrigin
                )
            }
            guard decoded.data.Page.pageInfo?.hasNextPage == true else { break }
        }
        return result
    }

    // MARK: Bangumi 中文名

    private struct 中文名表 {
        var 按条目: [Int: String] = [:]
        var 按原名: [String: String] = [:]
    }

    private static func Bangumi中文名() async -> 中文名表 {
        struct 星期: Decodable {
            struct 条目: Decodable { let id: Int; let name: String?; let name_cn: String? }
            let items: [条目]
        }
        var request = URLRequest(url: URL(string: "https://api.bgm.tv/calendar")!, timeoutInterval: 10)
        request.setValue("jizpaper/PaperVN (https://papervn.jizpaper.com)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let days = try? JSONDecoder().decode([星期].self, from: data) else {
            return 中文名表()
        }
        var table = 中文名表()
        for item in days.flatMap(\.items) {
            guard let chinese = item.name_cn?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !chinese.isEmpty, chinese != item.name else { continue }
            table.按条目[item.id] = chinese
            if let name = item.name {
                table.按原名[规范原名(name)] = chinese
            }
        }
        return table
    }

    private static func 规范原名(_ text: String) -> String {
        text.filter { !$0.isWhitespace }.lowercased()
    }

    private static func 补上中文名(_ item: Today放送, _ table: 中文名表) -> Today放送 {
        let bangumiID = 作品映射.平台ID(item.作品键, 平台: .bangumi, 类型: .anime).flatMap(Int.init)
        let native = item.作品.多语言标题.first(where: \.main)?.title
        guard let chinese = bangumiID.flatMap({ table.按条目[$0] })
                ?? native.flatMap({ table.按原名[规范原名($0)] }) else {
            return item
        }
        var item = item
        // Bangumi 的中文名由用户编辑，按非官方标题处理
        item.作品.多语言标题 = 作品多语言标题.合并([
            item.作品.多语言标题,
            作品多语言标题.生成(原名: nil, 罗马字: nil, 中文: chinese),
        ])
        return item
    }

    // MARK: 缓存

    private struct 缓存: Codable {
        let 周开始: Date
        let 保存时间: Date
        let 放送: [Today放送]
    }

    private static var 缓存地址: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Today放送表.json")
    }

    private static func 读取缓存() -> 缓存? {
        guard let data = try? Data(contentsOf: 缓存地址) else { return nil }
        return try? JSONDecoder().decode(缓存.self, from: data)
    }

    private static func 写入缓存(_ value: 缓存) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: 缓存地址, options: .atomic)
    }
}

/// 一个过生日的角色。资料库里的角色来自 `Today资料库生日模型`；`Today生日模型` 是 AniList 与 VNDB 上较受欢迎的，只用于 Debug 预览。
struct Today生日角色: Identifiable, Hashable {
    enum 来源: Hashable {
        case 视觉小说(探索角色)
        case 作品(作品搜索结果)
    }

    let id: String
    let 名字: String
    let 原名: String?
    let 图片: String?
    let 图片色情: Double?
    let 图片暴力: Double?
    let 来源: 来源
    /// 生日是明天（否则是今天）。
    var 是明天 = false
}

extension Today生日角色 {
    static func vndb(_ character: 探索角色) -> Today生日角色 {
        Today生日角色(
            id: "vndb-\(character.id)",
            名字: character.name,
            原名: character.original,
            图片: character.image?.url,
            图片色情: character.image?.sexual,
            图片暴力: character.image?.violence,
            来源: .视觉小说(character)
        )
    }
}

/// 资料库里动画、漫画与轻小说的角色生日表，按资料库条目编号保存在缓存目录里。
@MainActor
final class Today作品角色生日表 {
    static let shared = Today作品角色生日表()

    struct 作品项: Codable {
        struct 角色: Codable {
            let id: Int
            let 名字: String
            let 原名: String?
            let 图片: String?
            let 月: Int
            let 日: Int
        }
        let 作品: 作品搜索结果
        let 角色: [角色]
        let 读取时间: Date
    }

    private var 表: [String: 作品项]?
    private static let 有效期: TimeInterval = 30 * 86_400
    private static let 每批数量 = 25

    private static var 缓存地址: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Today资料库角色生日v2.json") // v2：不再含客串角色
    }

    func 角色(
        _ entries: [本地资料库条目],
        今天 today: (month: Int, day: Int),
        明天 tomorrow: (month: Int, day: Int)
    ) async -> [Today生日角色] {
        guard !entries.isEmpty else { return [] }
        await 准备(entries)

        var result: [Today生日角色] = []
        var seen: Set<Int> = []
        for entry in entries {
            guard let item = 表?[entry.id] else { continue }
            for character in item.角色 {
                let isToday = character.月 == today.month && character.日 == today.day
                let isTomorrow = character.月 == tomorrow.month && character.日 == tomorrow.day
                guard isToday || isTomorrow, seen.insert(character.id).inserted else { continue }
                result.append(Today生日角色(
                    id: "anilist-\(character.id)",
                    名字: character.名字,
                    原名: character.原名,
                    图片: character.图片,
                    图片色情: nil,
                    图片暴力: nil,
                    来源: .作品(item.作品),
                    是明天: !isToday
                ))
            }
        }
        return result
    }

    /// 这些作品里在给定日期（月、日）过生日的角色，连同生日。小组件要写今天起一周的生日。
    func 生日(
        _ entries: [本地资料库条目],
        日期 dates: [(month: Int, day: Int)]
    ) async -> [(角色: Today生日角色, 月: Int, 日: Int)] {
        guard !entries.isEmpty else { return [] }
        await 准备(entries)

        var result: [(角色: Today生日角色, 月: Int, 日: Int)] = []
        var seen: Set<Int> = []
        for entry in entries {
            guard let item = 表?[entry.id] else { continue }
            for character in item.角色 {
                guard dates.contains(where: { $0.month == character.月 && $0.day == character.日 }),
                      seen.insert(character.id).inserted else { continue }
                result.append((
                    Today生日角色(
                        id: "anilist-\(character.id)",
                        名字: character.名字,
                        原名: character.原名,
                        图片: character.图片,
                        图片色情: nil,
                        图片暴力: nil,
                        来源: .作品(item.作品)
                    ),
                    character.月,
                    character.日
                ))
            }
        }
        return result
    }

    private var 补齐任务: Task<Void, Never>?

    /// 读出缓存的表并补齐。Today 和小组件可能同时来要，同一时间只让一个去请求 AniList，另一个等它结束后再看还缺什么。
    private func 准备(_ entries: [本地资料库条目]) async {
        if 表 == nil {
            表 = (try? Data(contentsOf: Self.缓存地址)).flatMap { try? JSONDecoder().decode([String: 作品项].self, from: $0) } ?? [:]
            // 旧版缓存含客串角色，已由 v2 取代
            try? FileManager.default.removeItem(at: Self.缓存地址.deletingLastPathComponent().appendingPathComponent("Today资料库角色生日.json"))
        }
        while let running = 补齐任务 {
            await running.value
            // 等到的任务已经结束，不等发起它的那一方来清（否则这里会空转）
            if 补齐任务 == running { 补齐任务 = nil }
        }
        let task = Task { await 补齐(entries) }
        补齐任务 = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if 补齐任务 == task { 补齐任务 = nil }
    }

    /// 读取表里还没有、或者太久没更新的作品。遇到错误（例如请求太频繁）就先停下，下次再继续。
    private func 补齐(_ entries: [本地资料库条目]) async {
        let now = Date()
        let missing = entries.filter { entry in
            guard let item = 表?[entry.id] else { return true }
            return now.timeIntervalSince(item.读取时间) > Self.有效期
        }
        guard !missing.isEmpty else { return }

        // AniList 上动画是 ANIME，漫画与轻小说都是 MANGA；有 MAL ID 的按 MAL ID 查，否则按 AniList ID
        var batches: [(type: String, byMAL: Bool, ids: [Int], entries: [Int: [String]])] = []
        for type in ["ANIME", "MANGA"] {
            let group = missing.filter { ($0.类型 == .anime) == (type == "ANIME") }
            var mal: [Int: [String]] = [:]
            var aniList: [Int: [String]] = [:]
            for entry in group {
                if let malID = entry.malID {
                    mal[malID, default: []].append(entry.id)
                } else if let value = entry.平台ID[.aniList], let id = Int(value) {
                    aniList[id, default: []].append(entry.id)
                }
            }
            for (byMAL, table) in [(true, mal), (false, aniList)] {
                let ids = Array(table.keys).sorted()
                for start in stride(from: 0, to: ids.count, by: Self.每批数量) {
                    let chunk = Array(ids[start..<min(ids.count, start + Self.每批数量)])
                    batches.append((type, byMAL, chunk, table.filter { chunk.contains($0.key) }))
                }
            }
        }

        struct 响应: Decodable {
            struct 名字: Decodable { let full: String?; let native: String? }
            struct 图片: Decodable { let large: String?; let medium: String? }
            struct 生日: Decodable { let month: Int?; let day: Int? }
            struct 角色: Decodable { let id: Int; let name: 名字?; let image: 图片?; let dateOfBirth: 生日? }
            struct 角色边: Decodable { let role: String?; let node: 角色 }
            struct 角色列表: Decodable { let edges: [角色边] }
            struct 媒体: Decodable {
                let 作品: AniList作品
                let characters: 角色列表?
                private enum CodingKeys: String, CodingKey { case characters }
                init(from decoder: Decoder) throws {
                    作品 = try AniList作品(from: decoder)
                    characters = try decoder.container(keyedBy: CodingKeys.self)
                        .decodeIfPresent(角色列表.self, forKey: .characters)
                }
            }
            struct 页: Decodable { let media: [媒体] }
            struct 数据: Decodable { let Page: 页 }
            let data: 数据
        }

        for batch in batches {
            guard !Task.isCancelled,
                  let data = try? await 平台账户工具.graphQL(
                    endpoint: AniListOAuth配置.endpoint,
                    platform: "AniList",
                    accessToken: nil,
                    query: """
                    query ($ids: [Int]) {
                      Page(perPage: \(Self.每批数量)) {
                        media(\(batch.byMAL ? "idMal_in" : "id_in"): $ids, type: \(batch.type)) {
                          \(AniList作品.字段)
                          characters(perPage: 25, sort: [ROLE, FAVOURITES_DESC]) {
                            edges { role node { id name { full native } image { large medium } dateOfBirth { month day } } }
                          }
                        }
                      }
                    }
                    """,
                    variables: ["ids": batch.ids],
                    后台: true
                  ),
                  let decoded = try? JSONDecoder().decode(响应.self, from: data) else { break }

            var found: Set<Int> = []
            for media in decoded.data.Page.media {
                let work = media.作品
                guard let requested = batch.byMAL ? work.idMal : work.id,
                      let entryIDs = batch.entries[requested] else { continue }
                found.insert(requested)
                // BACKGROUND 是客串（例如《别当欧尼酱了！》里的《罪恶装备》角色），不算这部作品的角色
                let characters = (media.characters?.edges ?? []).compactMap { edge -> 作品项.角色? in
                    let node = edge.node
                    guard edge.role != "BACKGROUND",
                          let month = node.dateOfBirth?.month, let day = node.dateOfBirth?.day,
                          let name = node.name?.full ?? node.name?.native else { return nil }
                    return 作品项.角色(
                        id: node.id,
                        名字: name,
                        原名: node.name?.native,
                        图片: node.image?.large ?? node.image?.medium,
                        月: month,
                        日: day
                    )
                }
                let kind: 作品类型 = work.type == "ANIME" ? .anime : (work.format == "NOVEL" ? .lightNovel : .manga)
                let resultID = 作品搜索结果.编号(类型: kind, malID: work.idMal ?? 0, aniListID: work.id)
                guard let result = work.结果(请求的编号: [resultID]).first else { continue }
                for entryID in entryIDs {
                    表?[entryID] = 作品项(作品: result, 角色: work.isAdult == true ? [] : characters, 读取时间: Date())
                }
            }
            // AniList 上找不到的作品记一个空项，有效期内不再查
            for (id, entryIDs) in batch.entries where !found.contains(id) {
                for entryID in entryIDs where 表?[entryID] == nil {
                    表?[entryID] = 作品项(
                        作品: 作品搜索结果(id: entryID, 类型: .anime, malID: 0, 标题: "", 多语言标题: []),
                        角色: [],
                        读取时间: Date()
                    )
                }
            }
        }
        if let 表, let data = try? JSONEncoder().encode(表) {
            try? data.write(to: Self.缓存地址, options: .atomic)
        }
    }
}

/// 资料库里的动画，按作品编号、MAL ID 或 AniList ID 查找。
struct Today资料库动画索引 {
    private var 条目: [String: 本地资料库条目] = [:]

    init(_ entries: [本地资料库条目]) {
        for entry in entries where entry.类型 == .anime {
            条目[entry.id] = entry
            if let malID = entry.malID {
                条目["mal-anime:\(malID)"] = entry
            }
            if let aniListID = entry.平台ID[.aniList] {
                条目["aniList-anime:\(aniListID)"] = entry
            }
        }
    }

    func 查找(_ item: Today放送) -> 本地资料库条目? {
        条目[item.作品键]
            ?? (item.作品.malID > 0 ? 条目["mal-anime:\(item.作品.malID)"] : nil)
            ?? item.作品.aniListID.flatMap { 条目["aniList-anime:\($0)"] }
    }
}
