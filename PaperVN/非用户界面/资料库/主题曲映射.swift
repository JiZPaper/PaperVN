import CryptoKit
import Foundation

/// 主题曲与 Apple Music 歌曲的对应表（PaperVNThemeSongMap.json）。由 `Tools/生成主题曲映射.sh` 预先匹配生成，
/// App 安装包里预装一份，之后静默下载更新。键是 MAL 的主题曲编号，值是日本商店里的歌曲；
/// 值为 0 表示生成时确认 Apple Music 里没有这首歌。表里没有的主题曲（新番、冷门作品）才在 App 里现场匹配。
///
/// 插入曲来自 AnisongDB，只收录找到了 Apple Music 歌曲的：`inserts` 按作品（MAL ID）列出插入曲的键，
/// 键是 AnisongDB 歌曲编号的相反数，和 `songs` 里的键对应。
///
/// 文件格式：`{"version": "20261031-…", "format": 1, "songs": {"16132": [曲目编号, 歌手编号, "歌名", "歌手", "封面地址"], "21189": 0, "-11014": […]},
/// "inserts": {"9253": [-11014]}, "added": {"-9000000001": "op"}, "display": {"-9000000001": {"title": …}}}`。
/// Apple Music 没有原版、放宽标准配上的歌，歌曲数组后面多近似原因、动画里实际的歌名和歌手（旧版 App 不读）。
/// added 是数据维护添加的歌曲（MAL 和 AnisongDB 都没有）的种类，display 是 Apple Music 里没有时用户填写的歌曲信息；
/// 映射由服务器维护，后台的修改直接写进映射，App 只读映射本身，没有单独的覆盖列表
/// （服务器的 `/library-matches/theme-song-overrides` 只留给旧版 App）。
nonisolated enum 主题曲映射 {
    /// 近似版本的原因，App 里的标签按它显示（剪辑版本、其他阵容、其他版本）。翻唱、现场版听起来不一样，不算近似，不会配上。
    enum 近似原因: String, Sendable {
        case 剪辑版本 = "short"
        case 其他阵容 = "lineup"
        case 其他版本 = "version"
    }

    enum 条目: Sendable {
        case 歌曲(AppleMusic主题曲匹配.候选)
        /// 生成映射时确认 Apple Music 里没有。
        case 无
    }

    private struct 文件: Decodable {
        let version: String
        let songs: [String: 值]
        let inserts: [String: [Int]]?
        let added: [String: String]?
        let display: [String: 显示信息内容]?

        enum 值: Decodable {
            /// 地区：只在日本以外上架的歌（比如只在中国大陆上架的国产动画歌曲）所在的商店，日本有的不写
            case 歌曲(trackId: Int, artistId: Int?, 歌名: String, 歌手: String, 封面: String?, 近似: String?, 正确歌名: String?, 正确歌手: String?, 地区: String?)
            case 无

            init(from decoder: Decoder) throws {
                if let number = try? decoder.singleValueContainer().decode(Int.self), number == 0 {
                    self = .无
                    return
                }
                var container = try decoder.unkeyedContainer()
                let trackId = try container.decode(Int.self)
                let artistId = try container.decodeNil() ? nil : try container.decode(Int.self)
                self = .歌曲(
                    trackId: trackId, artistId: artistId,
                    歌名: try container.decode(String.self), 歌手: try container.decode(String.self),
                    封面: try container.decodeIfPresent(String.self),
                    近似: container.isAtEnd ? nil : try container.decodeIfPresent(String.self),
                    正确歌名: container.isAtEnd ? nil : try container.decodeIfPresent(String.self),
                    正确歌手: container.isAtEnd ? nil : try container.decodeIfPresent(String.self),
                    地区: container.isAtEnd ? nil : try container.decodeIfPresent(String.self)
                )
            }
        }
    }

    /// Apple Music 里没有时用户填写、经审核的歌曲信息，显示在详情页。
    struct 显示信息内容: Decodable, Sendable {
        let title: String
        let artist: String
        let album: String?
        let episodes: String?
    }

    private struct 表: Sendable {
        let 版本: String?
        let 条目: [Int: 条目]
        var 插入曲: [Int: [Int]] = [:]
        var 近似: [Int: 近似原因] = [:]
        var 正确: [Int: 正确信息] = [:]
        var 添加种类: [Int: 动画主题曲.种类] = [:]
        var 显示信息: [Int: 显示信息内容] = [:]
    }

    private static let 锁 = NSLock()
    nonisolated(unsafe) private static var 已载入: 表?
    /// 动画里实际用的版本。映射只为其他阵容、其他版本写这一项；片头曲、片尾曲没写时用 MAL 的。
    struct 正确信息: Sendable {
        let 歌名: String?
        let 歌手: String?
    }

    static func 查找正确信息(_ 主题曲编号: Int) -> 正确信息? { 数据.正确[主题曲编号] }

    /// 这首歌配上的是不是近似版本。
    static func 查找近似原因(_ 主题曲编号: Int) -> 近似原因? { 数据.近似[主题曲编号] }

    /// 用户填写的、不在 Apple Music 里的歌曲信息。
    static func 显示信息(_ 主题曲编号: Int) -> 显示信息内容? { 数据.显示信息[主题曲编号] }

    /// 数据维护添加的歌曲的种类。
    private static func 添加种类(_ 主题曲编号: Int) -> 动画主题曲.种类? { 数据.添加种类[主题曲编号] }

    private static var 数据: 表 {
        锁.lock()
        defer { 锁.unlock() }
        if let 已载入 { return 已载入 }
        let loaded = 载入(主题曲映射存储.当前URL)
        已载入 = loaded
        return loaded
    }

    private static func 载入(_ url: URL?) -> 表 {
        guard let url, let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(文件.self, from: data) else { return 表(版本: nil, 条目: [:]) }
        var entries: [Int: 条目] = [:]
        entries.reserveCapacity(file.songs.count)
        var approximate: [Int: 近似原因] = [:]
        var correct: [Int: 正确信息] = [:]
        for (key, value) in file.songs {
            guard let id = Int(key) else { continue }
            entries[id] = 转换(value)
            if case let .歌曲(_, _, _, _, _, reason?, title, artist, _) = value {
                approximate[id] = 近似原因(rawValue: reason) ?? .其他版本
                if title != nil || artist != nil { correct[id] = 正确信息(歌名: title, 歌手: artist) }
            }
        }
        var inserts: [Int: [Int]] = [:]
        for (key, ids) in file.inserts ?? [:] {
            if let malID = Int(key) { inserts[malID] = ids }
        }
        var added: [Int: 动画主题曲.种类] = [:]
        for (key, kind) in file.added ?? [:] {
            if let id = Int(key), let kind = 动画主题曲.种类(rawValue: kind) { added[id] = kind }
        }
        var display: [Int: 显示信息内容] = [:]
        for (key, info) in file.display ?? [:] {
            if let id = Int(key) { display[id] = info }
        }
        return 表(版本: file.version, 条目: entries, 插入曲: inserts, 近似: approximate, 正确: correct, 添加种类: added, 显示信息: display)
    }

    /// 只接受两个小写字母的地区代码，其余一律用日本商店。
    private static func 商店地区(_ region: String?) -> String {
        guard let region, region.count == 2, region.allSatisfy({ ("a"..."z").contains($0) }) else { return "jp" }
        return region
    }

    private static func 转换(_ value: 文件.值) -> 条目 {
        switch value {
        case .无:
            .无
        case let .歌曲(trackId, artistId, title, artist, artwork, _, _, _, region):
            .歌曲(.init(
                trackId: trackId, artistId: artistId, 曲名: title, 歌手: artist, 专辑: "", 发行日期: "", 可播放: true,
                封面: artwork.flatMap(URL.init(string:)),
                // 日本商店没有的歌用它上架的地区，否则网页和 App 都打不开
                链接: URL(string: "https://music.apple.com/\(Self.商店地区(region))/song/\(trackId)")
            ))
        }
    }

    /// nil 表示映射里没有这首主题曲，需要现场匹配。
    static func 查找(_ 主题曲编号: Int) -> 条目? { 数据.条目[主题曲编号] }

    static var 版本: String? { 数据.版本 }

    /// 这部作品在映射里的插入曲（都在 Apple Music 里找到了），按 AnisongDB 的顺序，用户添加的在最前。名称先用日本商店的写法，界面显示的也是它。
    static func 插入曲(malID: Int) -> [动画主题曲] {
        let listed = 数据.插入曲[malID] ?? []
        // 用户添加的排在最前：卡片只列前几首，排在最后会被收进“查看全部”，采纳后像是没加上
        let ordered = listed.filter { 添加种类($0) != nil } + listed.filter { 添加种类($0) == nil }
        return ordered.compactMap { key in
            if let display = 显示信息(key) {
                return 动画主题曲(插入曲编号: -key, 标题: display.title, 歌手: display.artist, 别名: [], 种类: 添加种类(key) ?? .插入曲, 话数: display.episodes)
            }
            guard case .歌曲(let item)? = 查找(key) else { return nil }
            return 动画主题曲(插入曲编号: -key, 标题: item.曲名, 歌手: item.歌手, 别名: [], 种类: 添加种类(key) ?? .插入曲)
        }
    }

    /// 映射里已有的结果，交给 `AppleMusic主题曲匹配`：有歌曲的给歌曲，确认没有的给 nil，不在映射里的不放进来。
    static func 已知结果(_ 歌曲: [动画主题曲]) -> [Int: AppleMusic主题曲匹配.候选?] {
        var known: [Int: AppleMusic主题曲匹配.候选?] = [:]
        for song in 歌曲 {
            switch 查找(song.id) {
            case .歌曲(let item)?: known[song.id] = .some(item)
            case .无?: known[song.id] = .some(nil)
            case nil: break
            }
        }
        return known
    }

    /// 下载了新的映射之后换用，并通知已经打开的详情页刷新主题曲。
    static func 重新载入() async {
        let loaded = await Task.detached(priority: .utility) { 载入(主题曲映射存储.当前URL) }.value
        锁.withLock { 已载入 = loaded }
        NotificationCenter.default.post(name: 映射已更新通知, object: nil)
    }

    /// 换用了新下载的映射后发出（后台的修改直接写进映射，采纳后静默下载）。
    static let 映射已更新通知 = Notification.Name("PaperVNThemeSongMapDidChange")

    /// 下载的映射能完整读取时返回它的版本。
    static func 验证(_ data: Data) throws -> String {
        let file = try JSONDecoder().decode(文件.self, from: data)
        guard !file.songs.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return file.version
    }
}

/// 版本规则和作品映射相同（“构建日期-内容摘要”），下载的更新放在 Application Support。
nonisolated enum 主题曲映射存储 {
    static let 文件名 = "PaperVNThemeSongMap.json"

    static var 目录: URL {
        URL.applicationSupportDirectory.appending(path: "PaperVNThemeSongMap", directoryHint: .isDirectory)
    }

    static var 下载URL: URL { 目录.appending(path: 文件名) }

    /// 旧版下载的后台人工匹配缓存：后台的修改已经直接写进映射，不再使用。
    static var 旧人工匹配URL: URL { 目录.appending(path: "PaperVNThemeSongOverrides.json") }

    static var 内置URL: URL? { Bundle.main.url(forResource: "PaperVNThemeSongMap", withExtension: "json") }

    static var 当前URL: URL? {
        guard let 下载 = 作品映射存储.版本(of: 下载URL) else { return 内置URL }
        guard let 内置URL, let 内置 = 作品映射存储.版本(of: 内置URL) else { return 下载URL }
        return 作品映射存储.比内置的新(下载, 内置: 内置) ? 下载URL : 内置URL
    }

    /// App 更新后内置的映射不比下载的旧时，删掉不再使用的下载文件。
    static func 清理过期的下载() async {
        try? FileManager.default.removeItem(at: 旧人工匹配URL)
        if UserDefaults.standard.object(forKey: "themeSongOverrides.etag") != nil {
            await MainActor.run {
                UserDefaults.standard.removeObject(forKey: "themeSongOverrides.etag")
            }
        }
        guard FileManager.default.fileExists(atPath: 下载URL.path), 当前URL != 下载URL else { return }
        try? FileManager.default.removeItem(at: 下载URL)
    }
}

/// 主题曲映射的静默更新：启动和回到前台时检查清单（`https://papervn.jizpaper.com/themesongs/manifest.json`，
/// 由服务器上的 theme-song-map.mjs 发布，后台每次修改都会发布新版本；最多每 10 分钟检查一次），有新版本就下载、解压、核对摘要、确认能完整读取后换用。
/// 文件只有一两 MB，不需要后台下载会话；下载没完成时下次检查重新下载。不显示任何界面。
actor 主题曲映射更新 {
    static let shared = 主题曲映射更新()
    static let 支持的结构版本 = 1
    static var 清单地址: URL {
        #if DEBUG
        // 调试用：-ThemeSongMapManifestURL <地址> 改用本机的测试清单，并且每次启动都检查
        if let value = UserDefaults.standard.string(forKey: "ThemeSongMapManifestURL"), let url = URL(string: value) { return url }
        #endif
        return URL(string: "https://papervn.jizpaper.com/themesongs/manifest.json")!
    }
    /// 后台的修改直接写进映射，所以检查得比较勤：清单只有几百字节，映射内容变了才下载。
    private static let 检查间隔: TimeInterval = 10 * 60
    private static let 上次检查键 = "themeSongMapUpdate.lastCheck"

    private var 正在检查 = false

    func 检查更新() async {
        guard !正在检查 else { return }
        正在检查 = true
        defer { 正在检查 = false }
        await 主题曲映射存储.清理过期的下载()
        // 在这里（不在主线程）先读入映射，打开详情页时不用等
        _ = 主题曲映射.版本

        let defaults = UserDefaults.standard
        var ignoresInterval = false
        #if DEBUG
        ignoresInterval = defaults.string(forKey: "ThemeSongMapManifestURL") != nil
        #endif
        if !ignoresInterval, let last = defaults.object(forKey: Self.上次检查键) as? Date,
           Date().timeIntervalSince(last) < Self.检查间隔 {
            return
        }
        await MainActor.run {
            UserDefaults.standard.set(Date(), forKey: Self.上次检查键)
        }

        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: Self.清单地址, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let manifest = try? JSONDecoder().decode(作品映射清单.self, from: data),
              manifest.format == Self.支持的结构版本,
              manifest.file.wholeMatch(of: /PaperVNThemeSongMap-[A-Za-z0-9-]+\.json\.deflate/) != nil,
              manifest.sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil else { return }
        if let current = 主题曲映射存储.当前URL.flatMap(作品映射存储.版本(of:)),
           !作品映射存储.比内置的新(manifest.version, 内置: current) {
            return
        }

        let fileURL = Self.清单地址.deletingLastPathComponent().appending(path: manifest.file)
        guard let (compressed, fileResponse) = try? await session.data(from: fileURL),
              (fileResponse as? HTTPURLResponse)?.statusCode == 200,
              let json = try? (compressed as NSData).decompressed(using: .zlib) as Data,
              SHA256.hash(data: json).map({ String(format: "%02x", $0) }).joined() == manifest.sha256,
              (try? 主题曲映射.验证(json)) == manifest.version else { return }
        do {
            var directory = 主题曲映射存储.目录
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            try json.write(to: 主题曲映射存储.下载URL, options: .atomic)
        } catch {
            return
        }
        await 主题曲映射.重新载入()
    }
}
