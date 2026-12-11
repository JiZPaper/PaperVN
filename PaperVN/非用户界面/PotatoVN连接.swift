import Combine
import CryptoKit
import Foundation
import OSLog
import Security

/// PotatoVN 同步服务器（GalgameManager.Server，用户自己部署在局域网或公网）返回的数据。
/// 接口没有文档，字段照 GoldenPotato137/PotatoVN 的 GalgameManager.Server 源码（ASP.NET Core，JSON 是小驼峰）。
nonisolated enum PotatoVN接口 {
    struct 服务器信息: Decodable, Sendable {
        let defaultLoginEnable: Bool?
        let serverVersion: String?
    }

    struct 用户: Codable, Sendable {
        let id: Int
        let userName: String
        let userDisplayName: String?
        let lastGalChangedTimeStamp: Int64?
    }

    struct 登录响应: Decodable, Sendable {
        let user: 用户
        let token: String
        /// JWT 过期时间（Unix 秒）
        let expire: Int64
    }

    struct 分页<Item: Decodable & Sendable>: Decodable, Sendable {
        let pageCnt: Int
        let items: [Item]
    }

    struct 游玩记录: Codable, Hashable, Sendable {
        /// 游玩那一天 0 点（PotatoVN 所在电脑的时区）的 Unix 秒
        let dateTimeStamp: Int64
        let minute: Int
    }

    struct 游戏: Decodable, Sendable {
        let id: Int
        let bgmId: String?
        let vndbId: String?
        let name: String?
        let cnName: String?
        /// PlayType：0 无、1 在玩、2 玩过、3 搁置、4 抛弃、5 想玩（枚举按整数序列化）
        let playType: Int?
        /// 我的评分，0 表示没有评分
        let myRate: Int?
        let playTime: [游玩记录]?
    }

    struct 已删除游戏: Decodable, Sendable {
        let galgameId: Int
    }
}

nonisolated enum PotatoVN错误: LocalizedError {
    case 地址无效
    case 需要HTTPS
    case 不允许密码登录
    case 用户名或密码不正确
    case 登录已过期
    case 无效响应
    case 服务器错误(Int)
    case 无法连接(String)

    var errorDescription: String? {
        switch self {
        case .地址无效: String(localized: "服务器地址无效。")
        case .需要HTTPS: String(localized: "使用域名连接时需要HTTPS。在本地网络中，可以使用IP地址或以“.local”结尾的名称。")
        case .不允许密码登录: String(localized: "此服务器不允许使用用户名和密码登录。")
        case .用户名或密码不正确: String(localized: "用户名或密码不正确。")
        case .登录已过期: String(localized: "登录已过期。请重新登录PotatoVN。")
        case .无效响应: String(localized: "此服务器不是PotatoVN同步服务器，或版本不受支持。")
        case let .服务器错误(code): String(localized: "PotatoVN服务器返回了错误（\(code)）。")
        case let .无法连接(message): message
        }
    }
}

/// PotatoVN连接：读取 PotatoVN 同步服务器中每部游戏每天的游玩时长，以“PotatoVN”为来源传入 Paper账户的游玩路径。
/// 连接信息只在这台设备上（令牌在钥匙串中），读到的数据随 Paper账户在所有设备上显示。
/// PotatoVN 只按天记录，传入后整体替换 Paper账户中 PotatoVN 来源的记录，所以在 PotatoVN 中删掉的也会删掉。
@MainActor
final class PotatoVN连接: ObservableObject {
    static let shared = PotatoVN连接()

    nonisolated struct 连接信息: Codable, Equatable, Sendable {
        var 服务器: URL
        var 用户名: String
        var 显示名称: String?
        /// 连接时登录的 Paper账户。换了账户就不再传入，免得把数据传到别人的账户。
        var paperAccountID: String
    }

    /// 本机保存的 PotatoVN 游戏和游玩记录，下次只读取有改动的游戏。
    nonisolated struct 本地缓存: Codable, Sendable {
        nonisolated struct 游戏记录: Codable, Hashable, Sendable {
            var vndbId: String?
            var bgmId: String?
            var 名称: String?
            var 中文名: String?
            var 状态: Int?
            var 评分: Int?
            var playTime: [PotatoVN接口.游玩记录]
        }

        /// 缓存格式改变时加一，旧格式的缓存作废、全部重新读取（版本 2 起记录名称、状态和评分）。
        static let 当前版本 = 2
        var 版本: Int?

        var 服务器: URL
        var 用户ID: Int
        /// PotatoVN 用户的 lastGalChangedTimeStamp，没变就不用再读取游戏。
        var 更改时间: Int64
        var 游戏: [Int: 游戏记录]
        var 已传入摘要: String?
    }

    private static let logger = Logger(subsystem: "com.jizpaper.PaperVN", category: "PotatoVN")
    private static let 信息键 = "potatoVNConnection"
    private static let 上次同步键 = "potatoVNLastSync"
    private static let 自动同步间隔: TimeInterval = 10 * 60
    static let 来源 = "potatovn"

    @Published private(set) var 信息: 连接信息?
    @Published private(set) var 正在同步 = false
    @Published private(set) var 正在登录 = false
    @Published private(set) var 登录已过期 = false
    @Published private(set) var 上次同步: Date?
    @Published private(set) var 错误: String?

    private var 同步任务: Task<Void, Never>?

    private init() {
        信息 = UserDefaults.standard.data(forKey: Self.信息键).flatMap { try? JSONDecoder().decode(连接信息.self, from: $0) }
        上次同步 = UserDefaults.standard.object(forKey: Self.上次同步键) as? Date
    }


    var 已连接: Bool { 信息 != nil }

    /// 登录了 Paper账户才能使用（游玩时长传入 Paper账户）。
    static var Paper账户已登录: Bool { PaperAccount账户.shared.isLoggedIn }

    // MARK: 连接与断开

    /// 输入的地址：没写 http(s):// 时补上 http://，去掉末尾的斜杠。
    nonisolated static func 规范地址(_ text: String) throws -> URL {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.lowercased().hasPrefix("http://") && !value.lowercased().hasPrefix("https://") {
            value = "http://" + value
        }
        while value.hasSuffix("/") { value.removeLast() }
        guard let url = URL(string: value), let host = url.host(), !host.isEmpty,
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.query == nil, url.fragment == nil else { throw PotatoVN错误.地址无效 }
        return url
    }

    /// App Transport Security 只放行局域网的明文连接：IP 地址、不带点的名称和 .local。
    nonisolated static func 允许明文(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if !host.contains(".") || host.hasSuffix(".local") || host.hasSuffix(".local.") { return true }
        var v4 = in_addr(), v6 = in6_addr()
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return inet_pton(AF_INET, bare, &v4) == 1 || inet_pton(AF_INET6, bare, &v6) == 1
    }

    func 登录(服务器 serverText: String, 用户名 username: String, 密码 password: String) async throws {
        guard let accountID = PaperAccount账户.shared.资料?.id else { throw PaperAccount错误.登录已过期 }
        正在登录 = true
        defer { 正在登录 = false }
        let server = try Self.规范地址(serverText)
        if server.scheme?.lowercased() == "http", !Self.允许明文(server) { throw PotatoVN错误.需要HTTPS }

        let info = try await Self.请求(PotatoVN接口.服务器信息.self, 服务器: server, 路径: "server/info")
        if info.defaultLoginEnable == false { throw PotatoVN错误.不允许密码登录 }

        let body = try JSONEncoder().encode(["userName": username, "password": password])
        let response: PotatoVN接口.登录响应
        do {
            response = try await Self.请求(PotatoVN接口.登录响应.self, 服务器: server, 路径: "user/session", 方法: "POST", 内容: body)
        } catch PotatoVN错误.服务器错误(400) {
            throw PotatoVN错误.用户名或密码不正确
        }

        // 换了服务器或用户：本机缓存作废
        if let old = 信息, old.服务器 != server || old.用户名.lowercased() != username.lowercased() {
            Self.删除缓存(old)
        }
        try 令牌存储.保存(.init(token: response.token, expire: response.expire))
        let value = 连接信息(
            服务器: server, 用户名: response.user.userName,
            显示名称: response.user.userDisplayName, paperAccountID: accountID
        )
        保存信息(value)
        登录已过期 = false
        错误 = nil
        await PaperVNSync中心.shared.同步PotatoVN()
    }

    /// 断开后不再读取 PotatoVN，已传入 Paper账户的游玩路径保留。退出 Paper账户时也会断开。
    func 断开连接() {
        同步任务?.cancel()
        同步任务 = nil
        if let 信息 { Self.删除缓存(信息) }
        令牌存储.删除()
        保存信息(nil)
        UserDefaults.standard.removeObject(forKey: Self.上次同步键)
        上次同步 = nil
        登录已过期 = false
        错误 = nil
    }

    private func 保存信息(_ value: 连接信息?) {
        信息 = value
        if let value, let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: Self.信息键)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.信息键)
        }
    }

    // MARK: 同步

    /// 打开游玩路径时调用：距离上次同步超过 10 分钟才在后台读取。
    func 需要时同步() {
        guard 信息 != nil, !登录已过期, 同步任务 == nil else { return }
        if let 上次同步, Date.now.timeIntervalSince(上次同步) < Self.自动同步间隔 { return }
        // 和资料库同步走同一个入口：同时更新可以添加的作品和缺失的作品
        Task { await PaperVNSync中心.shared.同步PotatoVN() }
    }

    func 同步() async {
        if let 同步任务 {
            await 同步任务.value
            return
        }
        let task = Task { await 执行同步() }
        同步任务 = task
        await task.value
        同步任务 = nil
    }

    private func 执行同步() async {
        guard let info = 信息 else { return }
        let account = PaperAccount账户.shared
        guard account.isLoggedIn, account.资料?.id == info.paperAccountID else { return }
        正在同步 = true
        defer { 正在同步 = false }
        do {
            let token = try await 有效令牌(info)
            var current = try await Self.读取更新(服务器: info.服务器, 令牌: token, 缓存: Self.读取缓存(info))

            let days = Self.按天记录(current)
            let digest = Self.摘要(days)
            if current.已传入摘要 != digest {
                let changed = try await account.替换按天游玩记录(来源: Self.来源, days)
                current.已传入摘要 = digest
                if changed { await 游玩路径中心.shared.刷新(强制: true) }
            }
            Self.保存缓存(current, info)
            上次同步 = .now
            UserDefaults.standard.set(Date.now, forKey: Self.上次同步键)
            错误 = nil
        } catch PotatoVN错误.登录已过期 {
            登录已过期 = true
            错误 = PotatoVN错误.登录已过期.localizedDescription
        } catch is CancellationError {
        } catch {
            错误 = error.localizedDescription
            Self.logger.error("PotatoVN sync failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 读取上次之后有改动的游戏和删除的游戏，更新本机缓存。没有缓存或换了用户时全部读取。
    nonisolated static func 读取更新(服务器 server: URL, 令牌 token: String, 缓存 cache: 本地缓存?) async throws -> 本地缓存 {
        let me = try await 请求(
            PotatoVN接口.用户.self, 服务器: server, 路径: "user/me",
            查询: [URLQueryItem(name: "withAvatar", value: "false")], 令牌: token
        )
        let cache = cache?.用户ID == me.id && cache?.服务器 == server && cache?.版本 == 本地缓存.当前版本 ? cache : nil
        let changedAt = me.lastGalChangedTimeStamp ?? 0
        var current = cache ?? 本地缓存(版本: 本地缓存.当前版本, 服务器: server, 用户ID: me.id, 更改时间: -1, 游戏: [:])
        guard current.更改时间 != changedAt else { return current }
        // 接口返回“更改时间严格晚于 timestamp”的游戏；往前多读一秒，同一秒内的改动也不会漏
        let since = cache == nil ? 0 : max(0, current.更改时间 - 1)
        let games: [PotatoVN接口.游戏] = try await 全部分页(服务器: server, 路径: "galgame", since: since, 令牌: token)
        for game in games {
            current.游戏[game.id] = .init(
                vndbId: game.vndbId, bgmId: game.bgmId,
                名称: game.name, 中文名: game.cnName, 状态: game.playType, 评分: game.myRate,
                playTime: game.playTime ?? []
            )
        }
        if cache != nil {
            let deleted: [PotatoVN接口.已删除游戏] = try await 全部分页(服务器: server, 路径: "galgame/deleted", since: since, 令牌: token)
            for item in deleted { current.游戏[item.galgameId] = nil }
        }
        current.更改时间 = changedAt
        return current
    }

    /// JWT 一个月过期；剩不到 7 天时换一个新的。
    private func 有效令牌(_ info: 连接信息) async throws -> String {
        guard let stored = 令牌存储.读取() else { throw PotatoVN错误.登录已过期 }
        let now = Int64(Date.now.timeIntervalSince1970)
        if stored.expire > 0, stored.expire <= now { throw PotatoVN错误.登录已过期 }
        guard stored.expire > 0, stored.expire - now < 7 * 86400 else { return stored.token }
        do {
            let refreshed = try await Self.请求(PotatoVN接口.登录响应.self, 服务器: info.服务器, 路径: "user/session/refresh", 令牌: stored.token)
            try 令牌存储.保存(.init(token: refreshed.token, expire: refreshed.expire))
            return refreshed.token
        } catch PotatoVN错误.登录已过期 {
            throw PotatoVN错误.登录已过期
        } catch {
            // 暂时换不了也先用旧的，还没过期
            return stored.token
        }
    }

    /// 本机缓存的 PotatoVN 游戏（按 PotatoVN 的游戏编号），PaperVN Sync 用来找出可以添加和缺失的作品。没有连接时为 nil。
    func 已读取的游戏() -> [Int: 本地缓存.游戏记录]? {
        guard let 信息 else { return nil }
        return Self.读取缓存(信息)?.游戏
    }

    // MARK: 转换

    /// VNDB编号可能是“17”或“v17”；没有时用 Bangumi 条目反查（只取能唯一确定的）。
    nonisolated static func VNDB编号(vndbId: String?, bgmId: String?, 反查 lookup: (归属: [Int: String], 条目: [Int: [String]])) -> String? {
        if let raw = vndbId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty {
            let digits = raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
            if let number = Int(digits), number > 0 { return "v\(number)" }
        }
        if let bgm = bgmId.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) {
            if let owner = lookup.归属[bgm] { return owner }
            if let entries = lookup.条目[bgm], entries.count == 1 { return entries[0] }
        }
        return nil
    }

    /// PotatoVN 存的是电脑时区的 0 点。加半天再取日期，两边时区不同（相差不到 12 小时）也落在同一天。
    nonisolated static func 日期文本(_ timestamp: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp) + 12 * 3600)
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    nonisolated static func 按天记录(_ cache: 本地缓存) -> [(vn: String, date: String, seconds: Int)] {
        let lookup = 作品映射.视觉小说Bangumi反查()
        var totals: [String: [String: Int]] = [:]
        for game in cache.游戏.values {
            guard let vn = VNDB编号(vndbId: game.vndbId, bgmId: game.bgmId, 反查: lookup) else { continue }
            for log in game.playTime where log.minute > 0 {
                totals[vn, default: [:]][日期文本(log.dateTimeStamp), default: 0] += log.minute * 60
            }
        }
        let today = 日期文本(Int64(Date.now.timeIntervalSince1970) - 12 * 3600)
        return totals.flatMap { vn, days in
            days.compactMap { date, seconds in
                // 电脑时间不对时可能有未来的日期，服务器不收
                guard date >= "1990-01-01", date <= today else { return nil }
                return (vn: vn, date: date, seconds: min(seconds, 86400))
            }
        }
        .sorted { ($0.vn, $0.date) < ($1.vn, $1.date) }
    }

    nonisolated private static func 摘要(_ days: [(vn: String, date: String, seconds: Int)]) -> String {
        let text = days.map { "\($0.vn)|\($0.date)|\($0.seconds)" }.joined(separator: "\n")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: 网络

    nonisolated private static func 全部分页<Item: Decodable & Sendable>(
        服务器 server: URL, 路径 path: String, since: Int64, 令牌 token: String
    ) async throws -> [Item] {
        var result: [Item] = []
        var page = 0
        while true {
            try Task.checkCancellation()
            let value = try await 请求(
                PotatoVN接口.分页<Item>.self, 服务器: server, 路径: path,
                查询: [
                    URLQueryItem(name: "timestamp", value: String(since)),
                    URLQueryItem(name: "pageIndex", value: String(page)),
                    URLQueryItem(name: "pageSize", value: "50"),
                ],
                令牌: token
            )
            result += value.items
            page += 1
            if page >= value.pageCnt || value.items.isEmpty || page > 2000 { break }
        }
        return result
    }

    nonisolated private static let 会话: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    nonisolated static func 请求<T: Decodable>(
        _ type: T.Type,
        服务器 server: URL,
        路径 path: String,
        方法 method: String = "GET",
        查询 query: [URLQueryItem] = [],
        内容 body: Data? = nil,
        令牌 token: String? = nil
    ) async throws -> T {
        var url = server.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await 资料库同步请求.发送(允许: method == "GET" && path != "user/session/refresh") {
                try await 会话.data(for: request)
            }
        } catch let error as URLError {
            if error.code == .appTransportSecurityRequiresSecureConnection { throw PotatoVN错误.需要HTTPS }
            if error.code == .cancelled { throw CancellationError() }
            throw PotatoVN错误.无法连接(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw PotatoVN错误.无效响应 }
        if http.statusCode == 401, token != nil { throw PotatoVN错误.登录已过期 }
        guard (200..<300).contains(http.statusCode) else { throw PotatoVN错误.服务器错误(http.statusCode) }
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw PotatoVN错误.无效响应 }
        return value
    }

    // MARK: 本地存储

    nonisolated private static func 缓存地址(_ info: 连接信息) -> URL {
        let key = SHA256.hash(data: Data("\(info.paperAccountID)|\(info.服务器.absoluteString)|\(info.用户名.lowercased())".utf8))
            .prefix(12).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory
            .appending(path: "PotatoVN", directoryHint: .isDirectory)
            .appending(path: "\(key).json")
    }

    nonisolated private static func 读取缓存(_ info: 连接信息) -> 本地缓存? {
        guard let data = try? Data(contentsOf: 缓存地址(info)),
              let value = try? JSONDecoder().decode(本地缓存.self, from: data),
              value.服务器 == info.服务器 else { return nil }
        return value
    }

    nonisolated private static func 保存缓存(_ cache: 本地缓存, _ info: 连接信息) {
        let url = 缓存地址(info)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    nonisolated private static func 删除缓存(_ info: 连接信息) {
        try? FileManager.default.removeItem(at: 缓存地址(info))
    }

    nonisolated private enum 令牌存储 {
        struct 令牌: Codable { let token: String; let expire: Int64 }

        private static let store = 钥匙串凭据存储<令牌>(service: "com.jizpaper.PaperVN.PotatoVN")

        static func 读取() -> 令牌? {
            try? store.read()
        }

        static func 保存(_ value: 令牌) throws {
            do {
                try store.save(value)
            } catch let 平台账户错误.keychain(status) {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            }
        }

        static func 删除() {
            store.delete()
        }
    }
}
