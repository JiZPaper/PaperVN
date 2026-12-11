import CryptoKit
import Foundation

/// 名称库的清单（服务器 /names/manifest.json，App 内置一份在 PaperVNNames/manifest.json）。
/// 名称库分成 256 片，每片按内容 sha256 命名；sha256 是解压后内容的。
public nonisolated struct 智能搜索名称库清单: Codable, Sendable, Equatable {
    public nonisolated struct 文件: Codable, Sendable, Equatable {
        public let file: String
        public let sha256: String
        public let bytes: Int
        public var count: Int?
    }

    public let format: Int
    /// “年月日时分-摘要”，摘要相同即同一份名称库。
    public let version: String
    public let createdAt: String
    public let shardCount: Int
    public let ranker: 文件
    public let shards: [文件]

    /// 开头的时间，用来比较新旧。
    public var 时间: Substring { version.prefix { $0 != "-" } }
}

/// 排序器文件：ranker、latinFold、phonetic 是模型里对应段的原文。
public nonisolated struct 智能搜索排序器文件: Decodable, Sendable {
    public nonisolated struct 参数: Decodable, Sendable {
        public let phoneticMinQueryLength: Int
        public let nameCandidateCount: Int
        public let coverageCandidateCount: Int
        public let phoneticCandidateCount: Int
        public let queryUnigramMaxHan: Int
        public let staticFeatures: [String]
    }

    public let formatVersion: Int
    public let identifier: String
    public let ranker: String
    public let latinFold: String
    public let phonetic: String
    public let params: 参数
}

/// 汉字 → 拼音、假名 → 罗马字（读音表和规则来自模型的 phonetic 段），与 `名称.读音` 一致。
public nonisolated struct 智能搜索读音转换: Sendable {
    private static let 未知片段: UInt64 = (1 << 21) - 1
    private static let 最长 = 40

    /// 键：一个字或两个字（第一个字 << 21 | 第二个字，一个字时第二个是 `未知片段`）；值：小写拉丁字母。
    private let 表: [UInt64: [UInt8]]
    private let 规则: [([UInt8], [UInt8])]

    public init(数据: Data) throws {
        struct 格式: Decodable {
            let map: [String: String]
            let rules: [[String]]
        }
        let 读音 = try JSONDecoder().decode(格式.self, from: 数据)
        var 表: [UInt64: [UInt8]] = [:]
        for (键, 值) in 读音.map {
            let 字 = Array(键.unicodeScalars)
            guard (1...2).contains(字.count) else { continue }
            表[Self.键(字[0], 字.count == 2 ? 字[1] : nil)] = Array(值.utf8)
        }
        self.表 = 表
        规则 = 读音.rules.compactMap { $0.count == 2 ? (Array($0[0].utf8), Array($0[1].utf8)) : nil }
    }

    private static func 键(_ 第一: Unicode.Scalar, _ 第二: Unicode.Scalar?) -> UInt64 {
        UInt64(第一.value) << 21 | (第二.map { UInt64($0.value) } ?? 未知片段)
    }

    private static func 是汉字(_ 字: Unicode.Scalar) -> Bool {
        (0x3400...0x9FFF).contains(字.value)
    }

    /// 规范化后的文本 → 读音（小写拉丁字母和数字）：读音表里的键最长两个字、按最长匹配；
    /// 汉字的拼音原样接上，假名和拉丁字母的部分套用读音规则；表里没有的拉丁字母、数字原样保留，其他字符丢掉；只取前 40 个字。
    public func 读音(_ 字: [Unicode.Scalar]) -> [UInt8] {
        var 结果: [UInt8] = []
        var 缓冲: [UInt8] = []
        func 冲刷() {
            guard !缓冲.isEmpty else { return }
            var 文本 = 缓冲
            for (旧, 新) in 规则 {
                文本 = Self.替换(文本, 旧, 新)
            }
            结果.append(contentsOf: 文本)
            缓冲.removeAll()
        }
        var i = 0
        while i < 字.count {
            if i + 1 < 字.count, let 音 = 表[Self.键(字[i], 字[i + 1])] {
                缓冲.append(contentsOf: 音)
                i += 2
                continue
            }
            let 单字 = 字[i]
            i += 1
            if let 音 = 表[Self.键(单字, nil)] {
                if Self.是汉字(单字) {
                    冲刷()
                    结果.append(contentsOf: 音)
                } else {
                    缓冲.append(contentsOf: 音)
                }
            } else if 单字.isASCII, 单字.properties.isAlphabetic || ("0"..."9").contains(单字) {
                缓冲.append(UInt8(单字.value))
            }
        }
        冲刷()
        return Array(结果.prefix(Self.最长))
    }

    private static func 替换(_ 字: [UInt8], _ 旧: [UInt8], _ 新: [UInt8]) -> [UInt8] {
        guard !旧.isEmpty, 字.count >= 旧.count else { return 字 }
        // 大多数规则对不上：先找一遍，没有就不复制
        var 有 = false
        for i in 0...(字.count - 旧.count) where 字[i] == 旧[0] && 字[i..<(i + 旧.count)].elementsEqual(旧) {
            有 = true
            break
        }
        guard 有 else { return 字 }
        var 结果: [UInt8] = []
        结果.reserveCapacity(字.count)
        var i = 0
        while i < 字.count {
            if i + 旧.count <= 字.count, 字[i..<(i + 旧.count)].elementsEqual(旧) {
                结果.append(contentsOf: 新)
                i += 旧.count
            } else {
                结果.append(字[i])
                i += 1
            }
        }
        return 结果
    }

    /// 读音的三字片段；不到三个字时整段作为一个片段，空位补 0（与 `名称.读音片段键` 一致）。
    public static func 片段(_ 音: [UInt8]) -> [UInt32] {
        guard !音.isEmpty else { return [] }
        guard 音.count >= 3 else {
            let 补齐 = 音 + [UInt8](repeating: 0, count: 3 - 音.count)
            return [UInt32(补齐[0]) << 16 | UInt32(补齐[1]) << 8 | UInt32(补齐[2])]
        }
        var 已有 = Set<UInt32>()
        var 结果: [UInt32] = []
        for i in 0..<(音.count - 2) {
            let 键 = UInt32(音[i]) << 16 | UInt32(音[i + 1]) << 8 | UInt32(音[i + 2])
            if 已有.insert(键).inserted { 结果.append(键) }
        }
        return 结果
    }
}

/// 从名称库构建格式 5 的模型文件：名称索引、读音索引、条目的静态特征，加上详情和手动标题。
/// 必须和服务器的 `PaperVN服务/deploy/vps/name-library.mjs` 的 buildModel 逐字节一致（头和 catalog 段除外），
/// 两边都和训练时（格式 4）的索引一致。
public nonisolated enum 智能搜索索引构建 {
    public nonisolated struct 条目: Sendable {
        /// 在 "vcpsamn" 里的位置
        public let 类型: Int
        public let 编号: UInt32
        let 键: String
        let 热度: Float
        /// 作品组：组里第一个条目的键（和自己相同时为 nil）
        let 组: String?
        let 系列: UInt32
        let 所属作品: UInt32
        let 名字: [String]
        let 标记: [UInt8]
        let 详情: Data
        let 手动标题: Data?
    }

    public enum 构建错误: LocalizedError {
        case 名称库无效(String)

        public var errorDescription: String? {
            switch self {
            case .名称库无效:
                return String(localized: "智能搜索模型文件已损坏，请重新下载。", bundle: .main)
            }
        }
    }

    public static let 格式版本: UInt32 = 5
    public static let 类型顺序 = Array("vcpsamn")
    private static let 未知片段: UInt64 = (1 << 21) - 1
    private static let 读音标记: UInt8 = 4

    // MARK: 名称库

    public static func sha256(_ 数据: Data) -> String {
        SHA256.hash(data: 数据).map { String(format: "%02x", $0) }.joined()
    }

    /// 分片文件是原始 DEFLATE。
    public static func 解压(_ 数据: Data) throws -> Data {
        try (数据 as NSData).decompressed(using: .zlib) as Data
    }

    /// 一个分片（已解压）：每行 <索引字段 JSON>\t<详情 JSON>\t<手动标题 JSON 或空>。
    public static func 读取分片(_ 数据: Data) throws -> [条目] {
        var 结果: [条目] = []
        var 行起点 = 数据.startIndex
        while 行起点 < 数据.endIndex {
            let 行终点 = 数据[行起点...].firstIndex(of: 0x0A) ?? 数据.endIndex
            defer { 行起点 = 行终点 < 数据.endIndex ? 行终点 + 1 : 数据.endIndex }
            guard 行终点 > 行起点 else { continue }
            let 行 = 数据[行起点..<行终点]
            guard let 第一 = 行.firstIndex(of: 0x09) else { throw 构建错误.名称库无效("行") }
            let 第二 = 行[(第一 + 1)...].firstIndex(of: 0x09) ?? 行终点
            结果.append(try 解析(索引: 行[行起点..<第一], 详情: 行[(第一 + 1)..<第二],
                              手动标题: 第二 < 行终点 ? 行[(第二 + 1)..<行终点] : Data()))
        }
        return 结果
    }

    private static func 解析(索引: Data, 详情: Data, 手动标题: Data) throws -> 条目 {
        var 键: String?
        var 热度: Double?
        var 组: String?
        var 系列: UInt32 = 0
        var 所属作品: UInt32 = 0
        var 名字: [String] = []
        var 标记: [UInt8] = []
        try 索引.withUnsafeBytes { (字节: UnsafeRawBufferPointer) in
            var 读 = 索引行读取(字节: 字节)
            try 读.期待(UInt8(ascii: "{"))
            while true {
                let 字段 = try 读.字符串()
                try 读.期待(UInt8(ascii: ":"))
                switch 字段 {
                case "k": 键 = try 读.字符串()
                case "g": 组 = try 读.字符串()
                case "p": 热度 = try 读.数字()
                case "s": 系列 = UInt32(try 读.数字())
                case "pa": 所属作品 = UInt32(try 读.数字())
                case "n":
                    if try 读.开始数组() {
                        repeat { 名字.append(try 读.字符串()) } while try 读.数组继续()
                    }
                case "f":
                    if try 读.开始数组() {
                        repeat { 标记.append(UInt8(try 读.数字())) } while try 读.数组继续()
                    }
                default:
                    throw 构建错误.名称库无效("字段")
                }
                if try 读.对象结束() { break }
            }
        }
        guard let 键, let 首字 = 键.first,
              let 类型 = 类型顺序.firstIndex(of: 首字),
              let 编号 = UInt32(键.dropFirst()),
              let 热度,
              标记.count == 名字.count else {
            throw 构建错误.名称库无效("条目")
        }
        return 条目(
            类型: 类型,
            编号: 编号,
            键: 键,
            热度: Float(热度),
            组: 组,
            系列: 系列,
            所属作品: 所属作品,
            名字: 名字,
            标记: 标记,
            详情: 详情.isEmpty ? Data("{}".utf8) : 详情,
            手动标题: 手动标题.isEmpty ? nil : 手动标题
        )
    }

    /// 索引字段的 JSON（JSON.stringify 写出的对象：字符串、数字、字符串数组、数字数组），直接读字节，
    /// 不经过 JSONSerialization（名字有一百万个，桥接成 NSString 很慢）。
    private struct 索引行读取 {
        let 字节: UnsafeRawBufferPointer
        var 位置 = 0

        init(字节: UnsafeRawBufferPointer) {
            self.字节 = 字节
        }

        private var 当前: UInt8? { 位置 < 字节.count ? 字节[位置] : nil }

        mutating func 期待(_ 字符: UInt8) throws {
            guard 当前 == 字符 else { throw 构建错误.名称库无效("格式") }
            位置 += 1
        }

        /// 读到 “,” 时返回 false（还有字段），读到 “}” 时返回 true。
        mutating func 对象结束() throws -> Bool {
            switch 当前 {
            case UInt8(ascii: ","): 位置 += 1; return false
            case UInt8(ascii: "}"): 位置 += 1; return true
            default: throw 构建错误.名称库无效("格式")
            }
        }

        /// 读到 “[”；数组是空的时连 “]” 一起读掉并返回 false。
        mutating func 开始数组() throws -> Bool {
            try 期待(UInt8(ascii: "["))
            guard 当前 == UInt8(ascii: "]") else { return true }
            位置 += 1
            return false
        }

        /// 元素后面是 “,” 时返回 true，是 “]” 时返回 false。
        mutating func 数组继续() throws -> Bool {
            switch 当前 {
            case UInt8(ascii: ","): 位置 += 1; return true
            case UInt8(ascii: "]"): 位置 += 1; return false
            default: throw 构建错误.名称库无效("格式")
            }
        }

        mutating func 数字() throws -> Double {
            let 起点 = 位置
            while let c = 当前, c != UInt8(ascii: ","), c != UInt8(ascii: "]"), c != UInt8(ascii: "}") { 位置 += 1 }
            guard let 值 = Double(String(decoding: UnsafeRawBufferPointer(rebasing: 字节[起点..<位置]), as: UTF8.self)) else {
                throw 构建错误.名称库无效("数字")
            }
            return 值
        }

        mutating func 字符串() throws -> String {
            try 期待(UInt8(ascii: "\""))
            let 起点 = 位置
            // 没有转义时直接解码这一段
            while let c = 当前, c != UInt8(ascii: "\""), c != UInt8(ascii: "\\") { 位置 += 1 }
            if 当前 == UInt8(ascii: "\"") {
                defer { 位置 += 1 }
                return String(decoding: UnsafeRawBufferPointer(rebasing: 字节[起点..<位置]), as: UTF8.self)
            }
            var 结果 = Array(字节[起点..<位置])
            while let c = 当前 {
                位置 += 1
                if c == UInt8(ascii: "\"") { return String(decoding: 结果, as: UTF8.self) }
                guard c == UInt8(ascii: "\\") else { 结果.append(c); continue }
                guard let e = 当前 else { break }
                位置 += 1
                switch e {
                case UInt8(ascii: "b"): 结果.append(0x08)
                case UInt8(ascii: "f"): 结果.append(0x0C)
                case UInt8(ascii: "n"): 结果.append(0x0A)
                case UInt8(ascii: "r"): 结果.append(0x0D)
                case UInt8(ascii: "t"): 结果.append(0x09)
                case UInt8(ascii: "u"):
                    var 码 = try 四位十六进制()
                    if (0xD800..<0xDC00).contains(码), 当前 == UInt8(ascii: "\\") {
                        位置 += 2
                        码 = 0x10000 + ((码 - 0xD800) << 10) + (try 四位十六进制() - 0xDC00)
                    }
                    结果.append(contentsOf: Array(String(Unicode.Scalar(码) ?? "\u{FFFD}").utf8))
                default: 结果.append(e)
                }
            }
            throw 构建错误.名称库无效("字符串")
        }

        private mutating func 四位十六进制() throws -> UInt32 {
            guard 位置 + 4 <= 字节.count,
                  let 值 = UInt32(String(decoding: UnsafeRawBufferPointer(rebasing: 字节[位置..<(位置 + 4)]), as: UTF8.self), radix: 16) else {
                throw 构建错误.名称库无效("转义")
            }
            位置 += 4
            return 值
        }
    }

    // MARK: 构建

    /// 名字的片段键（与 `名称.片段键` 是同一组键；构建时只关心有哪些键，所以排序去重，不保留原来的顺序）。
    private static func 片段(_ 字: [Unicode.Scalar], 写入 结果: inout [UInt64]) {
        结果.removeAll(keepingCapacity: true)
        guard !字.isEmpty else { return }
        guard 字.count > 1 else {
            结果.append(UInt64(字[0].value) << 21 | 未知片段)
            return
        }
        for i in 0..<(字.count - 1) {
            结果.append(UInt64(字[i].value) << 21 | UInt64(字[i + 1].value))
        }
        for 单字 in 字 where (0x3400...0x9FFF).contains(单字.value) {
            结果.append(UInt64(单字.value) << 21 | 未知片段)
        }
        排序去重(&结果)
    }

    private static func 排序去重<T: Comparable>(_ 数组: inout [T]) {
        guard 数组.count > 1 else { return }
        数组.sort()
        var 写 = 1
        for 读 in 1..<数组.count where 数组[读] != 数组[写 - 1] {
            数组[写] = 数组[读]
            写 += 1
        }
        数组.removeLast(数组.count - 写)
    }

    /// 读音的三字片段（与 `智能搜索读音转换.片段` 是同一组键，排序去重）。
    private static func 读音片段(_ 音: [UInt8], 写入 结果: inout [UInt32]) {
        结果.removeAll(keepingCapacity: true)
        guard !音.isEmpty else { return }
        guard 音.count >= 3 else {
            let 第二 = 音.count > 1 ? UInt32(音[1]) : 0
            结果.append(UInt32(音[0]) << 16 | 第二 << 8)
            return
        }
        for i in 0..<(音.count - 2) {
            结果.append(UInt32(音[i]) << 16 | UInt32(音[i + 1]) << 8 | UInt32(音[i + 2]))
        }
        排序去重(&结果)
    }

    private struct 倒排索引 {
        var 键: [UInt64] = []
        var 起点: [UInt32] = []
        var 倒排: [UInt32] = []
        var idf: [Float] = []
        var 权重: [Float] = []
        var 最大idf: Double = 0
    }

    /// 打包的（片段键 << 22 | 名字下标）排好序后按键分组；同一个键里名字下标升序（与 Python 按 (键, 下标) 排序一致）。
    /// idf = log1p(总数 / 含这个片段的名字数)；名字权重按片段键升序以单精度累加。
    private static func 倒排(_ 打包: inout [UInt64], 名字数: Int, 总数: Int) -> 倒排索引 {
        打包.withUnsafeMutableBufferPointer { $0.sort() }
        var 索引 = 倒排索引()
        索引.倒排.reserveCapacity(打包.count)
        let 下标掩码: UInt64 = (1 << 22) - 1
        var 上一个: UInt64? = nil
        for 值 in 打包 {
            let 键 = 值 >> 22
            if 键 != 上一个 {
                索引.键.append(键)
                索引.起点.append(UInt32(索引.倒排.count))
                上一个 = 键
            }
            索引.倒排.append(UInt32(值 & 下标掩码))
        }
        索引.起点.append(UInt32(索引.倒排.count))
        打包 = []
        索引.idf = (0..<索引.键.count).map { k in
            Float(log1p(Double(总数) / Double(索引.起点[k + 1] - 索引.起点[k])))
        }
        var 权重 = [Float](repeating: 0, count: 名字数)
        for k in 0..<索引.键.count {
            let w = 索引.idf[k]
            for p in Int(索引.起点[k])..<Int(索引.起点[k + 1]) {
                权重[Int(索引.倒排[p])] += w
            }
        }
        索引.权重 = 权重
        索引.最大idf = log1p(Double(总数))
        return 索引
    }

    private static func 字节<T>(_ 数组: [T]) -> Data {
        数组.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// 条目要先按 类型、编号 排好。模型文件写到 `输出`（一段一段写，不在内存里拼成整个文件）。
    public static func 构建(条目 全部: [条目], 排序器: 智能搜索排序器文件, 清单: 智能搜索名称库清单, 输出: URL) throws {
        var 类型数量 = [Int](repeating: 0, count: 类型顺序.count)
        var 上一个: (Int, UInt32)? = nil
        for 项 in 全部 {
            if let 上一个, (项.类型, 项.编号) <= 上一个 {
                throw 构建错误.名称库无效("顺序")
            }
            上一个 = (项.类型, 项.编号)
            类型数量[项.类型] += 1
        }

        // 名字
        var 名字字节 = Data()
        var 名字偏移: [UInt32] = [0]
        var 名字所属: [UInt32] = []
        var 名字标记: [UInt8] = []
        var 文档名字起点: [UInt32] = []
        let 读音 = try 智能搜索读音转换(数据: Data(排序器.phonetic.utf8))
        var 打包: [UInt64] = []
        var 读音打包: [UInt64] = []
        var 有读音 = 0
        var 字: [Unicode.Scalar] = []
        var 缓冲: [UInt64] = []
        var 读音缓冲: [UInt32] = []
        for (文档, 项) in 全部.enumerated() {
            文档名字起点.append(UInt32(名字所属.count))
            for (j, 名) in 项.名字.enumerated() {
                let i = UInt64(名字所属.count)
                名字字节.append(contentsOf: 名.utf8)
                名字偏移.append(UInt32(名字字节.count))
                名字所属.append(UInt32(文档))
                名字标记.append(项.标记[j])
                字.removeAll(keepingCapacity: true)
                字.append(contentsOf: 名.unicodeScalars)
                片段(字, 写入: &缓冲)
                for 键 in 缓冲 { 打包.append(键 << 22 | i) }
                // 读音
                if 项.标记[j] & 读音标记 != 0 {
                    读音片段(读音.读音(字), 写入: &读音缓冲)
                    if !读音缓冲.isEmpty { 有读音 += 1 }
                    for 键 in 读音缓冲 { 读音打包.append(UInt64(键) << 22 | i) }
                }
            }
        }
        文档名字起点.append(UInt32(名字所属.count))
        let 名字数 = 名字所属.count
        guard 名字数 < 1 << 22 else { throw 构建错误.名称库无效("名字数") }
        let 片段索引 = 倒排(&打包, 名字数: 名字数, 总数: 名字数)
        let 读音索引 = 倒排(&读音打包, 名字数: 名字数, 总数: 有读音)

        // 条目
        let 编号 = 全部.map(\.编号)
        let 热度 = 全部.map(\.热度)
        let 系列 = 全部.filter { $0.类型 == 0 }.map(\.系列)
        let 所属作品 = 全部.filter { $0.类型 == 1 }.map(\.所属作品)
        let 作品类型: Set<Int> = [0, 4, 5, 6]
        var 组最高: [String: Double] = [:]
        var 组数量: [String: Int] = [:]
        for 项 in 全部 where 作品类型.contains(项.类型) {
            let 组 = 项.组 ?? 项.键
            组最高[组] = max(组最高[组] ?? 0, Double(项.热度))
            组数量[组, default: 0] += 1
        }
        let 最多 = Double(组数量.values.max() ?? 1)
        var 静态 = [Float](repeating: 0, count: 全部.count * 2)
        for (文档, 项) in 全部.enumerated() where 作品类型.contains(项.类型) {
            let 组 = 项.组 ?? 项.键
            // 与 numpy 一致：(最高 − 1e-6) 先舍入成 float32 再比较
            静态[文档 * 2] = 项.热度 >= Float(组最高[组]! - 1e-6) ? 1 : 0
            静态[文档 * 2 + 1] = Float(log1p(Double(组数量[组]!)) / log1p(最多))
        }

        // 详情与手动标题
        var 详情偏移: [UInt32] = [0]
        var 详情长度 = 0
        var 标题文档: [UInt32] = []
        var 标题偏移: [UInt32] = [0]
        var 标题 = Data()
        for (文档, 项) in 全部.enumerated() {
            详情长度 += 项.详情.count
            详情偏移.append(UInt32(详情长度))
            if let 手动 = 项.手动标题 {
                标题文档.append(UInt32(文档))
                标题.append(手动)
                标题偏移.append(UInt32(标题.count))
            }
        }

        let 目录 = try JSONSerialization.data(withJSONObject: [
            "version": 清单.version,
            "createdAt": 清单.createdAt,
            "ranker": 清单.ranker.sha256,
            "shards": 清单.shards.map(\.sha256),
        ], options: [.sortedKeys])

        // 段的顺序与 name-library.mjs 相同；docs/info 按条目写入，不先拼成一整块
        enum 段内容 {
            case 数据(Data)
            case 详情
        }
        let 段: [(String, 段内容)] = [
            ("ranker", .数据(Data(排序器.ranker.utf8))),
            ("latinFold", .数据(Data(排序器.latinFold.utf8))),
            ("phonetic", .数据(Data(排序器.phonetic.utf8))),
            ("docs/ids", .数据(字节(编号))),
            ("docs/priors", .数据(字节(热度))),
            ("docs/series", .数据(字节(系列))),
            ("docs/parents", .数据(字节(所属作品))),
            ("docs/static", .数据(字节(静态))),
            ("names/strings", .数据(名字字节)),
            ("names/offsets", .数据(字节(名字偏移))),
            ("names/docs", .数据(字节(名字所属))),
            ("names/weights", .数据(字节(片段索引.权重))),
            ("names/docStarts", .数据(字节(文档名字起点))),
            ("names/flags", .数据(字节(名字标记.map { $0 & 3 }))),
            ("names/phoneticWeights", .数据(字节(读音索引.权重))),
            ("grams/keys", .数据(字节(片段索引.键))),
            ("grams/starts", .数据(字节(片段索引.起点))),
            ("grams/postings", .数据(字节(片段索引.倒排))),
            ("grams/idf", .数据(字节(片段索引.idf))),
            ("phoneticGrams/keys", .数据(字节(读音索引.键.map { UInt32($0) }))),
            ("phoneticGrams/starts", .数据(字节(读音索引.起点))),
            ("phoneticGrams/postings", .数据(字节(读音索引.倒排))),
            ("phoneticGrams/idf", .数据(字节(读音索引.idf))),
            ("docs/info", .详情),
            ("docs/infoOffsets", .数据(字节(详情偏移))),
            ("titles/docs", .数据(字节(标题文档))),
            ("titles/info", .数据(标题)),
            ("titles/offsets", .数据(字节(标题偏移))),
            ("catalog", .数据(目录)),
        ]
        func 长度(_ 内容: 段内容) -> Int {
            switch 内容 {
            case .数据(let 数据): return 数据.count
            case .详情: return 详情长度
            }
        }
        func 对齐(_ n: Int) -> Int { (n + 15) / 16 * 16 }

        let 参数 = 排序器.params
        var 头: [String: Any] = [
            "formatVersion": Int(格式版本),
            "createdAt": 清单.createdAt,
            "modelIdentifier": 清单.version,
            "rankerIdentifier": 排序器.identifier,
            "visualNovelCount": 类型数量[0],
            "characterCount": 类型数量[1],
            "producerCount": 类型数量[2],
            "staffCount": 类型数量[3],
            "animeCount": 类型数量[4],
            "mangaCount": 类型数量[5],
            "lightNovelCount": 类型数量[6],
            "nameCount": 名字数,
            "gramCount": 片段索引.键.count,
            "maxIDF": 片段索引.最大idf,
            "phoneticMaxIDF": 读音索引.最大idf,
            "phoneticMinQueryLength": 参数.phoneticMinQueryLength,
            "nameCandidateCount": 参数.nameCandidateCount,
            "coverageCandidateCount": 参数.coverageCandidateCount,
            "phoneticCandidateCount": 参数.phoneticCandidateCount,
            "queryUnigramMaxHan": 参数.queryUnigramMaxHan,
            "staticFeatures": 参数.staticFeatures,
        ]
        var 头长度 = 0
        var 编码头 = Data()
        while true {
            var 位置 = 对齐(12 + 头长度)
            var 段表: [String: Any] = [:]
            for (名, 内容) in 段 {
                段表[名] = ["offset": 位置, "length": 长度(内容)]
                位置 = 对齐(位置 + 长度(内容))
            }
            头["sections"] = 段表
            编码头 = try JSONSerialization.data(withJSONObject: 头, options: [.sortedKeys])
            if 编码头.count <= 头长度 { break }
            头长度 = 对齐(编码头.count + 64)
        }
        guard 12 + 头长度 <= 65_536 else { throw 构建错误.名称库无效("头") }

        FileManager.default.createFile(atPath: 输出.path, contents: nil)
        let 句柄 = try FileHandle(forWritingTo: 输出)
        defer { try? 句柄.close() }
        var 已写 = 0
        func 写(_ 数据: Data) throws {
            try 句柄.write(contentsOf: 数据)
            已写 += 数据.count
        }
        var 开头 = Data("PVSS".utf8)
        withUnsafeBytes(of: 格式版本.littleEndian) { 开头.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(头长度).littleEndian) { 开头.append(contentsOf: $0) }
        try 写(开头)
        try 写(编码头)
        try 写(Data(repeating: 0x20, count: 头长度 - 编码头.count))
        for (_, 内容) in 段 {
            try 写(Data(repeating: 0, count: 对齐(已写) - 已写))
            switch 内容 {
            case .数据(let 数据):
                try 写(数据)
            case .详情:
                // 一次写一批，减少系统调用
                var 批 = Data()
                for 项 in 全部 {
                    批.append(项.详情)
                    if 批.count >= 1 << 20 {
                        try 写(批)
                        批.removeAll(keepingCapacity: true)
                    }
                }
                try 写(批)
            }
        }
    }
}
