import SwiftUI

/// 用一部作品实时演示当前的标题设置。标题取自VNDB，韩语标题是非官方标题。
struct 标题预览: View {
    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.subTitleLang) private var subTitleLang: 副标题语言 = .none
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false

    private struct 示例标题: Equatable {
        let 文本: String
        let 语言: String
    }

    private static let 原名 = 示例标题(文本: "星空鉄道とシロの旅", 语言: "ja")

    private func 标题(_ language: 标题语言) -> 示例标题? {
        switch language {
        case .original, .japanese: Self.原名
        case .romanized: 示例标题(文本: "Hoshizora Tetsudou to Shiro no Tabi", 语言: "ja-Latn")
        case .chinese: 示例标题(文本: "星空列车与白的旅行", 语言: "zh-Hans")
        case .traditionalChinese: 示例标题(文本: "星空列車與白的旅行", 语言: "zh-Hant")
        case .korean: allowUnofficialTitles ? 示例标题(文本: "별하늘 철도와 시로의 여행", 语言: "ko") : nil
        case .english: nil
        }
    }

    private var 主标题: 示例标题 {
        标题(preferredTitleLang) ?? 标题(fallbackTitleLang) ?? Self.原名
    }

    private var 副标题: 示例标题? {
        guard subTitleLang != .none,
              let subtitle = 标题(subTitleLang.对应的标题语言),
              subtitle != 主标题 else { return nil }
        return subtitle
    }

    var body: some View {
        HStack(spacing: 14) {
            演示封面(图片: "WhatsNewHoshizora", 宽度: 44)
            VStack(alignment: .leading, spacing: 4) {
                文字(主标题)
                    .font(.headline)
                if let 副标题 {
                    文字(副标题)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.smooth(duration: 0.25), value: 主标题)
            .animation(.smooth(duration: 0.25), value: 副标题)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func 文字(_ title: 示例标题) -> some View {
        Text(verbatim: title.文本)
            .typesettingLanguage(.explicit(Locale.Language(identifier: title.语言)))
            .contentTransition(.opacity)
            .id(title.文本)
    }
}
