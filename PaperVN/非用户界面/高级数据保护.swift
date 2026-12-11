import CryptoKit
import Foundation
import Security

/// 高级数据保护：开启后资料库快照在上传前用资料库密钥加密，服务器只存密文。
/// 资料库密钥存在 iCloud 钥匙串里，登录同一 Apple 账户的设备自动取得，这些就是受信任设备；
/// 服务器另存一份用恢复密钥加密的资料库密钥，没有受信任设备时输入恢复密钥取回。
/// 格式与 PaperVN服务/deploy/vps/papervn-account.mjs、account.html 保持一致。
nonisolated enum 高级数据保护 {
    struct 资料库密钥: Codable, Equatable, Sendable {
        /// 8 字节，十六进制。写在每份密文的开头，换了密钥的设备一看就知道自己解不开。
        let keyID: String
        let key: Data
    }

    /// 服务器上的设置：用恢复密钥加密的资料库密钥。
    struct 云端设置: Codable, Equatable, Sendable {
        let keyID: String
        let salt: String
        let wrappedKey: String
    }

    enum 错误: LocalizedError {
        case 恢复密钥不正确
        case 数据无效
        case 随机源不可用
        case 保护设置不一致

        var errorDescription: String? {
            switch self {
            case .恢复密钥不正确: String(localized: "恢复密钥不正确。")
            case .数据无效: String(localized: "Paper账户暂时不可用。")
            case .随机源不可用: String(localized: "无法安全生成加密密钥，请稍后再试。")
            case .保护设置不一致: String(localized: "高级数据保护设置不一致。为保护你的数据，同步已暂停，请在受信任设备上检查设置。")
            }
        }
    }

    static let 魔数 = Data("PVE1".utf8)
    /// Crockford Base32：52个独立随机字符提供260位熵。继续接受旧版28字符恢复码。
    static let 恢复密钥字符 = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let 恢复密钥长度 = 52

    static func 生成密钥() throws -> 资料库密钥 {
        try 资料库密钥(keyID: 随机字节(8).十六进制, key: 随机字节(32))
    }

    static func 生成恢复密钥() throws -> String {
        // 256是32的整数倍，这里的映射没有模偏差。
        String(try 随机字节(恢复密钥长度).map { 恢复密钥字符[Int($0) % 恢复密钥字符.count] })
    }

    /// 每4个字符一组，用连字符隔开。
    static func 格式化(_ recoveryKey: String) -> String {
        stride(from: 0, to: recoveryKey.count, by: 4).map {
            let start = recoveryKey.index(recoveryKey.startIndex, offsetBy: $0)
            return String(recoveryKey[start..<(recoveryKey.index(start, offsetBy: 4, limitedBy: recoveryKey.endIndex) ?? recoveryKey.endIndex)])
        }.joined(separator: "-")
    }

    /// 同时接受新版52字符和旧版28字符恢复码，不截断或补齐用户输入。
    static func 规范化(_ input: String) -> String? {
        let characters = input.uppercased().compactMap { character -> Character? in
            switch character {
            case "-", " ", "\n", "\t", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}", "\u{2212}", "\u{3000}": nil
            case "I", "L": "1"
            case "O": "0"
            default: character
            }
        }
        guard [28, 恢复密钥长度].contains(characters.count), characters.allSatisfy(恢复密钥字符.contains) else { return nil }
        return String(characters)
    }

    static func 包装(_ key: 资料库密钥, 恢复密钥 recoveryKey: String, 账户ID accountID: String) throws -> 云端设置 {
        guard key.key.count == 32, Data(十六进制: key.keyID)?.count == 8,
              规范化(recoveryKey) == recoveryKey else { throw 错误.数据无效 }
        let salt = try 随机字节(16)
        let sealed = try AES.GCM.seal(key.key, using: 包装密钥(recoveryKey, salt: salt), authenticating: 包装附加数据(accountID, key.keyID))
        guard let combined = sealed.combined else { throw 错误.数据无效 }
        return 云端设置(keyID: key.keyID, salt: salt.base64EncodedString(), wrappedKey: combined.base64EncodedString())
    }

    static func 解包(_ settings: 云端设置, 恢复密钥 recoveryKey: String, 账户ID accountID: String) throws -> 资料库密钥 {
        guard let salt = Data(base64Encoded: settings.salt), salt.count == 16,
              let wrapped = Data(base64Encoded: settings.wrappedKey), wrapped.count == 60,
              Data(十六进制: settings.keyID)?.count == 8,
              规范化(recoveryKey) == recoveryKey else { throw 错误.数据无效 }
        do {
            let box = try AES.GCM.SealedBox(combined: wrapped)
            let key = try AES.GCM.open(box, using: 包装密钥(recoveryKey, salt: salt), authenticating: 包装附加数据(accountID, settings.keyID))
            guard key.count == 32 else { throw 错误.数据无效 }
            return 资料库密钥(keyID: settings.keyID, key: key)
        } catch is CryptoKitError {
            throw 错误.恢复密钥不正确
        }
    }

    /// “PVE1” + 8 字节密钥 ID + AES-GCM 的 nonce、密文与 tag。附加数据绑定账户与资料库所有者，服务器无法把密文挪到别处。
    static func 加密(_ plaintext: Data, 密钥 key: 资料库密钥, 账户ID accountID: String, 所有者 owner: String) throws -> Data {
        guard let keyID = Data(十六进制: key.keyID), keyID.count == 8, key.key.count == 32 else { throw 错误.数据无效 }
        let sealed = try AES.GCM.seal(plaintext, using: SymmetricKey(data: key.key), authenticating: 资料库附加数据(accountID, owner))
        guard let combined = sealed.combined else { throw 错误.数据无效 }
        return 魔数 + keyID + combined
    }

    static func 是密文(_ data: Data) -> Bool {
        data.count >= 4 && data.prefix(4) == 魔数
    }

    static func 密钥ID(_ data: Data) -> String? {
        guard 是密文(data), data.count >= 12 else { return nil }
        return data.subdata(in: data.startIndex + 4..<data.startIndex + 12).十六进制
    }

    static func 解密(_ data: Data, 密钥 key: 资料库密钥, 账户ID accountID: String, 所有者 owner: String) throws -> Data {
        guard key.key.count == 32, 密钥ID(data) == key.keyID, data.count >= 4 + 8 + 12 + 16 else { throw 错误.数据无效 }
        let box = try AES.GCM.SealedBox(combined: data.subdata(in: data.startIndex + 12..<data.endIndex))
        return try AES.GCM.open(box, using: SymmetricKey(data: key.key), authenticating: 资料库附加数据(accountID, owner))
    }

    // 恢复秘密来自随机源，HKDF用于派生；不能把此处换成人类自选口令。
    private static func 包装密钥(_ recoveryKey: String, salt: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(recoveryKey.utf8)), salt: salt,
            info: Data("PaperVN advanced data protection recovery".utf8), outputByteCount: 32
        )
    }

    private static func 包装附加数据(_ accountID: String, _ keyID: String) -> Data {
        Data("PaperVN advanced data protection key\n\(accountID)\n\(keyID)".utf8)
    }

    private static func 资料库附加数据(_ accountID: String, _ owner: String) -> Data {
        Data("PaperVN library\n\(accountID)\n\(owner)".utf8)
    }

    static func 随机字节(_ count: Int, 填充 fill: (Int, UnsafeMutableRawPointer) -> OSStatus = {
        SecRandomCopyBytes(kSecRandomDefault, $0, $1)
    }) throws -> Data {
        guard count > 0 else { throw 错误.数据无效 }
        var bytes = [UInt8](repeating: 0, count: count)
        guard fill(count, &bytes) == errSecSuccess else { throw 错误.随机源不可用 }
        return Data(bytes)
    }

    /// 独立于服务器响应的保护承诺。只允许用户明确确认的操作清除它。
    struct 保护承诺: Codable, Equatable, Sendable {
        let keyID: String?

        func 校验(_ settings: 云端设置?) throws {
            if let keyID, settings?.keyID != keyID { throw 错误.保护设置不一致 }
        }
    }
}

/// 资料库密钥放在 iCloud 钥匙串：同一 Apple 账户的设备同步取得，删除App后也还在。
nonisolated enum 资料库密钥存储 {
    private static let service = "com.jizpaper.PaperVN.advanced-data-protection"

    private static func query(_ accountID: String, 承诺: Bool = false) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            // macOS 也用与 iOS 相同的数据保护钥匙串，不用旧式登录钥匙串（会弹出授权框）；iOS 上此键无影响
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrService as String: 承诺 ? service + ".requirement" : service,
            kSecAttrAccount as String: accountID,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
        ]
    }

    static func 读取(账户ID accountID: String, 密钥ID keyID: String? = nil) -> 高级数据保护.资料库密钥? {
        try? 严格读取(账户ID: accountID, 密钥ID: keyID)
    }

    static func 严格读取(账户ID accountID: String, 密钥ID keyID: String? = nil) throws -> 高级数据保护.资料库密钥? {
        let active = try 读取项目(高级数据保护.资料库密钥.self, 账户ID: accountID, 承诺: false)
        guard let keyID, active?.keyID != keyID else { return active }
        return try 读取项目(高级数据保护.资料库密钥.self, 账户ID: accountID + ":" + keyID, 承诺: false)
    }

    static func 读取承诺(账户ID accountID: String) throws -> 高级数据保护.保护承诺? {
        try 读取项目(高级数据保护.保护承诺.self, 账户ID: accountID, 承诺: true)
    }

    private static func 读取项目<T: Decodable>(_ type: T.Type, 账户ID accountID: String, 承诺: Bool) throws -> T? {
        var query = query(accountID, 承诺: 承诺)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw 平台账户错误.keychain(status) }
        guard let data = item as? Data else { throw 高级数据保护.错误.数据无效 }
        return try JSONDecoder().decode(type, from: data)
    }

    static func 存储(_ key: 高级数据保护.资料库密钥, 账户ID accountID: String) throws {
        // 先按ID保留独立副本。两台设备同时设置或钥匙串同步到达顺序不同，也不会覆盖唯一的密钥。
        if let previous = try 严格读取(账户ID: accountID), previous.keyID != key.keyID {
            try 存储项目(previous, 账户ID: accountID + ":" + previous.keyID, 承诺: false)
        }
        try 存储项目(key, 账户ID: accountID + ":" + key.keyID, 承诺: false)
        try 存储项目(key, 账户ID: accountID, 承诺: false)
    }

    static func 存储承诺(_ value: 高级数据保护.保护承诺, 账户ID accountID: String) throws {
        try 存储项目(value, 账户ID: accountID, 承诺: true)
    }

    private static func 存储项目<T: Encodable>(_ value: T, 账户ID accountID: String, 承诺: Bool) throws {
        let data = try JSONEncoder().encode(value)
        var item = query(accountID, 承诺: 承诺)
        item[kSecAttrSynchronizable as String] = kCFBooleanTrue
        // 更新失败时保留旧密钥，绝不先删除所有已同步副本。
        let updated = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw 平台账户错误.keychain(updated) }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        item[kSecValueData as String] = data
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw 平台账户错误.keychain(status) }
    }

    static func 删除(账户ID accountID: String) {
        SecItemDelete(query(accountID) as CFDictionary)
        SecItemDelete(query(accountID, 承诺: true) as CFDictionary)
        var itemsQuery = query(accountID)
        itemsQuery.removeValue(forKey: kSecAttrAccount as String)
        itemsQuery[kSecReturnAttributes as String] = true
        itemsQuery[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        if SecItemCopyMatching(itemsQuery as CFDictionary, &result) == errSecSuccess,
           let items = result as? [[String: Any]] {
            for item in items {
                if let name = item[kSecAttrAccount as String] as? String, name.hasPrefix(accountID + ":") {
                    SecItemDelete(query(name) as CFDictionary)
                }
            }
        }
    }
}

private nonisolated extension Data {
    var 十六进制: String { map { String(format: "%02x", $0) }.joined() }

    init?(十六进制 text: String) {
        guard text.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
