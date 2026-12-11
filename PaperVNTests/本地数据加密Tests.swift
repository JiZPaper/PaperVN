import CryptoKit
import Foundation
import Testing
@testable import PaperVN

@Suite
struct 本地数据加密Tests {
    @Test func 旧文件自动迁移且可再次读取() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "library.json")
        let plain = Data("{\"备注\":\"这是私人的记录\"}".utf8)
        try plain.write(to: file)
        let key = try 高级数据保护.生成密钥()
        let store = 本地加密文件存储 { _ in key }
        #expect(try store.读取(file) == plain)
        let ciphertext = try Data(contentsOf: file)
        #expect(ciphertext.starts(with: 本地加密文件存储.魔数))
        #expect(ciphertext != plain)
        #expect(try 本地加密文件存储 { _ in key }.读取(file) == plain)
        let replacement = Data("更新后的记录".utf8)
        try store.写入(replacement, 到: file)
        #expect(try store.读取(file) == replacement)
        // 本地所有者迁移仅改变文件名，内容仍然能够解密。
        let moved = root.appending(path: "new-owner.json")
        try FileManager.default.moveItem(at: file, to: moved)
        #expect(try store.读取(moved) == replacement)
    }

    @Test func 密文损坏时拒绝读取与覆盖() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = try 高级数据保护.生成密钥()
        let store = 本地加密文件存储 { _ in key }
        let file = root.appending(path: "history.json")
        try store.写入(Data("原来的记录".utf8), 到: file)
        var damaged = try Data(contentsOf: file)
        damaged[damaged.count - 1] ^= 1
        try damaged.write(to: file)
        #expect(throws: (any Error).self) { try store.读取(file) }
        #expect(!store.可用)
        #expect(throws: (any Error).self) { try store.写入(Data("[]".utf8), 到: file) }
        #expect(try Data(contentsOf: file) == damaged)
    }

    @Test func 密钥丢失时不生成替代密钥也不覆盖密文() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = try 高级数据保护.生成密钥()
        let file = root.appending(path: "library.json")
        try 本地加密文件存储 { _ in key }.写入(Data("原来的记录".utf8), 到: file)
        let original = try Data(contentsOf: file)
        var allowedCreation = false
        let missing = 本地加密文件存储 { create in
            allowedCreation = allowedCreation || create
            throw 本地加密文件存储.错误.无法读取
        }
        #expect(throws: (any Error).self) { try missing.读取(file) }
        #expect(throws: (any Error).self) { try missing.写入(Data(), 到: file) }
        #expect(!allowedCreation)
        #expect(try Data(contentsOf: file) == original)
        #expect(try 本地加密文件存储 { _ in key }.读取(file) == Data("原来的记录".utf8))
    }

    @Test func 普通上传协议绑定账户所有者与密钥标识() throws {
        let key = 高级数据保护.资料库密钥(keyID: "0102030405060708", key: Data(0..<32))
        let plain = Data("普通模式仍会在上传前加密".utf8)
        let ciphertext = try 普通数据保护.加密(plain, 密钥: key, 账户ID: "pa1", 所有者: "local/history/2026-12")
        #expect(ciphertext.prefix(4) == Data("PVC1".utf8))
        #expect(!高级数据保护.是密文(ciphertext))
        let box = try AES.GCM.SealedBox(combined: ciphertext.dropFirst(12))
        let aad = Data("PaperVN standard upload\npa1\nlocal/history/2026-12\n0102030405060708".utf8)
        #expect(try AES.GCM.open(box, using: SymmetricKey(data: key.key), authenticating: aad) == plain)
        #expect(throws: (any Error).self) { try AES.GCM.open(box, using: SymmetricKey(data: key.key), authenticating: Data("other account".utf8)) }
    }
}
