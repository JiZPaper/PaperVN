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


nonisolated enum NextMoe内容设置 {
    static let 设置键 = "nextMoeContentEnabled"

    static func 用户IP国家代码() async -> String? {
        guard let url = URL(string: "https://ipapi.co/country/") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode),
                  let countryCode = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !countryCode.isEmpty else {
                return nil
            }
            return countryCode.uppercased()
        } catch {
            return nil
        }
    }

    static var 已启用: Bool {
        UserDefaults.standard.bool(forKey: 设置键)
    }
}

nonisolated enum 缓存策略: String, CaseIterable, Identifiable, Sendable {
    case less
    case balanced
    case more

    static let 设置键 = "cacheStrategy"

    var id: Self { self }

    var title: String {
        switch self {
        case .less:
            return String(localized: "更少")
        case .balanced:
            return String(localized: "平衡")
        case .more:
            // 与通用的“更多”按钮区分，部分语言需要不同译法
            return String(localized: "缓存策略.更多", defaultValue: "更多")
        }
    }

    var sliderPosition: Double {
        switch self {
        case .less: return 0
        case .balanced: return 1
        case .more: return 2
        }
    }

    init(sliderPosition: Double) {
        switch Int(sliderPosition.rounded()) {
        case 0: self = .less
        case 1: self = .balanced
        default: self = .more
        }
    }

    var maximumCacheBytes: Int64? {
        switch self {
        case .less: return 100 * 1_024 * 1_024
        case .balanced: return 300 * 1_024 * 1_024
        case .more: return nil
        }
    }

    var visualNovelDetailLifetime: TimeInterval {
        switch self {
        case .less: return 60
        case .balanced: return 24 * 60 * 60
        case .more: return 48 * 60 * 60
        }
    }

    var characterDetailLifetime: TimeInterval {
        switch self {
        case .less: return 60
        case .balanced, .more: return 48 * 60 * 60
        }
    }

    var releaseLifetime: TimeInterval {
        switch self {
        case .less: return 60
        case .balanced: return 24 * 60 * 60
        case .more: return 48 * 60 * 60
        }
    }

    var searchLifetime: TimeInterval {
        switch self {
        case .less: return 0
        case .balanced: return 60 * 60
        case .more: return 48 * 60 * 60
        }
    }

    var exploreFeedLifetime: TimeInterval {
        switch self {
        case .less: return 10 * 60
        case .balanced: return 30 * 60
        case .more: return 48 * 60 * 60
        }
    }

    static var 当前: Self {
        guard let rawValue = UserDefaults.standard.string(forKey: 设置键),
              let value = Self(rawValue: rawValue) else {
            return .balanced
        }
        return value
    }

    static func 应用URLCache配置() {
        let strategy = 当前
        let memoryCapacity: Int
        let diskCapacity: Int
        switch strategy {
        case .less:
            memoryCapacity = 50 * 1_024 * 1_024
            diskCapacity = 100 * 1_024 * 1_024
        case .balanced:
            memoryCapacity = 100 * 1_024 * 1_024
            diskCapacity = 300 * 1_024 * 1_024
        case .more:
            memoryCapacity = 500 * 1_024 * 1_024
            diskCapacity = 1_000 * 1_024 * 1_024
        }

        URLCache.shared = URLCache(
            memoryCapacity: memoryCapacity,
            diskCapacity: diskCapacity,
            diskPath: "paperVNImageCache"
        )
    }
}

nonisolated func normalizedVNDBLanguageCode(_ code: String) -> String {
    switch code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "zh", "zh-cn", "zh_cn", "zh-hans", "zh_hans":
        return "zh-Hans"
    case "zh-tw", "zh_tw", "zh-hant", "zh_hant":
        return "zh-Hant"
    default:
        return code
    }
}

nonisolated enum PaperVNConnect网络设置 {
    /// 美国节点。旧版 App 只认这个地址，Today 等写死的地址也用它
    static let connect基础地址 = "https://papervn.jizpaper.com/connect"
    /// 日本节点。国内到日本一个往返约 80ms，到美国约 430ms
    static let 日本节点基础地址 = "https://jp-vps.jizpaper.com/connect"

    struct 节点: Sendable, Equatable {
        let 标识: String
        let 基础地址: String
    }

    /// 测速之前先用日本节点
    static let 节点列表 = [
        节点(标识: "jp", 基础地址: 日本节点基础地址),
        节点(标识: "us", 基础地址: connect基础地址)
    ]

    private struct 上游映射: Sendable {
        let 直连基础地址: String
        let 转发路径: String
    }

    private static let 上游映射表 = [
        上游映射(直连基础地址: "https://api.vndb.org/kana", 转发路径: "/vndb"),
        上游映射(直连基础地址: "https://api.bgm.tv", 转发路径: "/bangumi"),
        上游映射(直连基础地址: "https://next.bgm.tv", 转发路径: "/bangumi"),
        上游映射(直连基础地址: "https://store.steampowered.com", 转发路径: "/steam"),
        上游映射(直连基础地址: "https://api.steampowered.com", 转发路径: "/steam-api"),
        上游映射(直连基础地址: "https://steamcommunity.com", 转发路径: "/steam-community"),
        上游映射(直连基础地址: "https://api.themoviedb.org", 转发路径: "/tmdb")
    ]

    /// 首选节点由测速决定；某个节点连续出错后暂停使用 5 分钟，期间请求走另一个节点，
    /// 两个都暂停时直接走直连
    enum 节点状态 {
        private static let 锁 = NSLock()
        nonisolated(unsafe) private static var 首选标识 = 节点列表[0].标识
        nonisolated(unsafe) private static var 失败次数: [String: Int] = [:]
        nonisolated(unsafe) private static var 暂停到: [String: Date] = [:]
        /// 记录节点尚未部署的转发路径（例如刚新增的 `/steam-api`），10 分钟内直接跳过以免每次多一次 404 往返。
        nonisolated(unsafe) private static var 未支持路径暂停到: [String: Date] = [:]

        static func 路径已标记未支持(节点标识: String, 转发路径: String, now: Date = Date()) -> Bool {
            锁.lock(); defer { 锁.unlock() }
            let key = "\(节点标识)|\(转发路径)"
            guard let until = 未支持路径暂停到[key] else { return false }
            if until <= now {
                未支持路径暂停到[key] = nil
                return false
            }
            return true
        }

        static func 记录路径未支持(节点标识: String, 转发路径: String, now: Date = Date()) {
            锁.lock(); defer { 锁.unlock() }
            未支持路径暂停到["\(节点标识)|\(转发路径)"] = now.addingTimeInterval(10 * 60)
        }

        static func 可用节点(now: Date = Date()) -> [节点] {
            锁.lock(); defer { 锁.unlock() }
            for (标识, until) in 暂停到 where until <= now {
                暂停到[标识] = nil
                失败次数[标识] = 0
            }
            let available = 节点列表.filter { 暂停到[$0.标识] == nil }
            return available.filter { $0.标识 == 首选标识 }
                + available.filter { $0.标识 != 首选标识 }
        }

        static var 首选: String {
            锁.lock(); defer { 锁.unlock() }
            return 首选标识
        }

        static func 设为首选(_ 标识: String) {
            锁.lock(); defer { 锁.unlock() }
            首选标识 = 标识
        }

        static func 记录失败(_ 标识: String, now: Date = Date()) {
            锁.lock(); defer { 锁.unlock() }
            let count = (失败次数[标识] ?? 0) + 1
            失败次数[标识] = count
            if count >= 2 { 暂停到[标识] = now.addingTimeInterval(5 * 60) }
        }

        static func 记录成功(_ 标识: String) {
            锁.lock(); defer { 锁.unlock() }
            失败次数[标识] = 0
        }

        /// 测试用
        static func 重置() {
            锁.lock(); defer { 锁.unlock() }
            首选标识 = 节点列表[0].标识
            失败次数 = [:]
            暂停到 = [:]
            未支持路径暂停到 = [:]
        }
    }

    /// 60 秒内只测速一次
    private enum 预热节流 {
        private static let 锁 = NSLock()
        nonisolated(unsafe) private static var 上次预热: Date?

        static func 应预热() -> Bool {
            锁.lock(); defer { 锁.unlock() }
            let now = Date()
            if let last = 上次预热, now.timeIntervalSince(last) < 60 { return false }
            上次预热 = now
            return true
        }
    }

    /// 开着 Connect 时同时连上两个节点并测速，之后的请求先走更快的那个。
    /// 新连接要先握手两个往返，预热后第一个真正的请求（作品、图片都用 URLSession.shared）直接复用连接
    static func 预热连接() {
        guard PaperVNConnect自动策略.自动转发已启用, 预热节流.应预热() else { return }
        Task.detached(priority: .utility) {
            let results = await withTaskGroup(
                of: (String, Duration?).self
            ) { group in
                for node in 节点列表 {
                    group.addTask { (node.标识, await 测量往返(node)) }
                }
                var values: [(String, Duration)] = []
                for await (标识, duration) in group {
                    if let duration {
                        节点状态.记录成功(标识)
                        values.append((标识, duration))
                    } else {
                        节点状态.记录失败(标识)
                    }
                }
                return values
            }
            if let fastest = results.min(by: { $0.1 < $1.1 }) {
                节点状态.设为首选(fastest.0)
            }
        }
    }

    /// 第一次请求建立连接，第二次复用连接，只量网络往返
    private static func 测量往返(_ node: 节点) async -> Duration? {
        guard let url = URL(string: "\(node.基础地址)/healthz") else { return nil }
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 8
        )
        request.httpMethod = "HEAD"
        let clock = ContinuousClock()
        do {
            for attempt in 0..<2 {
                let start = clock.now
                let (_, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                if attempt == 1 { return clock.now - start }
            }
        } catch {
            return nil
        }
        return nil
    }

    static func 是取消错误(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }

    static func 是Connect未知路径404(statusCode: Int, data: Data?) -> Bool {
        guard statusCode == 404,
              let data,
              !data.isEmpty,
              let text = String(data: data.prefix(256), encoding: .utf8) else {
            return false
        }
        return text.contains("unknown PaperVN Connect route")
    }

    static func 请求应回退(statusCode: Int, data: Data? = nil) -> Bool {
        if statusCode == 404 {
            return 是Connect未知路径404(statusCode: statusCode, data: data)
        }
        return statusCode == 403
            || statusCode == 408
            || statusCode == 429
            || (500...599).contains(statusCode)
    }

    private static func 图片转发地址(for url: URL, node: 节点) -> URL? {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "t.vndb.org",
              var components = URLComponents(string: "\(node.基础地址)/image") else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        return components.url
    }

    static func 是AniList图片(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.port == nil,
              url.user == nil,
              url.password == nil,
              let host = url.host?.lowercased(),
              host.hasSuffix(".anilist.co") else {
            return false
        }
        let prefix = host.dropLast(".anilist.co".count)
        guard prefix.first == "s",
              prefix.count >= 2,
              prefix.dropFirst().allSatisfy(\.isASCII),
              prefix.dropFirst().allSatisfy(\.isNumber) else {
            return false
        }
        let path = url.path(percentEncoded: true)
        return path.hasPrefix("/file/anilistcdn/")
            && path.count > "/file/anilistcdn/".count
            && !path.contains("..")
    }

    static func 规范化AniList图片地址(_ url: URL) -> URL? {
        guard 是AniList图片(url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.host = components.host?.lowercased()
        components.query = nil
        components.fragment = nil
        return components.url
    }

    static func AniList封面缓存地址(for url: URL, node: 节点) -> URL? {
        guard let normalized = 规范化AniList图片地址(url),
              var components = URLComponents(string: "\(node.基础地址)/anilist-cover") else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "url", value: normalized.absoluteString)]
        return components.url
    }

    static func 原始AniList图片地址(from url: URL) -> URL? {
        if let normalized = 规范化AniList图片地址(url) {
            return normalized
        }
        guard 所属节点(url) != nil,
              url.path == "/connect/anilist-cover",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let value = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let originalURL = URL(string: value) else {
            return nil
        }
        return 规范化AniList图片地址(originalURL)
    }

    static func 发送图片请求(
        _ request: URLRequest,
        session: URLSession
    ) async throws -> (Data, HTTPURLResponse) {
        try await 发送图片请求(request, session: session, 自动静默上传: true)
    }

    static func 发送图片请求(
        _ request: URLRequest,
        session: URLSession,
        自动静默上传: Bool,
        上传回调: (@Sendable (URL, Data) -> Void)? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let anilistOriginal = request.url.flatMap(原始AniList图片地址)
        let candidates = 图片请求候选(for: request)
        var lastError: Error?
        var vpsAniListCacheMiss = false

        for (index, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            let node = candidate.url.flatMap(所属节点)
            let isAniListVPS = anilistOriginal != nil && node != nil && candidate.url?.path == "/connect/anilist-cover"
            if isAniListVPS, vpsAniListCacheMiss {
                // 两个域名目前共用同一台 VPS 缓存，前一个节点明确返回 404 时不再重复查另一个节点
                continue
            }
            do {
                let (data, response) = try await session.data(for: candidate)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }
                if let node { 节点状态.记录成功(node.标识) }
                if isAniListVPS {
                    if (200...299).contains(httpResponse.statusCode), !data.isEmpty {
                        return (data, httpResponse)
                    }
                    if httpResponse.statusCode == 404 {
                        vpsAniListCacheMiss = true
                    }
                    if index < candidates.count - 1 {
                        continue
                    }
                    return (data, httpResponse)
                }
                if index < candidates.count - 1,
                   !(200...299).contains(httpResponse.statusCode) {
                    continue
                }
                if let anilistOriginal,
                   node == nil,
                   (200...299).contains(httpResponse.statusCode),
                   !data.isEmpty {
                    if let 上传回调 {
                        上传回调(anilistOriginal, data)
                    } else if 自动静默上传 {
                        Task.detached(priority: .utility) {
                            await AniList封面上传中心.shared.安排上传(anilistOriginal, data: data)
                        }
                    }
                }
                return (data, httpResponse)
            } catch {
                // 任务取消不是节点故障，立刻抛出，绝不污染节点熔断状态也不继续试后续节点
                if 是取消错误(error) { throw error }
                if let node, error is URLError { 节点状态.记录失败(node.标识) }
                guard index < candidates.count - 1 else { throw error }
                lastError = error
            }
        }

        throw lastError ?? URLError(.cannotConnectToHost)
    }

    static func 图片请求候选(
        for request: URLRequest,
        自动转发已启用: Bool = PaperVNConnect自动策略.自动转发已启用,
        可用节点: [节点] = 节点状态.可用节点()
    ) -> [URLRequest] {
        guard let url = request.url else {
            return [request]
        }
        // AniList 封面：无论是否开启 Connect，都优先尝试从 VPS 缓存读取，不存在或满 30 天过期后再回退直连 AniList
        if let anilistOriginal = 原始AniList图片地址(from: url) {
            var directRequest = request
            directRequest.url = anilistOriginal
            let cached = 可用节点.compactMap { node -> URLRequest? in
                guard let cacheURL = AniList封面缓存地址(for: anilistOriginal, node: node) else { return nil }
                var cacheRequest = request
                cacheRequest.url = cacheURL
                cacheRequest.timeoutInterval = min(request.timeoutInterval, 8)
                return cacheRequest
            }
            return cached + [directRequest]
        }

        guard let originalURL = 原始VNDB图片地址(from: url) else {
            return [request]
        }
        var directRequest = request
        directRequest.url = originalURL

        guard 自动转发已启用 else {
            // 关掉 Connect 时，已经写成转发地址的图片仍先试原地址
            return url == originalURL ? [request] : [request, directRequest]
        }
        let forwarded = 可用节点.compactMap { node -> URLRequest? in
            guard let forwardedURL = 图片转发地址(for: originalURL, node: node) else { return nil }
            var forwardedRequest = request
            forwardedRequest.url = forwardedURL
            return forwardedRequest
        }
        return forwarded + [directRequest]
    }

    private static func 原始VNDB图片地址(from url: URL) -> URL? {
        if url.scheme?.lowercased() == "https",
           url.host?.lowercased() == "t.vndb.org" {
            return url
        }

        guard 所属节点(url) != nil,
              url.path == "/connect/image",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let value = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let originalURL = URL(string: value),
              originalURL.scheme?.lowercased() == "https",
              originalURL.host?.lowercased() == "t.vndb.org" else {
            return nil
        }
        return originalURL
    }

    private static func 所属节点(_ url: URL) -> 节点? {
        节点列表.first { 地址(url.absoluteString, belongsTo: $0.基础地址) }
    }

    static func 发送请求(
        _ request: URLRequest,
        session: URLSession
    ) async throws -> (Data, HTTPURLResponse) {
        let candidates = try 请求候选(for: request)
        var lastError: Error?

        for (index, candidateRequest) in candidates.enumerated() {
            try Task.checkCancellation()
            let node = candidateRequest.url.flatMap(所属节点)
            do {
                let (data, response) = try await session.data(
                    for: candidateRequest
                )
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }
                if let node { 节点状态.记录成功(node.标识) }

                if let node,
                   是Connect未知路径404(statusCode: httpResponse.statusCode, data: data),
                   let prefix = 转发路径前缀(for: candidateRequest.url, node: node) {
                    节点状态.记录路径未支持(节点标识: node.标识, 转发路径: prefix)
                }

                // 一个节点被上游限流（429）或尚未支持该转发路径时，换另一个节点或直连
                if index < candidates.count - 1,
                   请求应回退(statusCode: httpResponse.statusCode, data: data) {
                    continue
                }
                return (data, httpResponse)
            } catch {
                // 任务取消（页面关闭、超时取消等）不是节点故障，立刻抛出，绝不污染节点熔断状态
                if 是取消错误(error) { throw error }
                // 节点在网络层出错（TLS 握手失败、超时等）：之后一段时间跳过这个节点，
                // 不然每个请求都要先等它超时，同步会非常慢
                if let node, error is URLError { 节点状态.记录失败(node.标识) }
                guard index < candidates.count - 1 else { throw error }
                lastError = error
            }
        }

        throw lastError ?? URLError(.cannotConnectToHost)
    }

    static func 请求候选(
        for request: URLRequest,
        自动转发已启用: Bool = PaperVNConnect自动策略.自动转发已启用,
        可用节点: [节点] = 节点状态.可用节点()
    ) throws -> [URLRequest] {
        guard let url = request.url else {
            throw URLError(.badURL)
        }
        guard 自动转发已启用, !可用节点.isEmpty else { return [request] }
        let absoluteString = url.absoluteString

        func forwarded(_ address: String) throws -> URLRequest {
            guard let replacementURL = URL(string: address) else { throw URLError(.badURL) }
            var forwardedRequest = request
            forwardedRequest.url = replacementURL
            forwardedRequest.timeoutInterval = min(request.timeoutInterval, 8)
            return forwardedRequest
        }

        // 原站地址：依次经过支持该路径的节点，最后直连
        if let mapping = 上游映射表.first(where: {
            地址(absoluteString, belongsTo: $0.直连基础地址)
        }) {
            let suffix = absoluteString.dropFirst(mapping.直连基础地址.count)
            let supportedNodes = 可用节点.filter {
                !节点状态.路径已标记未支持(节点标识: $0.标识, 转发路径: mapping.转发路径)
            }
            return try supportedNodes.map {
                try forwarded($0.基础地址 + mapping.转发路径 + suffix)
            } + [request]
        }

        // 已经写成某个节点的地址（Today 等）：按测速顺序换节点；原节点暂停了也留作最后的选择
        if let original = 所属节点(url) {
            let suffix = absoluteString.dropFirst(original.基础地址.count)
            var candidates = try 可用节点.map { try forwarded($0.基础地址 + suffix) }
            if !可用节点.contains(original) { candidates.append(request) }
            candidates[candidates.count - 1].timeoutInterval = request.timeoutInterval
            return candidates
        }

        return [request]
    }

    private static func 转发路径前缀(for url: URL?, node: 节点) -> String? {
        guard let url else { return nil }
        let raw = url.absoluteString
        guard raw.hasPrefix(node.基础地址) else { return nil }
        let suffix = raw.dropFirst(node.基础地址.count)
        return 上游映射表.first {
            suffix == $0.转发路径 || suffix.hasPrefix($0.转发路径 + "/") || suffix.hasPrefix($0.转发路径 + "?")
        }?.转发路径
    }

    private static func 地址(_ address: String, belongsTo baseURL: String) -> Bool {
        address == baseURL
            || address.hasPrefix(baseURL + "/")
            || address.hasPrefix(baseURL + "?")
    }
}

/// 将客户端从 AniList 下载到的封面静默上传到 VPS，供所有用户共享 30 天。
/// 限制并发数并按会话去重，任何网络错误均静默忽略，不影响正常展示。
actor AniList封面上传中心 {
    static let shared = AniList封面上传中心()

    private static let 最大并发 = 3
    private static let 最大队列长度 = 24
    private static let 最大字节数 = 4 * 1024 * 1024
    private static let 最大总队列字节数 = 24 * 1024 * 1024
    /// 同一会话内已上传或服务器已确认存在的封面，24 小时内不再重复上传
    private static let 重复上传屏蔽时长: TimeInterval = 24 * 60 * 60

    private var 进行中: Set<String> = []
    private var 已完成: [String: Date] = [:]
    private var 待上传: [(url: URL, key: String, data: Data)] = []
    private var 队列总字节数 = 0
    private var 活跃任务数 = 0

    func 安排上传(_ originalURL: URL, data: Data, session: URLSession = .shared) {
        guard let normalized = PaperVNConnect网络设置.规范化AniList图片地址(originalURL),
              Self.是有效图片数据(data) else {
            return
        }
        let key = normalized.absoluteString
        let now = Date()
        if let doneAt = 已完成[key], now.timeIntervalSince(doneAt) < Self.重复上传屏蔽时长 {
            return
        }
        if 进行中.contains(key) || 待上传.contains(where: { $0.key == key }) {
            return
        }
        while !待上传.isEmpty && (待上传.count >= Self.最大队列长度 || 队列总字节数 + data.count > Self.最大总队列字节数) {
            let removed = 待上传.removeFirst()
            队列总字节数 = max(0, 队列总字节数 - removed.data.count)
        }
        待上传.append((normalized, key, data))
        队列总字节数 += data.count
        调度下一批(session: session)
    }

    private func 调度下一批(session: URLSession) {
        while 活跃任务数 < Self.最大并发, !待上传.isEmpty {
            let item = 待上传.removeFirst()
            队列总字节数 = max(0, 队列总字节数 - item.data.count)
            进行中.insert(item.key)
            活跃任务数 += 1
            Task.detached(priority: .utility) {
                let succeeded = await Self.执行上传(item.url, data: item.data, session: session)
                await self.上传结束(key: item.key, succeeded: succeeded, session: session)
            }
        }
    }

    private func 上传结束(key: String, succeeded: Bool, session: URLSession) {
        进行中.remove(key)
        活跃任务数 = max(0, 活跃任务数 - 1)
        if succeeded {
            已完成[key] = Date()
            if 已完成.count > 2000 {
                let cutoff = Date().addingTimeInterval(-Self.重复上传屏蔽时长)
                已完成 = 已完成.filter { $0.value > cutoff }
            }
        }
        调度下一批(session: session)
    }

    nonisolated private static func 执行上传(_ normalizedURL: URL, data: Data, session: URLSession) async -> Bool {
        let nodes = PaperVNConnect网络设置.节点状态.可用节点()
        for node in nodes {
            guard let uploadURL = PaperVNConnect网络设置.AniList封面缓存地址(for: normalizedURL, node: node) else {
                continue
            }
            var request = URLRequest(url: uploadURL, timeoutInterval: 15)
            request.httpMethod = "PUT"
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            do {
                let (_, response) = try await session.upload(for: request, from: data)
                guard let http = response as? HTTPURLResponse else { continue }
                PaperVNConnect网络设置.节点状态.记录成功(node.标识)
                if (200...299).contains(http.statusCode) {
                    return true
                }
                // 4xx（如 429 限流、413/415 参数拒收）不再换另一个节点重传
                if (400...499).contains(http.statusCode) {
                    return false
                }
            } catch {
                if PaperVNConnect网络设置.是取消错误(error) { return false }
                if error is URLError {
                    PaperVNConnect网络设置.节点状态.记录失败(node.标识)
                }
            }
        }
        return false
    }

    nonisolated static func 是有效图片数据(_ data: Data) -> Bool {
        guard data.count >= 16, data.count <= 最大字节数 else { return false }
        let bytes = [UInt8](data.prefix(12))
        // JPEG
        if bytes[0] == 0xff, bytes[1] == 0xd8, bytes[2] == 0xff { return true }
        // PNG
        if bytes.prefix(8).elementsEqual([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) { return true }
        // WebP (RIFF....WEBP)
        if bytes.prefix(4).elementsEqual([0x52, 0x49, 0x46, 0x46]),
           bytes[8..<12].elementsEqual([0x57, 0x45, 0x42, 0x50]) { return true }
        // GIF87a / GIF89a
        if bytes.prefix(6).elementsEqual([0x47, 0x49, 0x46, 0x38, 0x37, 0x61])
            || bytes.prefix(6).elementsEqual([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]) { return true }
        return false
    }

    /// 测试用
    func 重置() {
        进行中.removeAll()
        已完成.removeAll()
        待上传.removeAll()
        队列总字节数 = 0
    }
}


nonisolated enum PaperVNConnect自动策略 {
    static let 自动转发状态键 = "vndbRequestForwardingEnabled"
    static let 首次区域默认已应用键 =
        "paperVNConnectDidApplyInitialRegionDefault"
    private static let 旧自动状态键 =
        "paperVNConnectAutomaticallyEnabled"

    static var 自动转发已启用: Bool {
        UserDefaults.standard.bool(forKey: 自动转发状态键)
    }

    static func 准备初始状态(
        defaults: UserDefaults = .standard
    ) {
        guard !defaults.bool(forKey: 首次区域默认已应用键) else {
            return
        }

        defaults.set(
            当前设备具有中国大陆特征,
            forKey: 自动转发状态键
        )
        defaults.removeObject(forKey: 旧自动状态键)
        defaults.set(true, forKey: 首次区域默认已应用键)
    }

    static var 当前设备具有中国大陆特征: Bool {
        具有中国大陆特征(
            timeZoneIdentifier: TimeZone.autoupdatingCurrent.identifier,
            preferredLanguageIdentifiers:
                Bundle.main.preferredLocalizations
                + Locale.preferredLanguages
                + [
                    Locale.autoupdatingCurrent.identifier,
                    Locale.current.identifier
                ],
            regionIdentifiers: [
                Locale.autoupdatingCurrent.region?.identifier,
                Locale.current.region?.identifier
            ].compactMap { $0 }
        )
    }

    static func 具有中国大陆特征(
        timeZoneIdentifier: String,
        preferredLanguageIdentifiers: [String],
        regionIdentifiers: [String]
    ) -> Bool {
        let mainlandTimeZones = [
            "Asia/Shanghai",
            "Asia/Chongqing",
            "Asia/Harbin",
            "Asia/Urumqi",
            "Asia/Kashgar",
            "PRC"
        ]
        if mainlandTimeZones.contains(timeZoneIdentifier) {
            return true
        }
        if regionIdentifiers.contains(where: { $0.uppercased() == "CN" }) {
            return true
        }

        return preferredLanguageIdentifiers.contains { identifier in
            let language = Locale.Language(identifier: identifier)
            guard language.languageCode?.identifier.lowercased() == "zh" else {
                return false
            }
            if language.script?.identifier == "Hant" {
                return false
            }
            if let region = language.region?.identifier.uppercased(),
               ["TW", "HK", "MO"].contains(region) {
                return false
            }
            return language.script?.identifier == "Hans"
                || language.region?.identifier.uppercased() == "CN"
                || language.script == nil
        }
    }
}
