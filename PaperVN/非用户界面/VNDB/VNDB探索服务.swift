import Foundation
import CryptoKit

enum VNDB探索服务错误: LocalizedError, Equatable, Sendable {
    case token无效
    case 请求过于频繁
    case 服务暂时不可用
    case 无效响应
    case 请求失败(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .token无效:
            return String(localized: "VNDB Token无效或已过期，请重新登录。")
        case .请求过于频繁:
            return String(localized: "请求过于频繁，请稍后再试。")
        case .服务暂时不可用:
            return String(localized: "VNDB服务暂时不可用，请稍后再试。")
        case .无效响应:
            return String(localized: "VNDB返回了无法识别的数据。")
        case let .请求失败(_, message):
            return String(localized: "VNDB请求失败：\(message)")
        }
    }
}

@MainActor
protocol VNDB探索服务协议: AnyObject {
    func 视觉小说(
        来源: 探索视觉小说来源,
        页码: Int,
        每页: Int,
        强制刷新: Bool
    ) async throws -> 探索页面<探索视觉小说>

    func 发行版本(
        来源: 探索发行来源,
        页码: Int,
        每页: Int,
        强制刷新: Bool
    ) async throws -> 探索页面<探索发行版本>

    func 发行详情(id: String, 强制刷新: Bool) async throws -> 探索发行版本?

    func 角色(
        来源: 探索角色来源,
        页码: Int,
        每页: Int,
        强制刷新: Bool
    ) async throws -> 探索页面<探索角色>

    func 角色详情(id: String, 强制刷新: Bool) async throws -> 探索角色?

    func 制作人员(
        来源: 探索制作人员来源,
        页码: Int,
        每页: Int,
        强制刷新: Bool
    ) async throws -> 探索页面<探索制作人员>

    func 会社(
        来源: 探索会社来源,
        页码: Int,
        每页: Int,
        强制刷新: Bool
    ) async throws -> 探索页面<探索会社>

    func 标签(
        来源: 探索标签来源,
        页码: Int,
        每页: Int,
        强制刷新: Bool
    ) async throws -> 探索页面<探索标签>

    func 所有标签(强制刷新: Bool) async throws -> [探索标签]
    func 已缓存标签目录() -> [探索标签]?

    func 特征(
        来源: 探索特征来源,
        页码: Int,
        每页: Int,
        强制刷新: Bool
    ) async throws -> 探索页面<探索特征>

    func 所有特征(强制刷新: Bool) async throws -> [探索特征]
    func 已缓存特征目录() -> [探索特征]?
    func 随机语录(强制刷新: Bool) async throws -> 探索语录?

    func 清除缓存() async
}

@MainActor
final class VNDB探索服务: VNDB探索服务协议 {
    static let shared = VNDB探索服务()

    private struct 缓存条目<Value: Codable>: Codable {
        let savedAt: Date
        let value: Value
    }

    private struct 完整目录缓存<Item: Codable>: Codable {
        let items: [Item]
        let isComplete: Bool
    }

    private struct 完整目录页面<Item: Codable>: Codable {
        let results: [Item]
        let more: Bool
        let count: Int?
    }

    private let session: URLSession
    private let baseURL: String
    private let cacheDirectory: URL
    private let recommendationDataDirectory: URL
    private let now: @Sendable () -> Date
    private let randomInteger: @Sendable (ClosedRange<Int>) -> Int
    private var memoryCache: [String: Data] = [:]
    private var lastRequestStartedAt: ContinuousClock.Instant?
    private var rateLimitCooldownUntil: ContinuousClock.Instant?
    private var cacheWritesEnabled = true
    private var diskWriteTasks: [UUID: Task<Void, Never>] = [:]
    private var cacheLimitCleanupTask: Task<Void, Never>?
    private var diskWritesSinceLastLimitCheck = 0
    private var lastCacheLimitCheckAt: Date?
    private var 标签目录任务: Task<[探索标签], Error>?
    private var 特征目录任务: Task<[探索特征], Error>?

    private var feedLifetime: TimeInterval {
        缓存策略.当前.exploreFeedLifetime
    }
    private let dailyLifetime: TimeInterval = 24 * 60 * 60
    private let taxonomyLifetime: TimeInterval = 7 * 24 * 60 * 60

    init(
        session: URLSession = .shared,
        baseURL: String = "https://api.vndb.org/kana",
        cacheDirectory: URL? = nil,
        recommendationDataDirectory: URL? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        randomInteger: @escaping @Sendable (ClosedRange<Int>) -> Int = {
            Int.random(in: $0)
        }
    ) {
        self.session = session
        self.baseURL = baseURL.trimmingCharacters(
            in: CharacterSet(charactersIn: "/")
        )
        self.cacheDirectory = cacheDirectory
            ?? FileManager.default.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            ).first!
                .appendingPathComponent("PaperVNExplore", isDirectory: true)
        self.recommendationDataDirectory = recommendationDataDirectory
            ?? FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first!
                .appendingPathComponent(
                    "PaperVNRecommendationAnalysis",
                    isDirectory: true
                )
        self.now = now
        self.randomInteger = randomInteger
        try? FileManager.default.createDirectory(
            at: self.cacheDirectory,
            withIntermediateDirectories: true
        )
        try? FileManager.default.createDirectory(
            at: self.recommendationDataDirectory,
            withIntermediateDirectories: true
        )
        if recommendationDataDirectory == nil {
            var directory = self.recommendationDataDirectory
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try? directory.setResourceValues(resourceValues)
        }
    }

    func 视觉小说(
        来源: 探索视觉小说来源,
        页码: Int = 1,
        每页: Int = 12,
        强制刷新: Bool = false
    ) async throws -> 探索页面<探索视觉小说> {
        let page = max(1, 页码)
        let pageSize = min(100, max(1, 每页))
        let key = "vn_\(来源.id)_\(page)_\(pageSize)"
        let cached: 缓存条目<探索页面<探索视觉小说>>? = page == 1
            ? loadCache(key: key)
            : nil

        if !强制刷新, let cached,
           isFresh(cached.savedAt, lifetime: feedLifetime) {
            return cached.value.markingCache(.fresh)
        }

        do {
            let query = visualNovelQuery(for: 来源)
            let body: [String: Any] = [
                "filters": query.filters,
                "fields": Self.visualNovelFields,
                "sort": query.sort,
                "reverse": query.reverse,
                "results": pageSize,
                "page": page,
                "count": false
            ]
            let response: 探索页面<探索视觉小说> = try await post(
                endpoint: "vn",
                body: body
            )
            if page == 1 { saveCache(response, key: key) }
            if 缓存策略.当前 == .more {
                VNDB服务.shared.prefetchVisualNovelGraph(
                    vnIDs: response.results.map(\.id),
                    maximumDepth: 1
                )
            }
            return response
        } catch {
            if let cached { return cached.value.markingCache(.stale) }
            throw error
        }
    }

    /// 按编号批量读取视觉小说（“为你推荐”补齐标题和封面用），每次最多 100 部，按传入顺序返回。
    func 视觉小说(编号 ids: [String]) async throws -> [探索视觉小说] {
        var results: [String: 探索视觉小说] = [:]
        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = Array(ids[start..<min(start + 100, ids.count)])
            let response: 探索页面<探索视觉小说> = try await post(
                endpoint: "vn",
                body: [
                    "filters": chunk.count == 1
                        ? ["id", "=", chunk[0]]
                        : ["or"] + chunk.map { ["id", "=", $0] as [Any] },
                    "fields": Self.visualNovelFields,
                    "results": chunk.count,
                ]
            )
            for item in response.results { results[item.id] = item }
        }
        return ids.compactMap { results[$0] }
    }

    func 发行版本(
        来源: 探索发行来源,
        页码: Int = 1,
        每页: Int = 24,
        强制刷新: Bool = false
    ) async throws -> 探索页面<探索发行版本> {
        let page = max(1, 页码)
        let pageSize = min(100, max(1, 每页))
        let key = "release_\(来源.id)_\(page)_\(pageSize)"
        let cached: 缓存条目<探索页面<探索发行版本>>? = page == 1
            ? loadCache(key: key)
            : nil
        if !强制刷新, let cached,
           isFresh(cached.savedAt, lifetime: feedLifetime) {
            return cached.value.markingCache(.fresh)
        }
        do {
            let query = releaseQuery(for: 来源)
            let response: 探索页面<探索发行版本> = try await post(
                endpoint: "release",
                body: queryBody(
                    filters: query.filters,
                    fields: Self.releaseFields,
                    sort: query.sort,
                    reverse: query.reverse,
                    page: page,
                    pageSize: pageSize
                )
            )
            if page == 1 { saveCache(response, key: key) }
            return response
        } catch {
            if let cached { return cached.value.markingCache(.stale) }
            throw error
        }
    }

    func 发行详情(id: String, 强制刷新: Bool = false) async throws -> 探索发行版本? {
        try await single(
            endpoint: "release",
            id: id,
            fields: Self.releaseFields,
            key: "release_detail_\(id)",
            lifetime: dailyLifetime,
            force: 强制刷新
        )
    }

    func 角色(
        来源: 探索角色来源,
        页码: Int = 1,
        每页: Int = 24,
        强制刷新: Bool = false
    ) async throws -> 探索页面<探索角色> {
        let query = characterQuery(for: 来源)
        return try await paged(
            endpoint: "character",
            key: "character_\(来源.id)",
            filters: query.filters,
            fields: Self.characterFields,
            sort: "id",
            reverse: query.reverse,
            page: 页码,
            pageSize: 每页,
            lifetime: feedLifetime,
            force: 强制刷新
        )
    }

    /// Today的“今日生日”：今天过生日的主要角色，只取投票较多的视觉小说里的。
    func 今日生日角色(月 month: Int, 日 day: Int, 强制刷新: Bool = false) async throws -> [探索角色] {
        try await paged(
            endpoint: "character",
            key: "character_today_birthday_\(month)_\(day)",
            filters: [
                "and",
                ["birthday", "=", [month, day]],
                ["or", ["role", "=", "main"], ["role", "=", "primary"]],
                ["vn", "=", ["votecount", ">=", 200]]
            ] as [Any],
            fields: Self.characterFields,
            sort: "id",
            reverse: true,
            page: 1,
            pageSize: 24,
            lifetime: dailyLifetime,
            force: 强制刷新
        ).results
    }

    /// Today的角色生日：资料库里这些视觉小说中，在给定日期（月、日）过生日的角色。
    func 生日角色(日期 dates: [(month: Int, day: Int)], 视觉小说 vnIDs: [String]) async throws -> [探索角色] {
        guard !vnIDs.isEmpty, !dates.isEmpty else { return [] }
        let ids = vnIDs.sorted()
        // 缓存键要稳定（hashValue 每次启动都不同）
        let digest = ids.joined(separator: ",").unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1.value) }
        let dateKey = dates.map { "\($0.month)-\($0.day)" }.joined(separator: "_")
        let dateFilters = dates.map { ["birthday", "=", [$0.month, $0.day]] as [Any] }
        return try await paged(
            endpoint: "character",
            key: "character_library_birthday_\(dateKey)_\(ids.count)_\(String(digest, radix: 36))",
            filters: [
                "and",
                dateFilters.count == 1 ? dateFilters[0] : (["or"] as [Any]) + dateFilters.map { $0 as Any },
                ["vn", "=", Self.任一编号(ids)] as [Any]
            ] as [Any],
            fields: Self.characterFields,
            sort: "id",
            reverse: false,
            page: 1,
            pageSize: 100,
            lifetime: dailyLifetime,
            force: false
        ).results
    }

    /// “编号是其中之一”的筛选。只有一个编号时不包一层 or。
    private static func 任一编号(_ ids: [String]) -> [Any] {
        if ids.count == 1 { return ["id", "=", ids[0]] }
        return (["or"] as [Any]) + ids.map { ["id", "=", $0] as Any }
    }

    func 角色详情(id: String, 强制刷新: Bool = false) async throws -> 探索角色? {
        try await single(
            endpoint: "character",
            id: id,
            fields: Self.characterFields,
            key: "character_detail_\(id)",
            lifetime: dailyLifetime,
            force: 强制刷新
        )
    }

    func 制作人员(
        来源: 探索制作人员来源,
        页码: Int = 1,
        每页: Int = 24,
        强制刷新: Bool = false
    ) async throws -> 探索页面<探索制作人员> {
        let sourceFilters = staffFilters(for: 来源)
        return try await paged(
            endpoint: "staff",
            key: "staff_\(来源.id)",
            filters: combine(["ismain", "=", 1], with: sourceFilters),
            fields: Self.staffFields,
            sort: "id",
            reverse: true,
            page: 页码,
            pageSize: 每页,
            lifetime: feedLifetime,
            force: 强制刷新
        )
    }

    func 会社(
        来源: 探索会社来源,
        页码: Int = 1,
        每页: Int = 24,
        强制刷新: Bool = false
    ) async throws -> 探索页面<探索会社> {
        return try await paged(
            endpoint: "producer",
            key: "producer_\(来源.id)",
            filters: producerFilters(for: 来源),
            fields: Self.producerFields,
            sort: "id",
            reverse: true,
            page: 页码,
            pageSize: 每页,
            lifetime: feedLifetime,
            force: 强制刷新
        )
    }

    func 标签(
        来源: 探索标签来源,
        页码: Int = 1,
        每页: Int = 40,
        强制刷新: Bool = false
    ) async throws -> 探索页面<探索标签> {
        if !强制刷新,
           let cachedPage = 完整标签缓存页面(
               来源: 来源,
               页码: 页码,
               每页: 每页
           ) {
            return cachedPage
        }

        let filters: Any = switch 来源 {
        case .popular: []
        case let .category(category): ["category", "=", category.rawValue]
        }
        return try await paged(
            endpoint: "tag",
            key: "tag_\(来源.id)",
            filters: filters,
            fields: Self.tagFields,
            sort: "vn_count",
            reverse: true,
            page: 页码,
            pageSize: 每页,
            lifetime: taxonomyLifetime,
            force: 强制刷新
        )
    }

    func 所有标签(强制刷新: Bool = false) async throws -> [探索标签] {
        let cached = 完整标签缓存()
        if !强制刷新, let cached {
            return cached.value.items
        }
        if let task = 标签目录任务 { return try await task.value }

        // 完整目录有三千多个、要三十多次请求（每次间隔 3 秒），放在共享的任务里：
        // 关掉筛选页面不会中断，再次打开时接着等同一个任务；已下载的页面一周内不重新请求，中途失败下次从断开的地方继续
        let task = Task { () throws -> [探索标签] in
            defer { self.标签目录任务 = nil }
            do {
                let items: [探索标签] = try await self.获取完整目录可续传(
                    endpoint: "tag",
                    fields: Self.tagFields,
                    pageCacheKeyPrefix: "recommendation_tag_catalog_v1"
                )
                self.saveCache(完整目录缓存(items: items, isComplete: true), key: "tag_catalog_all")
                return items
            } catch {
                if let cached { return cached.value.items }
                throw error
            }
        }
        标签目录任务 = task
        return try await task.value
    }

    /// 筛选页面用：有完整目录就用（过期了在后台刷新），没有时等待下载。
    func 标签目录需要刷新() -> Bool {
        guard let cached = 完整标签缓存() else { return true }
        return !isFresh(cached.savedAt, lifetime: taxonomyLifetime)
    }

    /// 按名称搜索标签（完整目录还没下载完时，筛选页面里的搜索用）。
    func 搜索标签(_ 关键词: String) async throws -> [探索标签] {
        let page: 完整目录页面<探索标签> = try await post(
            endpoint: "tag",
            body: [
                "filters": ["search", "=", 关键词],
                "fields": Self.tagFields,
                "sort": "vn_count",
                "reverse": true,
                "results": 50
            ]
        )
        return page.results
    }

    func 已缓存标签目录() -> [探索标签]? {
        完整标签缓存()?.value.items
    }

    func 特征(
        来源: 探索特征来源 = .popular,
        页码: Int = 1,
        每页: Int = 40,
        强制刷新: Bool = false
    ) async throws -> 探索页面<探索特征> {
        try await paged(
            endpoint: "trait",
            key: "trait_\(来源.id)",
            filters: [],
            fields: Self.traitFields,
            sort: "char_count",
            reverse: true,
            page: 页码,
            pageSize: 每页,
            lifetime: taxonomyLifetime,
            force: 强制刷新
        )
    }

    func 所有特征(强制刷新: Bool = false) async throws -> [探索特征] {
        let cached = 完整特征缓存()
        if !强制刷新, let cached {
            return cached.value.items
        }
        if let task = 特征目录任务 { return try await task.value }

        // 与标签目录相同：共享的任务，关掉页面不中断，可以续传
        let task = Task { () throws -> [探索特征] in
            defer { self.特征目录任务 = nil }
            do {
                let items: [探索特征] = try await self.获取完整目录可续传(
                    endpoint: "trait",
                    fields: Self.traitCatalogFields,
                    pageCacheKeyPrefix: "recommendation_trait_catalog_v1"
                )
                self.saveCache(完整目录缓存(items: items, isComplete: true), key: "trait_catalog_all")
                return items
            } catch {
                if let cached { return cached.value.items }
                throw error
            }
        }
        特征目录任务 = task
        return try await task.value
    }

    func 特征目录需要刷新() -> Bool {
        guard let cached = 完整特征缓存() else { return true }
        return !isFresh(cached.savedAt, lifetime: taxonomyLifetime)
    }

    /// 按名称搜索特征（完整目录还没下载完时，筛选页面里的搜索用）。
    func 搜索特征(_ 关键词: String) async throws -> [探索特征] {
        let page: 完整目录页面<探索特征> = try await post(
            endpoint: "trait",
            body: [
                "filters": ["search", "=", 关键词],
                "fields": Self.traitCatalogFields,
                "sort": "char_count",
                "reverse": true,
                "results": 50
            ]
        )
        return page.results
    }

    func 已缓存特征目录() -> [探索特征]? {
        完整特征缓存()?.value.items
    }

    private func 完整标签缓存()
        -> 缓存条目<完整目录缓存<探索标签>>? {
        let cached: 缓存条目<完整目录缓存<探索标签>>? = loadCache(
            key: "tag_catalog_all"
        )
        guard let cached, cached.value.isComplete, !cached.value.items.isEmpty else {
            return nil
        }
        return cached
    }

    private func 完整特征缓存()
        -> 缓存条目<完整目录缓存<探索特征>>? {
        let cached: 缓存条目<完整目录缓存<探索特征>>? = loadCache(
            key: "trait_catalog_all"
        )
        guard let cached, cached.value.isComplete, !cached.value.items.isEmpty else {
            return nil
        }
        return cached
    }

    private func 完整标签缓存页面(
        来源: 探索标签来源,
        页码: Int,
        每页: Int
    ) -> 探索页面<探索标签>? {
        guard let cached = 完整标签缓存(),
              isFresh(cached.savedAt, lifetime: taxonomyLifetime) else {
            return nil
        }

        let filtered: [探索标签]
        switch 来源 {
        case .popular:
            filtered = cached.value.items
        case let .category(category):
            filtered = cached.value.items.filter {
                $0.category == category.rawValue
            }
        }

        let sorted = filtered.sorted { lhs, rhs in
            let lhsCount = lhs.visualNovelCount ?? Int.min
            let rhsCount = rhs.visualNovelCount ?? Int.min
            if lhsCount != rhsCount { return lhsCount > rhsCount }

            let nameOrder = lhs.name.localizedStandardCompare(rhs.name)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.id.localizedStandardCompare(rhs.id) == .orderedAscending
        }

        let normalizedPage = max(1, 页码)
        let normalizedSize = min(100, max(1, 每页))
        let start = (normalizedPage - 1) * normalizedSize
        let end = min(sorted.count, start + normalizedSize)
        let results = start < sorted.count ? Array(sorted[start..<end]) : []
        let cacheState: 探索缓存状态 = isFresh(
            cached.savedAt,
            lifetime: taxonomyLifetime
        ) ? .fresh : .stale

        return 探索页面(
            results: results,
            more: end < sorted.count,
            count: sorted.count,
            cacheState: cacheState
        )
    }

    /// 先用一周内下载过的页面拼（续传）；页面之间不一致（总数对不上）时全部重新下载。
    private func 获取完整目录可续传<Item: Codable & Identifiable>(
        endpoint: String,
        fields: String,
        pageCacheKeyPrefix: String
    ) async throws -> [Item] where Item.ID == String {
        do {
            return try await 获取完整目录(
                endpoint: endpoint,
                fields: fields,
                pageCacheKeyPrefix: pageCacheKeyPrefix,
                页面有效期: taxonomyLifetime
            )
        } catch VNDB探索服务错误.无效响应 {
            return try await 获取完整目录(
                endpoint: endpoint,
                fields: fields,
                pageCacheKeyPrefix: pageCacheKeyPrefix,
                强制刷新: true
            )
        }
    }

    private func 获取完整目录<Item: Codable & Identifiable>(
        endpoint: String,
        fields: String,
        pageCacheKeyPrefix: String,
        强制刷新: Bool = false,
        页面有效期: TimeInterval? = nil
    ) async throws -> [Item] where Item.ID == String {
        var pageNumber = 1
        var items: [Item] = []
        var seen: Set<String> = []
        var hasMore = true
        var expectedCount: Int?

        while hasMore {
            try Task.checkCancellation()
            let pageKey = "\(pageCacheKeyPrefix)_page_\(pageNumber)"
            let cachedPage: 缓存条目<完整目录页面<Item>>? = loadCache(
                key: pageKey
            )
            let page: 完整目录页面<Item>
            if !强制刷新,
               let cachedPage,
               页面有效期.map({ isFresh(cachedPage.savedAt, lifetime: $0) }) ?? true {
                page = cachedPage.value
            } else {
                page = try await post(
                    endpoint: endpoint,
                    body: [
                        "filters": [],
                        "fields": fields,
                        "sort": "id",
                        "reverse": false,
                        "results": 100,
                        "page": pageNumber,
                        "count": pageNumber == 1
                    ]
                )
                saveCache(page, key: pageKey)
            }
            if pageNumber == 1 {
                expectedCount = page.count
            }
            items.append(contentsOf: page.results.filter {
                seen.insert($0.id).inserted
            })
            hasMore = page.more
            pageNumber += 1
        }

        guard !hasMore,
              !items.isEmpty,
              expectedCount.map({ $0 == items.count }) ?? true else {
            throw VNDB探索服务错误.无效响应
        }
        return items
    }

    func 随机语录(强制刷新: Bool = false) async throws -> 探索语录? {
        let key = "random_quote"
        let cached: 缓存条目<探索语录>? = loadCache(key: key)
        if !强制刷新, let cached,
           isFresh(cached.savedAt, lifetime: dailyLifetime) {
            return cached.value
        }
        do {
            let response: 探索页面<探索语录> = try await post(
                endpoint: "quote",
                body: [
                    "filters": ["random", "=", 1],
                    "fields": Self.quoteFields,
                    "results": 1
                ]
            )
            if let quote = response.results.first {
                saveCache(quote, key: key)
                return quote
            }
            return cached?.value
        } catch {
            if let cached { return cached.value }
            throw error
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
        ) else {
            return 0
        }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: keys),
                  values.isRegularFile == true else {
                continue
            }
            total += Int64(
                values.totalFileAllocatedSize ?? values.fileSize ?? 0
            )
        }
        return total
    }

    func 清除缓存() async {
        cacheWritesEnabled = false
        cacheLimitCleanupTask?.cancel()
        await cacheLimitCleanupTask?.value
        cacheLimitCleanupTask = nil
        let pendingWrites = Array(diskWriteTasks.values)
        diskWriteTasks.removeAll()
        for task in pendingWrites {
            task.cancel()
            await task.value
        }
        diskWritesSinceLastLimitCheck = 0
        lastCacheLimitCheckAt = nil
        memoryCache.removeAll()
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )
    }

    private func paged<Item: Codable>(
        endpoint: String,
        key: String,
        filters: Any,
        fields: String,
        sort: String,
        reverse: Bool,
        page: Int,
        pageSize: Int,
        lifetime: TimeInterval,
        force: Bool
    ) async throws -> 探索页面<Item> {
        let normalizedPage = max(1, page)
        let normalizedSize = min(100, max(1, pageSize))
        let cacheKey = "\(key)_\(normalizedPage)_\(normalizedSize)"
        let cached: 缓存条目<探索页面<Item>>? = normalizedPage == 1
            ? loadCache(key: cacheKey)
            : nil
        if !force, let cached, isFresh(cached.savedAt, lifetime: lifetime) {
            return cached.value.markingCache(.fresh)
        }
        do {
            let response: 探索页面<Item> = try await post(
                endpoint: endpoint,
                body: queryBody(
                    filters: filters,
                    fields: fields,
                    sort: sort,
                    reverse: reverse,
                    page: normalizedPage,
                    pageSize: normalizedSize
                )
            )
            if normalizedPage == 1 { saveCache(response, key: cacheKey) }
            return response
        } catch {
            if let cached { return cached.value.markingCache(.stale) }
            throw error
        }
    }

    private func single<Item: Codable>(
        endpoint: String,
        id: String,
        extraFilter: Any? = nil,
        fields: String,
        key: String,
        lifetime: TimeInterval,
        force: Bool
    ) async throws -> Item? {
        let cached: 缓存条目<Item>? = loadCache(key: key)
        if !force, let cached, isFresh(cached.savedAt, lifetime: lifetime) {
            return cached.value
        }
        let idFilter: [Any] = ["id", "=", id]
        let filters = extraFilter.map { combine(idFilter, with: $0) } ?? idFilter
        do {
            let page: 探索页面<Item> = try await post(
                endpoint: endpoint,
                body: [
                    "filters": filters,
                    "fields": fields,
                    "results": 1
                ]
            )
            if let item = page.results.first { saveCache(item, key: key) }
            return page.results.first ?? cached?.value
        } catch {
            if let cached { return cached.value }
            throw error
        }
    }

    private func post<Value: Decodable>(
        endpoint: String,
        body: [String: Any],
        token: String? = nil
    ) async throws -> Value {
        guard let url = URL(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token, !token.isEmpty {
            request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await perform(request)
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private func get<Value: Decodable>(endpoint: String) async throws -> Value {
        let data = try await getData(endpoint: endpoint)
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private func getData(endpoint: String) async throws -> Data {
        guard let url = URL(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }
        return try await perform(URLRequest(url: url))
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        cacheWritesEnabled = true
        let throttleBackoffs = [15, 45, 90]
        var throttleAttempt = 0
        while true {
            try await waitForRequestSlot()
            let (data, response) = try await PaperVNConnect网络设置.发送请求(
                request,
                session: session
            )
            switch response.statusCode {
            case 200...299:
                return data
            case 401:
                throw VNDB探索服务错误.token无效
            case 429:
                guard throttleAttempt < throttleBackoffs.count else {
                    throw VNDB探索服务错误.请求过于频繁
                }
                scheduleRateLimitCooldown(
                    response: response,
                    fallbackSeconds: throttleBackoffs[throttleAttempt]
                )
                throttleAttempt += 1
            case 500, 502, 503, 504:
                throw VNDB探索服务错误.服务暂时不可用
            default:
                let message = String(
                    data: data,
                    encoding: .utf8
                )?.trimmingCharacters(in: .whitespacesAndNewlines)
                throw VNDB探索服务错误.请求失败(
                    statusCode: response.statusCode,
                    message: message?.isEmpty == false
                        ? message!
                        : HTTPURLResponse.localizedString(
                            forStatusCode: response.statusCode
                        )
                )
            }
        }
    }

    private func waitForRequestSlot() async throws {
        let clock = ContinuousClock()
        while true {
            try Task.checkCancellation()
            let current = clock.now
            let previousLast = lastRequestStartedAt
            var scheduled = current
            if let lastRequestStartedAt {
                scheduled = max(
                    scheduled,
                    lastRequestStartedAt.advanced(by: .milliseconds(1200))
                )
            }
            if let rateLimitCooldownUntil {
                scheduled = max(scheduled, rateLimitCooldownUntil)
            }

            lastRequestStartedAt = scheduled
            if current < scheduled {
                do {
                    try await Task.sleep(until: scheduled, clock: clock)
                } catch {
                    // 任务取消时释放刚占用的时间槽，避免后续正常请求白白等待已取消的任务
                    if lastRequestStartedAt == scheduled {
                        lastRequestStartedAt = previousLast
                    }
                    throw error
                }
            }

            let resumedAt = clock.now
            if let rateLimitCooldownUntil, rateLimitCooldownUntil > resumedAt {
                continue
            }
            if rateLimitCooldownUntil != nil {
                self.rateLimitCooldownUntil = nil
            }
            return
        }
    }

    private func scheduleRateLimitCooldown(
        response: HTTPURLResponse,
        fallbackSeconds: Int
    ) {
        let headerSeconds = response.value(
            forHTTPHeaderField: "Retry-After"
        ).flatMap(Int.init)
        let seconds = min(
            300,
            max(fallbackSeconds, headerSeconds ?? 0)
        )
        let clock = ContinuousClock()
        let proposed = clock.now.advanced(by: .seconds(seconds))
        rateLimitCooldownUntil = max(
            rateLimitCooldownUntil ?? proposed,
            proposed
        )
    }

    private func visualNovelQuery(
        for source: 探索视觉小说来源
    ) -> (filters: Any, sort: String, reverse: Bool) {
        let commonFinished: [Any] = [
            "and",
            ["released", "<=", "today"],
            ["devstatus", "!=", 2]
        ]
        switch source {
        case .popular:
            return (commonFinished, "votecount", true)
        case .topRated:
            return (combine(commonFinished, with: ["votecount", ">=", 50]), "rating", true)
        case .recent:
            return (commonFinished, "released", true)
        case .upcoming:
            return (
                ["and", ["released", ">", "today"], ["released", "!=", "TBA"], ["devstatus", "!=", 2]],
                "released",
                false
            )
        case let .tag(id, _):
            return (["tag", "=", id], "votecount", true)
        case let .language(code, _):
            return (["lang", "=", code], "votecount", true)
        case let .platform(code, _):
            return (["platform", "=", code], "votecount", true)
        case let .length(value):
            return (["length", "=", min(5, max(1, value))], "votecount", true)
        case let .releaseYear(year):
            return (
                ["and", ["released", ">=", "\(year)-01-01"], ["released", "<", "\(year + 1)-01-01"]],
                "released",
                true
            )
        case let .producer(id, _):
            return (["developer", "=", ["id", "=", id]], "votecount", true)
        case let .staff(id, _):
            return (["staff", "=", ["id", "=", id]], "votecount", true)
        }
    }

    private func releaseQuery(
        for source: 探索发行来源
    ) -> (filters: Any, sort: String, reverse: Bool) {
        switch source {
        case .recent:
            return (["released", "<=", "today"], "released", true)
        case .upcoming:
            return (["and", ["released", ">", "today"], ["released", "!=", "TBA"]], "released", false)
        case .freeware:
            return (["freeware", "=", 1], "released", true)
        case .official:
            return (["official", "=", 1], "released", true)
        case let .language(code, _):
            return (["lang", "=", code], "released", true)
        case let .platform(code, _):
            return (["platform", "=", code], "released", true)
        case let .visualNovel(id, _):
            return (["vn", "=", ["id", "=", id]], "released", true)
        case let .producer(id, _):
            return (["producer", "=", ["id", "=", id]], "released", true)
        }
    }

    private func characterQuery(
        for source: 探索角色来源
    ) -> (filters: Any, reverse: Bool) {
        switch source {
        case .recentlyAdded:
            return ([], true)
        case let .trait(id, _):
            return (["trait", "=", id], true)
        case let .role(role):
            return (["role", "=", role], true)
        case let .birthday(month, day):
            return (["birthday", "=", [month, day ?? 0]], true)
        case let .visualNovel(id, _):
            return (["vn", "=", ["id", "=", id]], true)
        }
    }

    private func staffFilters(for source: 探索制作人员来源) -> Any {
        switch source {
        case .recentlyAdded: return []
        case let .language(code, _): return ["lang", "=", code]
        case let .gender(value): return ["gender", "=", value]
        case let .role(code, _): return ["role", "=", code]
        }
    }

    private func producerFilters(for source: 探索会社来源) -> Any {
        switch source {
        case .recentlyAdded: return []
        case let .language(code, _): return ["lang", "=", code]
        case let .type(type): return ["type", "=", type.rawValue]
        }
    }

    private func queryBody(
        filters: Any,
        fields: String,
        sort: String,
        reverse: Bool,
        page: Int,
        pageSize: Int
    ) -> [String: Any] {
        [
            "filters": filters,
            "fields": fields,
            "sort": sort,
            "reverse": reverse,
            "results": min(100, max(1, pageSize)),
            "page": max(1, page),
            "count": false
        ]
    }

    private func combine(_ lhs: Any, with rhs: Any) -> [Any] {
        if let lhs = lhs as? [Any], lhs.isEmpty { return rhs as? [Any] ?? [rhs] }
        if let rhs = rhs as? [Any], rhs.isEmpty { return lhs as? [Any] ?? [lhs] }
        return ["and", lhs, rhs]
    }

    private func loadCache<Value: Codable>(
        key: String
    ) -> 缓存条目<Value>? {
        let decoder = JSONDecoder()
        if let data = memoryCache[key],
           let value = try? decoder.decode(缓存条目<Value>.self, from: data) {
            return value
        }
        let data: Data?
        if let stored = try? Data(contentsOf: dataURL(for: key)) {
            data = stored
        } else if isPersistentRecommendationData(key),
                  let legacy = try? Data(contentsOf: cacheURL(for: key)) {
            data = legacy
            if cacheWritesEnabled {
                try? legacy.write(to: dataURL(for: key), options: .atomic)
            }
        } else {
            data = nil
        }
        guard let data,
              let value = try? decoder.decode(缓存条目<Value>.self, from: data) else {
            return nil
        }
        if shouldRetainCacheInMemory(key) {
            memoryCache[key] = data
        }
        return value
    }

    private func saveCache<Value: Codable>(_ value: Value, key: String) {
        guard cacheWritesEnabled else { return }
        let entry = 缓存条目(savedAt: now(), value: value)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        if shouldRetainCacheInMemory(key) {
            memoryCache[key] = data
        } else {
            memoryCache[key] = nil
        }
        let targetURL = dataURL(for: key)
        let taskID = UUID()
        let task = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            try? data.write(to: targetURL, options: .atomic)
        }
        diskWriteTasks[taskID] = task
        Task { [weak self] in
            await task.value
            self?.enforceCacheLimitIfNeeded()
            self?.diskWriteTasks[taskID] = nil
        }
    }

    private func enforceCacheLimitIfNeeded() {
        guard let maximum = 缓存策略.当前.maximumCacheBytes,
              maximum > 0 else {
            return
        }
        diskWritesSinceLastLimitCheck += 1
        let current = now()
        let elapsed = lastCacheLimitCheckAt.map { current.timeIntervalSince($0) } ?? .infinity
        guard (diskWritesSinceLastLimitCheck >= 15 || elapsed >= 45),
              cacheLimitCleanupTask == nil else {
            return
        }
        diskWritesSinceLastLimitCheck = 0
        lastCacheLimitCheckAt = current
        let directory = cacheDirectory
        let cleanupTask = Task.detached(priority: .utility) {
            Self.清理超限探索缓存(directory: directory, maximum: maximum)
        }
        cacheLimitCleanupTask = cleanupTask
        Task { [weak self] in
            await cleanupTask.value
            guard let self else { return }
            if self.cacheLimitCleanupTask == cleanupTask {
                self.cacheLimitCleanupTask = nil
            }
        }
    }

    private nonisolated static func 清理超限探索缓存(
        directory: URL,
        maximum: Int64
    ) {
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
        ) else {
            return
        }
        var files: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard !Task.isCancelled else { return }
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { continue }
            let size = Int64(
                values.totalFileAllocatedSize ?? values.fileSize ?? 0
            )
            files.append((
                url: url,
                size: size,
                date: values.contentModificationDate ?? .distantPast
            ))
            total += size
        }
        let protectedPrefixes = [
            "tag_catalog_all",
            "trait_catalog_all",
            "recommendation_tag_catalog_v1_page_",
            "recommendation_trait_catalog_v1_page_"
        ]
        for file in files.sorted(by: { $0.date < $1.date }) {
            guard !Task.isCancelled else { break }
            let name = file.url.deletingPathExtension().lastPathComponent
            if protectedPrefixes.contains(where: name.hasPrefix) {
                continue
            }
            guard total > maximum else { break }
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    private func isFresh(_ date: Date, lifetime: TimeInterval) -> Bool {
        now().timeIntervalSince(date) < lifetime
    }

    private func cacheURL(for key: String) -> URL {
        cacheDirectory.appendingPathComponent(safeFilename(for: key) + ".json")
    }

    private func dataURL(for key: String) -> URL {
        let directory = isPersistentRecommendationData(key)
            ? recommendationDataDirectory
            : cacheDirectory
        return directory.appendingPathComponent(safeFilename(for: key) + ".json")
    }

    private func safeFilename(for key: String) -> String {
        let safe = key.map { character -> Character in
            character.isLetter || character.isNumber || character == "-" || character == "_"
                ? character
                : "_"
        }
        return String(safe)
    }

    private func isPersistentRecommendationData(_ key: String) -> Bool {
        key.hasPrefix("recommendation_")
            || key.hasPrefix("recommendations_")
            || key == "tag_catalog_all"
            || key == "trait_catalog_all"
            || key == "stats"
    }

    private func shouldRetainCacheInMemory(_ key: String) -> Bool {
        !(isPersistentRecommendationData(key) && key.contains("_page_"))
    }

    private static let visualNovelFields = """
    title,alttitle,titles{lang,title,latin,official,main},aliases,released,languages,platforms,\
    image{id,url,thumbnail,dims,sexual,violence},length,length_minutes,rating,votecount,\
    tags{id,name,rating,spoiler,lie,category},developers{id,name,original,lang,type},\
    relations{id,relation,relation_official}
    """

    private static let releaseFields = """
    title,alttitle,languages{lang,title,latin,mtl,main},platforms,media{medium,qty},\
    vns{rtype,id,title,titles{lang,title,latin,official,main},image{id,url,thumbnail,dims,sexual,violence}},\
    producers{developer,publisher,id,name,original},\
    images{id,url,thumbnail,dims,sexual,violence,type,vn,languages,photo},\
    released,minage,patch,freeware,uncensored,official,has_ero,resolution,engine,voiced,notes,gtin,catalog,\
    extlinks{url,label,name,id}
    """

    private static let characterFields = """
    name,original,aliases,description,image{id,url,dims,sexual,violence},blood_type,height,weight,bust,waist,hips,cup,age,birthday,sex,gender,\
    vns{spoiler,role,id,title,titles{lang,title,latin,official,main},image{id,url,thumbnail,dims,sexual,violence}},\
    traits{spoiler,lie,id,name,group_name,sexual}
    """

    private static let staffFields = "name,original,aid,ismain,lang,gender,description,extlinks{url,label,name,id},aliases{aid,name,latin,ismain}"
    private static let producerFields = "name,original,aliases,lang,type,description,extlinks{url,label,name,id}"
    private static let tagFields = "name,aliases,description,category,searchable,applicable,vn_count"
    private static let traitFields = "name,aliases,description,searchable,applicable,sexual,group_id,group_name,char_count"
    private static let traitCatalogFields = "name,sexual,group_id,group_name,char_count"
    private static let quoteFields = "quote,score,vn{id,title,titles{lang,title,latin,official,main},image{id,url,thumbnail,dims,sexual,violence}},character{id,name,original,image{id,url,dims,sexual,violence}}"
    private static let userListFields = """
    added,voted,lastmod,vote,started,finished,labels{id,label},vn{title,titles{lang,title,latin,official,main},\
    image{url,thumbnail,dims,sexual,violence},languages,platforms,length,rating,votecount,\
    tags{id,name,rating,spoiler,lie,category},developers{id,name},\
    relations{id,relation,relation_official}}
    """
}

