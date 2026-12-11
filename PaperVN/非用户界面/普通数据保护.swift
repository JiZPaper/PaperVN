import CryptoKit
import Foundation

/// 普通模式也在上传前加密。此密钥由账户服务器保管，可在重新登录后取回；它不是端对端加密密钥。
/// PVC1与高级数据保护的PVE1分开，不能互相代替或据此改变账户的保护设置。
nonisolated enum 普通数据保护 {
    static let 魔数 = Data("PVC1".utf8)

    static func 加密(_ plaintext: Data, 密钥 key: 高级数据保护.资料库密钥, 账户ID accountID: String, 所有者 owner: String) throws -> Data {
        guard key.key.count == 32, key.keyID.count == 16,
              key.keyID.allSatisfy({ $0.isHexDigit }) else { throw 高级数据保护.错误.数据无效 }
        let keyID = stride(from: 0, to: 16, by: 2).compactMap { index -> UInt8? in
            let start = key.keyID.index(key.keyID.startIndex, offsetBy: index)
            return UInt8(key.keyID[start..<key.keyID.index(start, offsetBy: 2)], radix: 16)
        }
        guard keyID.count == 8 else { throw 高级数据保护.错误.数据无效 }
        let aad = Data("PaperVN standard upload\n\(accountID)\n\(owner)\n\(key.keyID)".utf8)
        let box = try AES.GCM.seal(plaintext, using: SymmetricKey(data: key.key), authenticating: aad)
        guard let combined = box.combined else { throw 高级数据保护.错误.数据无效 }
        return 魔数 + Data(keyID) + combined
    }
}
