import Foundation

/// 名称库里每个条目的详情：搜索结果卡片要显示的内容，格式和以前联网读到的相同，解码后直接交给原来的界面。
/// - 视觉小说、角色、制作人员、会社：VNDB API 的对象（`视觉小说搜索结果`、`角色搜索结果`、`探索制作人员`、`探索会社`）
/// - 动画、漫画、轻小说：{"anilist": AniList 对象} 或 {"bangumi": Bangumi 条目} 或 {"mal": MAL 条目} 或 {"title": 显示名}
/// 封面等图片仍然联网读取。
enum 智能搜索详情 {
    private struct 作品详情: Decodable {
        struct Bangumi条目: Decodable {
            struct 图片: Decodable { let large: String?; let common: String? }
            let id: Int
            let name: String
            let name_cn: String?
            let date: String?
            let platform: String?
            let nsfw: Bool?
            let images: 图片?
        }

        /// MAL API 的条目（AniList 和 Bangumi 上都没有的动画，多是单独的特别篇）
        struct MAL条目: Decodable {
            struct 别名: Decodable { let en: String?; let ja: String? }
            struct 图片: Decodable { let large: String? }
            let id: Int
            let title: String
            let alternative_titles: 别名?
            let main_picture: 图片?
            let start_date: String?
            let media_type: String?
            let nsfw: String?
        }

        let anilist: AniList作品?
        let bangumi: Bangumi条目?
        let mal: MAL条目?
        let title: String?
    }

    static func 解码<T: Decodable>(_ 类型: T.Type, _ 数据: Data?) -> T? {
        guard let 数据, 数据.count > 2 else { return nil }
        return try? JSONDecoder().decode(T.self, from: 数据)
    }

    /// 供后台判定（书籍类型、不可导入条目等）直接从本地名称库读取格式，免去向 AniList 联网查询。
    nonisolated static func 作品格式(_ 数据: Data?) -> (anilist: String?, mal: String?, bangumi: String?)? {
        struct 精简详情: Decodable {
            struct AniList精简: Decodable { let format: String? }
            struct MAL精简: Decodable { let media_type: String? }
            struct Bangumi精简: Decodable { let platform: String? }
            let anilist: AniList精简?
            let mal: MAL精简?
            let bangumi: Bangumi精简?
        }
        guard let 数据, 数据.count > 2,
              let decoded = try? JSONDecoder().decode(精简详情.self, from: 数据) else { return nil }
        return (decoded.anilist?.format, decoded.mal?.media_type, decoded.bangumi?.platform)
    }

    /// 动画、漫画、轻小说（编号是“a”“m”“n”加 MAL ID 或带来源标记的编号）。
    static func 作品(编号: String, _ 数据: Data?) -> 作品搜索结果? {
        guard let parsed = 作品搜索结果.解析(编号),
              let 详情 = 解码(作品详情.self, 数据) else { return nil }
        let 类型: 作品类型 = switch 编号.first {
        case "a": .anime
        case "n": .lightNovel
        default: .manga
        }
        if let media = 详情.anilist {
            return media.结果(编号: 编号, 类型: 类型)
        }
        if let subject = 详情.bangumi {
            let chinese = subject.name_cn.flatMap { $0.isEmpty || $0 == subject.name ? nil : $0 }
            return 作品搜索结果(
                id: 编号,
                类型: 类型,
                malID: parsed.malID,
                aniListID: parsed.aniListID,
                bangumiID: parsed.bangumiID ?? subject.id,
                标题: subject.name,
                // Bangumi 的 name 没有标明语言；中文名由用户编辑，按非官方标题处理（和 作品聚合搜索 读 Bangumi 时一样）
                多语言标题: 作品多语言标题.生成(原名: subject.name, 罗马字: nil, 中文: chinese),
                封面: subject.images?.large ?? subject.images?.common,
                年份: subject.date.flatMap { Int($0.prefix(4)) },
                格式: subject.platform,
                成人内容: subject.nsfw ?? false
            )
        }
        if let item = 详情.mal {
            let 原名 = item.alternative_titles?.ja.flatMap { $0.isEmpty ? nil : $0 }
            return 作品搜索结果(
                id: 编号,
                类型: 类型,
                malID: parsed.malID,
                aniListID: parsed.aniListID,
                bangumiID: parsed.bangumiID,
                标题: item.title,
                多语言标题: 作品多语言标题.生成(原名: 原名 ?? item.title, 罗马字: 原名 == nil ? nil : item.title,
                                        英文: item.alternative_titles?.en.flatMap { $0.isEmpty ? nil : $0 }),
                封面: 作品封面.选择([item.main_picture?.large], malID: parsed.malID, bangumiID: parsed.bangumiID.map(String.init), 类型: 类型),
                年份: item.start_date.flatMap { Int($0.prefix(4)) },
                // MAL 的 media_type 转成大写（和 PaperVN Sync 读 MAL 时一样，用来判断音乐等不能导入的条目）
                格式: item.media_type?.uppercased(),
                成人内容: item.nsfw == "black"
            )
        }
        guard let title = 详情.title else { return nil }
        return 作品搜索结果(
            id: 编号,
            类型: 类型,
            malID: parsed.malID,
            aniListID: parsed.aniListID,
            bangumiID: parsed.bangumiID,
            标题: title,
            多语言标题: 作品多语言标题.生成(原名: title, 罗马字: nil),
            封面: nil
        )
    }
}
