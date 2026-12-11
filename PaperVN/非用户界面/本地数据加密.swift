import CryptoKit
import Foundation
import Security

/// 与云端保护模式无关的本地文件加密。钥匙串密钥不写入资料库目录，也不交给服务器。
nonisolated enum 本地数据加密 {
    static let 目录名称 = ["本地资料库", "资料库更改记录", "Paper Account同步", "PaperVN Sync"]
    static let 单独文件 = ["视觉小说运行/待上传游玩路径.json"]
    private static let 存储 = 本地加密文件存储 { create in try 本地文件密钥.获取(允许创建: create) }
    private static let 缓存存储 = 本地加密文件存储(允许重建缓存: true) { create in try 本地文件密钥.获取(允许创建: create) }

    static var 可用: Bool { 存储.可用 }
    static func 检查可用() throws { try 存储.检查可用() }
    static func 读取(_ url: URL) throws -> Data { try 存储.读取(url) }
    static func 读取<T: Decodable>(_ type: T.Type, 从 url: URL, 解码器 decoder: JSONDecoder = JSONDecoder()) throws -> T {
        let data = try 存储.读取(url)
        do { return try decoder.decode(type, from: data) }
        catch { 存储.记录读取失败(url); throw error }
    }
    static func 写入(_ data: Data, 到 url: URL) throws { try 存储.写入(data, 到: url) }
    static func 读取缓存(_ url: URL) throws -> Data { try 缓存存储.读取(url) }
    static func 写入缓存(_ data: Data, 到 url: URL) throws { try 缓存存储.写入(data, 到: url) }
    static func 记录读取失败(_ url: URL) { 存储.记录读取失败(url) }

    private static let 迁移锁 = NSLock()
    private nonisolated(unsafe) static var 已完成迁移 = false

    /// 升级时也处理暂时没有打开的账户、旧快照与历史月份。逐文件原子替换，可中断后重试。
    static func 迁移已有文件() throws {
        let shouldRun = 迁移锁.withLock { () -> Bool in
            if 已完成迁移 { return false }
            已完成迁移 = true
            return true
        }
        guard shouldRun else { return }
        do {
            for name in 单独文件 {
                let file = URL.applicationSupportDirectory.appending(path: name)
                if FileManager.default.fileExists(atPath: file.path()) { _ = try 存储.读取(file) }
            }
            for name in 目录名称 {
                let directory = URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
                guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
                for case let file as URL in files {
                    guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
                    _ = try 存储.读取(file)
                }
            }
            // 衍生缓存中也可能有备注、游玩记录或资料库ID；损坏的缓存可重新下载，不阻止主资料库。
            var caches = [URL.cachesDirectory.appending(path: "PaperVNWorkRecommendations.json"),
                          URL.applicationSupportDirectory.appending(path: "Spotlight索引/记录.json")]
            let history = URL.applicationSupportDirectory.appending(path: "游玩路径")
            caches += (try? FileManager.default.contentsOfDirectory(at: history, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
            let vndb = URL.cachesDirectory.appending(path: "PaperVNContentCache")
            caches += ((try? FileManager.default.contentsOfDirectory(at: vndb, includingPropertiesForKeys: [.isRegularFileKey])) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("user_list_") || $0.lastPathComponent.hasPrefix("user_item_") }
            for file in caches where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                _ = try? 缓存存储.读取(file)
            }
        } catch {
            迁移锁.withLock { 已完成迁移 = false }
            throw error
        }
    }
}

/// 同一进程中的读、迁移与写串行化；密钥丢失、锁定或密文损坏时保留原文件，禁止空值覆盖。
nonisolated final class 本地加密文件存储: @unchecked Sendable {
    enum 错误: LocalizedError {
        case 无法读取
        var errorDescription: String? {
            String(localized: "无法读取加密的本地资料库。请确认系统钥匙串可用后重试，原文件已保留。")
        }
    }

    static let 魔数 = Data("PVL1".utf8)
    private let lock = NSRecursiveLock()
    private var 失败文件: Set<URL> = []
    /// 记录本进程已用某 keyID 成功验证解密或写入过的文件，避免每次写入都重复整文件读盘与全量解密。
    private var 已验证文件密钥: [URL: String] = [:]
    private let 取密钥: (Bool) throws -> 高级数据保护.资料库密钥
    private let 允许重建缓存: Bool

    init(允许重建缓存: Bool = false, 取密钥: @escaping (Bool) throws -> 高级数据保护.资料库密钥) {
        self.允许重建缓存 = 允许重建缓存
        self.取密钥 = 取密钥
    }

    var 可用: Bool { lock.withLock { 失败文件.isEmpty } }
    func 检查可用() throws { if !可用 { throw 错误.无法读取 } }
    func 记录读取失败(_ url: URL) {
        lock.withLock {
            let std = url.standardizedFileURL
            失败文件.insert(std)
            已验证文件密钥.removeValue(forKey: std)
        }
    }

    func 读取(_ url: URL) throws -> Data {
        try lock.withLock {
            let stdURL = url.standardizedFileURL
            do {
                let data = try Data(contentsOf: url)
                let plaintext: Data
                let verifiedKeyID: String
                if data.starts(with: Self.魔数) {
                    let key = try 取密钥(false)
                    plaintext = try Self.解密(data, 密钥: key)
                    verifiedKeyID = key.keyID
                } else {
                    let key = try 取密钥(true)
                    let sealed = try Self.加密(data, 密钥: key)
                    guard try Self.解密(sealed, 密钥: key) == data else { throw 错误.无法读取 }
                    try Self.原子写入(sealed, 到: url)
                    plaintext = data
                    verifiedKeyID = key.keyID
                }
                失败文件.remove(stdURL)
                已验证文件密钥[stdURL] = verifiedKeyID
                return plaintext
            } catch {
                // 仅“文件不存在”可以被调用方当作初始空值，权限和钥匙串错误都要阻止后续覆盖。
                if (error as NSError).domain != NSCocoaErrorDomain || (error as NSError).code != NSFileReadNoSuchFileError {
                    失败文件.insert(stdURL)
                    已验证文件密钥.removeValue(forKey: stdURL)
                }
                throw error
            }
        }
    }

    func 写入(_ data: Data, 到 url: URL) throws {
        try lock.withLock {
            guard 允许重建缓存 || 失败文件.isEmpty else { throw 错误.无法读取 }
            let stdURL = url.standardizedFileURL
            do {
                let key = try 取密钥(true)
                // 已有密文必须仍可解密；绝不在钥匙串项目丢失后另造密钥覆盖它。
                // 若本进程已用同一 keyID 验证过该文件且磁盘头部 keyID 未变，无需重复整文件解密。
                if !允许重建缓存, FileManager.default.fileExists(atPath: url.path()) {
                    let expectedHeader = Self.魔数 + Data(key.keyID.utf8)
                    var verifiedByFastPath = false
                    if 已验证文件密钥[stdURL] == key.keyID,
                       let handle = try? FileHandle(forReadingFrom: url) {
                        defer { try? handle.close() }
                        if let header = try? handle.read(upToCount: 20), header == expectedHeader {
                            verifiedByFastPath = true
                        }
                    }
                    if !verifiedByFastPath {
                        let old = try Data(contentsOf: url)
                        if old.starts(with: Self.魔数) {
                            _ = try Self.解密(old, 密钥: try 取密钥(false))
                        }
                    }
                }
                let sealed = try Self.加密(data, 密钥: key)
                try Self.原子写入(sealed, 到: url)
                已验证文件密钥[stdURL] = key.keyID
            } catch {
                失败文件.insert(stdURL)
                已验证文件密钥.removeValue(forKey: stdURL)
                throw error
            }
        }
    }

    private static func 原子写入(_ data: Data, 到 url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func 加密(_ data: Data, 密钥 key: 高级数据保护.资料库密钥) throws -> Data {
        guard key.key.count == 32, key.keyID.utf8.count == 16 else { throw 错误.无法读取 }
        // 密钥标识也在认证范围中。文件名不作为AAD，资料库随账户搬移时仍能解密。
        let header = 魔数 + Data(key.keyID.utf8)
        let box = try AES.GCM.seal(data, using: SymmetricKey(data: key.key), authenticating: header)
        guard let combined = box.combined else { throw 错误.无法读取 }
        return header + combined
    }

    static func 解密(_ data: Data, 密钥 key: 高级数据保护.资料库密钥) throws -> Data {
        guard key.key.count == 32, data.count >= 20 + 12 + 16,
              data.prefix(20) == 魔数 + Data(key.keyID.utf8) else { throw 错误.无法读取 }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: data.dropFirst(20)), using: SymmetricKey(data: key.key), authenticating: data.prefix(20))
    }
}

private nonisolated enum 本地文件密钥 {
    private static let lock = NSLock()
    private static let 标识地址 = URL.applicationSupportDirectory.appending(path: "资料库加密/key-id")
    private nonisolated(unsafe) static var 内存缓存: 高级数据保护.资料库密钥?
    private nonisolated(unsafe) static var 已保存标识: String?

    static func 获取(允许创建 create: Bool) throws -> 高级数据保护.资料库密钥 {
        try lock.withLock {
            if let cached = 内存缓存 {
                return cached
            }
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecUseDataProtectionKeychain as String: true,
                kSecAttrService as String: "com.jizpaper.PaperVN.local-library-encryption",
                kSecAttrAccount as String: "library-files",
                kSecAttrSynchronizable as String: false,
            ]
            var read = query
            read[kSecReturnData as String] = true
            read[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(read as CFDictionary, &result)
            if status == errSecSuccess {
                guard let data = result as? Data else { throw 本地加密文件存储.错误.无法读取 }
                let key = try JSONDecoder().decode(高级数据保护.资料库密钥.self, from: data)
                guard key.key.count == 32, key.keyID.count == 16 else { throw 本地加密文件存储.错误.无法读取 }
                try 保存标识(key.keyID)
                内存缓存 = key
                return key
            }
            guard status == errSecItemNotFound else { throw 平台账户错误.keychain(status) }
            guard create, !FileManager.default.fileExists(atPath: 标识地址.path()) else { throw 本地加密文件存储.错误.无法读取 }
            // 防止文件已迁移但标识文件被单独移除后生成替代密钥。
            for name in 本地数据加密.单独文件 {
                let file = URL.applicationSupportDirectory.appending(path: name)
                if let handle = try? FileHandle(forReadingFrom: file) {
                    defer { try? handle.close() }
                    if try handle.read(upToCount: 4) == 本地加密文件存储.魔数 { throw 本地加密文件存储.错误.无法读取 }
                }
            }
            for name in 本地数据加密.目录名称 {
                let directory = URL.applicationSupportDirectory.appending(path: name)
                guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
                for case let file as URL in files {
                    guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                    let handle = try FileHandle(forReadingFrom: file)
                    defer { try? handle.close() }
                    if try handle.read(upToCount: 4) == 本地加密文件存储.魔数 { throw 本地加密文件存储.错误.无法读取 }
                }
            }
            let key = try 高级数据保护.生成密钥()
            var item = query
            // 非ThisDeviceOnly：随受保护的系统备份迁移，避免设备恢复后本地文件失去密钥。
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            item[kSecValueData as String] = try JSONEncoder().encode(key)
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw 平台账户错误.keychain(added) }
            try 保存标识(key.keyID)
            内存缓存 = key
            return key
        }
    }

    private static func 保存标识(_ id: String) throws {
        if 已保存标识 == id { return }
        if (try? String(contentsOf: 标识地址, encoding: .utf8)) == id {
            已保存标识 = id
            return
        }
        try FileManager.default.createDirectory(at: 标识地址.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(id.utf8).write(to: 标识地址, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        已保存标识 = id
    }
}
