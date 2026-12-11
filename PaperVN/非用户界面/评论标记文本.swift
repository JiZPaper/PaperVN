import Foundation
import SwiftUI

nonisolated struct 评论行内样式: Hashable, Sendable {
    var 粗体 = false
    var 斜体 = false
    var 下划线 = false
    var 删除线 = false
    var 剧透 = false
    var 链接: URL?
}

nonisolated struct 评论文本片段: Hashable, Sendable {
    var 文本: String
    var 样式: 评论行内样式
}

nonisolated enum 评论文本块类型: Hashable, Sendable {
    case 正文
    case 标题(级别: Int)
    case 引用
    case 代码
    case 列表项(标号: String?)
    case 分隔线
}

nonisolated struct 评论文本块: Identifiable, Hashable, Sendable {
    let id: Int
    var 类型: 评论文本块类型
    var 片段: [评论文本片段]

    var 纯文本: String { 片段.map(\.文本).joined() }
}

nonisolated struct 评论标记文本: Hashable, Sendable {
    var 块列表: [评论文本块]
    var 含剧透: Bool
    var 纯文本: String
    var 预估行数: Int

    var isEmpty: Bool { 块列表.isEmpty }
}

private nonisolated struct 标记标签 {
    let 名称: String
    let 参数: String?
    let 是结束: Bool

    init?(_ 内容: String) {
        var 主体 = 内容
        let 结束 = 主体.hasPrefix("/")
        if 结束 { 主体.removeFirst() }

        let 部分 = 主体.split(separator: "=", maxSplits: 1)
        guard let 名称部分 = 部分.first else { return nil }
        let 名称 = 名称部分
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
        guard !名称.isEmpty,
              名称.allSatisfy({
                  $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "*" || $0 == "_")
              }) else { return nil }

        self.名称 = 名称
        self.是结束 = 结束
        guard !结束, 部分.count > 1 else {
            self.参数 = nil
            return
        }
        let 原始参数 = 部分[1]
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        self.参数 = 原始参数.isEmpty ? nil : 原始参数
    }
}

nonisolated enum 评论标记解析 {
    private static let 已知标签: Set<String> = [
        "b", "strong", "i", "em", "u", "s", "strike", "strikethrough", "del",
        "spoiler", "mask", "noparse", "url", "img", "color", "size", "font",
        "center", "left", "right", "indent", "sub", "sup", "style",
        "h1", "h2", "h3", "h4", "h5", "h6", "quote", "code",
        "list", "olist", "ol", "ul", "*", "hr", "br", "p",
        "table", "tr", "td", "th"
    ]

    static func 解析(_ 输入: String) -> 评论标记文本 {
        let 原文 = 输入
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var 解析器 = 标记解析器()
        var 位置 = 原文.startIndex

        while 位置 < 原文.endIndex {
            if 原文[位置] == "[" {
                if let (标签, 结束位置) = 读取标签(原文, from: 位置) {
                    if 解析器.处理(标签) {
                        位置 = 结束位置
                    } else {
                        解析器.追加文本(原文[位置..<结束位置])
                        位置 = 结束位置
                    }
                } else {
                    let 下一位置 = 原文.index(after: 位置)
                    解析器.追加文本(原文[位置..<下一位置])
                    位置 = 下一位置
                }
            } else {
                // 一次性切出到下一个 `[` 之间的整段纯文本，避免逐字符分配与 O(N²) 拷贝
                let 下一个左括号 = 原文[位置...].firstIndex(of: "[") ?? 原文.endIndex
                解析器.追加文本(原文[位置..<下一个左括号])
                位置 = 下一个左括号
            }
        }

        return 解析器.完成()
    }

    private static func 读取标签(
        _ 原文: String,
        from 起点: String.Index
    ) -> (标记标签, String.Index)? {
        var 位置 = 原文.index(after: 起点)
        var 内容 = ""

        while 位置 < 原文.endIndex, 内容.count <= 120 {
            let 字符 = 原文[位置]
            if 字符 == "]" {
                guard let 标签 = 标记标签(内容),
                      已知标签.contains(标签.名称) else { return nil }
                return (标签, 原文.index(after: 位置))
            }
            guard 字符 != "[", !字符.isNewline else { return nil }
            内容.append(字符)
            位置 = 原文.index(after: 位置)
        }
        return nil
    }
}

private nonisolated struct 标记解析器 {
    private var 块列表: [评论文本块] = []
    private var 片段列表: [评论文本片段] = []
    private var 当前类型: 评论文本块类型 = .正文
    private var 样式栈: [评论行内样式] = [评论行内样式()]
    private var 列表栈: [(有序: Bool, 计数: Int)] = []
    private var 原样标签: String?
    private var 抑制层级 = 0
    private var 待定链接起点: Int?
    private var 含剧透 = false
    private var 下一个ID = 0

    private var 当前样式: 评论行内样式 { 样式栈[样式栈.count - 1] }

    mutating func 追加文本(_ 文本: Substring) {
        guard 抑制层级 == 0, !文本.isEmpty else { return }
        if let lastIndex = 片段列表.indices.last, 片段列表[lastIndex].样式 == 当前样式 {
            // 原地下标修改，保持 Swift Copy-on-Write 缓冲区唯一引用，消除 O(N²) 重分配
            片段列表[lastIndex].文本.append(contentsOf: 文本)
        } else {
            片段列表.append(评论文本片段(文本: String(文本), 样式: 当前样式))
        }
    }

    mutating func 追加文本(_ 文本: String) {
        追加文本(文本[...])
    }

    mutating func 处理(_ 标签: 标记标签) -> Bool {
        if let 原样标签 {
            guard 标签.是结束, 标签.名称 == 原样标签 else { return false }
            self.原样标签 = nil
            if 标签.名称 == "code" { 结束块() }
            else if 样式栈.count > 1 { 样式栈.removeLast() }
            return true
        }

        switch 标签.名称 {
        case "b", "strong": 应用行内(标签) { $0.粗体 = true }
        case "i", "em": 应用行内(标签) { $0.斜体 = true }
        case "u": 应用行内(标签) { $0.下划线 = true }
        case "s", "strike", "strikethrough", "del": 应用行内(标签) { $0.删除线 = true }
        case "spoiler", "mask":
            应用行内(标签) { $0.剧透 = true }
            if !标签.是结束 { 含剧透 = true }
        case "color", "size", "font", "style", "center", "left", "right",
             "indent", "sub", "sup":
            break
        case "noparse":
            if 标签.是结束 { 原样标签 = nil } else { 原样标签 = "noparse" }
        case "url": 处理链接(标签)
        case "img": 抑制层级 = 标签.是结束 ? max(抑制层级 - 1, 0) : 抑制层级 + 1
        default: return 处理块级(标签)
        }
        return true
    }

    private mutating func 应用行内(
        _ 标签: 标记标签,
        _ 变更: (inout 评论行内样式) -> Void
    ) {
        if 标签.是结束 {
            if 样式栈.count > 1 { 样式栈.removeLast() }
        } else {
            var 样式 = 当前样式
            变更(&样式)
            样式栈.append(样式)
        }
    }

    private mutating func 处理链接(_ 标签: 标记标签) {
        guard !标签.是结束 else {
            if let 起点 = 待定链接起点 {
                待定链接起点 = nil
                补全链接(从: 起点)
            }
            if 样式栈.count > 1 { 样式栈.removeLast() }
            return
        }

        var 样式 = 当前样式
        样式.下划线 = true
        if let 参数 = 标签.参数, let 地址 = 规范化地址(参数) {
            样式.链接 = 地址
        } else {
            待定链接起点 = 片段列表.count
        }
        样式栈.append(样式)
    }

    private mutating func 补全链接(从 起点: Int) {
        guard 起点 < 片段列表.count else { return }
        let 文字 = 片段列表[起点...].map(\.文本).joined()
        guard let 地址 = 规范化地址(文字) else { return }
        for 序号 in 起点..<片段列表.count {
            片段列表[序号].样式.链接 = 地址
        }
    }

    private func 规范化地址(_ 原始: String) -> URL? {
        let 修剪 = 原始.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !修剪.isEmpty, !修剪.contains(" ") else { return nil }
        let 补全 = 修剪.contains("://") ? 修剪 : "https://\(修剪)"
        guard let 地址 = URL(string: 补全),
              let 协议 = 地址.scheme?.lowercased(),
              协议 == "https" || 协议 == "http",
              地址.host?.isEmpty == false else { return nil }
        return 地址
    }
}

nonisolated extension 标记解析器 {
    fileprivate mutating func 处理块级(_ 标签: 标记标签) -> Bool {
        switch 标签.名称 {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let 级别 = Int(标签.名称.dropFirst()) ?? 1
            结束块()
            if !标签.是结束 { 当前类型 = .标题(级别: 级别) }
        case "quote":
            结束块()
            if !标签.是结束 { 当前类型 = .引用 }
        case "code":
            结束块()
            if !标签.是结束 {
                当前类型 = .代码
                原样标签 = "code"
            }
        case "list", "ul":
            结束块()
            if 标签.是结束 { 退出列表() } else { 列表栈.append((有序: false, 计数: 0)) }
        case "olist", "ol":
            结束块()
            if 标签.是结束 { 退出列表() } else { 列表栈.append((有序: true, 计数: 0)) }
        case "*":
            结束块()
            if !标签.是结束 { 当前类型 = .列表项(标号: 下一个标号()) }
        case "hr":
            guard !标签.是结束 else { return true }
            结束块()
            块列表.append(评论文本块(id: 取用ID(), 类型: .分隔线, 片段: []))
        case "br":
            if !标签.是结束 { 追加文本("\n") }
        case "p", "table", "tr":
            结束块()
        case "td", "th":
            if !标签.是结束, !片段列表.isEmpty { 追加文本("  ") }
        default:
            return false
        }
        return true
    }

    private mutating func 退出列表() {
        if !列表栈.isEmpty { 列表栈.removeLast() }
    }

    private mutating func 下一个标号() -> String? {
        guard var 末尾 = 列表栈.last else { return nil }
        guard 末尾.有序 else { return nil }
        末尾.计数 += 1
        列表栈[列表栈.count - 1] = 末尾
        return "\(末尾.计数)."
    }

    fileprivate mutating func 结束块(下一个类型: 评论文本块类型 = .正文) {
        defer { 当前类型 = 下一个类型 }
        guard !片段列表.isEmpty else { return }

        var 片段 = 片段列表
        片段列表 = []
        修剪首尾空白(&片段)
        guard !片段.isEmpty else { return }
        块列表.append(评论文本块(id: 取用ID(), 类型: 当前类型, 片段: 片段))
    }

    private func 修剪首尾空白(_ 片段: inout [评论文本片段]) {
        while let 首个 = 片段.first {
            let 修剪 = 去掉前导空白(首个.文本)
            if 修剪.isEmpty { 片段.removeFirst() } else {
                片段[0].文本 = 修剪
                break
            }
        }
        while let 末尾 = 片段.last {
            let 修剪 = 去掉尾随空白(末尾.文本)
            if 修剪.isEmpty { 片段.removeLast() } else {
                片段[片段.count - 1].文本 = 修剪
                break
            }
        }
    }

    private func 去掉前导空白(_ 文本: String) -> String {
        String(文本.drop { $0.isWhitespace || $0.isNewline })
    }

    private func 去掉尾随空白(_ 文本: String) -> String {
        var 结果 = Substring(文本)
        while let 末尾 = 结果.last, 末尾.isWhitespace || 末尾.isNewline {
            结果.removeLast()
        }
        return String(结果)
    }

    private mutating func 取用ID() -> Int {
        defer { 下一个ID += 1 }
        return 下一个ID
    }

    fileprivate mutating func 完成() -> 评论标记文本 {
        结束块()
        var 结果 = 块列表
        规整空行(&结果)
        let 纯文本 = 结果.map(\.纯文本).joined(separator: "\n")
        return 评论标记文本(
            块列表: 结果,
            含剧透: 含剧透,
            纯文本: 纯文本,
            预估行数: 估算行数(纯文本)
        )
    }

    private func 估算行数(_ 文本: String) -> Int {
        var 行数 = 0
        var 当前行宽 = 0

        func 结束当前行() {
            行数 += max(1, (当前行宽 + 41) / 42)
            当前行宽 = 0
        }

        for 标量 in 文本.unicodeScalars {
            if 标量 == "\n" {
                结束当前行()
                continue
            }
            let 是宽字符 = (0x2E80...0x9FFF).contains(标量.value)
                || (0x3040...0x30FF).contains(标量.value)
                || (0xAC00...0xD7AF).contains(标量.value)
            当前行宽 += 是宽字符 ? 2 : 1
        }
        结束当前行()
        return 行数
    }

    private func 规整空行(_ 块列表: inout [评论文本块]) {
        for 块序号 in 块列表.indices {
            for 片段序号 in 块列表[块序号].片段.indices {
                块列表[块序号].片段[片段序号].文本 = 块列表[块序号]
                    .片段[片段序号].文本
                    .replacingOccurrences(
                        of: "\n{3,}",
                        with: "\n\n",
                        options: .regularExpression
                    )
            }
        }
    }
}

@MainActor
final class 评论标记缓存 {
    static let shared = 评论标记缓存()

    private struct 富文本缓存键: Hashable {
        let 块: 评论文本块
        let 语言代码: String?
        let 已解除剧透: Bool
    }

    private struct 合并富文本缓存键: Hashable {
        let 原文: String
        let 语言代码: String?
        let 已解除剧透: Bool
    }

    private struct 队列缓存<Key: Hashable, Value> {
        private var storage: [Key: Value] = [:]
        private var order: [Key] = []
        private var head = 0
        let limit: Int

        init(limit: Int) {
            self.limit = limit
        }

        subscript(key: Key) -> Value? {
            storage[key]
        }

        mutating func insert(_ value: Value, for key: Key) {
            if storage[key] == nil {
                order.append(key)
            }
            storage[key] = value
            while storage.count > limit, head < order.count {
                let oldest = order[head]
                head += 1
                storage.removeValue(forKey: oldest)
            }
            if head > 128 && head * 2 >= order.count {
                order.removeFirst(head)
                head = 0
            }
        }
    }

    private var 标记缓存 = 队列缓存<String, 评论标记文本>(limit: 400)
    private var 富文本缓存 = 队列缓存<富文本缓存键, AttributedString>(limit: 1200)
    private var 合并富文本缓存 = 队列缓存<合并富文本缓存键, AttributedString>(limit: 240)
    private var 预览富文本缓存 = 队列缓存<合并富文本缓存键, AttributedString>(limit: 240)

    private init() {}

    func 标记文本(for 原文: String) -> 评论标记文本 {
        if let 已有 = 标记缓存[原文] { return 已有 }
        let 结果 = 评论标记解析.解析(原文)
        标记缓存.insert(结果, for: 原文)
        return 结果
    }

    func 富文本(
        for 块: 评论文本块,
        语言代码: String?,
        已解除剧透: Bool,
        构建: () -> AttributedString
    ) -> AttributedString {
        let 键 = 富文本缓存键(
            块: 块,
            语言代码: 语言代码,
            已解除剧透: 已解除剧透
        )
        if let 已有 = 富文本缓存[键] { return 已有 }

        let 结果 = 构建()
        富文本缓存.insert(结果, for: 键)
        return 结果
    }

    func 合并富文本(
        for 原文: String,
        语言代码: String?,
        已解除剧透: Bool,
        构建: () -> AttributedString
    ) -> AttributedString {
        let 键 = 合并富文本缓存键(
            原文: 原文,
            语言代码: 语言代码,
            已解除剧透: 已解除剧透
        )
        if let 已有 = 合并富文本缓存[键] { return 已有 }

        let 结果 = 构建()
        合并富文本缓存.insert(结果, for: 键)
        return 结果
    }

    func 预览富文本(
        for 原文: String,
        语言代码: String?,
        构建: () -> AttributedString
    ) -> AttributedString {
        let 键 = 合并富文本缓存键(
            原文: 原文,
            语言代码: 语言代码,
            已解除剧透: false
        )
        if let 已有 = 预览富文本缓存[键] { return 已有 }

        let 结果 = 构建()
        预览富文本缓存.insert(结果, for: 键)
        return 结果
    }
}
