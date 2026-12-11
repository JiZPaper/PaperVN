import Foundation
import SwiftUI

struct 评论正文: View {
    let 原文: String
    var 字体: Font = .callout
    var 语言代码: String? = nil
    var 预先布局完整正文 = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var 已解除剧透 = false
    @State private var 已展开 = false
    @State private var 完整高度: CGFloat = 0
    @State private var 收起高度: CGFloat = 0
    @ScaledMetric(relativeTo: .callout) private var 日文额外行距: CGFloat = 4

    private var 展开动画: Animation {
        .smooth(duration: 0.34, extraBounce: 0)
    }

    var body: some View {
        let 内容 = 评论标记缓存.shared.标记文本(for: 原文)
        let 需要解除剧透 = 内容.含剧透 && !已解除剧透
        let 可单层渲染 = 是极短单段正文(内容)

        VStack(alignment: .leading, spacing: 6) {
            正文层(内容, 可单层渲染: 可单层渲染)
                .animation(展开动画, value: 已展开)

            if !可单层渲染, 应显示更多按钮(内容) {
                Button {
                    withAnimation(展开动画) {
                        已展开.toggle()
                    }
                } label: {
                    Text(已展开 ? "收起" : "更多")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 2)
                .accessibilityLabel(已展开 ? "收起评论" : "展开评论")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            guard 需要解除剧透 else { return }
            withAnimation(.easeInOut(duration: 0.2)) { 已解除剧透 = true }
        }
        .accessibilityHint(需要解除剧透 ? Text("轻点以显示剧透内容") : Text(verbatim: ""))
        .animation(.easeInOut(duration: 0.2), value: 已解除剧透)
    }

    /// 绝大多数短评论绝不可能超过 6 行，跳过隐藏完整正文与双重高度测量。
    private func 是极短单段正文(_ 内容: 评论标记文本) -> Bool {
        guard !dynamicTypeSize.isAccessibilitySize else { return false }
        guard 内容.块列表.count == 1,
              内容.块列表[0].类型 == .正文,
              内容.预估行数 <= 3,
              内容.纯文本.count <= 72 else {
            return false
        }
        return true
    }

    private func 应显示更多按钮(_ 内容: 评论标记文本) -> Bool {
        guard 预先布局完整正文 else { return 内容.预估行数 > 6 }
        return 完整高度 > 0 && 收起高度 > 0 && 完整高度 > 收起高度 + 1
    }

    private var 评论语言是日文: Bool {
        let 语言 = 语言代码?
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        return 语言 == "ja" || 语言 == "ja-jp"
    }

    @ViewBuilder
    private func 正文层(_ 内容: 评论标记文本, 可单层渲染: Bool) -> some View {
        if 可单层渲染 {
            收起正文(内容)
        } else {
            ZStack(alignment: .topLeading) {
                if 预先布局完整正文 || 已展开 {
                    完整正文(内容)
                        .opacity(已展开 ? 1 : 0)
                        .transition(.opacity)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { newHeight in
                            if abs(完整高度 - newHeight) > 0.5 {
                                完整高度 = newHeight
                            }
                        }
                }

                if 预先布局完整正文 || !已展开 {
                    收起正文(内容)
                        .opacity(已展开 ? 0 : 1)
                        .transition(.opacity)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { newHeight in
                            if abs(收起高度 - newHeight) > 0.5 {
                                收起高度 = newHeight
                            }
                        }
                }
            }
            .frame(
                maxWidth: .infinity,
                minHeight: 0,
                alignment: .topLeading
            )
            .frame(
                height: 已展开
                    ? (完整高度 > 0 ? 完整高度 : nil)
                    : (收起高度 > 0 ? 收起高度 : nil),
                alignment: .topLeading
            )
            .clipped()
        }
    }

    @ViewBuilder
    private func 收起正文(_ 内容: 评论标记文本) -> some View {
        if 预先布局完整正文 {
            合并正文文本(内容)
                .lineLimit(6)
                .lineSpacing(评论语言是日文 ? 日文额外行距 : 0)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            轻量预览文本(内容)
                .lineLimit(6)
                .lineSpacing(评论语言是日文 ? 日文额外行距 : 0)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func 轻量预览文本(_ 内容: 评论标记文本) -> Text {
        let 结果 = 评论标记缓存.shared.预览富文本(
            for: 原文,
            语言代码: 语言代码
        ) {
            var 富文本 = AttributedString(内容.纯文本)
            富文本.font = 评论预览字体
            评论文字语言标记.应用(
                to: &富文本,
                文本原文: 内容.纯文本,
                语言代码: 语言代码,
                日文字体: .custom("HiraginoSans-W4", size: 17, relativeTo: .callout),
                日文字体名称: "HiraginoSans-W4",
                中文字体: .custom("PingFangSC-Regular", size: 17, relativeTo: .callout)
            )
            return 富文本
        }
        return Text(结果)
    }

    private var 评论预览字体: Font {
        let 语言 = 语言代码?
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        switch 语言 {
        case "ja", "ja-jp":
            return 字体
        case "zh", "zh-hans", "zh-cn", "zh-sg":
            return .custom("PingFangSC-Regular", size: 17, relativeTo: .callout)
        case "zh-hant", "zh-tw", "zh-hk", "zh-mo":
            return .custom("PingFangTC-Regular", size: 17, relativeTo: .callout)
        case "ko", "ko-kr":
            return .custom("AppleSDGothicNeo-Regular", size: 17, relativeTo: .callout)
        default:
            return 字体
        }
    }

    private func 完整正文(_ 内容: 评论标记文本) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(内容.块列表) { 块 in
                块视图(块)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func 合并正文文本(_ 内容: 评论标记文本) -> Text {
        let 结果 = 评论标记缓存.shared.合并富文本(
            for: 原文,
            语言代码: 语言代码,
            已解除剧透: 已解除剧透
        ) {
            var 合并结果 = AttributedString()
            for (索引, 块) in 内容.块列表.enumerated() {
                if 索引 > 0 {
                    合并结果 += AttributedString("\n\n")
                }
                if case .列表项(let 标号) = 块.类型 {
                    var 前缀 = AttributedString("\(标号 ?? "•") ")
                    前缀.font = 字体.weight(.semibold)
                    前缀.foregroundColor = .secondary
                    合并结果 += 前缀
                }
                合并结果 += 富文本(块)
            }
            return 合并结果
        }
        return Text(结果)
    }

    @ViewBuilder
    private func 块视图(_ 块: 评论文本块) -> some View {
        switch 块.类型 {
        case .分隔线:
            Divider()
                .padding(.vertical, 2)
        case .引用:
            HStack(alignment: .top, spacing: 8) {
                Capsule(style: .continuous)
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 3)
                文本视图(块)
                    .foregroundStyle(.secondary)
            }
        case .代码:
            文本视图(块)
                .padding(10)
                .background(
                    Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
        case .列表项(let 标号):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: 标号 ?? "•")
                    .font(字体.weight(.semibold))
                    .foregroundStyle(.secondary)
                文本视图(块)
            }
        case .正文, .标题:
            文本视图(块)
        }
    }

    private func 文本视图(_ 块: 评论文本块) -> some View {
        Text(富文本(块))
            .lineSpacing(评论语言是日文 ? 日文额外行距 : 0)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func 基准字体(_ 块: 评论文本块) -> Font {
        switch 块.类型 {
        case .标题(let 级别):
            switch 级别 {
            case 1: return .title3.weight(.bold)
            case 2: return .headline
            default: return .subheadline.weight(.semibold)
            }
        case .代码:
            return .system(.footnote, design: .monospaced)
        default:
            return 字体
        }
    }

    private func 富文本(_ 块: 评论文本块) -> AttributedString {
        评论标记缓存.shared.富文本(
            for: 块,
            语言代码: 语言代码,
            已解除剧透: 已解除剧透
        ) {
            var 结果 = AttributedString()
            for 片段 in 块.片段 {
                var 部分 = AttributedString(片段.文本)
                部分.font = 评论基准字体(for: 块)
                var 强调: InlinePresentationIntent = []
                if 片段.样式.粗体 { 强调.insert(.stronglyEmphasized) }
                if 片段.样式.斜体 { 强调.insert(.emphasized) }
                if !强调.isEmpty { 部分.inlinePresentationIntent = 强调 }
                if 片段.样式.下划线 { 部分.underlineStyle = .single }
                if 片段.样式.删除线 { 部分.strikethroughStyle = .single }
                if let 链接 = 片段.样式.链接 { 部分.link = 链接 }
                if 片段.样式.剧透 {
                    if 已解除剧透 {
                        部分.backgroundColor = .secondary.opacity(0.22)
                    } else {
                        部分.foregroundColor = .clear
                        部分.backgroundColor = .secondary.opacity(0.55)
                    }
                }
                结果 += 部分
            }

            评论文字语言标记.应用(
                to: &结果,
                文本原文: 块.片段.map(\.文本).joined(),
                语言代码: 语言代码,
                日文字体: 日文字体(for: 块),
                日文字体名称: 日文字体名称(for: 块),
                中文字体: 中文字体(for: 块)
            )
            return 结果
        }
    }

    private func 评论基准字体(for 块: 评论文本块) -> Font {
        let 样式: Font.TextStyle
        switch 块.类型 {
        case .标题(let 级别):
            样式 = 级别 == 1 ? .title3 : (级别 == 2 ? .headline : .subheadline)
        case .代码:
            样式 = .footnote
        default:
            样式 = .callout
        }

        let 语言 = 语言代码?
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        let 字体名称: String?
        switch 语言 {
        case "zh", "zh-hans", "zh-cn", "zh-sg":
            字体名称 = "PingFangSC-Regular"
        case "zh-hant", "zh-tw", "zh-hk", "zh-mo":
            字体名称 = "PingFangTC-Regular"
        case "ko", "ko-kr":
            字体名称 = "AppleSDGothicNeo-Regular"
        case "ja", "ja-jp":
            字体名称 = nil
        default:
            字体名称 = nil
        }
        guard let 字体名称 else { return 基准字体(块) }
        let 字体 = Font.custom(字体名称, size: 17, relativeTo: 样式)
        switch 块.类型 {
        case .标题(let 级别):
            return 字体.weight(级别 == 1 ? .bold : (级别 == 2 ? .semibold : .medium))
        case .代码:
            return 基准字体(块)
        default:
            return 字体
        }
    }

    private func 日文字体(for 块: 评论文本块) -> Font {
        let 相对样式: Font.TextStyle
        switch 块.类型 {
            case .标题(let 级别):
            相对样式 = 级别 == 1 ? .title3 : (级别 == 2 ? .headline : .subheadline)
        case .代码:
            相对样式 = .footnote
        default:
            相对样式 = .callout
        }
        return .custom(日文字体名称(for: 块), size: 17, relativeTo: 相对样式)
    }

    private func 日文字体名称(for 块: 评论文本块) -> String {
        switch 块.类型 {
        case .标题(let 级别):
            switch 级别 {
            case 1: return "HiraginoSans-W6"
            case 2: return "HiraginoSans-W5"
            default: return "HiraginoSans-W4"
            }
        default:
            return "HiraginoSans-W4"
        }
    }

    private func 中文字体(for 块: 评论文本块) -> Font {
        let 样式: Font.TextStyle
        switch 块.类型 {
        case .标题(let 级别):
            样式 = 级别 == 1 ? .title3 : (级别 == 2 ? .headline : .subheadline)
        case .代码:
            return 基准字体(块)
        default:
            样式 = .callout
        }

        let 字体 = Font.custom("PingFangSC-Regular", size: 17, relativeTo: 样式)
        switch 块.类型 {
        case .标题(let 级别):
            return 字体.weight(级别 == 1 ? .bold : (级别 == 2 ? .semibold : .medium))
        default:
            return 字体
        }
    }
}

private enum 评论文字语言标记 {
    private static let 日文词组正则 = try! NSRegularExpression(
        pattern: "[\\p{Hiragana}\\p{Katakana}\\uFF66-\\uFF9D]+"
    )
    private static let 日文文字正则 = try! NSRegularExpression(
        pattern: "[\\p{Hiragana}\\p{Katakana}\\p{Han}\\u3000-\\u303F\\uFF66-\\uFF9D]+"
    )
    private static let 句末字符: Set<Character> = Set("。！？!?；;：:\n\r.")

    static func 应用(
        to 文本: inout AttributedString,
        文本原文: String,
        语言代码: String?,
        日文字体: Font,
        日文字体名称: String,
        中文字体: Font
    ) {
        let 语言 = 语言代码?.replacingOccurrences(of: "_", with: "-").lowercased()

        switch 语言 {
        case "ja", "ja-jp":
            文本.languageIdentifier = "ja"
            标记日文文字(
                文本原文: 文本原文,
                文本: &文本,
                日文字体: 日文字体,
                日文字体名称: 日文字体名称,
                中文字体: 中文字体
            )
        case "zh", "zh-hans", "zh-cn", "zh-sg":
            文本.languageIdentifier = "zh-Hans"
            标记日文假名(文本原文: 文本原文, 文本: &文本, 字体: 日文字体)
        case "zh-hant", "zh-tw", "zh-hk", "zh-mo":
            文本.languageIdentifier = "zh-Hant"
            标记日文假名(文本原文: 文本原文, 文本: &文本, 字体: 日文字体)
        case "ko", "ko-kr":
            文本.languageIdentifier = "ko"
            标记日文假名(文本原文: 文本原文, 文本: &文本, 字体: 日文字体)
        case "en", "en-us", "en-gb":
            文本.languageIdentifier = "en"
            标记日文假名(文本原文: 文本原文, 文本: &文本, 字体: 日文字体)
        default:
            标记日文假名(文本原文: 文本原文, 文本: &文本, 字体: 日文字体)
        }
    }

    private static func 标记日文假名(
        文本原文: String,
        文本: inout AttributedString,
        字体: Font
    ) {
        guard 文本原文.unicodeScalars.contains(where: { scalar in
            switch scalar.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D:
                return true
            default:
                return false
            }
        }) else { return }

        标记(
            nil,
            正则: 日文词组正则,
            文本原文: 文本原文,
            文本: &文本,
            字体: 字体
        )
    }

    private static func 标记日文文字(
        文本原文: String,
        文本: inout AttributedString,
        日文字体: Font,
        日文字体名称: String,
        中文字体: Font
    ) {
        guard 文本原文.unicodeScalars.contains(where: { scalar in
            switch scalar.value {
            case 0x3000...0x30FF, 0x31F0...0x31FF,
                 0x3400...0x4DBF, 0x4E00...0x9FFF,
                 0xF900...0xFAFF, 0xFF66...0xFF9D:
                return true
            default:
                return false
            }
        }) else { return }

        标记(
            nil,
            正则: 日文文字正则,
            文本原文: 文本原文,
            文本: &文本,
            字体: 日文字体
        )

        标记中文句子(
            文本原文: 文本原文,
            文本: &文本,
            日文字体名称: 日文字体名称,
            字体: 中文字体
        )
    }

    private static func 标记中文句子(
        文本原文: String,
        文本: inout AttributedString,
        日文字体名称: String,
        字体: Font
    ) {
        var 句子起点 = 文本原文.startIndex
        var 游标 = 句子起点

        while 游标 < 文本原文.endIndex {
            let 下一位置 = 文本原文.index(after: 游标)
            if 句末字符.contains(文本原文[游标]) {
                标记中文句子(
                    文本原文: 文本原文,
                    文本: &文本,
                    范围: 句子起点..<下一位置,
                    日文字体名称: 日文字体名称,
                    字体: 字体
                )
                句子起点 = 下一位置
            }
            游标 = 下一位置
        }

        if 句子起点 < 文本原文.endIndex {
            标记中文句子(
                文本原文: 文本原文,
                文本: &文本,
                范围: 句子起点..<文本原文.endIndex,
                日文字体名称: 日文字体名称,
                字体: 字体
            )
        }
    }

    private static func 标记中文句子(
        文本原文: String,
        文本: inout AttributedString,
        范围: Range<String.Index>,
        日文字体名称: String,
        字体: Font
    ) {
        let 句子 = 文本原文[范围]
        guard 标题工具.日文句子需要中文字体(
            句子,
            日文字体名称: 日文字体名称
        ) else {
            return
        }

        let NS范围 = NSRange(范围, in: 文本原文)
        let matches = 日文文字正则.matches(in: 文本原文, range: NS范围)
        应用匹配(
            matches,
            in: 文本原文,
            to: &文本,
            语言: "zh-Hans",
            字体: 字体
        )
    }

    private static func 标记(
        _ 语言: String?,
        正则: NSRegularExpression,
        文本原文: String,
        文本: inout AttributedString,
        字体: Font? = nil
    ) {
        let matches = 正则.matches(
            in: 文本原文,
            range: NSRange(location: 0, length: 文本原文.utf16.count)
        )
        应用匹配(
            matches,
            in: 文本原文,
            to: &文本,
            语言: 语言,
            字体: 字体
        )
    }

    /// 按 UTF-16 偏移单遍线性推进 AttributedString 游标，避免每次匹配从头线性扫描（O(M×N) -> O(N)）。
    private static func 应用匹配(
        _ matches: [NSTextCheckingResult],
        in 文本原文: String,
        to 文本: inout AttributedString,
        语言: String?,
        字体: Font?
    ) {
        guard !matches.isEmpty else { return }
        let utf16 = 文本原文.utf16
        var strPos = 文本原文.startIndex
        var attrPos = 文本.startIndex
        var utf16Offset = 0

        @inline(__always)
        func advance(to targetUTF16: Int) -> AttributedString.Index? {
            guard targetUTF16 >= utf16Offset else { return nil }
            if targetUTF16 == utf16Offset { return attrPos }
            guard let nextUTF16 = utf16.index(
                strPos,
                offsetBy: targetUTF16 - utf16Offset,
                limitedBy: utf16.endIndex
            ),
            let nextStr = String.Index(nextUTF16, within: 文本原文) else {
                return nil
            }
            let charDelta = 文本原文.distance(from: strPos, to: nextStr)
            let nextAttr = 文本.index(attrPos, offsetByCharacters: charDelta)
            strPos = nextStr
            attrPos = nextAttr
            utf16Offset = targetUTF16
            return attrPos
        }

        for 匹配 in matches {
            let nsRange = 匹配.range
            guard nsRange.location != NSNotFound, nsRange.length > 0 else { continue }
            guard let lower = advance(to: nsRange.location),
                  let upper = advance(to: nsRange.location + nsRange.length),
                  lower < upper else {
                continue
            }
            if let 语言 {
                文本[lower..<upper].languageIdentifier = 语言
            }
            if let 字体 {
                文本[lower..<upper].font = 字体
            }
        }
    }
}
