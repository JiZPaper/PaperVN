import Combine
import Foundation
import SwiftUI

/// 旧版视觉小说评分设置，只用于迁移到 `评分设置`。
enum 评分数据来源: String, CaseIterable, Identifiable {
    static let 设置键 = "visualNovelRatingSource"

    case combined
    case vndb
    case bangumi

    var id: Self { self }

    var title: String {
        switch self {
        case .combined: return String(localized: "综合")
        case .vndb: return "VNDB"
        case .bangumi: return String(localized: "Bangumi番组计划")
        }
    }

    static var current: Self {
        guard let rawValue = UserDefaults.standard.string(forKey: 设置键),
              let value = Self(rawValue: rawValue) else { return .combined }
        return value
    }
}

enum 评论数据来源: String, CaseIterable, Identifiable {
    static let 设置键 = "visualNovelCommentSource"

    case combined
    case bangumi
    case steam

    var id: Self { self }

    var title: String {
        switch self {
        case .combined: return String(localized: "综合")
        case .bangumi: return String(localized: "Bangumi番组计划")
        case .steam: return "Steam"
        }
    }

    static var current: Self {
        guard let rawValue = UserDefaults.standard.string(forKey: 设置键),
              let value = Self(rawValue: rawValue) else { return .combined }
        return value
    }
}

enum Steam评论语言: String, CaseIterable, Identifiable, Codable, Sendable {
    static let 设置键 = "steamReviewLanguages"

    case japanese
    case simplifiedChinese = "schinese"
    case traditionalChinese = "tchinese"
    case korean = "koreana"
    case english

    var id: Self { self }

    var title: String {
        switch self {
        case .japanese: return String(localized: "日语")
        case .simplifiedChinese: return String(localized: "简体中文")
        case .traditionalChinese: return String(localized: "繁体中文")
        case .korean: return String(localized: "韩语")
        case .english: return String(localized: "英语")
        }
    }

    static var selected: Set<Self> {
        guard UserDefaults.standard.object(forKey: 设置键) != nil else {
            return Set(allCases)
        }
        let values = UserDefaults.standard.string(forKey: 设置键)?
            .split(separator: ",")
            .compactMap { Self(rawValue: String($0)) } ?? []
        return Set(values)
    }

    static func save(_ values: Set<Self>) {
        let ordered = allCases.filter(values.contains).map(\.rawValue)
        UserDefaults.standard.set(ordered.joined(separator: ","), forKey: 设置键)
    }
}

nonisolated struct 视觉小说外部ID: Hashable, Sendable {
    let bangumiIDs: [Int]
    let steamIDs: [Int]

    var cacheIdentity: String {
        let bangumi = bangumiIDs.sorted().map(String.init).joined(separator: ",")
        let steam = steamIDs.sorted().map(String.init).joined(separator: ",")
        return "bangumi:\(bangumi)|steam:\(steam)"
    }
}

private nonisolated struct 视觉小说外部ID文件: Decodable {
    struct 条目: Decodable {
        let steam: String
        let bangumi: String
        let vndb: String
    }

    let entries: [条目]
}

nonisolated final class 视觉小说外部ID目录: @unchecked Sendable {
    static let shared = 视觉小说外部ID目录()

    private final class 存储表: Sendable {
        let values: [String: 视觉小说外部ID]
        let vndbByBangumi: [Int: [String]]

        init(values: [String: 视觉小说外部ID], vndbByBangumi: [Int: [String]]) {
            self.values = values
            self.vndbByBangumi = vndbByBangumi
        }
    }

    private let lock = NSLock()
    private var loaded: 存储表?
    private let bundle: Bundle

    private init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    /// 8.9 MB 的对照表在应用启动时后台预读，避免首次打开视觉小说详情页在主线程同步解码。
    static func 预载() async {
        guard !shared.isLoaded else { return }
        await Task.detached(priority: .utility) {
            _ = shared.table
        }.value
    }

    private var isLoaded: Bool {
        guard lock.try() else { return false }
        defer { lock.unlock() }
        return loaded != nil
    }

    private var table: 存储表 {
        lock.lock()
        if let loaded {
            lock.unlock()
            return loaded
        }
        lock.unlock()

        let parsed = Self.loadTable(from: bundle)
        lock.lock()
        if let existing = loaded {
            lock.unlock()
            return existing
        }
        loaded = parsed
        lock.unlock()
        return parsed
    }

    private static func loadTable(from bundle: Bundle) -> 存储表 {
        guard let url = bundle.url(forResource: "vndb_id_connector", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(视觉小说外部ID文件.self, from: data) else {
            return 存储表(values: [:], vndbByBangumi: [:])
        }

        var bangumi: [String: [Int]] = [:]
        var steam: [String: [Int]] = [:]
        bangumi.reserveCapacity(file.entries.count)
        steam.reserveCapacity(file.entries.count / 3)
        for entry in file.entries {
            let vndbID = entry.vndb
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !vndbID.isEmpty else { continue }
            if let id = Int(entry.bangumi), id > 0,
               !bangumi[vndbID, default: []].contains(id) {
                bangumi[vndbID, default: []].append(id)
            }
            if let id = Int(entry.steam), id > 0,
               !steam[vndbID, default: []].contains(id) {
                steam[vndbID, default: []].append(id)
            }
        }
        var reverse: [Int: [String]] = [:]
        reverse.reserveCapacity(bangumi.count)
        for (vndbID, ids) in bangumi {
            for id in ids {
                reverse[id, default: []].append(vndbID)
            }
        }
        let keys = Set(bangumi.keys).union(steam.keys)
        let values = Dictionary(uniqueKeysWithValues: keys.map { key in
            (key, 视觉小说外部ID(bangumiIDs: bangumi[key] ?? [], steamIDs: steam[key] ?? []))
        })
        return 存储表(values: values, vndbByBangumi: reverse)
    }

    /// 把 Bangumi 条目对应到VNDB作品的查找函数。一个条目对应几部作品时，取共用条目的归属或以它为主条目的那部；
    /// 仍然分不清时不对应，免得导入错的作品。没有对应的条目（一般游戏）返回 nil。
    func Bangumi反查() -> (Int) -> String? {
        let mapping = 作品映射.视觉小说Bangumi反查()
        let reverse = table.vndbByBangumi
        return { bangumiID in
            if let owner = mapping.归属[bangumiID] { return owner }
            // 对应文件配错的（作品映射里列出的同名的另一部作品）不算
            let candidates = Set((reverse[bangumiID] ?? []) + (mapping.条目[bangumiID] ?? []))
                .filter { !作品映射.视觉小说错误Bangumi条目($0).contains(bangumiID) }
            if candidates.count == 1 { return candidates.first }
            return candidates.first { 作品映射.视觉小说Bangumi主条目($0) == bangumiID }
        }
    }

    func ids(for vndbID: String) -> 视觉小说外部ID {
        let normalizedID = vndbID
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if let value = table.values[normalizedID] {
            // 对应文件按名称自动对应，偶尔配到同名的另一部作品：作品映射里列出的不用
            let wrong = 作品映射.视觉小说错误Bangumi条目(normalizedID)
            guard !wrong.isEmpty else { return value }
            return 视觉小说外部ID(bangumiIDs: value.bangumiIDs.filter { !wrong.contains($0) }, steamIDs: value.steamIDs)
        }
        // 对应文件里没有的作品，用作品映射里从 Wikidata 补充的 Bangumi 条目
        let extra = 作品映射.视觉小说补充Bangumi条目(normalizedID).map { [$0] } ?? []
        return 视觉小说外部ID(bangumiIDs: extra, steamIDs: [])
    }
}

nonisolated struct 统一视觉小说评分: Codable, Hashable, Sendable {
    let score: Double
    let voteCount: Int?
    var shortText: String { String(format: "%.2f", score) }
    var detailedText: String {
        guard let voteCount else { return shortText }
        return String(localized: "\(shortText)（\(String(localized: "\(voteCount)人评分"))）")
    }
}

nonisolated enum 视觉小说评论来源: String, Codable, Sendable {
    case bangumi
    case steam
    var title: String {
        self == .bangumi ? String(localized: "Bangumi番组计划") : "Steam"
    }
}

nonisolated struct 视觉小说评论: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let source: 视觉小说评论来源
    let username: String
    let avatarURL: String?
    let text: String
    let rating: Int?
    let isRecommended: Bool?
    let dateText: String?
    let timestamp: Int?
    let language: String?

    var commentLanguageCode: String? {
        switch source {
        case .bangumi:
            return "zh-Hans"
        case .steam:
            let 标记 = language?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "_", with: "-")
                .lowercased()
            switch 标记 {
            case "schinese", "simplified chinese", "zh", "zh-cn", "zh-hans":
                return "zh-Hans"
            case "tchinese", "traditional chinese", "zh-tw", "zh-hant":
                return "zh-Hant"
            case "japanese", "ja", "ja-jp":
                return "ja"
            case "koreana", "korean", "ko", "ko-kr":
                return "ko"
            case "english", "en", "en-us", "en-gb":
                return "en"
            default: return nil
            }
        }
    }
}

/// 后台文件缓存执行器：所有磁盘读写、JSON 编解码与定期容量清理全部脱离主线程执行。
private actor 外部数据磁盘缓存 {
    struct 条目<Value: Codable & Sendable>: Codable, Sendable {
        let savedAt: Date
        let value: Value
    }

    let directory: URL
    private var writesSinceLastEviction = 0
    private var lastEvictionAt: Date = .distantPast

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func load<Value: Codable & Sendable>(_ type: Value.Type, key: String, maxAge: TimeInterval) -> Value? {
        let url = cacheURL(key)
        guard let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(条目<Value>.self, from: data),
              Date().timeIntervalSince(entry.savedAt) < maxAge else {
            return nil
        }
        return entry.value
    }

    func save<Value: Codable & Sendable>(_ value: Value, key: String) {
        let entry = 条目(savedAt: Date(), value: value)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: cacheURL(key), options: .atomic)
        writesSinceLastEviction += 1
        let now = Date()
        if writesSinceLastEviction >= 12 || now.timeIntervalSince(lastEvictionAt) >= 45 {
            writesSinceLastEviction = 0
            lastEvictionAt = now
            enforceCacheLimitIfNeeded()
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        writesSinceLastEviction = 0
    }

    private func enforceCacheLimitIfNeeded() {
        guard let maximum = 缓存策略.当前.maximumCacheBytes,
              maximum > 0 else { return }
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .fileSizeKey,
            .totalFileAllocatedSizeKey,
            .contentModificationDateKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return }
        var files: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { continue }
            let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            files.append((url: url, size: size, date: values.contentModificationDate ?? .distantPast))
            total += size
        }
        guard total > maximum else { return }
        for file in files.sorted(by: { $0.date < $1.date }) {
            guard total > maximum else { break }
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    private func cacheURL(_ key: String) -> URL {
        var safe = ""
        safe.reserveCapacity(key.count)
        for scalar in key.unicodeScalars {
            let v = scalar.value
            if (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || v == 95 || v == 45 {
                safe.unicodeScalars.append(scalar)
            } else {
                safe.append("_")
            }
        }
        return directory.appendingPathComponent(safe + ".json")
    }
}

private nonisolated struct 外部HTTP状态错误: Error, Sendable {
    let statusCode: Int
    let retryAfter: TimeInterval?

    var isRetryable: Bool {
        statusCode == 408 || statusCode == 429 || (500...599).contains(statusCode)
    }
}

@MainActor
final class 视觉小说外部数据服务: ObservableObject {
    static let shared = 视觉小说外部数据服务()

    private nonisolated struct Bangumi条目: Decodable {
        struct 评分: Decodable { let total: Int; let score: Double }
        let rating: 评分?
    }

    /// Valve `IUserReviewsService/GetAppReviews/v1/` 响应结构（也兼容旧结构字段）。
    private nonisolated struct SteamWebAPI评论响应: Decodable {
        struct 载荷: Decodable {
            struct 评论: Decodable {
                struct 作者: Decodable {
                    let steamid: String
                    let personaname: String?
                    let avatar: String?
                }
                let recommendationid: String
                let author: 作者
                let language: String
                let review: String
                let timestamp_created: Int
                let voted_up: Bool
            }
            let reviews: [评论]?
        }
        let response: 载荷?
    }

    private nonisolated struct 评论请求: Sendable {
        let url: URL
        let bangumiID: Int?
        let steamAppID: Int?
        var accessToken: String?
        let allowBangumiAuthRecovery: Bool
    }

    private nonisolated struct 评论响应: Sendable {
        let request: 评论请求
        let data: Data
    }

    private nonisolated struct 评论响应批次: Sendable {
        let responses: [评论响应]
        let notFoundCount: Int
        let failedRequestCount: Int
        let retryAfterSeconds: TimeInterval?
    }

    private nonisolated enum 评论请求结果: Sendable {
        case response(评论响应)
        case notFound
        case failure(retryAfter: TimeInterval?)
        case deadline
    }

    private struct 内存评论缓存项 {
        let savedAt: Date
        let lifetime: TimeInterval
        let comments: [视觉小说评论]

        var isValid: Bool {
            Date().timeIntervalSince(savedAt) < lifetime
        }
    }

    private struct 进行中的评论请求 {
        let id: UUID
        let task: Task<(comments: [视觉小说评论], isPartial: Bool), Error>
        var waiters: Int
    }

    private nonisolated struct Bangumi评论响应: Decodable {
        struct 评论: Decodable {
            struct 用户: Decodable {
                struct 头像: Decodable {
                    let medium: String?
                }

                let id: Int
                let nickname: String?
                let username: String?
                let avatar: 头像?
            }

            let id: Int
            let user: 用户?
            let rate: Int?
            let comment: String?
            let updatedAt: Int?
        }

        let data: [评论]
    }

    /// Steam 作者昵称与头像（来自 `steamcommunity.com/miniprofile/<accountID>/json`）。
    private nonisolated struct Steam作者资料: Codable, Sendable {
        let personaName: String?
        let avatarURL: String?
    }

    private nonisolated struct Steam迷你资料响应: Decodable {
        let persona_name: String?
        let avatar_url: String?
    }

    /// 线程安全的 Steam 作者资料缓存（内存 1000 条 + 磁盘 7 天 + 同 ID 并发去重）。
    private actor Steam作者资料缓存 {
        private let profileLifetime: TimeInterval = 7 * 24 * 60 * 60
        private var memory: [String: Steam作者资料] = [:]
        private var order: [String] = []
        private var inFlight: [String: Task<Steam作者资料?, Never>] = [:]

        func clear() {
            inFlight.values.forEach { $0.cancel() }
            inFlight.removeAll()
            memory.removeAll()
            order.removeAll()
        }

        private func store(_ profile: Steam作者资料, for steamID: String) {
            if memory[steamID] == nil {
                order.append(steamID)
            }
            memory[steamID] = profile
            while memory.count > 1000, !order.isEmpty {
                let oldest = order.removeFirst()
                memory.removeValue(forKey: oldest)
            }
        }

        func resolve(
            steamIDs: [String],
            session: URLSession,
            diskCache: 外部数据磁盘缓存,
            maxConcurrency: Int = 10,
            deadline: Duration = .seconds(5)
        ) async -> [String: Steam作者资料] {
            var unique: [String] = []
            var seen = Set<String>()
            for id in steamIDs where seen.insert(id).inserted {
                unique.append(id)
            }
            guard !unique.isEmpty else { return [:] }

            var resolved: [String: Steam作者资料] = [:]
            var missingFromMemory: [String] = []
            for id in unique {
                if let cached = memory[id] {
                    resolved[id] = cached
                } else {
                    missingFromMemory.append(id)
                }
            }
            guard !missingFromMemory.isEmpty else { return resolved }

            // 先批量查 7 天本地磁盘缓存
            var toFetch: [String] = []
            for id in missingFromMemory {
                if let disk = await diskCache.load(
                    Steam作者资料.self,
                    key: "steam_profile_v1_\(id)",
                    maxAge: profileLifetime
                ) {
                    store(disk, for: id)
                    resolved[id] = disk
                } else {
                    toFetch.append(id)
                }
            }
            guard !toFetch.isEmpty else { return resolved }

            // 并行补齐缺失的 Steam 昵称与头像（限并发与总超时，避免拖慢整体评论呈现）
            enum 结果: Sendable {
                case item(String, Steam作者资料?)
                case deadline
            }
            let initialCount = min(maxConcurrency, toFetch.count)
            await withTaskGroup(of: 结果.self) { group in
                for id in toFetch.prefix(initialCount) {
                    group.addTask {
                        let profile = await self.fetchSingle(
                            steamID: id,
                            session: session,
                            diskCache: diskCache
                        )
                        return .item(id, profile)
                    }
                }
                group.addTask {
                    try? await Task.sleep(for: deadline)
                    return .deadline
                }

                var completed = 0
                var nextIndex = initialCount
                while completed < toFetch.count, let event = await group.next() {
                    switch event {
                    case .item(let id, let profile):
                        completed += 1
                        if let profile {
                            resolved[id] = profile
                        }
                        if nextIndex < toFetch.count {
                            let nextID = toFetch[nextIndex]
                            nextIndex += 1
                            group.addTask {
                                let profile = await self.fetchSingle(
                                    steamID: nextID,
                                    session: session,
                                    diskCache: diskCache
                                )
                                return .item(nextID, profile)
                            }
                        }
                    case .deadline:
                        group.cancelAll()
                        return
                    }
                }
                group.cancelAll()
            }
            return resolved
        }

        private func fetchSingle(
            steamID: String,
            session: URLSession,
            diskCache: 外部数据磁盘缓存
        ) async -> Steam作者资料? {
            if let cached = memory[steamID] { return cached }
            if let existing = inFlight[steamID] {
                return await existing.value
            }
            guard let url = 视觉小说外部数据服务.steamMiniProfileURL(steamID: steamID) else {
                return nil
            }
            let task = Task<Steam作者资料?, Never> {
                do {
                    let data = try await 视觉小说外部数据服务.request(url, using: session)
                    guard let decoded = try? JSONDecoder().decode(Steam迷你资料响应.self, from: data) else {
                        return nil
                    }
                    let name = decoded.persona_name?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let validName = (name?.isEmpty == false) ? name : nil
                    let avatar = 视觉小说外部数据服务.normalizeSteamAvatarURL(decoded.avatar_url)
                    guard validName != nil || avatar != nil else { return nil }
                    return Steam作者资料(personaName: validName, avatarURL: avatar)
                } catch {
                    return nil
                }
            }
            inFlight[steamID] = task
            let profile = await task.value
            inFlight[steamID] = nil
            if let profile {
                store(profile, for: steamID)
                Task.detached(priority: .utility) {
                    await diskCache.save(profile, key: "steam_profile_v1_\(steamID)")
                }
            }
            return profile
        }
    }

    private let session: URLSession
    private let cacheDirectory: URL
    private let diskCache: 外部数据磁盘缓存
    private let steamAuthorCache = Steam作者资料缓存()
    private let cacheLifetime: TimeInterval = 12 * 60 * 60
    private let partialCacheLifetime: TimeInterval = 2 * 60
    private let commentRetryDelays: [Duration] = [
        .milliseconds(800),
        .seconds(2)
    ]
    private var bangumiRatings: [String: 统一视觉小说评分] = [:]
    private var bangumiRatingOrder: [String] = []
    private var commentCache: [String: 内存评论缓存项] = [:]
    private var commentCacheOrder: [String] = []
    private var pendingCommentRequests: [String: 进行中的评论请求] = [:]

    private init(session: URLSession? = nil) {
        // 复用 URLSession.shared：直接复用启动时预热的 PaperVN Connect TLS 1.3 连接与持久会话池
        self.session = session ?? .shared
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        cacheDirectory = root.appendingPathComponent("PaperVNExternalContentCache", isDirectory: true)
        diskCache = 外部数据磁盘缓存(directory: cacheDirectory)
    }

    func rating(vndbID: String, vndbRating: Double?, vndbVoteCount: Int?, forceRefresh: Bool = false) async -> 统一视觉小说评分? {
        // 按“评分”设置里视觉小说选中的平台合成
        let sources = 评分设置.已选平台(.visualNovel)
        var ratings: [(平台: 评分平台, 分数: Double, 人数: Int?)] = []
        if sources.contains(.vndb), let vndbRating {
            ratings.append((.vndb, vndbRating / 10, vndbVoteCount))
        }
        if sources.contains(.bangumi),
           let bangumiValue = await bangumiRating(vndbID: vndbID, forceRefresh: forceRefresh) {
            ratings.append((.bangumi, bangumiValue.score, bangumiValue.voteCount))
        }
        return 评分设置.合成(ratings, type: .visualNovel).map {
            统一视觉小说评分(score: $0.分数, voteCount: $0.人数)
        }
    }

    /// 同步读取内存中的视觉小说评论缓存，供详情页 init 立即填充，避免进入页面闪烁骨架。
    func cachedComments(vndbID: String) -> [视觉小说评论]? {
        let source = 评论数据来源.current
        let selectedLanguages = Steam评论语言.selected
        let externalIDs = 视觉小说外部ID目录.shared.ids(for: vndbID)
        let key = vnCommentCacheKey(
            vndbID: vndbID,
            source: source,
            selectedLanguages: selectedLanguages,
            externalIDs: externalIDs
        )
        guard let entry = commentCache[key], entry.isValid else { return nil }
        return entry.comments
    }

    /// 同步读取内存中的 Bangumi 条目评论缓存（动画、漫画、轻小说详情页用）。
    func cachedBangumiComments(subjectID: Int) -> [视觉小说评论]? {
        let key = "bgm_comments_v2_\(subjectID)"
        guard let entry = commentCache[key], entry.isValid else { return nil }
        return entry.comments
    }

    func comments(vndbID: String, forceRefresh: Bool = false) async throws -> [视觉小说评论] {
        let source = 评论数据来源.current
        let selectedLanguages = Steam评论语言.selected
        let externalIDs = await Task.detached(priority: .userInitiated) {
            视觉小说外部ID目录.shared.ids(for: vndbID)
        }.value
        try Task.checkCancellation()
        let key = vnCommentCacheKey(
            vndbID: vndbID,
            source: source,
            selectedLanguages: selectedLanguages,
            externalIDs: externalIDs
        )
        return try await loadOrFetchComments(key: key, forceRefresh: forceRefresh) {
            try await self.fetchCommentsWithRetry(
                source: source,
                selectedLanguages: selectedLanguages,
                externalIDs: externalIDs
            )
        }
    }

    /// 读取任意 Bangumi 条目的吐槽（动画、漫画、轻小说详情页用），带内存/磁盘缓存、并发去重与自动重试。
    func bangumiComments(subjectID: Int, forceRefresh: Bool = false) async throws -> [视觉小说评论] {
        guard subjectID > 0 else { return [] }
        let key = "bgm_comments_v2_\(subjectID)"
        return try await loadOrFetchComments(key: key, forceRefresh: forceRefresh) {
            let comments = try await self.fetchSingleSourceWithRetry {
                try await self.bangumiComments(ids: [subjectID])
            }
            return (comments: Self.sortedTopComments(comments), isPartial: false)
        }
    }

    private func vnCommentCacheKey(
        vndbID: String,
        source: 评论数据来源,
        selectedLanguages: Set<Steam评论语言>,
        externalIDs: 视觉小说外部ID
    ) -> String {
        let languages = selectedLanguages
            .map(\.rawValue)
            .sorted()
            .joined(separator: ",")
        let mappingSignature = Self.stableIdentifier(externalIDs.cacheIdentity)
        return "comments_v6_\(vndbID)_\(source.rawValue)_\(languages)_\(mappingSignature)"
    }

    private func loadOrFetchComments(
        key: String,
        forceRefresh: Bool,
        fetcher: @escaping @MainActor () async throws -> (comments: [视觉小说评论], isPartial: Bool)
    ) async throws -> [视觉小说评论] {
        if !forceRefresh, let cached = commentCache[key], cached.isValid {
            return cached.comments
        }
        if !forceRefresh, let disk = await diskCache.load([视觉小说评论].self, key: key, maxAge: cacheLifetime) {
            try Task.checkCancellation()
            storeCommentCache(disk, lifetime: cacheLifetime, for: key)
            return disk
        }

        let entryID: UUID
        let task: Task<(comments: [视觉小说评论], isPartial: Bool), Error>
        if !forceRefresh, var existing = pendingCommentRequests[key] {
            existing.waiters += 1
            pendingCommentRequests[key] = existing
            entryID = existing.id
            task = existing.task
        } else {
            let newID = UUID()
            let newTask = Task {
                try await fetcher()
            }
            pendingCommentRequests[key] = 进行中的评论请求(id: newID, task: newTask, waiters: 1)
            entryID = newID
            task = newTask
        }

        return try await withTaskCancellationHandler {
            do {
                let outcome = try await task.value
                releasePendingCommentRequest(key: key, id: entryID)
                let lifetime = outcome.isPartial ? partialCacheLifetime : cacheLifetime
                storeCommentCache(outcome.comments, lifetime: lifetime, for: key)
                if !outcome.isPartial {
                    let disk = diskCache
                    let commentsToSave = outcome.comments
                    Task.detached(priority: .utility) {
                        await disk.save(commentsToSave, key: key)
                    }
                }
                return outcome.comments
            } catch {
                releasePendingCommentRequest(key: key, id: entryID)
                throw error
            }
        } onCancel: {
            Task { @MainActor in
                self.cancelPendingCommentWaiter(key: key, id: entryID)
            }
        }
    }

    private func releasePendingCommentRequest(key: String, id: UUID) {
        guard var entry = pendingCommentRequests[key], entry.id == id else { return }
        entry.waiters -= 1
        if entry.waiters <= 0 {
            pendingCommentRequests[key] = nil
        } else {
            pendingCommentRequests[key] = entry
        }
    }

    private func cancelPendingCommentWaiter(key: String, id: UUID) {
        guard var entry = pendingCommentRequests[key], entry.id == id else { return }
        entry.waiters -= 1
        if entry.waiters <= 0 {
            entry.task.cancel()
            pendingCommentRequests[key] = nil
        } else {
            pendingCommentRequests[key] = entry
        }
    }

    private func storeCommentCache(_ comments: [视觉小说评论], lifetime: TimeInterval, for key: String) {
        if commentCache[key] == nil {
            commentCacheOrder.append(key)
        }
        commentCache[key] = 内存评论缓存项(savedAt: Date(), lifetime: lifetime, comments: comments)
        while commentCache.count > 80, !commentCacheOrder.isEmpty {
            let oldest = commentCacheOrder.removeFirst()
            commentCache.removeValue(forKey: oldest)
        }
    }

    private func storeBangumiRating(_ rating: 统一视觉小说评分, for vndbID: String) {
        if bangumiRatings[vndbID] == nil {
            bangumiRatingOrder.append(vndbID)
        }
        bangumiRatings[vndbID] = rating
        while bangumiRatings.count > 200, !bangumiRatingOrder.isEmpty {
            let oldest = bangumiRatingOrder.removeFirst()
            bangumiRatings.removeValue(forKey: oldest)
        }
    }

    private func fetchSingleSourceWithRetry(
        operation: () async throws -> [视觉小说评论]
    ) async throws -> [视觉小说评论] {
        var retryIndex = 0
        while true {
            do {
                return try await operation()
            } catch is CancellationError {
                throw CancellationError()
            } catch let urlError as URLError where urlError.code == .cancelled {
                throw CancellationError()
            } catch {
                guard retryIndex < commentRetryDelays.count,
                      Self.isRetryableCommentError(error) else {
                    throw error
                }
                let delay = Self.retryDelay(for: error, defaultDelay: commentRetryDelays[retryIndex])
                try await Task.sleep(for: delay)
                retryIndex += 1
            }
        }
    }

    private func fetchCommentsWithRetry(
        source: 评论数据来源,
        selectedLanguages: Set<Steam评论语言>,
        externalIDs: 视觉小说外部ID
    ) async throws -> (comments: [视觉小说评论], isPartial: Bool) {
        var retryIndex = 0
        while true {
            do {
                return try await fetchComments(
                    source: source,
                    selectedLanguages: selectedLanguages,
                    externalIDs: externalIDs
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch let urlError as URLError where urlError.code == .cancelled {
                throw CancellationError()
            } catch {
                guard retryIndex < commentRetryDelays.count,
                      Self.isRetryableCommentError(error) else {
                    throw error
                }
                let delay = Self.retryDelay(for: error, defaultDelay: commentRetryDelays[retryIndex])
                try await Task.sleep(for: delay)
                retryIndex += 1
            }
        }
    }

    private static func retryDelay(for error: Error, defaultDelay: Duration) -> Duration {
        if let http = error as? 外部HTTP状态错误, let retryAfter = http.retryAfter, retryAfter > 0 {
            return .seconds(min(max(retryAfter, 0.8), 10))
        }
        return defaultDelay
    }

    private static func isRetryableCommentError(_ error: Error) -> Bool {
        if let http = error as? 外部HTTP状态错误 {
            return http.isRetryable
        }
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .cannotLoadFromNetwork,
             .cannotConnectToHost,
             .networkConnectionLost,
             .notConnectedToInternet,
             .timedOut,
             .dnsLookupFailed,
             .resourceUnavailable,
             .badServerResponse:
            return true
        default:
            return false
        }
    }

    private func fetchComments(
        source: 评论数据来源,
        selectedLanguages: Set<Steam评论语言>,
        externalIDs: 视觉小说外部ID
    ) async throws -> (comments: [视觉小说评论], isPartial: Bool) {
        switch source {
        case .bangumi:
            let values = try await bangumiComments(ids: externalIDs.bangumiIDs)
            return (Self.sortedTopComments(values), false)
        case .steam:
            let values = try await steamComments(
                ids: externalIDs.steamIDs,
                languages: selectedLanguages
            )
            let top = Self.sortedTopComments(values)
            let (enriched, profilesIncomplete) = await enrichSteamAuthors(top)
            return (enriched, profilesIncomplete)
        case .combined:
            let hasBangumi = !externalIDs.bangumiIDs.isEmpty
            let hasSteam = !externalIDs.steamIDs.isEmpty && !selectedLanguages.isEmpty
            async let bangumiOutcome: Result<[视觉小说评论], Error> = {
                guard hasBangumi else { return .success([]) }
                do { return .success(try await self.bangumiComments(ids: externalIDs.bangumiIDs)) }
                catch { return .failure(error) }
            }()
            async let steamOutcome: Result<[视觉小说评论], Error> = {
                guard hasSteam else { return .success([]) }
                do { return .success(try await self.steamComments(ids: externalIDs.steamIDs, languages: selectedLanguages)) }
                catch { return .failure(error) }
            }()
            let bangumiResult = await bangumiOutcome
            let steamResult = await steamOutcome
            try Task.checkCancellation()

            let bangumiValues: [视觉小说评论]?
            let bangumiError: Error?
            switch bangumiResult {
            case .success(let list):
                bangumiValues = list
                bangumiError = nil
            case .failure(let error):
                if PaperVNConnect网络设置.是取消错误(error) { throw CancellationError() }
                bangumiValues = nil
                bangumiError = error
            }

            let steamValues: [视觉小说评论]?
            let steamError: Error?
            switch steamResult {
            case .success(let list):
                steamValues = list
                steamError = nil
            case .failure(let error):
                if PaperVNConnect网络设置.是取消错误(error) { throw CancellationError() }
                steamValues = nil
                steamError = error
            }

            let combined = (bangumiValues ?? []) + (steamValues ?? [])
            let bangumiFailed = hasBangumi && bangumiError != nil
            let steamFailed = hasSteam && steamError != nil

            // 全部启用来源均失败，或无任何评论且至少一侧真实网络报错时抛出错误
            if combined.isEmpty && (bangumiFailed || steamFailed) {
                if (hasBangumi && !bangumiFailed) || (hasSteam && !steamFailed) {
                    // 一侧明确成功（0条评论），另一侧失败：若仅剩单侧失败仍抛出以提示重试
                    throw bangumiError ?? steamError ?? URLError(.cannotLoadFromNetwork)
                }
                throw bangumiError ?? steamError ?? URLError(.cannotLoadFromNetwork)
            }
            let top = Self.sortedTopComments(combined)
            let (enriched, profilesIncomplete) = await enrichSteamAuthors(top)
            let isPartial = bangumiFailed || steamFailed || profilesIncomplete
            return (enriched, isPartial)
        }
    }

    private nonisolated static func sortedTopComments(_ values: [视觉小说评论]) -> [视觉小说评论] {
        Array(
            values
                .sorted { ($0.timestamp ?? 0) > ($1.timestamp ?? 0) }
                .prefix(60)
        )
    }

    func clearCache() {
        pendingCommentRequests.values.forEach { $0.task.cancel() }
        pendingCommentRequests.removeAll()
        bangumiRatings.removeAll()
        bangumiRatingOrder.removeAll()
        commentCache.removeAll()
        commentCacheOrder.removeAll()
        let disk = diskCache
        let authorCache = steamAuthorCache
        Task.detached(priority: .utility) {
            await authorCache.clear()
            await disk.clear()
        }
    }

    func cacheSizeInBytes() -> Int64 {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .fileSizeKey,
            .totalFileAllocatedSizeKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }

    private func bangumiRating(vndbID: String, forceRefresh: Bool) async -> 统一视觉小说评分? {
        let key = "bangumi_rating_\(vndbID)"
        if !forceRefresh, let value = bangumiRatings[vndbID] { return value }
        if !forceRefresh,
           let cached = await diskCache.load(统一视觉小说评分.self, key: key, maxAge: cacheLifetime) {
            storeBangumiRating(cached, for: vndbID)
            return cached
        }
        let accessToken = await Bangumi账户.有效访问令牌()
        let ids = await Task.detached(priority: .userInitiated) {
            视觉小说外部ID目录.shared.ids(for: vndbID).bangumiIDs
        }.value
        guard !ids.isEmpty else { return nil }
        let session = self.session
        let values: [统一视觉小说评分] = await withTaskGroup(of: 统一视觉小说评分?.self) { group in
            for id in ids {
                group.addTask {
                    guard let url = URL(string: "https://api.bgm.tv/v0/subjects/\(id)") else { return nil }
                    guard let data = try? await Self.request(
                        url,
                        using: session,
                        accessToken: accessToken,
                        allowBangumiAuthRecovery: accessToken != nil
                    ),
                    let item = try? JSONDecoder().decode(Bangumi条目.self, from: data),
                    let rating = item.rating,
                    rating.total > 0 else { return nil }
                    return 统一视觉小说评分(score: rating.score, voteCount: rating.total)
                }
            }
            var collected: [统一视觉小说评分] = []
            for await value in group {
                if let value { collected.append(value) }
            }
            return collected
        }
        guard !values.isEmpty else { return nil }
        let votes = values.reduce(0) { $0 + ($1.voteCount ?? 0) }
        let score = values.reduce(0) { $0 + $1.score * Double($1.voteCount ?? 0) } / Double(max(votes, 1))
        let result = 统一视觉小说评分(score: score, voteCount: votes)
        storeBangumiRating(result, for: vndbID)
        let disk = diskCache
        Task.detached(priority: .utility) {
            await disk.save(result, key: key)
        }
        return result
    }

    private func bangumiComments(ids: [Int]) async throws -> [视觉小说评论] {
        guard !ids.isEmpty else { return [] }
        let 访问令牌 = await Bangumi账户.有效访问令牌()
        let requests = ids.compactMap { id -> 评论请求? in
            var components = URLComponents(
                string: "https://next.bgm.tv/p1/subjects/\(id)/comments"
            )
            components?.queryItems = [URLQueryItem(name: "limit", value: "30")]
            guard let url = components?.url else { return nil }
            return 评论请求(
                url: url,
                bangumiID: id,
                steamAppID: nil,
                accessToken: 访问令牌,
                allowBangumiAuthRecovery: 访问令牌 != nil
            )
        }
        let session = self.session
        return try await Task.detached(priority: .userInitiated) {
            let batch = await Self.fetchCommentResponses(requests, using: session)
            try Task.checkCancellation()
            var result: [视觉小说评论] = []
            var decodedResponseCount = 0
            let decoder = JSONDecoder()
            for responseValue in batch.responses {
                guard let id = responseValue.request.bangumiID,
                      let response = try? decoder.decode(
                          Bangumi评论响应.self,
                          from: responseValue.data
                      ) else { continue }
                decodedResponseCount += 1
                result.append(contentsOf: response.data.compactMap {
                    Self.转换Bangumi评论($0, subjectID: id)
                })
            }
            try Self.validateCommentBatch(
                batch,
                decodedResponseCount: decodedResponseCount,
                hasComments: !result.isEmpty
            )
            return result
        }.value
    }

    private func steamComments(ids: [Int], languages: Set<Steam评论语言>) async throws -> [视觉小说评论] {
        guard !ids.isEmpty, !languages.isEmpty else { return [] }
        let selectedLanguageCodes = Set(languages.map(\.rawValue))
        let orderedLanguageCodes = Steam评论语言.allCases
            .filter(languages.contains)
            .map(\.rawValue)

        // 使用 Valve 现行公开接口 IUserReviewsService/GetAppReviews/v1/（单次请求支持多语言数组，
        // 替代已于 2026-10 302 废弃的 store.steampowered.com/appreviews/）。
        let requests: [评论请求] = ids.compactMap { appID in
            guard let url = Self.steamReviewAPIURL(
                appID: appID,
                languages: orderedLanguageCodes,
                numPerPage: 50
            ) else { return nil }
            return 评论请求(
                url: url,
                bangumiID: nil,
                steamAppID: appID,
                accessToken: nil,
                allowBangumiAuthRecovery: false
            )
        }
        let session = self.session
        return try await Task.detached(priority: .userInitiated) {
            let batch = await Self.fetchCommentResponses(requests, using: session)
            try Task.checkCancellation()
            var result: [视觉小说评论] = []
            var decodedResponseCount = 0
            let decoder = JSONDecoder()
            for responseValue in batch.responses {
                guard let appID = responseValue.request.steamAppID,
                      let decoded = try? decoder.decode(
                          SteamWebAPI评论响应.self,
                          from: responseValue.data
                      ),
                      let payload = decoded.response else { continue }
                decodedResponseCount += 1
                let reviews = payload.reviews ?? []
                result.append(contentsOf: reviews.lazy.filter {
                    selectedLanguageCodes.contains($0.language)
                }.map { review in
                    视觉小说评论(
                        id: "steam-\(appID)-\(review.recommendationid)",
                        source: .steam,
                        username: review.author.personaname ?? review.author.steamid,
                        avatarURL: review.author.avatar.map { "https://avatars.fastly.steamstatic.com/\($0)_medium.jpg" },
                        text: review.review,
                        rating: nil,
                        isRecommended: review.voted_up,
                        dateText: Self.dateText(forUnixTimestamp: review.timestamp_created),
                        timestamp: review.timestamp_created,
                        language: review.language
                    )
                })
            }
            try Self.validateCommentBatch(
                batch,
                decodedResponseCount: decodedResponseCount,
                hasComments: !result.isEmpty
            )
            return result
        }.value
    }

    /// `IUserReviewsService/GetAppReviews/v1/` 不再返回 `personaname` 与 `avatar`，
    /// 通过 `steamcommunity.com/miniprofile/<accountID>/json` 并发补齐展示用的 Steam 昵称与头像（带 7 天本地缓存）。
    private func enrichSteamAuthors(
        _ comments: [视觉小说评论]
    ) async -> (comments: [视觉小说评论], incomplete: Bool) {
        let steamIDsToLookup = comments.compactMap { comment -> String? in
            guard comment.source == .steam,
                  comment.avatarURL == nil,
                  Self.steamMiniProfileURL(steamID: comment.username) != nil else {
                return nil
            }
            return comment.username
        }
        guard !steamIDsToLookup.isEmpty else { return (comments, false) }
        let profiles = await steamAuthorCache.resolve(
            steamIDs: steamIDsToLookup,
            session: session,
            diskCache: diskCache
        )
        guard !profiles.isEmpty else {
            return (comments, true)
        }
        let updated = comments.map { comment -> 视觉小说评论 in
            guard comment.source == .steam,
                  let profile = profiles[comment.username] else {
                return comment
            }
            return 视觉小说评论(
                id: comment.id,
                source: comment.source,
                username: profile.personaName ?? comment.username,
                avatarURL: profile.avatarURL ?? comment.avatarURL,
                text: comment.text,
                rating: comment.rating,
                isRecommended: comment.isRecommended,
                dateText: comment.dateText,
                timestamp: comment.timestamp,
                language: comment.language
            )
        }
        return (updated, false)
    }

    nonisolated static func steamMiniProfileURL(steamID: String) -> URL? {
        let base: UInt64 = 76_561_197_960_265_728
        guard let id64 = UInt64(steamID), id64 > base else { return nil }
        let accountID = id64 - base
        return URL(string: "https://steamcommunity.com/miniprofile/\(accountID)/json")
    }

    nonisolated static func normalizeSteamAvatarURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasSuffix("_full.jpg") {
            return String(trimmed.dropLast("_full.jpg".count)) + "_medium.jpg"
        }
        return trimmed
    }

    nonisolated static func steamReviewAPIURL(
        appID: Int,
        languages: [String],
        numPerPage: Int = 50
    ) -> URL? {
        struct InputPayload: Encodable {
            let appid: Int
            let num_per_page: Int
            let filter: String
            let purchase_type: String
            let languages: [String]
            let cursor: String
        }
        let payload = InputPayload(
            appid: appID,
            num_per_page: numPerPage,
            filter: "recent",
            purchase_type: "all",
            languages: languages,
            cursor: "*"
        )
        guard let jsonData = try? JSONEncoder().encode(payload),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            return nil
        }
        var components = URLComponents(
            string: "https://api.steampowered.com/IUserReviewsService/GetAppReviews/v1/"
        )
        components?.queryItems = [
            URLQueryItem(name: "input_json", value: jsonString)
        ]
        return components?.url
    }

    private nonisolated static func 转换Bangumi评论(
        _ 评论: Bangumi评论响应.评论,
        subjectID: Int
    ) -> 视觉小说评论? {
        let 正文 = (评论.comment ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !正文.isEmpty else { return nil }
        let 名称 = [评论.user?.nickname, 评论.user?.username]
            .compactMap { $0 }
            .first { !$0.isEmpty }
            ?? String(评论.user?.id ?? 评论.id)
        return 视觉小说评论(
            id: "bangumi-\(subjectID)-\(评论.id)",
            source: .bangumi,
            username: 名称,
            avatarURL: 评论.user?.avatar?.medium,
            text: 正文,
            rating: 评论.rate.flatMap { $0 > 0 ? $0 : nil },
            isRecommended: nil,
            dateText: 评论.updatedAt.map { dateText(forUnixTimestamp: $0) },
            timestamp: 评论.updatedAt,
            language: nil
        )
    }

    private nonisolated static func dateText(forUnixTimestamp timestamp: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(timestamp)).formatted(
            date: .abbreviated,
            time: .omitted
        )
    }

    private nonisolated static func stableIdentifier(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    private nonisolated static func fetchCommentResponses(
        _ requests: [评论请求],
        using session: URLSession,
        maximumConcurrentRequestCount: Int = 12,
        deadline: Duration = .seconds(18)
    ) async -> 评论响应批次 {
        guard !requests.isEmpty else {
            return 评论响应批次(
                responses: [],
                notFoundCount: 0,
                failedRequestCount: 0,
                retryAfterSeconds: nil
            )
        }
        let initialRequestCount = min(maximumConcurrentRequestCount, requests.count)
        return await withTaskGroup(
            of: 评论请求结果.self,
            returning: 评论响应批次.self
        ) { group in
            for request in requests.prefix(initialRequestCount) {
                group.addTask {
                    await executeCommentRequest(request, using: session)
                }
            }
            group.addTask {
                do {
                    try await Task.sleep(for: deadline)
                } catch {
                    return .deadline
                }
                return .deadline
            }

            var responses: [评论响应] = []
            var notFoundCount = 0
            var failedCount = 0
            var maxRetryAfter: TimeInterval?
            var nextRequestIndex = initialRequestCount
            var completedRequestCount = 0
            while completedRequestCount < requests.count,
                  let result = await group.next() {
                switch result {
                case .response(let response):
                    responses.append(response)
                    completedRequestCount += 1
                case .notFound:
                    notFoundCount += 1
                    completedRequestCount += 1
                case .failure(let retryAfter):
                    failedCount += 1
                    completedRequestCount += 1
                    if let retryAfter {
                        maxRetryAfter = max(maxRetryAfter ?? 0, retryAfter)
                    }
                case .deadline:
                    group.cancelAll()
                    let remaining = max(0, requests.count - completedRequestCount)
                    return 评论响应批次(
                        responses: responses,
                        notFoundCount: notFoundCount,
                        failedRequestCount: failedCount + remaining,
                        retryAfterSeconds: maxRetryAfter
                    )
                }
                if nextRequestIndex < requests.count {
                    let nextRequest = requests[nextRequestIndex]
                    nextRequestIndex += 1
                    group.addTask {
                        await executeCommentRequest(nextRequest, using: session)
                    }
                }
            }
            group.cancelAll()
            return 评论响应批次(
                responses: responses,
                notFoundCount: notFoundCount,
                failedRequestCount: failedCount,
                retryAfterSeconds: maxRetryAfter
            )
        }
    }

    private nonisolated static func executeCommentRequest(
        _ request: 评论请求,
        using session: URLSession
    ) async -> 评论请求结果 {
        do {
            let data = try await Self.request(
                request.url,
                using: session,
                accessToken: request.accessToken,
                allowBangumiAuthRecovery: request.allowBangumiAuthRecovery
            )
            return .response(评论响应(request: request, data: data))
        } catch let httpError as 外部HTTP状态错误 where httpError.statusCode == 404 {
            // 未登录访问 Bangumi R18 条目或已删除条目返回明确 404，视为无评论而非网络异常
            return .notFound
        } catch let httpError as 外部HTTP状态错误 {
            return .failure(retryAfter: httpError.retryAfter)
        } catch {
            return .failure(retryAfter: nil)
        }
    }

    private nonisolated static func validateCommentBatch(
        _ batch: 评论响应批次,
        decodedResponseCount: Int,
        hasComments: Bool
    ) throws {
        try Task.checkCancellation()
        if batch.responses.isEmpty {
            // 全部是明确 404（例如未登录访问 Bangumi R18 条目）且无网络失败时，干净返回空列表
            if batch.notFoundCount > 0, batch.failedRequestCount == 0 {
                return
            }
            if let retryAfter = batch.retryAfterSeconds {
                throw 外部HTTP状态错误(statusCode: 429, retryAfter: retryAfter)
            }
            throw URLError(.cannotLoadFromNetwork)
        }
        guard decodedResponseCount > 0 else {
            throw URLError(.cannotDecodeContentData)
        }
        if !hasComments, batch.failedRequestCount > 0 {
            if let retryAfter = batch.retryAfterSeconds {
                throw 外部HTTP状态错误(statusCode: 429, retryAfter: retryAfter)
            }
            throw URLError(.cannotLoadFromNetwork)
        }
    }

    private nonisolated static func request(
        _ url: URL,
        using session: URLSession,
        accessToken: String? = nil,
        allowBangumiAuthRecovery: Bool = false
    ) async throws -> Data {
        func send(token: String?) async throws -> (Data, HTTPURLResponse) {
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue(
                "JiZPaper/PaperVN/1.6.0 (https://github.com/JiZPaper/PaperVN)",
                forHTTPHeaderField: "User-Agent"
            )
            if let token {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            return try await PaperVNConnect网络设置.发送请求(request, session: session)
        }

        let (data, response) = try await send(token: accessToken)
        if (200..<300).contains(response.statusCode) {
            return data
        }

        // Bangumi 令牌在服务端提前失效/吊销时返回 401：先尝试刷新一次令牌，若仍失败则回退到无鉴权请求（公开条目仍可正常加载）
        if response.statusCode == 401, allowBangumiAuthRecovery, accessToken != nil {
            if let refreshed = await Bangumi账户.强制刷新访问令牌(), !refreshed.isEmpty, refreshed != accessToken {
                let (retryData, retryResponse) = try await send(token: refreshed)
                if (200..<300).contains(retryResponse.statusCode) {
                    return retryData
                }
                if retryResponse.statusCode != 401 {
                    throw 外部HTTP状态错误(
                        statusCode: retryResponse.statusCode,
                        retryAfter: parseRetryAfter(retryResponse)
                    )
                }
            }
            let (anonData, anonResponse) = try await send(token: nil)
            if (200..<300).contains(anonResponse.statusCode) {
                return anonData
            }
            throw 外部HTTP状态错误(
                statusCode: anonResponse.statusCode,
                retryAfter: parseRetryAfter(anonResponse)
            )
        }

        throw 外部HTTP状态错误(
            statusCode: response.statusCode,
            retryAfter: parseRetryAfter(response)
        )
    }

    private nonisolated static func parseRetryAfter(_ response: HTTPURLResponse) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespacesAndNewlines),
              let seconds = TimeInterval(raw), seconds > 0 else {
            return nil
        }
        return seconds
    }
}
