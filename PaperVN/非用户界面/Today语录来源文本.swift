import SwiftUI

/// Today“随机语录”的来源文字（“来自‘角色名’”“来自‘作品名’”），iOS 与 Mac 共用。
/// 从 iOS 的 Today语录栏目 原样搬出来。
enum Today语录来源文本 {
    /// “来自‘角色名’”，人名按“制作人员语言”设置显示。
    static func 角色(_ character: 探索语录角色, 偏好: 制作人员语言) -> AttributedString {
        let name = 人物名称工具.显示名称(name: character.name, original: character.original, 偏好: 偏好)
        return 标题工具.生成富文本(
            文本: String(localized: "来自“\(name)”"),
            isJapanese: 偏好 == .original,
            基础大小: 16,
            日文字体名称: "HiraginoSans-W4",
            语言来源已知: false,
            空格视为日语: true
        )
    }

    /// “来自‘作品名’”，标题按标题语言设置显示。
    static func 作品(_ vn: 探索语录作品, 偏好: 标题语言, 备用: 标题语言, 允许非官方标题: Bool) -> AttributedString {
        quoteVisualNovelSourceText(标题(for: vn, preferredTitleLang: 偏好, fallbackTitleLang: 备用, allowUnofficialTitles: 允许非官方标题))
    }

    /// 作品按标题语言设置显示的标题（偏好语言＞备用语言＞默认标题）。
    static func 标题(
        for vn: 探索语录作品,
        preferredTitleLang: 标题语言,
        fallbackTitleLang: 标题语言,
        allowUnofficialTitles: Bool
    ) -> (text: String, languageCode: String?) {
        if let title = title(
            for: preferredTitleLang,
            in: vn.titles,
            allowUnofficialTitles: allowUnofficialTitles
        ) {
            return title
        }
        if let title = title(
            for: fallbackTitleLang,
            in: vn.titles,
            allowUnofficialTitles: allowUnofficialTitles
        ) {
            return title
        }
        return (vn.title, nil)
    }

    private static func title(
        for preference: 标题语言,
        in titles: [探索多语言标题]?,
        allowUnofficialTitles: Bool
    ) -> (text: String, languageCode: String?)? {
        guard let titles else { return nil }
        let candidates = titles.filter {
            allowUnofficialTitles || ($0.official ?? false)
        }

        switch preference {
        case .original:
            guard let match = candidates.first(where: { $0.main == true })
                    ?? candidates.first else {
                return nil
            }
            return (match.title, match.lang)

        case .romanized:
            let match = candidates.first(where: {
                $0.main == true
                    && !($0.latin ?? "").trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty
            }) ?? candidates.first(where: {
                !($0.latin ?? "").trimmingCharacters(
                    in: .whitespacesAndNewlines
                ).isEmpty
            })
            guard let latin = match?.latin else { return nil }
            return (latin, nil)

        case .japanese, .chinese, .traditionalChinese, .korean, .english:
            guard let languageCode = preference.langCode,
                  let match = candidates.first(where: {
                      $0.lang == languageCode
                  }) else {
                return nil
            }
            return (match.title, match.lang)
        }
    }

    private static func quoteVisualNovelSourceText(
        _ title: (text: String, languageCode: String?)
    ) -> AttributedString {
        let placeholder = "__PAPERVN_QUOTE_SOURCE__"
        let localizedSource = String(localized: "来自“\(placeholder)”")
        guard let placeholderRange = localizedSource.range(of: placeholder) else {
            return 标题工具.生成富文本(
                文本: localizedSource,
                isJapanese: title.languageCode == "ja",
                基础大小: 16,
                日文字体名称: "HiraginoSans-W4",
                语言来源已知: true
            )
        }

        var result = AttributedString(localizedSource[..<placeholderRange.lowerBound])
        result.font = .callout
        result += 标题工具.生成富文本(
            文本: title.text,
            isJapanese: title.languageCode == "ja",
            基础大小: 16,
            日文字体名称: "HiraginoSans-W4",
            语言来源已知: true,
            语言代码: title.languageCode
        )
        var suffix = AttributedString(localizedSource[placeholderRange.upperBound...])
        suffix.font = .callout
        result += suffix
        return result
    }
}
