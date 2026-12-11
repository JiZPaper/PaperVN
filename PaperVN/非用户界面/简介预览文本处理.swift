import Foundation

nonisolated enum 简介预览文本处理 {
    /// 去掉简介结尾 [] / （）里的来源信息，原文和译文共用。
    static func 外部显示文本(_ text: String) -> String {
        var lines = 规范换行(text).components(separatedBy: "\n")
        while lines.last.map(是空白行) == true {
            lines.removeLast()
        }
        guard lines.count > 1 || lines.first.map(是空白行) == false,
              let lastLine = lines.last,
              let trimmedLine = 去掉末尾来源(lastLine),
              lines.count > 1 || !是空白行(trimmedLine) else {
            return lines.joined(separator: "\n")
        }

        if 是空白行(trimmedLine) {
            lines.removeLast()
            while lines.last.map(是空白行) == true {
                lines.removeLast()
            }
        } else {
            lines[lines.count - 1] = trimmedLine
        }
        return lines.joined(separator: "\n")
    }

    static func 规范换行(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
    }

    static func 是空白行(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static let 括号对: [Character: Character] = [
        "]": "[",
        "］": "［",
        "】": "【",
        ")": "(",
        "）": "（"
    ]

    private static let 来源关键词 = [
        "from", "source", "translated", "edited", "taken", "adapted",
        "wikipedia", "getchu", "official", "website", "dlsite", "steam",
        "来源", "来自", "摘自", "出自", "引自", "译自", "节选", "官网",
        "官方", "翻译", "維基", "维基", "出典", "引用", "公式", "より"
    ]

    /// 返回去掉末尾来源后的行；没有来源时返回 nil。
    /// 整行都是括号时直接视为来源，行内结尾括号需含来源关键词。
    private static func 去掉末尾来源(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let closing = trimmed.last,
              let opening = 括号对[closing] else {
            return nil
        }

        var depth = 0
        var openingIndex: String.Index?
        var index = trimmed.endIndex
        while index > trimmed.startIndex {
            index = trimmed.index(before: index)
            let character = trimmed[index]
            if character == closing {
                depth += 1
            } else if character == opening {
                depth -= 1
                if depth == 0 {
                    openingIndex = index
                    break
                }
            }
        }
        guard let openingIndex else { return nil }

        if openingIndex == trimmed.startIndex {
            return ""
        }

        let content = trimmed[openingIndex...].lowercased()
        guard 来源关键词.contains(where: content.contains) else {
            return nil
        }
        return String(trimmed[..<openingIndex])
            .trimmingCharacters(in: .whitespaces)
    }
}

enum 平台列表分页 {
    static let 每页 = 40
    static let 预取余量 = 16
}
