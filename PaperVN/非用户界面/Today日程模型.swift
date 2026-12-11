import Combine
import SwiftUI

/// 资料库里今天有新一话的动画（观看中、计划观看），以及今天发售的视觉小说。
enum Today今日更新条目: Identifiable {
    case 放送(Today放送, 本地资料库条目)
    case 发售(本地资料库条目)

    var id: String {
        switch self {
        case let .放送(item, _): "airing-\(item.id)"
        case let .发售(entry): "release-\(entry.id)"
        }
    }

    @MainActor
    static func 今天(
        资料库 entries: [本地资料库条目],
        放送表 schedule: Today放送表模型,
        动画: Bool,
        视觉小说: Bool
    ) -> [Today今日更新条目] {
        var result: [Today今日更新条目] = []
        if 视觉小说 {
            let today = Today放送表模型.日历.startOfDay(for: Date()).formatted(.iso8601.year().month().day())
            result += entries
                .filter { entry in
                    entry.类型 == .visualNovel
                        && entry.发行日期 == today
                        && entry.状态 != .completed && entry.状态 != .dropped
                }
                .map(Today今日更新条目.发售)
        }
        if 动画 {
            let index = Today资料库动画索引(entries)
            result += schedule.放送(第: Today放送表模型.今天序号()).compactMap { item in
                guard let entry = index.查找(item),
                      entry.状态 == .inProgress || entry.状态 == .planning else { return nil }
                return .放送(item, entry)
            }
        }
        return result
    }
}

@MainActor
final class Today生日模型: ObservableObject {
    static let shared = Today生日模型()

    @Published private(set) var 角色: [Today生日角色] = []
    @Published private(set) var 已载入 = false

    private var 载入键: String?
    private static let 每个来源最多 = 10

    func 载入(类型 types: Set<作品类型>) async {
        let now = Date()
        let calendar = Today放送表模型.日历
        let month = calendar.component(.month, from: now)
        let day = calendar.component(.day, from: now)
        let key = "\(month)-\(day)|" + types.map(\.rawValue).sorted().joined(separator: ",")
        guard key != 载入键 else { return }
        载入键 = key

        async let visualNovel = types.contains(.visualNovel)
            ? Self.视觉小说角色(月: month, 日: day) : []
        async let works = Self.AniList角色(types.subtracting([.visualNovel]))
        let (a, b) = await (works, visualNovel)
        // 两个来源交替排列
        var merged: [Today生日角色] = []
        for index in 0..<max(a.count, b.count) {
            if index < a.count { merged.append(a[index]) }
            if index < b.count { merged.append(b[index]) }
        }
        guard 载入键 == key else { return }
        角色 = merged
        // 一个也没有时（可能是请求失败）下次再试
        if merged.isEmpty { 载入键 = nil }
        已载入 = true
    }

    private static func 视觉小说角色(月 month: Int, 日 day: Int) async -> [Today生日角色] {
        let characters = (try? await VNDB探索服务.shared.今日生日角色(月: month, 日: day)) ?? []
        return characters.prefix(每个来源最多).map { character in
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

    private static func AniList角色(_ types: Set<作品类型>) async -> [Today生日角色] {
        guard !types.isEmpty else { return [] }
        struct 响应: Decodable {
            struct 名字: Decodable { let full: String?; let native: String? }
            struct 图片: Decodable { let large: String?; let medium: String? }
            struct 作品列表: Decodable { let nodes: [AniList作品] }
            struct 角色: Decodable { let id: Int; let name: 名字?; let image: 图片?; let media: 作品列表? }
            struct 页: Decodable { let characters: [角色] }
            struct 数据: Decodable { let Page: 页 }
            let data: 数据
        }
        guard let data = try? await 平台账户工具.graphQL(
            endpoint: AniListOAuth配置.endpoint,
            platform: "AniList",
            accessToken: nil,
            query: """
            query {
              Page(perPage: 30) {
                characters(isBirthday: true, sort: [FAVOURITES_DESC]) {
                  id name { full native } image { large medium }
                  media(perPage: 1, sort: [POPULARITY_DESC]) { nodes { \(AniList作品.字段) } }
                }
              }
            }
            """
        ), let decoded = try? JSONDecoder().decode(响应.self, from: data) else {
            return []
        }
        let characters = decoded.data.Page.characters.compactMap { character -> Today生日角色? in
            guard let media = character.media?.nodes.first, media.isAdult != true,
                  let name = character.name?.full ?? character.name?.native else { return nil }
            let kind: 作品类型 = media.type == "ANIME" ? .anime : (media.format == "NOVEL" ? .lightNovel : .manga)
            guard types.contains(kind) else { return nil }
            let id = 作品搜索结果.编号(类型: kind, malID: media.idMal ?? 0, aniListID: media.id)
            guard let work = media.结果(请求的编号: [id]).first else { return nil }
            return Today生日角色(
                id: "anilist-\(character.id)",
                名字: name,
                原名: character.name?.native,
                图片: character.image?.large ?? character.image?.medium,
                图片色情: nil,
                图片暴力: nil,
                来源: .作品(work)
            )
        }
        return Array(characters.prefix(每个来源最多))
    }
}

enum Today日程格式 {
    static func 时间(_ date: Date) -> String {
        中西文间距.去除空格(date.formatted(date: .omitted, time: .shortened))
    }

    static func 话数(_ episode: Int) -> String {
        String(localized: "第\(episode)话")
    }

    static let 卡片圆角: CGFloat = 28
}

/// 播出表、角色生日与为你推荐共用的海报尺寸。
enum Today海报 {
    static let 宽度: CGFloat = 124
    static let 高度: CGFloat = 宽度 * 1.42
    static let 圆角: CGFloat = 16

    /// 播出表与为你推荐的书架：一屏露出两张完整海报和第三张的开头。
    static func 书架宽度(容器: CGFloat) -> CGFloat {
        min((容器 - 14 * 2 - 28) / 2, 200)
    }
}
