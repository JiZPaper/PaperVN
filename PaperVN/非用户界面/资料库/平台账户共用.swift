import Foundation
import Security

/// 本机数据保护钥匙串的原始二进制读写（只在本机、首次解锁后可读）。
nonisolated struct 钥匙串原始存储 {
    let service: String
    let account: String

    init(service: String, account: String = "session") {
        self.service = service
        self.account = account
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            // macOS 也用与 iOS 相同的数据保护钥匙串，不用旧式登录钥匙串（会弹出授权框）；iOS 上此键无影响
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func readData() throws -> Data? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw 平台账户错误.keychain(status)
        }
        return data
    }

    func saveData(_ data: Data) throws {
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw 平台账户错误.keychain(updateStatus) }
        var newItem = query
        values.forEach { newItem[$0.key] = $0.value }
        let addStatus = SecItemAdd(newItem as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw 平台账户错误.keychain(addStatus) }
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

/// 把平台账户的登录凭据以 JSON 存进钥匙串，只在本机、首次解锁后可读。
nonisolated struct 钥匙串凭据存储<Value: Codable> {
    let service: String
    let account: String

    init(service: String, account: String = "session") {
        self.service = service
        self.account = account
    }

    private var rawStore: 钥匙串原始存储 {
        钥匙串原始存储(service: service, account: account)
    }

    func read() throws -> Value? {
        guard let data = try rawStore.readData() else { return nil }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    func save(_ value: Value) throws {
        try rawStore.saveData(try JSONEncoder().encode(value))
    }

    func delete() {
        rawStore.delete()
    }
}

/// AniList、Annict 等平台账户共用的错误。
enum 平台账户错误: LocalizedError {
    case notConfigured(String)
    case loginIncomplete(String)
    case notLoggedIn(String)
    case service(String, String?)
    case invalidResponse(String)
    case rateLimited(String, TimeInterval)
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case let .notConfigured(platform):
            String(localized: "需要先在App配置中设置\(platform)的Client ID。")
        case .loginIncomplete:
            String(localized: "登录未完成，请重试。")
        case .notLoggedIn:
            String(localized: "请重新登录。")
        case let .service(_, message):
            message ?? String(localized: "请求失败。")
        case .invalidResponse:
            String(localized: "返回的内容无效。")
        case .rateLimited:
            String(localized: "请求过于频繁，请稍后再试。")
        case let .keychain(status):
            String(localized: "无法读取登录凭据（\(status)）。")
        }
    }
}

/// 统一协调发往 `graphql.anilist.co` 的请求速率与 429 冷却，避免前后台多个模块同时把每分钟 30 次限额打穿。
actor AniList限流调度器 {
    static let shared = AniList限流调度器()

    private var 冷却截止: ContinuousClock.Instant?
    private var 下次放行: ContinuousClock.Instant?
    private var 限额上限 = 30
    private var 剩余配额: Int?
    private var 重置时间: Date?

    func 等待放行(后台 isBackground: Bool) async throws {
        while true {
            try Task.checkCancellation()
            let now = ContinuousClock.now
            if let cooldown = 冷却截止, cooldown > now {
                if isBackground {
                    // 后台批量任务在冷却期主动放弃本轮，避免排长队继续撞上限流
                    throw 平台账户错误.rateLimited("AniList", 60)
                }
                try await Task.sleep(for: now.duration(to: cooldown))
                continue
            }
            // 配额紧缺时后台任务提前退让，把最后几次额度留给前台交互（详情页、搜索、翻页）
            if isBackground, let remaining = 剩余配额, remaining <= 4 {
                if let reset = 重置时间, reset > .now {
                    let wait = min(max(1, reset.timeIntervalSinceNow + 1), 65)
                    try await Task.sleep(for: .seconds(wait))
                    continue
                }
            }
            let minGap = 最小间隔(后台: isBackground)
            let slot: ContinuousClock.Instant
            if let next = 下次放行, next > now {
                slot = next
            } else {
                slot = now
            }
            下次放行 = slot + minGap
            if slot > now {
                try await Task.sleep(for: now.duration(to: slot))
            }
            return
        }
    }

    func 记录响应(_ response: HTTPURLResponse?) {
        guard let response else { return }
        if let limit = response.value(forHTTPHeaderField: "X-RateLimit-Limit").flatMap(Int.init), limit > 0 {
            限额上限 = limit
        }
        if let remaining = response.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init) {
            剩余配额 = remaining
        }
        if let resetEpoch = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init), resetEpoch > 0 {
            重置时间 = Date(timeIntervalSince1970: resetEpoch)
        }
        if response.statusCode == 429 {
            let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                ?? 重置时间.map { max(5, $0.timeIntervalSinceNow + 1) }
                ?? 60
            let clamped = min(max(retryAfter, 5), 120)
            let deadline = ContinuousClock.now + .seconds(clamped)
            if 冷却截止.map({ deadline > $0 }) ?? true {
                冷却截止 = deadline
            }
            下次放行 = 冷却截止
            剩余配额 = 0
        }
    }

    private func 最小间隔(后台 isBackground: Bool) -> Duration {
        let baseSeconds = 60.0 / Double(max(限额上限, 10))
        if isBackground {
            // 后台批量查询始终按每分钟限额均速错峰（30 req/min -> ~2.2s），绝不突发打穿配额
            return .milliseconds(Int((baseSeconds * 1100).rounded()))
        }
        if let remaining = 剩余配额 {
            if remaining <= 6 {
                return .milliseconds(Int((baseSeconds * 1100).rounded()))
            }
            if remaining <= 12 {
                return .milliseconds(Int((baseSeconds * 600).rounded()))
            }
        }
        return .milliseconds(200)
    }
}

enum 平台账户工具 {
    static func randomString(length: Int) -> String {
        let characters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return String(bytes.map { characters[Int($0) % characters.count] })
    }

    nonisolated static func infoValue(_ key: String, environment: String) -> String {
        if let value = ProcessInfo.processInfo.environment[environment]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
            return value
        }
        return (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// GraphQL 请求；返回 data 字段的原始 JSON。errors 里的第一条作为错误抛出。
    static func graphQL(
        endpoint: URL,
        platform: String,
        accessToken: String?,
        query: String,
        variables: [String: Any] = [:],
        后台: Bool = false
    ) async throws -> Data {
        let isAniList = endpoint.host?.lowercased() == "graphql.anilist.co"
        if isAniList {
            try await AniList限流调度器.shared.等待放行(后台: 后台)
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        let (data, response) = try await 资料库同步请求.发送 {
            try await URLSession.shared.data(for: request)
        }
        let httpResponse = response as? HTTPURLResponse
        if isAniList {
            await AniList限流调度器.shared.记录响应(httpResponse)
        }
        let status = httpResponse?.statusCode ?? 0

        struct 响应: Decodable {
            struct 错误: Decodable { let message: String?; let status: Int? }
            let errors: [错误]?
        }
        let errors = (try? JSONDecoder().decode(响应.self, from: data))?.errors ?? []
        guard (200...299).contains(status), errors.isEmpty else {
            if status == 401 { throw 平台账户错误.notLoggedIn(platform) }
            if status == 429 {
                let retryAfter = httpResponse?
                    .value(forHTTPHeaderField: "Retry-After")
                    .flatMap(TimeInterval.init) ?? 60
                throw 平台账户错误.rateLimited(platform, retryAfter)
            }
            throw 平台账户错误.service(platform, errors.first?.message)
        }
        return data
    }

    /// “2019-05-31”这类日期；年月日缺失的部分省略。
    static func 日期文本(year: Int?, month: Int?, day: Int?) -> String? {
        guard let year else { return nil }
        guard let month else { return String(format: "%04d", year) }
        guard let day else { return String(format: "%04d-%02d", year, month) }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}
