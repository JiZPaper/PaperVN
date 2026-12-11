import Foundation

/// 预装在 App 内的作品 ID 映射（`PaperVNWorkMap.json`，由 `Tools/构建作品映射.py` 生成）。
///
/// 同步时不再按标题现场匹配：各平台的条目先查这份映射，得到它属于哪一部作品。
/// - 动画以 Annict 的作品划分为准：一部 Annict 作品是一部作品；没有 Annict 作品的按 MAL 划分。
/// - 漫画与轻小说以 MAL 为准（Annict 没有漫画与轻小说）。
/// - 反过来，MAL 偶尔把几部作品记成一个条目（分成几集）：同步时按集数拆成几条记录（“55357#1”“55357#2”），
///   写回 MAL 时再合成一个条目，见 `MAL拆分条目`。
/// - 一部作品在同一个平台上可以有多个条目：主条目之外的是“附属条目”（例如 Bangumi 单独成条目的特别篇、
///   Annict 并入正篇的 MAL 特别篇、Bangumi 书籍的单行本）。附属条目在导入时并入作品，不单独成为一部作品，
///   也不会被写入。
/// 映射里没有的条目仍按 MAL ID 对应；对不上的作品可以在同步任务里手动匹配。后台审核的对应、拆分、并入都直接写在映射里
/// （服务器上的映射是唯一来源，见 PaperVN服务/deploy/vps/work-map.mjs），没有单独的校准表。
nonisolated enum 作品映射 {
    struct 结果: Equatable {
        /// 作品在资料库里的编号，例如“mal-anime:5114”。
        let 键: String
        let 附属: Bool
    }

    /// MAL 把几部作品记成一个条目（分成几集）时的一部（例如两部剧场总集篇在 MAL 上是一个 2 集的条目）。
    struct 拆分部分: Equatable, Sendable {
        /// 这部作品在资料库里的编号。
        let 键: String
        /// 它在 MAL 条目里占的集数，按顺序排在前一部之后。
        let 集数: Int
        /// 这部作品自己的原名（MAL 条目的标题是几部合在一起的）。
        let 标题: String
        var 罗马字: String? = nil
        var 英文: String? = nil
        /// 原名的语言；后台的拆分没有标明时为 nil，和 MAL 的原名一样按作品映射判断。
        var 原名语言: String? = nil
    }

    private struct 文件: Decodable {
        /// “构建日期-内容摘要”，旧的映射文件只有日期。
        let version: String?
        struct 分组: Decodable {
            /// [编号, MAL, AniList, Annict, Bangumi, TMDB（可省略）]，没有的为 null；编号能由 MAL 或 AniList ID 推出时也为 null。
            let works: [[JSONValue]]
            /// 平台 → [平台上的 ID, works 的下标, ID, 下标, …]
            let attached: [String: [Int]]
            /// Annict 把这些作品（MAL 的特别篇）并在正篇的话里：不写入 Annict，也不算在 Annict 上找不到
            let annictFolded: [Int]?
            /// 和别的作品共用一个 TMDB 条目（整个系列一个条目）：不写入 TMDB，也不算在 TMDB 上找不到
            let tmdbNoWrite: [Int]?
            /// [作品下标, 系列下标, …]：AniList 续作、前作关系连起来的动画（各季），系列下标是其中下标最小的作品
            let series: [Int]?
            /// 平台 → 平台上的 ID → [[作品下标, 集数, 原名, 罗马字, 英文, 原名语言], …]：平台把这几部作品记成一个条目，按集数依次分给它们
            let split: [String: [String: [[JSONValue]]]]?
            /// 平台 → 作品下标 → 平台上包含它的条目：这部作品在这个平台上没有自己的条目，并在别的条目里
            /// （例如 Bangumi 把 OVA 算在 TV 版里、TMDB 把 OVA 算在整部剧里）。不写入这个平台，也不算找不到。
            let folded: [String: [String: String]]?
            /// [特别篇下标, 正篇下标, …]：特别篇、OVA、总集篇所属的正篇，资料库“与正篇合并显示”时用
            let specials: [Int]?
        }
        let anime: 分组
        let manga: 分组
        /// 类别（anime、manga）→ 语言 → MAL ID：原名不是日文的作品（来自 AniList 的出品国家）
        let originalLanguage: [String: [String: [Int]]]?
        /// VNDB ID → 推送到 Bangumi 时使用的主条目（只列出有多个 Bangumi 条目的作品；0 表示没有自己的条目，不推送）
        let visualNovels: [String: Int]?
        /// 被几部 VNDB 作品共用的 Bangumi 条目 → 唯一写入它的 VNDB 作品
        let visualNovelSharedBangumi: [String: String]?
        /// 对应文件里没有、从 Wikidata 补充的 VNDB → Bangumi 条目
        let visualNovelExtraBangumi: [String: Int]?
        /// VNDB ID → vndb_id_connector.json 里配错的 Bangumi 条目（同名的另一部作品），详情、导入和推送都不用
        let visualNovelWrongBangumi: [String: [Int]]?
        /// 类别（anime、manga）→ Bangumi 主条目 → 简体中文名（没有中文名或与原名相同的不列出）
        let chineseTitles: [String: [String: String]]?
    }

    /// 只需要字符串、整数和 null 三种值。
    private enum JSONValue: Decodable {
        case string(String), int(Int), null
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() { self = .null }
            else if let value = try? container.decode(Int.self) { self = .int(value) }
            else { self = .string(try container.decode(String.self)) }
        }
        var text: String? {
            switch self {
            case let .string(value): value
            case let .int(value): String(value)
            case .null: nil
            }
        }
    }

    fileprivate struct 表 {
        /// “平台|ID” → 结果
        var 条目: [String: 结果] = [:]
        /// 编号 → TMDB 上的季（例如“tv/8853/season/2”）：第二季以后在 TMDB 上没有单独的条目
        var TMDB季: [String: String] = [:]
        /// 编号 → TMDB 上的完整路径（“tv/123”“tv/123/season/2”“movie/123”），读取详情时使用
        var TMDB路径: [String: String] = [:]
        /// Annict 上没有单独作品的编号
        var Annict并入正篇: Set<String> = []
        /// 编号 → 平台 → 主条目 ID（Annict 为 GraphQL 节点 ID）
        var 主条目: [String: [资料库平台: String]] = [:]
        /// MAL ID → 原名的语言（只有不是日文的作品）
        var 原名语言: [Int: String] = [:]
        /// 编号 → 所属系列（系列里第一部作品的编号）
        var 系列: [String: String] = [:]
        /// Bangumi 主条目 → 简体中文名
        var 中文名: [Int: String] = [:]
        /// MAL ID → 这个条目拆成的几部作品
        var MAL拆分: [Int: [拆分部分]] = [:]
        /// 编号 → 它在 MAL 上的拆分条目 ID（“55357#2”）
        var MAL拆分ID: [String: String] = [:]
        /// 平台 → 编号 → 平台上包含这部作品的条目
        var 并入: [资料库平台: [String: String]] = [:]
        /// 特别篇的编号 → 正篇的编号
        var 正篇: [String: String] = [:]
        /// 正篇的编号 → 特别篇的编号（按映射里的顺序）
        var 特别篇: [String: [String]] = [:]
    }

    private static let 平台顺序: [资料库平台] = [.myAnimeList, .aniList, .annict, .bangumi, .tmdb]

    fileprivate struct 视觉小说表 {
        var 主条目: [String: Int] = [:]
        var 共用条目归属: [Int: String] = [:]
        var 补充条目: [String: Int] = [:]
        var 错误条目: [String: Set<Int>] = [:]
    }

    /// 使用引用类型持有只读映射表，避免每次加锁返回时拷贝/增减 20 余个字典和集合的引用计数。
    fileprivate final class 全部表: @unchecked Sendable {
        let anime: 表
        let manga: 表
        let visualNovels: 视觉小说表
        /// 映射文件的版本（“构建日期-内容摘要”）。
        let 版本: String?

        init(
            anime: 表 = 表(),
            manga: 表 = 表(),
            visualNovels: 视觉小说表 = 视觉小说表(),
            版本: String? = nil
        ) {
            self.anime = anime
            self.manga = manga
            self.visualNovels = visualNovels
            self.版本 = 版本
        }
    }

    /// 读出来的映射。App 内静默下载了新的映射文件时由 `重新载入()` 换掉，见 `作品映射更新`。
    private nonisolated(unsafe) static var 已载入: 全部表?
    private static let 锁 = NSLock()

    private static var 数据: 全部表 {
        锁.lock()
        defer { 锁.unlock() }
        if let 已载入 { return 已载入 }
        let loaded = 载入(作品映射存储.当前URL)
        已载入 = loaded
        return loaded
    }

    private static func 载入(_ url: URL?) -> 全部表 {
        guard let url, let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(文件.self, from: data) else { return 全部表() }
        return 整理(file)
    }

    private static func 整理(_ file: 文件) -> 全部表 {
        var visualNovels = 视觉小说表()
        visualNovels.主条目 = file.visualNovels ?? [:]
        for (bangumi, vndb) in file.visualNovelSharedBangumi ?? [:] {
            if let id = Int(bangumi) { visualNovels.共用条目归属[id] = vndb }
        }
        visualNovels.补充条目 = file.visualNovelExtraBangumi ?? [:]
        visualNovels.错误条目 = (file.visualNovelWrongBangumi ?? [:]).mapValues(Set.init)
        var anime = 读取(file.anime, 种类: "anime")
        var manga = 读取(file.manga, 种类: "manga")
        for (kind, languages) in file.originalLanguage ?? [:] {
            var table: [Int: String] = [:]
            for (language, ids) in languages { for id in ids { table[id] = language } }
            if kind == "anime" { anime.原名语言 = table } else if kind == "manga" { manga.原名语言 = table }
        }
        for (kind, titles) in file.chineseTitles ?? [:] {
            var table: [Int: String] = [:]
            table.reserveCapacity(titles.count)
            for (id, title) in titles { if let id = Int(id) { table[id] = title } }
            if kind == "anime" { anime.中文名 = table } else if kind == "manga" { manga.中文名 = table }
        }
        return 全部表(anime: anime, manga: manga, visualNovels: visualNovels, 版本: file.version)
    }

    /// 映射文件有几 MB，在后台先读出来，免得第一次查找时卡住主线程。
    static func 预载() async {
        guard !已读好() else { return }
        await Task.detached(priority: .utility) { _ = 数据.anime.条目.count }.value
    }

    /// 已经读好时 `预载` 直接返回。正在读（锁被占用）时不在调用方（常在主线程）上等锁，当作还没读好、交给后台等。
    private static func 已读好() -> Bool {
        guard 锁.try() else { return false }
        defer { 锁.unlock() }
        return 已载入 != nil
    }

    /// 换用磁盘上现在的映射文件（下载了新的映射之后）。先在锁外读完，读的期间查找照常用旧的。
    static func 重新载入() async {
        let loaded = await Task.detached(priority: .utility) { 载入(作品映射存储.当前URL) }.value
        锁.withLock { 已载入 = loaded }
    }

    /// 正在使用的映射的版本。
    static var 版本: String? { 数据.版本 }

    /// 下载的映射文件能完整读取时返回它的版本，替换前用来检查。
    static func 验证(_ data: Data) throws -> String? {
        let file = try JSONDecoder().decode(文件.self, from: data)
        guard !file.anime.works.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return file.version
    }

    /// 视觉小说在 Bangumi 上有多个条目（不同发行版本）时，推送用的主条目；0 表示没有自己的条目。
    static func 视觉小说Bangumi主条目(_ vndbID: String) -> Int? {
        数据.visualNovels.主条目[vndbID.lowercased()]
    }

    /// 这个 Bangumi 条目被几部 VNDB 作品共用时，只有归属的那部作品能写入。
    static func 视觉小说可以写入(_ bangumiID: Int, vndbID: String) -> Bool {
        guard let owner = 数据.visualNovels.共用条目归属[bangumiID] else { return true }
        return owner == vndbID.lowercased()
    }

    /// Bangumi 条目 → VNDB作品：共用条目归属、主条目与补充条目反过来查。主条目为 0 的不算。
    static func 视觉小说Bangumi反查() -> (归属: [Int: String], 条目: [Int: [String]]) {
        let table = 数据.visualNovels
        var entries: [Int: [String]] = [:]
        for (vndb, bangumi) in table.主条目 where bangumi > 0 { entries[bangumi, default: []].append(vndb) }
        for (vndb, bangumi) in table.补充条目 where bangumi > 0 { entries[bangumi, default: []].append(vndb) }
        return (table.共用条目归属, entries)
    }

    /// vndb_id_connector.json 给这部作品配错的 Bangumi 条目（同名的另一部作品）。
    static func 视觉小说错误Bangumi条目(_ vndbID: String) -> Set<Int> {
        数据.visualNovels.错误条目[vndbID.lowercased()] ?? []
    }

    /// 对应文件里没有、从 Wikidata 补充的 Bangumi 条目。
    static func 视觉小说补充Bangumi条目(_ vndbID: String) -> Int? {
        数据.visualNovels.补充条目[vndbID.lowercased()]
    }

    private static func 读取(_ group: 文件.分组, 种类 kind: String) -> 表 {
        var table = 表()
        table.条目.reserveCapacity(group.works.count * 3 + group.attached.count)
        var keys: [String] = []
        keys.reserveCapacity(group.works.count)
        let tmdbNoWrite = Set(group.tmdbNoWrite ?? [])
        for (rowIndex, row) in group.works.enumerated() {
            // 编号为 null 时由 MAL ID（或 AniList ID）推出
            let mal = row.count > 1 ? row[1].text : nil
            let ani = row.count > 2 ? row[2].text : nil
            guard let key = row.first?.text ?? mal.map({ "mal-\(kind):\($0)" }) ?? ani.map({ "aniList-\(kind):\($0)" }) else {
                keys.append("")
                continue
            }
            keys.append(key)
            var ids: [资料库平台: String] = [:]
            for (offset, platform) in 平台顺序.enumerated() {
                guard row.count > offset + 1, let raw = row[offset + 1].text else { continue }
                if platform == .tmdb {
                    table.TMDB路径[key] = raw
                    // “tv/123/season/1”和“tv/123”是 TMDB 上的同一个条目；第二季以后不写入 TMDB
                    let parts = raw.split(separator: "/")
                    if tmdbNoWrite.contains(rowIndex) || (parts.count == 4 && parts[2] == "season" && parts[3] != "1") {
                        table.TMDB季[key] = raw
                        continue
                    }
                    let id = parts.prefix(2).joined(separator: "/")
                    ids[.tmdb] = id
                    if table.条目["tmdb|\(id)"] == nil { table.条目["tmdb|\(id)"] = 结果(键: key, 附属: false) }
                    continue
                }
                let id = platform == .annict ? Annict节点ID(raw) : raw
                ids[platform] = id
                table.条目["\(platform.rawValue)|\(id)"] = 结果(键: key, 附属: false)
            }
            table.主条目[key] = ids
        }
        for index in group.annictFolded ?? [] where keys.indices.contains(index) && !keys[index].isEmpty {
            table.Annict并入正篇.insert(keys[index])
        }
        if let series = group.series {
            for offset in stride(from: 0, to: series.count - 1, by: 2) {
                let (index, root) = (series[offset], series[offset + 1])
                guard keys.indices.contains(index), keys.indices.contains(root),
                      !keys[index].isEmpty, !keys[root].isEmpty else { continue }
                table.系列[keys[index]] = keys[root]
            }
        }
        for (malText, parts) in group.split?[资料库平台.myAnimeList.rawValue] ?? [:] {
            guard let malID = Int(malText) else { continue }
            var list: [拆分部分] = []
            for part in parts {
                guard part.count >= 3, let index = part[0].text.flatMap(Int.init), keys.indices.contains(index), !keys[index].isEmpty,
                      let episodes = part[1].text.flatMap(Int.init), let title = part[2].text else { continue }
                list.append(拆分部分(
                    键: keys[index], 集数: episodes, 标题: title,
                    罗马字: part.count > 3 ? part[3].text : nil,
                    英文: part.count > 4 ? part[4].text : nil,
                    原名语言: part.count > 5 ? part[5].text : nil
                ))
            }
            guard list.count == parts.count else { continue }
            table.MAL拆分[malID] = list
            for (offset, part) in list.enumerated() {
                let id = "\(malID)#\(offset + 1)"
                table.MAL拆分ID[part.键] = id
                table.条目["\(资料库平台.myAnimeList.rawValue)|\(id)"] = 结果(键: part.键, 附属: false)
            }
        }
        for (name, entries) in group.folded ?? [:] {
            guard let platform = 资料库平台(rawValue: name) else { continue }
            for (indexText, owner) in entries {
                guard let index = Int(indexText), keys.indices.contains(index), !keys[index].isEmpty else { continue }
                table.并入[platform, default: [:]][keys[index]] = owner
            }
        }
        if let specials = group.specials {
            for offset in stride(from: 0, to: specials.count - 1, by: 2) {
                let (index, parent) = (specials[offset], specials[offset + 1])
                guard keys.indices.contains(index), keys.indices.contains(parent),
                      !keys[index].isEmpty, !keys[parent].isEmpty, index != parent else { continue }
                table.正篇[keys[index]] = keys[parent]
                table.特别篇[keys[parent], default: []].append(keys[index])
            }
        }
        for (name, values) in group.attached {
            guard let platform = 资料库平台(rawValue: name) else { continue }
            for offset in stride(from: 0, to: values.count - 1, by: 2) {
                let index = values[offset + 1]
                guard keys.indices.contains(index), !keys[index].isEmpty else { continue }
                let id = platform == .annict ? Annict节点ID(String(values[offset])) : String(values[offset])
                // 同一个条目既是某部作品的主条目又被列为附属时，以主条目为准
                if table.条目["\(platform.rawValue)|\(id)"] == nil {
                    table.条目["\(platform.rawValue)|\(id)"] = 结果(键: keys[index], 附属: true)
                }
            }
        }
        return table
    }

    private static func 分组表(for type: 作品类型) -> 表 { type == .anime ? 数据.anime : 数据.manga }

    /// 平台上的条目属于哪部作品。
    static func 查找(_ platform: 资料库平台, 平台ID id: String, 类型 type: 作品类型) -> 结果? {
        分组表(for: type).条目["\(platform.rawValue)|\(id)"]
    }

    /// 平台条目所属作品的 MAL ID（作品以 MAL 编号时）。
    static func malID(_ platform: 资料库平台, 平台ID id: String, 类型 type: 作品类型) -> Int? {
        guard let key = 查找(platform, 平台ID: id, 类型: type)?.键, key.hasPrefix("mal-"),
              let colon = key.firstIndex(of: ":") else { return nil }
        return Int(key[key.index(after: colon)...])
    }

    /// 作品在平台上的主条目 ID，新增到该平台时使用。MAL 上和别的作品共用一个条目时是拆分条目 ID（“55357#2”）。
    static func 平台ID(_ key: String, 平台 platform: 资料库平台, 类型 type: 作品类型) -> String? {
        if platform == .myAnimeList, let id = 分组表(for: type).MAL拆分ID[key] { return id }
        return 分组表(for: type).主条目[key]?[platform]
    }

    /// MAL 把几部作品记成一个条目时，按集数顺序拆成的几部作品。
    static func MAL拆分(_ malID: Int, 类型 type: 作品类型) -> [拆分部分]? {
        分组表(for: type).MAL拆分[malID]
    }

    /// 作品在 MAL 上和别的作品共用一个条目时，它的拆分条目 ID（“55357#2”：MAL 条目 55357 的第 2 部）。
    static func MAL拆分ID(_ key: String, 类型 type: 作品类型) -> String? {
        分组表(for: type).MAL拆分ID[key]
    }

    /// 拆分条目 ID（“55357#2”）里的 MAL ID。
    static func MAL拆分条目(_ platformID: String) -> Int? {
        guard let hash = platformID.firstIndex(of: "#") else { return nil }
        return Int(platformID[..<hash])
    }

    /// 作品的 Bangumi 主条目的简体中文名。映射里有这部作品但没有中文名时为 nil。
    static func 中文名(_ key: String, 类型 type: 作品类型) -> String? {
        let table = 分组表(for: type)
        guard let id = table.主条目[key]?[.bangumi].flatMap(Int.init) else { return nil }
        return table.中文名[id]
    }

    /// 作品在 TMDB 上没有单独的条目（某部剧的第二季以后，或和别的作品共用一个条目）：返回 TMDB 上的路径。
    static func TMDB季(_ key: String) -> String? {
        分组表(for: .anime).TMDB季[key]
    }

    /// 作品在这个平台上没有自己的条目，并在别的条目里（后台审核时定的，例如 Bangumi 把 OVA 算在 TV 版里）：返回包含它的条目。
    /// 第二季以后的 TMDB 季、Annict 并入正篇的特别篇另见 `TMDB季`、`Annict并入正篇`。
    static func 并入条目(_ key: String, 平台 platform: 资料库平台, 类型 type: 作品类型) -> String? {
        分组表(for: type).并入[platform]?[key]
    }

    /// 已知各平台 ID 的作品在映射里的编号：按 MAL、AniList、Annict、Bangumi、TMDB 的顺序，只看主条目。
    static func 作品键(已知 known: [资料库平台: String], 类型 type: 作品类型) -> String? {
        for platform in 平台顺序 {
            guard let id = known[platform], let mapped = 查找(platform, 平台ID: id, 类型: type), !mapped.附属 else { continue }
            return mapped.键
        }
        return nil
    }

    /// 特别篇（OVA、总集篇等）所属的正篇。不是特别篇、或者不能确定属于哪部正篇时为 nil。
    static func 正篇(_ key: String, 类型 type: 作品类型) -> String? {
        type == .anime ? 分组表(for: type).正篇[key] : nil
    }

    /// 属于这部正篇的特别篇（按映射里的顺序）。
    static func 特别篇(_ key: String, 类型 type: 作品类型) -> [String] {
        type == .anime ? 分组表(for: type).特别篇[key] ?? [] : []
    }

    /// Annict 把这部作品（MAL 的特别篇）并在正篇的话里，Annict 上没有单独的作品。
    static func Annict并入正篇(_ key: String) -> Bool {
        分组表(for: .anime).Annict并入正篇.contains(key)
    }

    /// 原名的语言：MAL 的 ja 字段放的是原名，中国、韩国作品其实是中文、韩文。映射里没有列出的返回 nil（按来源标明的语言）。
    static func 原名语言(_ type: 作品类型, malID: Int) -> String? {
        分组表(for: type).原名语言[malID]
    }

    /// 动画所属的系列（各季、续篇）：同一系列的作品返回相同的编号，不属于任何系列时为 nil。搜索页用它把各季叠在一起。
    static func 系列(_ key: String, 类型 type: 作品类型) -> String? {
        分组表(for: type).系列[key]
    }

    /// 作品在 TMDB 上的完整路径，读取详情时使用。
    static func TMDB路径(_ key: String) -> String? {
        分组表(for: .anime).TMDB路径[key]
    }

    #if DEBUG
    /// 测试用：换掉之前的映射，结束后用 `测试用还原` 换回去。
    struct 测试用快照 { fileprivate let 表: 全部表 }

    /// 测试用：在当前的动画映射上加上作品的主条目和并入条目（后台审核时写进映射的那种），返回原来的映射。
    static func 测试用加入(
        主条目: [(键: String, ids: [资料库平台: String])] = [],
        并入: [(键: String, 平台: 资料库平台, 条目: String)] = [],
        特别篇: [(特别篇: String, 正篇: String)] = [],
        Annict并入: [String] = []
    ) -> 测试用快照 {
        锁.lock()
        defer { 锁.unlock() }
        let previous = 已载入 ?? 载入(作品映射存储.当前URL)
        var anime = previous.anime
        for (key, ids) in 主条目 {
            for (platform, id) in ids {
                anime.条目["\(platform.rawValue)|\(id)"] = 结果(键: key, 附属: false)
                anime.主条目[key, default: [:]][platform] = id
            }
        }
        for (key, platform, owner) in 并入 { anime.并入[platform, default: [:]][key] = owner }
        for (special, parent) in 特别篇 {
            anime.正篇[special] = parent
            anime.特别篇[parent, default: []].append(special)
        }
        anime.Annict并入正篇.formUnion(Annict并入)
        已载入 = 全部表(
            anime: anime,
            manga: previous.manga,
            visualNovels: previous.visualNovels,
            版本: previous.版本
        )
        return 测试用快照(表: previous)
    }

    static func 测试用还原(_ snapshot: 测试用快照) {
        锁.lock()
        已载入 = snapshot.表
        锁.unlock()
    }
    #endif

    /// Annict 的 GraphQL 节点 ID 是“Work-编号”的 Base64。
    static func Annict节点ID(_ annictID: String) -> String {
        Data("Work-\(annictID)".utf8).base64EncodedString()
    }

    /// 把 Annict 的 GraphQL 节点 ID（“Work-编号”的 Base64）还原为数字编号；本身就是数字时直接返回。
    static func Annict数字ID(节点 nodeID: String) -> Int? {
        if let id = Int(nodeID) { return id }
        guard let data = Data(base64Encoded: nodeID),
              let text = String(data: data, encoding: .utf8),
              text.hasPrefix("Work-") else { return nil }
        return Int(text.dropFirst(5))
    }

    /// 作品在 Annict 上的数字编号（用于 `https://annict.com/works/<编号>`）。
    static func Annict数字ID(_ key: String) -> Int? {
        if let node = 平台ID(key, 平台: .annict, 类型: .anime),
           let id = Annict数字ID(节点: node) {
            return id
        }
        let prefix = "annict-anime:"
        if key.hasPrefix(prefix) {
            return Annict数字ID(节点: String(key.dropFirst(prefix.count)))
        }
        return nil
    }
}
