import Foundation

enum VNDB服务错误: LocalizedError, Equatable {
    case token无效
    case 缺少资料库写入权限
    case NextMoe令牌无效
    case NextMoe权限不足
    case NextMoe请求过于频繁
    case NextMoe服务暂时不可用
    case NextMoe请求失败(statusCode: Int, message: String)
    case 无效搜索关键词
    case 请求过于频繁
    case 服务暂时不可用
    case 请求失败(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .token无效:
            return String(localized: "VNDB Token无效或已过期，请重新登录。")
        case .缺少资料库写入权限:
            return String(
                localized: "当前VNDB Token没有资料库写入权限，请在VNDB上重新创建Token并启用listwrite权限。"
            )
        case .NextMoe令牌无效:
            return String(localized: "鲲Galgame登录已失效，请重新登录。")
        case .NextMoe权限不足:
            return String(localized: "鲲Galgame登录缺少NextMoe内容权限，请重新登录以授权。")
        case .NextMoe请求过于频繁:
            return String(localized: "NextMoe请求过于频繁，请稍后再试。")
        case .NextMoe服务暂时不可用:
            return String(localized: "NextMoe服务暂时不可用，请稍后再试。")
        case let .NextMoe请求失败(_, message):
            return String(localized: "NextMoe请求失败：\(message)")
        case .无效搜索关键词:
            return String(localized: "请键入搜索内容。")
        case .请求过于频繁:
            return String(localized: "请求过于频繁，请稍后再试。")
        case .服务暂时不可用:
            return String(localized: "VNDB服务暂时不可用，请稍后再试。")
        case let .请求失败(_, message):
            return String(localized: "VNDB请求失败：\(message)")
        }
    }
}

nonisolated struct VNDB视觉小说详情响应: Decodable, Sendable {
    let results: [视觉小说详细信息]
}

nonisolated struct VNDB视觉小说详情缓存条目: Codable, Sendable {
    let savedAt: Date
    let value: 视觉小说详细信息
}

nonisolated struct VNDB视觉小说活动元数据: Codable, Hashable, Sendable {
    let id: String
    let title: String
    let titles: [用户多语言标题]?
    let aliases: [String]?
    let va: [声优关系]?

    struct 声优: Codable, Hashable, Sendable {
        let name: String?
        let original: String?
    }

    struct 声优关系: Codable, Hashable, Sendable {
        let staff: 声优
    }
}

nonisolated struct VNDB视觉小说活动元数据响应: Decodable, Sendable {
    let results: [VNDB视觉小说活动元数据]
}

nonisolated struct VNDB用户资料库活动项目: Codable, Hashable, Sendable {
    let id: String
    let vn: 作品

    struct 作品: Codable, Hashable, Sendable {
        let title: String
        let titles: [用户多语言标题]?
    }
}

nonisolated struct VNDB用户资料库活动响应: Decodable, Sendable {
    let results: [VNDB用户资料库活动项目]
    let more: Bool
}

nonisolated struct NextMoe列表<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: [Item]
    let nextCursor: String?

    private enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
    }
}

nonisolated struct NextMoe本地化文本: Decodable, Sendable {
    let value: String
}

nonisolated struct NextMoe图片: Decodable, Sendable {
    let url: String
    let width: Int?
    let height: Int?
    let sexual: String?
    let violence: String?
}

nonisolated struct NextMoe标题: Decodable, Sendable {
    let lang: String
    let title: String
    let latin: String?
    let titleKind: String

    private enum CodingKeys: String, CodingKey {
        case lang, title, latin
        case titleKind = "title_kind"
    }
}

nonisolated struct NextMoeRef: Decodable, Sendable {
    let source: String
    let externalID: String

    private enum CodingKeys: String, CodingKey {
        case source
        case externalID = "external_id"
    }
}

nonisolated struct NextMoeIntro: Decodable, Sendable {
    let lang: String
    let value: String
}

nonisolated struct NextMoeRating: Decodable, Sendable {
    let source: String
    let score: Double
    let voteCount: Int

    private enum CodingKeys: String, CodingKey {
        case source, score
        case voteCount = "vote_count"
    }
}

nonisolated struct NextMoe标签: Decodable, Sendable {
    let id: String?
    let displayName: String
    let isSexual: Bool
    let spoiler: String
    let tagKind: String?

    private enum CodingKeys: String, CodingKey {
        case id, displayName = "display_name"
        case isSexual = "is_sexual"
        case spoiler
        case tagKind = "tag_kind"
    }
}

nonisolated struct NextMoe公司: Decodable, Sendable {
    let id: String
    let displayName: String
    let attributionRole: String

    private enum CodingKeys: String, CodingKey {
        case id, displayName = "display_name"
        case attributionRole = "attribution_role"
    }
}

nonisolated struct NextMoe平台: Decodable, Sendable {
    let platform: String
}

nonisolated struct NextMoe链接: Decodable, Sendable {
    let source: String
    let url: String
}

nonisolated struct NextMoe截图: Decodable, Sendable {
    let url: String
    let hash: String
    let width: Int?
    let height: Int?
    let sexual: String?
    let violence: String?
}

nonisolated struct NextMoe发行版本: Decodable, Sendable {
    let id: String
    let workID: String?
    let title: String?
    let date: String?
    let lang: String
    let platform: String
    let platforms: [String]
    let releaseKind: String
    let refs: [NextMoeRef]

    private enum CodingKeys: String, CodingKey {
        case id, title, date, lang, platform, platforms, refs
        case workID = "work_id"
        case releaseKind = "release_kind"
    }
}

nonisolated struct NextMoe声优: Decodable, Sendable {
    let id: String
    let displayName: String
    let latin: String?

    private enum CodingKeys: String, CodingKey {
        case id, latin
        case displayName = "display_name"
    }
}

nonisolated struct NextMoe角色: Decodable, Sendable {
    let id: String
    let displayName: String
    let latin: String?
    let localized: [String: NextMoe本地化文本]
    let image: NextMoe图片?
    let rosterRole: String?
    let voices: [NextMoe声优]?
    let aliases: [NextMoe实体名称]?
    let intros: [NextMoeIntro]?
    let traits: [NextMoe特征]?
    let refs: [NextMoeRef]?
    let heightCM: Int?
    let weightKG: Int?
    let bloodType: String?
    let measurements: NextMoe三围?
    let gender: String?
    let birthday: String?

    private enum CodingKeys: String, CodingKey {
        case id, image, localized, voices, aliases, intros, traits, refs, latin
        case displayName = "display_name"
        case rosterRole = "roster_role"
        case heightCM = "height_cm"
        case weightKG = "weight_kg"
        case bloodType = "blood_type"
        case measurements
        case gender, birthday
    }
}

nonisolated struct NextMoe角色摘要: Decodable, Sendable {
    let id: String
    let displayName: String
    let latin: String?
    let localized: [String: NextMoe本地化文本]
    let image: NextMoe图片?
    let figure: NextMoe图片?
    let rosterRole: String
    let spoiler: String
    let voices: [NextMoe声优]

    private enum CodingKeys: String, CodingKey {
        case id, latin, localized, image, figure, voices, spoiler
        case displayName = "display_name"
        case rosterRole = "roster_role"
    }
}

nonisolated struct NextMoe实体名称: Decodable, Sendable {
    let value: String
}

nonisolated struct NextMoe特征: Decodable, Sendable {
    let id: String
    let displayName: String
    let group: String?
    let spoiler: String
    let isSexual: Bool
    let isLie: Bool

    private enum CodingKeys: String, CodingKey {
        case id, group, spoiler
        case displayName = "display_name"
        case isSexual = "is_sexual"
        case isLie = "is_lie"
    }
}

nonisolated struct NextMoe三围: Decodable, Sendable {
    let bustCM: Int?
    let waistCM: Int?
    let hipCM: Int?
    let cup: String?

    private enum CodingKeys: String, CodingKey {
        case cup
        case bustCM = "bust_cm"
        case waistCM = "waist_cm"
        case hipCM = "hip_cm"
    }
}

nonisolated struct NextMoe关系: Decodable, Sendable {
    let relationType: String
    let work: NextMoe作品

    private enum CodingKeys: String, CodingKey {
        case work
        case relationType = "relation_type"
    }
}

nonisolated struct NextMoe出演: Decodable, Sendable {
    let work: NextMoe作品
    let rosterRole: String
    let spoiler: String
    let voices: [NextMoe声优]

    private enum CodingKeys: String, CodingKey {
        case work, spoiler, voices
        case rosterRole = "roster_role"
    }
}

nonisolated struct NextMoe署名: Decodable, Sendable {
    let id: String
    let displayName: String
    let latin: String?
    let characterID: String?

    private enum CodingKeys: String, CodingKey {
        case id, latin
        case displayName = "display_name"
        case characterID = "character_id"
    }
}

nonisolated struct NextMoe署名分组: Decodable, Sendable {
    let roleKey: String
    let credits: [NextMoe署名]

    private enum CodingKeys: String, CodingKey {
        case credits
        case roleKey = "role_key"
    }
}

nonisolated struct NextMoe作品: Decodable, Sendable {
    let id: String
    let displayName: String
    let latin: String?
    let localized: [String: NextMoe本地化文本]
    let olang: String
    let releaseDate: String?
    let releaseStatus: String
    let cover: NextMoe图片?
    let titles: [NextMoe标题]?
    let refs: [NextMoeRef]?
    let intros: [NextMoeIntro]?
    let ratings: [NextMoeRating]?
    let tags: [NextMoe标签]?
    let companies: [NextMoe公司]?
    let platforms: [NextMoe平台]?
    let screenshots: [NextMoe截图]?
    let releases: [NextMoe发行版本]?
    let characters: [NextMoe角色摘要]?
    let relations: [NextMoe关系]?
    let credits: [NextMoe署名分组]?
    let links: [NextMoe链接]?

    private enum CodingKeys: String, CodingKey {
        case id, latin, localized, olang, cover, titles, refs, intros
        case ratings, tags, companies, platforms, screenshots, releases
        case characters, relations, credits, links
        case displayName = "display_name"
        case releaseDate = "release_date"
        case releaseStatus = "release_status"
    }
}

