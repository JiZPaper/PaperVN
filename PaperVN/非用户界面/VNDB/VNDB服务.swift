import Foundation
import Combine
import OSLog
@preconcurrency import BackgroundTasks
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import CryptoKit


@MainActor
final class VNDB服务: ObservableObject, VNDB搜索服务协议 {
    static let shared = VNDB服务()

    @Published var isLoading = false
    @Published var errorMessage: String?

    let baseURL: String
    let session: URLSession
    // added：资料库的“添加日期”和按添加时间排序要用（以前没有请求，视觉小说的添加日期一直是空的）
    let userListFields = """
    id,added,lastmod,vote,started,finished,notes,labels{id,label},\
    releases{list_status,id,title,alttitle,released,languages{lang,title,latin,mtl,main},platforms},\
    vn{title,titles{lang,title,latin,official,main},image{url,thumbnail,dims,sexual,violence},rating,votecount,released}
    """

    static let searchReleaseFields = """
    title,alttitle,languages{lang,title,latin,mtl,main},platforms,media{medium,qty},\
    vns{rtype,id,title,titles{lang,title,latin,official,main},image{id,url,thumbnail,dims,sexual,violence}},\
    producers{developer,publisher,id,name,original},images{id,url,thumbnail,dims,sexual,violence,type,vn,languages,photo},\
    released,minage,patch,freeware,uncensored,official,has_ero,resolution,engine,voiced,notes,gtin,catalog,\
    extlinks{url,label,name,id}
    """
    static let searchStaffFields = "name,original,aid,ismain,lang,gender,description,extlinks{url,label,name,id},aliases{aid,name,latin,ismain}"
    static let searchProducerFields = "name,original,aliases,lang,type,description,extlinks{url,label,name,id}"
    var searchCacheLifetime: TimeInterval {
        缓存策略.当前.searchLifetime
    }

    var detailCacheLifetime: TimeInterval {
        缓存策略.当前.visualNovelDetailLifetime
    }
    let eventMetadataCacheLifetime: TimeInterval = 12 * 60 * 60
    let eventLibraryCacheLifetime: TimeInterval = 10 * 60
    var releaseCacheLifetime: TimeInterval {
        缓存策略.当前.releaseLifetime
    }
    let userCacheLifetime: TimeInterval = 10 * 60
    let schemaCacheLifetime: TimeInterval = 30 * 24 * 60 * 60

    struct 缓存条目<Value: Codable>: Codable {
        let savedAt: Date
        let value: Value
    }

    var visualNovelMemoryCache:
        [String: 缓存条目<视觉小说详细信息>] = [:]
    var eventMetadataMemoryCache:
        [String: 缓存条目<VNDB视觉小说活动元数据>] = [:]
    var eventLibraryMemoryCache:
        [String: 缓存条目<[VNDB用户资料库活动项目]>] = [:]
    var characterMemoryCache:
        [String: 缓存条目<角色详细信息>] = [:]
    var releaseMemoryCache:
        [String: 缓存条目<[视觉小说发行版本]>] = [:]
    var userListMemoryCache:
        [String: 缓存条目<用户列表响应>] = [:]
    var userItemMemoryCache:
        [String: 缓存条目<用户列表项目?>] = [:]
    var schemaMemoryCache: 缓存条目<VNDB搜索筛选目录>?
    var validatedListWriteTokens: Set<String> = []
    var recentPrefetchTask: Task<Void, Never>?
    var graphPrefetchTask: Task<Void, Never>?
    var prefetchedRecentVNIDs: Set<String> = []
    var diskWriteTasks: [UUID: Task<Void, Never>] = [:]
    var cacheLimitCleanupTask: Task<Void, Never>?
    var diskWritesSinceLastLimitCheck = 0
    var lastCacheLimitCheckAt: Date?
    var cacheWritesEnabled = true
    /// VNDB 返回 429 后的冷却：期间新请求先等冷却结束，免得接着撞上限流
    var 限流冷却截止: ContinuousClock.Instant?
    /// 冷却结束后逐个放行的请求时间，所有请求同时重发会再次超出限流
    var 冷却后放行时间: ContinuousClock.Instant?
    var 连续限流次数 = 0
    var lastSearchCacheCleanupAt: Date?
    let cacheDirectory: URL

    private convenience init() {
        self.init(session: .shared)
    }

    init(
        session: URLSession,
        baseURL: String = "https://api.vndb.org/kana",
        cacheDirectory: URL? = nil
    ) {
        self.session = session
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let root = cacheDirectory ?? FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first!
        self.cacheDirectory = cacheDirectory == nil
            ? root.appendingPathComponent("PaperVNContentCache", isDirectory: true)
            : root
        try? FileManager.default.createDirectory(
            at: self.cacheDirectory,
            withIntermediateDirectories: true
        )
    }

    func cacheSizeInBytes() -> Int64 {
        Int64(URLCache.shared.currentDiskUsage)
            + diskUsage(of: cacheDirectory)
    }

    func clearCache() async {
        cacheWritesEnabled = false
        recentPrefetchTask?.cancel()
        recentPrefetchTask = nil
        graphPrefetchTask?.cancel()
        graphPrefetchTask = nil
        cacheLimitCleanupTask?.cancel()
        await cacheLimitCleanupTask?.value
        cacheLimitCleanupTask = nil
        let pendingWrites = Array(diskWriteTasks.values)
        diskWriteTasks.removeAll()
        for task in pendingWrites {
            task.cancel()
            await task.value
        }
        cacheWritesEnabled = false
        diskWritesSinceLastLimitCheck = 0
        lastCacheLimitCheckAt = nil
        prefetchedRecentVNIDs.removeAll()
        visualNovelMemoryCache.removeAll()
        eventMetadataMemoryCache.removeAll()
        eventLibraryMemoryCache.removeAll()
        characterMemoryCache.removeAll()
        releaseMemoryCache.removeAll()
        userListMemoryCache.removeAll()
        userItemMemoryCache.removeAll()
        schemaMemoryCache = nil
        let oldURLCache = URLCache.shared
        oldURLCache.removeAllCachedResponses()
        oldURLCache.memoryCapacity = 0
        oldURLCache.diskCapacity = 0
        缓存策略.应用URLCache配置()

        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )
    }

    func clearTransientDetailCache() async {
        cacheLimitCleanupTask?.cancel()
        await cacheLimitCleanupTask?.value
        cacheLimitCleanupTask = nil
        let pendingWrites = Array(diskWriteTasks.values)
        diskWriteTasks.removeAll()
        for task in pendingWrites {
            task.cancel()
            await task.value
        }

        visualNovelMemoryCache.removeAll()
        characterMemoryCache.removeAll()
        releaseMemoryCache.removeAll()

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }

        let transientPrefixes = [
            "vn_detail_v2_",
            "character_detail_",
            "vn_releases_"
        ]
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            guard transientPrefixes.contains(where: name.hasPrefix) else {
                continue
            }
            try? FileManager.default.removeItem(at: file)
        }
    }

    func diskUsage(of directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .fileSizeKey,
            .totalFileAllocatedSizeKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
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


    func visualNovelCacheEntry(
        for key: String
    ) -> 缓存条目<视觉小说详细信息>? {
        if let cached = visualNovelMemoryCache[key] {
            guard isFresh(cached.savedAt, lifetime: detailCacheLifetime) else {
                visualNovelMemoryCache[key] = nil
                try? FileManager.default.removeItem(at: cacheFileURL(for: key))
                return nil
            }
            return cached
        }
        guard let cached: 缓存条目<视觉小说详细信息> = loadDiskCache(
            key: key
        ) else {
            return nil
        }
        guard isFresh(cached.savedAt, lifetime: detailCacheLifetime) else {
            try? FileManager.default.removeItem(at: cacheFileURL(for: key))
            return nil
        }
        visualNovelMemoryCache[key] = cached
        return cached
    }

    func characterCacheEntry(
        for key: String
    ) -> 缓存条目<角色详细信息>? {
        if let cached = characterMemoryCache[key] {
            guard isFresh(
                cached.savedAt,
                lifetime: 缓存策略.当前.characterDetailLifetime
            ) else {
                characterMemoryCache[key] = nil
                try? FileManager.default.removeItem(at: cacheFileURL(for: key))
                return nil
            }
            return cached
        }
        guard let cached: 缓存条目<角色详细信息> = loadDiskCache(
            key: key
        ) else {
            return nil
        }
        guard isFresh(
            cached.savedAt,
            lifetime: 缓存策略.当前.characterDetailLifetime
        ) else {
            try? FileManager.default.removeItem(at: cacheFileURL(for: key))
            return nil
        }
        characterMemoryCache[key] = cached
        return cached
    }

    func releaseCacheEntry(
        for key: String
    ) -> 缓存条目<[视觉小说发行版本]>? {
        if let cached = releaseMemoryCache[key] {
            guard isFresh(cached.savedAt, lifetime: releaseCacheLifetime) else {
                releaseMemoryCache[key] = nil
                try? FileManager.default.removeItem(at: cacheFileURL(for: key))
                return nil
            }
            return cached
        }
        guard let cached: 缓存条目<[视觉小说发行版本]> = loadDiskCache(
            key: key
        ) else {
            return nil
        }
        guard isFresh(cached.savedAt, lifetime: releaseCacheLifetime) else {
            try? FileManager.default.removeItem(at: cacheFileURL(for: key))
            return nil
        }
        releaseMemoryCache[key] = cached
        return cached
    }

    func userListCacheEntry(
        for key: String
    ) -> 缓存条目<用户列表响应>? {
        if let cached = userListMemoryCache[key] {
            return cached
        }
        guard let cached: 缓存条目<用户列表响应> = loadDiskCache(
            key: key
        ) else {
            return nil
        }
        userListMemoryCache[key] = cached
        return cached
    }

    func userItemCacheEntry(
        for key: String
    ) -> 缓存条目<用户列表项目?>? {
        if let cached = userItemMemoryCache[key] {
            return cached
        }
        guard let cached: 缓存条目<用户列表项目?> = loadDiskCache(
            key: key
        ) else {
            return nil
        }
        userItemMemoryCache[key] = cached
        return cached
    }

    func 搜索筛选目录缓存() -> 缓存条目<VNDB搜索筛选目录>? {
        if let schemaMemoryCache {
            let normalized = 缓存条目(
                savedAt: schemaMemoryCache.savedAt,
                value: Self.规范化搜索筛选目录(schemaMemoryCache.value)
            )
            self.schemaMemoryCache = normalized
            return normalized
        }
        guard let cached: 缓存条目<VNDB搜索筛选目录> = loadDiskCache(
            key: "vndb_schema_filter_catalog"
        ) else {
            return nil
        }
        let normalized = 缓存条目(
            savedAt: cached.savedAt,
            value: Self.规范化搜索筛选目录(cached.value)
        )
        schemaMemoryCache = normalized
        return normalized
    }

    func saveVisualNovelCache(
        _ value: 视觉小说详细信息,
        key: String
    ) {
        guard cacheWritesEnabled else { return }
        let savedAt = Date()
        let entry = 缓存条目(savedAt: savedAt, value: value)
        visualNovelMemoryCache[key] = entry

        let url = cacheFileURL(for: key)
        let diskEntry = VNDB视觉小说详情缓存条目(
            savedAt: savedAt,
            value: value
        )
        let taskID = UUID()
        let task = Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(diskEntry) else {
                return
            }
            guard !Task.isCancelled else { return }
            try? data.write(to: url, options: .atomic)
        }
        diskWriteTasks[taskID] = task
        Task { [weak self] in
            await task.value
            self?.enforceCacheLimitIfNeeded()
            self?.diskWriteTasks[taskID] = nil
        }
    }

    func saveCharacterCache(
        _ value: 角色详细信息,
        key: String
    ) {
        let entry = 缓存条目(savedAt: Date(), value: value)
        characterMemoryCache[key] = entry
        saveDiskCache(entry, key: key)
    }

    func saveReleaseCache(
        _ value: [视觉小说发行版本],
        key: String
    ) {
        let entry = 缓存条目(savedAt: Date(), value: value)
        releaseMemoryCache[key] = entry
        saveDiskCache(entry, key: key)
    }

    func saveUserListCache(
        _ value: 用户列表响应,
        key: String
    ) {
        let entry = 缓存条目(savedAt: Date(), value: value)
        userListMemoryCache[key] = entry
        saveDiskCache(entry, key: key)
    }

    func saveUserItemCache(
        _ value: 用户列表项目?,
        key: String
    ) {
        let entry = 缓存条目(savedAt: Date(), value: value)
        userItemMemoryCache[key] = entry
        saveDiskCache(entry, key: key)
    }

    func loadDiskCache<Value: Codable>(
        key: String
    ) -> 缓存条目<Value>? {
        let url = cacheFileURL(for: key)
        let privateData = key.hasPrefix("user_list_") || key.hasPrefix("user_item_")
        guard let data = try? (privateData ? 本地数据加密.读取缓存(url) : Data(contentsOf: url)) else { return nil }
        return try? JSONDecoder().decode(
            缓存条目<Value>.self,
            from: data
        )
    }

    func saveDiskCache<Value: Codable>(
        _ entry: 缓存条目<Value>,
        key: String
    ) {
        guard cacheWritesEnabled else { return }
        guard let data = try? JSONEncoder().encode(entry) else { return }
        let url = cacheFileURL(for: key)
        let isPrivate = key.hasPrefix("user_list_") || key.hasPrefix("user_item_")
        let taskID = UUID()
        let task = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            if isPrivate {
                try? 本地数据加密.写入缓存(data, 到: url)
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
        diskWriteTasks[taskID] = task
        Task { [weak self] in
            await task.value
            self?.enforceCacheLimitIfNeeded()
            self?.diskWriteTasks[taskID] = nil
        }
    }

    func enforceCacheLimitIfNeeded(force: Bool = false) {
        guard let maximum = 缓存策略.当前.maximumCacheBytes,
              maximum > 0 else {
            return
        }
        diskWritesSinceLastLimitCheck += 1
        let now = Date()
        if !force {
            let elapsed = lastCacheLimitCheckAt.map { now.timeIntervalSince($0) } ?? .infinity
            guard diskWritesSinceLastLimitCheck >= 15 || elapsed >= 45 else {
                return
            }
            guard cacheLimitCleanupTask == nil else { return }
        }
        diskWritesSinceLastLimitCheck = 0
        lastCacheLimitCheckAt = now
        let directory = cacheDirectory
        let cleanupTask = Task.detached(priority: .utility) {
            Self.清理超限磁盘缓存(directory: directory, maximum: maximum)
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

    private nonisolated static func 清理超限磁盘缓存(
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

        var files: [(url: URL, size: Int64, modifiedAt: Date)] = []
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard !Task.isCancelled else { return }
            guard let values = try? fileURL.resourceValues(forKeys: keys),
                  values.isRegularFile == true else {
                continue
            }
            let size = Int64(
                values.totalFileAllocatedSize ?? values.fileSize ?? 0
            )
            files.append((
                url: fileURL,
                size: size,
                modifiedAt: values.contentModificationDate ?? .distantPast
            ))
            total += size
        }

        guard total > maximum else { return }
        for file in files.sorted(by: { $0.modifiedAt < $1.modifiedAt }) {
            guard !Task.isCancelled, total > maximum else { break }
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    func cacheFileURL(for key: String) -> URL {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(key.utf8.count)
        for b in key.utf8 {
            let isSafe = (b >= 48 && b <= 57) // 0-9
                || (b >= 65 && b <= 90) // A-Z
                || (b >= 97 && b <= 122) // a-z
                || b == 95 // _
                || b == 45 // -
            bytes.append(isSafe ? b : 95)
        }
        let safeKey = String(decoding: bytes, as: UTF8.self)
        return cacheDirectory
            .appendingPathComponent(safeKey)
            .appendingPathExtension("json")
    }

    func isFresh(
        _ date: Date,
        lifetime: TimeInterval
    ) -> Bool {
        Date().timeIntervalSince(date) < lifetime
    }

    func visualNovelCacheKey(_ vnID: String) -> String {
        "vn_detail_v2_\(vnID)"
    }

    func characterCacheKey(_ characterID: String) -> String {
        "character_detail_\(characterID)"
    }

    func releaseCacheKey(_ vnID: String) -> String {
        "vn_releases_\(vnID)"
    }

    func userListCacheKey(
        userID: String,
        filter: 用户列表筛选,
        sort: 用户列表排序,
        isDescending: Bool,
        page: Int
    ) -> String {
        let direction = isDescending ? "descending" : "ascending"
        return "user_list_v2_\(userID)_\(filter.rawValue)_\(sort.rawValue)_\(direction)_\(page)"
    }

    func userItemCacheKey(
        userID: String,
        vnID: String
    ) -> String {
        "user_item_\(userID)_\(vnID)"
    }

    func invalidateUserCaches() {
        userListMemoryCache.removeAll()
        userItemMemoryCache.removeAll()

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }

        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            if name.hasPrefix("user_list_")
                || name.hasPrefix("user_item_") {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    func patchUserList(
        token: String,
        vnID: String,
        values: [String: Any]
    ) async throws {
        // 没登录VNDB：写进本地资料库（随 Paper Account 同步），登录VNDB后再写入VNDB
        if token.isEmpty {
            try await 本地资料库.shared.本地写入视觉小说(vnID: vnID, values: values)
            NotificationCenter.default.post(name: .paperVNLibraryDidChange, object: vnID)
            return
        }
        // VNDB的文档说 null 可以清除字段，但 started、finished 传 null 会返回“Invalid 'finished' member.”，
        // 整次写入失败（这两项的验证规则没有 default => undef）。日期为空时不发送这两项，VNDB上原有的日期保留。
        var values = values
        for key in ["started", "finished"] where values[key] is NSNull {
            values.removeValue(forKey: key)
        }
        guard !values.isEmpty else { return }
        try await ensureListWritePermission(token: token)

        let url = URL(string: "\(baseURL)/ulist/\(vnID)")!
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: values)
        _ = try await perform(request, accepting: [204])
        invalidateUserCaches()
        NotificationCenter.default.post(
            name: .paperVNLibraryDidChange,
            object: vnID
        )
    }

    func deleteRelease(
        token: String,
        releaseID: String
    ) async throws {
        let url = URL(string: "\(baseURL)/rlist/\(releaseID)")!
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        _ = try await perform(request, accepting: [204])
    }

    func perform(
        _ request: URLRequest,
        accepting statusCodes: Set<Int>
    ) async throws -> Data {
        cacheWritesEnabled = true
        try await 等待限流冷却()
        let (data, httpResponse) = try await 资料库同步请求.发送 {
            try await PaperVNConnect网络设置.发送请求(request, session: session)
        }

        if httpResponse.statusCode == 429 {
            记录限流(httpResponse)
            throw VNDB服务错误.请求过于频繁
        }
        连续限流次数 = 0

        if httpResponse.statusCode == 401 {
            throw VNDB服务错误.token无效
        }

        if httpResponse.statusCode == 403 {
            throw VNDB服务错误.缺少资料库写入权限
        }

        if [500, 502, 503, 504].contains(httpResponse.statusCode) {
            throw VNDB服务错误.服务暂时不可用
        }

        guard statusCodes.contains(httpResponse.statusCode) else {
            let responseText = String(data: data, encoding: .utf8)
                ?? String(localized: "未知服务器错误")
            throw VNDB服务错误.请求失败(
                statusCode: httpResponse.statusCode,
                message: responseText
            )
        }

        return data
    }

    func 等待限流冷却() async throws {
        let clock = ContinuousClock()
        while let 截止 = 限流冷却截止 {
            let now = clock.now
            if now >= 截止, 冷却后放行时间.map({ now >= $0 }) ?? true {
                限流冷却截止 = nil
                冷却后放行时间 = nil
                return
            }
            // 冷却结束后每 0.5 秒放行一个请求
            let 放行 = 冷却后放行时间.map { max(截止, $0.advanced(by: .milliseconds(500))) } ?? 截止
            冷却后放行时间 = 放行
            try await Task.sleep(until: 放行, clock: clock)
            // 等待期间又被限流时冷却会延后，重新排队
            if let 新截止 = 限流冷却截止, 新截止 > 截止 { continue }
            return
        }
    }

    func 记录限流(_ response: HTTPURLResponse) {
        连续限流次数 += 1
        // 优先用 Retry-After；没有时按 3、6、12 秒递增，最多 30 秒
        let 退避秒数 = min(30, 3 << min(连续限流次数 - 1, 4))
        let 秒数 = response.value(forHTTPHeaderField: "Retry-After")
            .flatMap(Int.init)
            .map { min(max($0, 1), 60) } ?? 退避秒数
        let 截止 = ContinuousClock.now.advanced(by: .seconds(秒数))
        if 限流冷却截止.map({ 截止 > $0 }) ?? true {
            限流冷却截止 = 截止
            冷却后放行时间 = nil
        }
    }
}
