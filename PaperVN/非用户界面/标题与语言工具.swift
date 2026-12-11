import SwiftUI
import Combine
import CoreText
import ImageIO
#if canImport(UIKit)
import UIKit
#endif

enum 标题语言: String, CaseIterable, Identifiable {
    case original = "原语言"
    case japanese = "日语"
    case chinese = "简体中文"
    case traditionalChinese = "繁体中文"
    case korean = "韩语"
    case english = "英语"
    case romanized = "罗马字"

    var id: Self { self }

    var localizedTitle: String {
        switch self {
        case .original: return String(localized: "原语言")
        case .japanese: return String(localized: "日语")
        case .chinese: return String(localized: "简体中文")
        case .traditionalChinese: return String(localized: "繁体中文")
        case .korean: return String(localized: "韩语")
        case .english: return String(localized: "英语")
        case .romanized: return String(localized: "罗马字")
        }
    }

    var langCode: String? {
        switch self {
        case .original: return nil
        case .japanese: return "ja"
        case .chinese: return "zh-Hans"
        case .traditionalChinese: return "zh-Hant"
        case .korean: return "ko"
        case .english: return "en"
        case .romanized: return nil
        }
    }
}

enum 简介翻译语言: String, CaseIterable, Identifiable {
    case japanese = "ja"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case korean = "ko"
    case english = "en"

    var id: String { rawValue }

    var localeLanguage: Locale.Language {
        Locale.Language(identifier: rawValue)
    }

    var title: String {
        switch self {
        case .simplifiedChinese: return String(localized: "简体中文")
        case .traditionalChinese: return String(localized: "繁体中文")
        case .japanese: return String(localized: "日语")
        case .korean: return String(localized: "韩语")
        case .english: return String(localized: "英语")
        }
    }

    var locale: Locale {
        Locale(identifier: rawValue)
    }

    /// 英语为原始简介语言，不需要翻译。
    nonisolated var 需要翻译: Bool {
        self != .english
    }

    /// 对应 TMDB API 的 `language` 参数。
    nonisolated var tmdbLanguageCode: String {
        switch self {
        case .simplifiedChinese: "zh-CN"
        case .traditionalChinese: "zh-TW"
        case .japanese: "ja-JP"
        case .korean: "ko-KR"
        case .english: "en-US"
        }
    }

    var supportsAutomaticMetadataTranslation: Bool {
        false
    }
}

    enum 制作人员语言: String, CaseIterable, Identifiable {
        case original = "原语言"
        case romaji = "罗马音/英语"

        var id: Self { self }

        var localizedTitle: String {
            switch self {
            case .original: return String(localized: "原语言")
            case .romaji: return String(localized: "英语")
            }
        }
    }

    enum 内容过滤模式: String, CaseIterable, Identifiable {
        case sexualOnly = "色情"
        case violenceOnly = "暴力"
        case both = "色情与暴力"

        var id: Self { self }

        var localizedTitle: String {
            switch self {
            case .sexualOnly: return String(localized: "色情")
            case .violenceOnly: return String(localized: "暴力")
            case .both: return String(localized: "色情与暴力")
            }
        }
    }

    enum 内容限制方式: String, CaseIterable, Identifiable {
        case hidden
        case blurred

        var id: Self { self }

        var localizedTitle: String {
            switch self {
            case .hidden: return String(localized: "隐藏")
            case .blurred: return String(localized: "模糊")
            }
        }
    }

    enum 强制内容安全策略 {
        static let 色情阈值 = 0.8
        /// VNDB图片色情评分高于此值视为露骨。即使在网站上开启了敏感内容，
        /// 露骨图片也始终受限制，只能逐张点按显示。
        static let 露骨阈值 = 1.3
        static let 最大色情阈值 = 露骨阈值

        /// 敏感内容只能在PaperVN网站上开启，见`敏感内容网页设置`。
        static func 可使用高级设置(
            defaults: UserDefaults = .standard
        ) -> Bool {
            敏感内容网页设置.已开启(defaults: defaults)
        }

        static var 当前色情阈值上限: Double {
            可使用高级设置() ? 最大色情阈值 : 色情阈值
        }

        static func 应用到用户设置(
            _ defaults: UserDefaults = .standard,
            保留更严格阈值: Bool = true
        ) {
            if 紧急回避设置.会话正在进行(defaults: defaults) {
                紧急回避设置.应用最严格限制(to: defaults)
                return
            }

            let allowsAdvancedSettings = 可使用高级设置(defaults: defaults)
            if !allowsAdvancedSettings,
               defaults.object(forKey: App设置键.contentFilterEnabled) as? Bool != true {
                defaults.set(true, forKey: App设置键.contentFilterEnabled)
            }

            let storedThreshold = 保留更严格阈值
                ? defaults.object(forKey: App设置键.sexualThreshold) as? Double
                : nil
            let thresholdLimit = allowsAdvancedSettings
                ? 最大色情阈值
                : 色情阈值
            let requiredThreshold = min(
                max(storedThreshold ?? 色情阈值, 0),
                thresholdLimit
            )
            if storedThreshold != requiredThreshold {
                defaults.set(requiredThreshold, forKey: App设置键.sexualThreshold)
            }

            let storedMode = defaults.string(forKey: App设置键.filterMode)
            if !内容过滤模式.allCases.contains(where: {
                $0.rawValue == storedMode
            }) {
                defaults.set(内容过滤模式.both.rawValue, forKey: App设置键.filterMode)
            }
        }
    }

    private struct 详情内容限制方式覆盖键: EnvironmentKey {
        static let defaultValue: 内容限制方式? = nil
    }

    extension EnvironmentValues {
        var 详情内容限制方式覆盖: 内容限制方式? {
            get { self[详情内容限制方式覆盖键.self] }
            set { self[详情内容限制方式覆盖键.self] = newValue }
        }
    }

    private struct 不安全内容限制效果: ViewModifier {
        let isRestricted: Bool
        let method: 内容限制方式
        let blurRadius: CGFloat

        @ViewBuilder
        func body(content: Content) -> some View {
            if isRestricted && method == .hidden {
                content
                    .hidden()
                    .accessibilityHidden(true)
            } else {
                content
                    .blur(radius: isRestricted ? blurRadius : 0)
            }
        }
    }

    enum 内容安全限制判定 {
        static func 色情图片需要限制(
            sexual: Double?,
            enabled: Bool,
            sexualThreshold: Double,
            mode: 内容过滤模式
        ) -> Bool {
            // 露骨图片不受安全限制开关和限制范围影响。
            if 是露骨图片(sexual) { return true }
            guard 色情内容需要限制(enabled: enabled, mode: mode) else {
                return false
            }
            return (sexual ?? 0) > min(
                sexualThreshold,
                强制内容安全策略.当前色情阈值上限
            )
        }

        static func 是露骨图片(_ sexual: Double?) -> Bool {
            (sexual ?? 0) > 强制内容安全策略.露骨阈值
        }

        static func 图片允许手动解除模糊(
            sexual: Double?,
            enabled: Bool,
            sexualThreshold: Double,
            mode: 内容过滤模式,
            defaults: UserDefaults = .standard
        ) -> Bool {
            允许手动解除模糊(
                色情限制: 色情图片需要限制(
                    sexual: sexual,
                    enabled: enabled,
                    sexualThreshold: sexualThreshold,
                    mode: mode
                ),
                defaults: defaults
            )
        }

        static func 允许手动解除模糊(
            色情限制: Bool,
            defaults: UserDefaults = .standard
        ) -> Bool {
            !色情限制 || 强制内容安全策略.可使用高级设置(defaults: defaults)
        }

        static func 色情标签需要限制(
            _ isAdultContent: Bool,
            enabled: Bool,
            mode: 内容过滤模式
        ) -> Bool {
            isAdultContent && 色情内容需要限制(enabled: enabled, mode: mode)
        }

        static func 色情特征需要限制(
            _ isSexual: Bool?,
            enabled: Bool,
            mode: 内容过滤模式
        ) -> Bool {
            isSexual == true && 色情内容需要限制(
                enabled: enabled,
                mode: mode
            )
        }

        static func 图片需要限制(
            sexual: Double?,
            violence: Double?,
            enabled: Bool,
            sexualThreshold: Double,
            violenceThreshold: Double,
            mode: 内容过滤模式
        ) -> Bool {
            if 色情图片需要限制(
                sexual: sexual,
                enabled: enabled,
                sexualThreshold: sexualThreshold,
                mode: mode
            ) {
                return true
            }
            guard enabled, mode != .sexualOnly else { return false }
            return (violence ?? 0) > violenceThreshold
        }

        /// 详情页截屏完全遵循“安全限制”开关；用户关闭后，不再单独保留截屏的模糊效果。
        static func 视觉小说截屏需要限制(
            sexual: Double?,
            violence: Double?,
            enabled: Bool,
            sexualThreshold: Double,
            violenceThreshold: Double,
            mode: 内容过滤模式
        ) -> Bool {
            guard enabled else { return false }
            return 图片需要限制(
                sexual: sexual,
                violence: violence,
                enabled: true,
                sexualThreshold: sexualThreshold,
                violenceThreshold: violenceThreshold,
                mode: mode
            )
        }

        static func 视觉小说需要限制(
            _ item: 视觉小说搜索结果,
            enabled: Bool,
            sexualThreshold: Double,
            violenceThreshold: Double,
            mode: 内容过滤模式
        ) -> Bool {
            if 图片需要限制(
                sexual: item.image?.sexual,
                violence: item.image?.violence,
                enabled: enabled,
                sexualThreshold: sexualThreshold,
                violenceThreshold: violenceThreshold,
                mode: mode
            ) {
                return true
            }

            return 色情内容需要限制(enabled: enabled, mode: mode)
                && item.tags?.contains(where: \.isAdultContent) == true
        }

        private static func 色情内容需要限制(
            enabled: Bool,
            mode: 内容过滤模式
        ) -> Bool {
            enabled && mode != .violenceOnly
        }
    }

    extension View {
        func 应用不安全内容限制(
            _ isRestricted: Bool,
            method: 内容限制方式,
            blurRadius: CGFloat
        ) -> some View {
            modifier(
                不安全内容限制效果(
                    isRestricted: isRestricted,
                    method: method,
                    blurRadius: blurRadius
                )
            )
        }
    }

    enum 副标题语言: String, CaseIterable, Identifiable {
        case none = "无"
        case original = "原语言"
        case japanese = "日语"
        case chinese = "简体中文"
        case traditionalChinese = "繁体中文"
        case korean = "韩语"
        case english = "英语"
        case romanized = "罗马字"

        var id: Self { self }

        var localizedTitle: String {
            switch self {
            case .none: return String(localized: "无")
            case .original: return String(localized: "原语言")
            case .japanese: return String(localized: "日语")
            case .chinese: return String(localized: "简体中文")
            case .traditionalChinese: return String(localized: "繁体中文")
            case .korean: return String(localized: "韩语")
            case .english: return String(localized: "英语")
            case .romanized: return String(localized: "罗马字")
            }
        }

        var langCode: String? {
            switch self {
            case .none, .original: return nil
            case .chinese: return "zh-Hans"
            case .traditionalChinese: return "zh-Hant"
            case .korean: return "ko"
            case .english: return "en"
            case .japanese: return "ja"
            case .romanized: return nil
            }
        }

        var 对应的标题语言: 标题语言 {
            switch self {
            case .none, .original: return .original
            case .chinese: return .chinese
            case .traditionalChinese: return .traditionalChinese
            case .korean: return .korean
            case .english: return .english
            case .japanese: return .japanese
            case .romanized: return .romanized
            }
        }
    }

    struct 人物名称工具 {
        static func 显示名称(name: String, original: String?, 偏好: 制作人员语言) -> String {
            if 偏好 == .original,
               let original,
               !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return original
            }
            return name
        }

        static func 备用名称(name: String, original: String?, 偏好: 制作人员语言) -> String? {
            guard let original, !original.isEmpty, original != name else { return nil }
            return 偏好 == .original ? name : original
        }

        static func 生成富文本(
            name: String,
            original: String?,
            偏好: 制作人员语言,
            基础大小: CGFloat,
            系统字体粗细: Font.Weight? = nil
        ) -> AttributedString {
            标题工具.生成富文本(
                文本: 显示名称(name: name, original: original, 偏好: 偏好),
                isJapanese: 偏好 == .original,
                基础大小: 基础大小,
                日文字体名称: "HiraginoSans-W4",
                系统字体粗细: 系统字体粗细,
                语言来源已知: false,
                空格视为日语: true
            )
        }

    }

    struct VNDB显示工具 {
        static func 平台名称(
            _ code: String,
            fallbackName: String? = nil
        ) -> String {
            switch code.lowercased() {
            case "win": return String(localized: "Windows")
            case "mac": return String(localized: "macOS")
            case "lin": return String(localized: "Linux")
            case "ios": return String(localized: "iOS")
            case "and": return String(localized: "Android")
            case "web": return String(localized: "网页")
            case "dos": return String(localized: "DOS")
            case "switch": return String(localized: "Nintendo Switch")
            case "ps5": return String(localized: "PlayStation 5")
            case "ps4": return String(localized: "PlayStation 4")
            case "ps3": return String(localized: "PlayStation 3")
            case "ps2": return String(localized: "PlayStation 2")
            case "ps1": return String(localized: "PlayStation")
            case "psv": return String(localized: "PlayStation Vita")
            case "psp": return String(localized: "PSP")
            case "xboxx": return String(localized: "Xbox Series")
            case "xone": return String(localized: "Xbox One")
            case "x360": return String(localized: "Xbox 360")
            case "n3ds": return String(localized: "Nintendo 3DS")
            case "nds": return String(localized: "Nintendo DS")
            case "wiiu": return String(localized: "Wii U")
            case "wii": return String(localized: "Wii")
            case "dc": return String(localized: "Dreamcast")
            case "sat": return String(localized: "Sega Saturn")
            case "sfc": return String(localized: "Super Nintendo")
            case "nes": return String(localized: "Nintendo Entertainment System")
            case "gba": return String(localized: "Game Boy Advance")
            case "gbc": return String(localized: "Game Boy Color")
            case "pce": return String(localized: "PC Engine")
            case "pcfx": return String(localized: "PC-FX")
            case "p98": return String(localized: "PC-98")
            case "p88": return String(localized: "PC-88")
            case "fmt": return String(localized: "FM Towns")
            case "msx": return String(localized: "MSX")
            case "x68": return String(localized: "Sharp X68000")
            case "ws": return String(localized: "WonderSwan")
            case "ngp": return String(localized: "Neo Geo Pocket")
            case "dvd": return String(localized: "DVD Player")
            case "bdp": return String(localized: "Blu-ray Player")
            default:
                if let fallbackName, !fallbackName.isEmpty {
                    return fallbackName
                }
                return code.uppercased()
            }
        }

        static func 平台图标(_ code: String) -> String {
            switch code.lowercased() {
            case "win", "mac", "lin", "dos", "p98", "p88", "fmt", "msx", "x68":
                return "desktopcomputer"
            case "ios":
                return "iphone.gen3"
            case "and":
                return "rectangle.portrait"
            case "web":
                return "globe"
            case "switch", "psv", "psp", "n3ds", "nds", "gba", "gbc", "ws", "ngp":
                return "handheld"
            case "ps5", "ps4", "ps3", "ps2", "ps1":
                return "playstation.logo"
            case "xboxx", "xone", "x360":
                return "xbox.logo"
            case "wiiu", "wii", "dc", "sat", "sfc", "nes", "pce", "pcfx":
                return "gamecontroller"
            case "dvd", "bdp":
                return "opticaldisc"
            default:
                return "display"
            }
        }

        static func 语言名称(
            _ code: String,
            fallbackName: String? = nil
        ) -> String {
            switch code.lowercased() {
            case "ar": return String(localized: "阿拉伯语")
            case "bg": return String(localized: "保加利亚语")
            case "ca": return String(localized: "加泰罗尼亚语")
            case "ck", "chr": return String(localized: "切罗基语")
            case "cs": return String(localized: "捷克语")
            case "da": return String(localized: "丹麦语")
            case "de": return String(localized: "德语")
            case "el": return String(localized: "希腊语")
            case "en": return String(localized: "英语")
            case "eo": return String(localized: "世界语")
            case "es": return String(localized: "西班牙语")
            case "eu": return String(localized: "巴斯克语")
            case "fa": return String(localized: "波斯语")
            case "fi": return String(localized: "芬兰语")
            case "fr": return String(localized: "法语")
            case "ga": return String(localized: "爱尔兰语")
            case "he": return String(localized: "希伯来语")
            case "hi": return String(localized: "印地语")
            case "hr": return String(localized: "克罗地亚语")
            case "hu": return String(localized: "匈牙利语")
            case "id": return String(localized: "印度尼西亚语")
            case "it": return String(localized: "意大利语")
            case "ja": return String(localized: "日语")
            case "ko": return String(localized: "韩语")
            case "lt": return String(localized: "立陶宛语")
            case "lv": return String(localized: "拉脱维亚语")
            case "ms": return String(localized: "马来语")
            case "nl": return String(localized: "荷兰语")
            case "no": return String(localized: "挪威语")
            case "pl": return String(localized: "波兰语")
            case "pt-br": return String(localized: "巴西葡萄牙语")
            case "pt-pt", "pt": return String(localized: "葡萄牙语")
            case "ro": return String(localized: "罗马尼亚语")
            case "ru": return String(localized: "俄语")
            case "sk": return String(localized: "斯洛伐克语")
            case "sl": return String(localized: "斯洛文尼亚语")
            case "sr": return String(localized: "塞尔维亚语")
            case "sv": return String(localized: "瑞典语")
            case "ta": return String(localized: "泰米尔语")
            case "th": return String(localized: "泰语")
            case "tr": return String(localized: "土耳其语")
            case "uk": return String(localized: "乌克兰语")
            case "ur": return String(localized: "乌尔都语")
            case "vi": return String(localized: "越南语")
            case "zh", "zh-hans": return String(localized: "简体中文")
            case "zh-hant": return String(localized: "繁体中文")
            default:
                return Locale.current.localizedString(forLanguageCode: code)
                ?? Locale.current.localizedString(forIdentifier: code)
                ?? fallbackName
                ?? code
            }
        }

        static func 声优语言名称(_ value: String) -> String {
            let normalized = value
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "_", with: "-")

            let languageCodes: [String: String] = [
                "arabic": "ar", "bulgarian": "bg", "catalan": "ca",
                "czech": "cs", "danish": "da", "german": "de",
                "greek": "el", "english": "en", "esperanto": "eo",
                "spanish": "es", "basque": "eu", "persian": "fa",
                "farsi": "fa", "finnish": "fi", "french": "fr",
                "irish": "ga", "hebrew": "he", "hindi": "hi",
                "croatian": "hr", "hungarian": "hu", "indonesian": "id",
                "italian": "it", "japanese": "ja", "korean": "ko",
                "lithuanian": "lt", "latvian": "lv", "malay": "ms",
                "dutch": "nl", "norwegian": "no", "polish": "pl",
                "portuguese": "pt", "romanian": "ro", "russian": "ru",
                "slovak": "sk", "slovenian": "sl", "serbian": "sr",
                "swedish": "sv", "tamil": "ta", "thai": "th",
                "turkish": "tr", "ukrainian": "uk", "urdu": "ur",
                "vietnamese": "vi"
            ]

            switch normalized {
            case "chinese", "mandarin", "mandarin chinese", "zh", "zh-cn",
                "zh-hans":
                return String(localized: "普通话")
            case "traditional chinese", "cantonese", "zh-tw", "zh-hant":
                return String(localized: "繁体中文")
            default:
                if let code = languageCodes[normalized] {
                    return 语言名称(code)
                }
                return value
            }
        }

    }

    struct 视觉小说标签类别样式 {
        let title: String
        let systemImage: String
        let color: Color

        init(category: String?) {
            switch category {
            case "ero":
                title = String(localized: "色情")
                systemImage = "exclamationmark.triangle.fill"
                color = .pink
            case "tech":
                title = String(localized: "技术")
                systemImage = "gearshape.fill"
                color = .secondary
            default:
                title = String(localized: "内容")
                systemImage = "book.pages.fill"
                color = .accentColor
            }
        }

        init(_ category: 探索标签类别) {
            self.init(category: category.rawValue)
        }
    }

    enum VNDB标签人工翻译 {
        private static let 日语人工译文表 = 读取人工译文表(target: .japanese)
        private static let 简体中文人工译文表 = 读取人工译文表(target: .simplifiedChinese)
        private static let 繁体中文人工译文表 = 读取人工译文表(target: .traditionalChinese)
        private static let 韩语人工译文表 = 读取人工译文表(target: .korean)

        static func 界面译文(for tag: 视觉小说标签) -> String? {
            guard let language = VNDB人工译文界面语言.current else {
                return nil
            }

            switch language {
            case .english:
                return tag.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : tag.name
            case .japanese:
                return 译文(for: tag, target: .japanese)
            case .simplifiedChinese:
                return 译文(for: tag, target: .simplifiedChinese)
            case .traditionalChinese:
                return 译文(for: tag, target: .traditionalChinese)
            case .korean:
                return 译文(for: tag, target: .korean)
            }
        }

        static func 译文(
            for tag: 视觉小说标签,
            target: 简介翻译语言
        ) -> String? {
            //避开 String Catalog 对保留键 "Type" 的自动重命名，以及源文本含百分号时的格式警告；须与 Tools/获取VNDB标签.py 一致
            let key = tag.name == "Type" || tag.name.contains("%")
                ? tag.name.replacingOccurrences(of: "%", with: " percent") + "_tag"
                : tag.name

            if let value = 人工译文表(target: target)[key]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }

            let localized = String(
                localized: String.LocalizationValue(key),
                table: "VNDBTags",
                bundle: .main,
                locale: target.locale
            )
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !localized.isEmpty, localized != key, localized != tag.name else {
                return nil
            }

            return localized
        }

        private static func 人工译文表(
            target: 简介翻译语言
        ) -> [String: String] {
            switch target {
            case .japanese:
                return 日语人工译文表
            case .simplifiedChinese:
                return 简体中文人工译文表
            case .traditionalChinese:
                return 繁体中文人工译文表
            case .korean:
                return 韩语人工译文表
            case .english:
                return [:]
            }
        }

        private static func 读取人工译文表(
            target: 简介翻译语言
        ) -> [String: String] {
            guard
                let localizationPath = Bundle.main.path(
                    forResource: target.rawValue,
                    ofType: "lproj"
                ),
                let localizedBundle = Bundle(path: localizationPath),
                let tableURL = localizedBundle.url(
                    forResource: "VNDBTags",
                    withExtension: "strings"
                ),
                let data = try? Data(contentsOf: tableURL),
                let propertyList = try? PropertyListSerialization.propertyList(
                    from: data,
                    options: [],
                    format: nil
                ),
                let table = propertyList as? [String: String]
            else {
                return [:]
            }

            return table
        }
    }

    enum VNDB特征人工翻译 {
        private static let 日语人工译文表 = 读取人工译文表(target: .japanese)
        private static let 简体中文人工译文表 = 读取人工译文表(target: .simplifiedChinese)
        private static let 繁体中文人工译文表 = 读取人工译文表(target: .traditionalChinese)
        private static let 韩语人工译文表 = 读取人工译文表(target: .korean)

        static func 界面译文(_ source: String) -> String? {
            guard let language = VNDB人工译文界面语言.current else {
                return nil
            }

            switch language {
            case .english:
                return source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : source
            case .japanese:
                return 译文(source, target: .japanese)
            case .simplifiedChinese:
                return 译文(source, target: .simplifiedChinese)
            case .traditionalChinese:
                return 译文(source, target: .traditionalChinese)
            case .korean:
                return 译文(source, target: .korean)
            }
        }

        static func 译文(
            _ source: String,
            target: 简介翻译语言
        ) -> String? {
            let key = "trait.\(source)"

            if let value = 人工译文表(target: target)[key]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }

            let localized = String(
                localized: String.LocalizationValue(key),
                table: "VNDBTraits",
                bundle: .main,
                locale: target.locale
            )
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !localized.isEmpty, localized != key, localized != source else {
                return nil
            }
            return localized
        }

        private static func 人工译文表(
            target: 简介翻译语言
        ) -> [String: String] {
            switch target {
            case .japanese:
                return 日语人工译文表
            case .simplifiedChinese:
                return 简体中文人工译文表
            case .traditionalChinese:
                return 繁体中文人工译文表
            case .korean:
                return 韩语人工译文表
            case .english:
                return [:]
            }
        }

        private static func 读取人工译文表(
            target: 简介翻译语言
        ) -> [String: String] {
            guard
                let localizationPath = Bundle.main.path(
                    forResource: target.rawValue,
                    ofType: "lproj"
                ),
                let localizedBundle = Bundle(path: localizationPath),
                let tableURL = localizedBundle.url(
                    forResource: "VNDBTraits",
                    withExtension: "strings"
                ),
                let data = try? Data(contentsOf: tableURL),
                let propertyList = try? PropertyListSerialization.propertyList(
                    from: data,
                    options: [],
                    format: nil
                ),
                let table = propertyList as? [String: String]
            else {
                return [:]
            }

            return table
        }
    }

    private enum VNDB人工译文界面语言 {
        case english
        case japanese
        case simplifiedChinese
        case traditionalChinese
        case korean

        static var current: Self? {
            guard let identifier = Bundle.main.preferredLocalizations.first?
                .replacingOccurrences(of: "_", with: "-")
                .lowercased()
            else {
                return nil
            }

            if identifier == "en" || identifier.hasPrefix("en-") {
                return .english
            }
            if identifier == "ja" || identifier.hasPrefix("ja-") {
                return .japanese
            }
            if identifier == "zh-hans" || identifier.hasPrefix("zh-hans-") {
                return .simplifiedChinese
            }
            if identifier == "zh-hant" || identifier.hasPrefix("zh-hant-") {
                return .traditionalChinese
            }
            if identifier == "ko" || identifier.hasPrefix("ko-") {
                return .korean
            }
            return nil
        }
    }

struct 标题工具 {
    struct 标题结果 {
        let text: String
        let isJapanese: Bool
        let languageCode: String?

        init(
            text: String,
            isJapanese: Bool,
            languageCode: String? = nil
        ) {
            // 各平台写错的标题（“Love Live!”）在显示时统一改成官方写法
            self.text = 作品多语言标题.校正(text)
            self.isJapanese = isJapanese
            self.languageCode = languageCode
        }
    }

    static func 获取主标题(
        titles: [用户多语言标题]?,
        defaultTitle: String,
        偏好: 标题语言,
        回退: 标题语言,
        允许非官方: Bool = false
    ) -> 标题结果 {
        if let title = 查找标题(
            titles: titles,
            lang: 偏好,
            允许非官方: 允许非官方
        ) {
            return title
        }
        if let title = 查找标题(
            titles: titles,
            lang: 回退,
            允许非官方: 允许非官方
        ) {
            return title
        }
        return 标题结果(
            text: defaultTitle,
            isJapanese: requiresJapaneseFont(defaultTitle),
            languageCode: requiresJapaneseFont(defaultTitle) ? "ja" : nil
        )
    }

    static func 获取副标题(
        titles: [用户多语言标题]?,
        defaultTitle: String,
        偏好: 标题语言,
        回退: 标题语言,
        副标题设置: 副标题语言,
        允许非官方: Bool = false
    ) -> 标题结果? {
        guard let titles else { return nil }

        let result: 标题结果?
        switch 副标题设置 {
        case .none: return nil
        case .original:
            result = 查找标题(
                titles: titles,
                lang: .original,
                允许非官方: 允许非官方
            )
        case .chinese:
            result = 查找标题(
                titles: titles,
                lang: .chinese,
                允许非官方: 允许非官方
            )
        case .traditionalChinese:
            result = 查找标题(
                titles: titles,
                lang: .traditionalChinese,
                允许非官方: 允许非官方
            )
        case .korean:
            result = 查找标题(
                titles: titles,
                lang: .korean,
                允许非官方: 允许非官方
            )
        case .english:
            result = 查找标题(
                titles: titles,
                lang: .english,
                允许非官方: 允许非官方
            )
        case .japanese:
            result = 查找标题(
                titles: titles,
                lang: .japanese,
                允许非官方: 允许非官方
            )
        case .romanized:
            result = 查找标题(
                titles: titles,
                lang: .romanized,
                允许非官方: 允许非官方
            )
        }

        guard let result else { return nil }
        let main = 获取主标题(
            titles: titles,
            defaultTitle: defaultTitle,
            偏好: 偏好,
            回退: 回退,
            允许非官方: 允许非官方
        )
        return main.text == result.text ? nil : result
    }

    private static func 查找标题(
        titles: [用户多语言标题]?,
        lang: 标题语言,
        允许非官方: Bool
    ) -> 标题结果? {
        guard let titles else { return nil }

        if lang == .original {
            if let main = titles.first(where: {
                $0.main && (允许非官方 || $0.official)
            }) {
                return 标题结果(
                    text: main.title,
                    isJapanese: main.lang == "ja",
                    languageCode: main.lang
                )
            }
            if let first = titles.first(where: {
                允许非官方 || $0.official
            }) {
                return 标题结果(
                    text: first.title,
                    isJapanese: first.lang == "ja",
                    languageCode: first.lang
                )
            }
            return nil
        }

        if lang == .romanized {
            let candidates = titles.filter {
                允许非官方 || $0.official
            }
            let match = candidates.first(where: {
                $0.main && !($0.latin ?? "").isEmpty
            }) ?? candidates.first(where: {
                !($0.latin ?? "").isEmpty
            })
            guard let romanized = match?.latin,
                  !romanized.trimmingCharacters(
                    in: .whitespacesAndNewlines
                  ).isEmpty else {
                return nil
            }
            return 标题结果(
                text: romanized,
                isJapanese: false,
                languageCode: nil
            )
        }

        guard let match = titles.first(where: {
            $0.lang == lang.langCode && (允许非官方 || $0.official)
        }) else {
            return nil
        }
        return 标题结果(
            text: match.title,
            isJapanese: match.lang == "ja",
            languageCode: match.lang
        )
    }

    static func 生成富文本(
        文本: String,
        isJapanese: Bool,
        基础大小: CGFloat,
        是粗体: Bool = false,
        日文字体名称: String = "HiraginoSans-W5",
        系统字体粗细: Font.Weight? = nil,
        语言来源已知: Bool = true,
        空格视为日语: Bool = false,
        语言代码: String? = nil
    ) -> AttributedString {
        生成富文本(
            文本: 文本,
            isJapanese: isJapanese,
            基础大小: 基础大小,
            是粗体: 是粗体,
            日文字体名称: 日文字体名称,
            系统字体粗细: 系统字体粗细,
            语言来源已知: 语言来源已知,
            空格视为日语: 空格视为日语,
            语言代码: 语言代码,
            精确字号: false
        )
    }

    static func 生成富文本(
        文本: String,
        isJapanese: Bool,
        基础大小: CGFloat,
        是粗体: Bool = false,
        日文字体名称: String = "HiraginoSans-W5",
        系统字体粗细: Font.Weight? = nil,
        语言来源已知: Bool = true,
        空格视为日语: Bool = false,
        语言代码: String? = nil,
        精确字号: Bool,
        辅助功能粗体: Bool = false
    ) -> AttributedString {
        let cacheKey = 富文本缓存键(
            文本: 文本,
            isJapanese: isJapanese,
            基础大小Tenths: Int((基础大小 * 10).rounded()),
            是粗体: 是粗体,
            日文字体名称: 日文字体名称,
            系统字体粗细标识: weightTag(系统字体粗细),
            语言来源已知: 语言来源已知,
            空格视为日语: 空格视为日语,
            语言代码: 语言代码,
            精确字号: 精确字号,
            辅助功能粗体: 辅助功能粗体,
            界面是日语: isJapaneseInterfaceLanguage
        )
        if let cached = 字体与富文本缓存.shared.richText(for: cacheKey) {
            return cached
        }

        var attributed = AttributedString(文本)
        let textStyle = textStyle(for: 基础大小)
        let makeFont: (Font.Weight) -> Font = { weight in
            精确字号
                ? .system(size: 基础大小, weight: weight)
                : .system(textStyle, weight: weight)
        }
        let normalizedLanguageCode = normalizedLanguageCode(语言代码)
        let sharedHanName = 语言代码 == nil
            && 空格视为日语
            && isSharedHanName(文本)
        let hanNameHasInternalWhitespace = 语言代码 == nil
            && 空格视为日语
            && isHanOnlyNameTextWithInternalWhitespace(文本)
        let hanNameIsChinese = sharedHanName
            && (
                !containsInternalWhitespace(文本)
                || spacedHanNameShouldUseChineseTypography(文本)
            )
        let spacedHanNameSuggestsJapanese = hanNameHasInternalWhitespace
            && !hanNameIsChinese
        let effectiveIsJapanese = (isJapanese && !hanNameIsChinese)
            || spacedHanNameSuggestsJapanese
        let usesJapaneseTypography = normalizedLanguageCode.map {
            $0 == "ja" || $0.hasPrefix("ja-")
        } ?? effectiveIsJapanese
        // 中文（来源标明的，或没有标明语言、按名字判断为中文的）标题整段用 medium：
        // 苹方 Semibold 比同一层级冬青黑体 W5 的日文重得多。调用方明确指定粗细时以调用方为准
        let isChineseText = !usesJapaneseTypography && (
            normalizedLanguageCode.map { $0 == "zh" || $0.hasPrefix("zh-") }
                ?? (containsHan(文本) && !requiresJapaneseFont(文本))
        )
        let defaultWeight = 系统字体粗细
            ?? (是粗体 ? (isChineseText ? .medium : .semibold) : .regular)
        let defaultFont = makeFont(defaultWeight)

        attributed.font = defaultFont

        if usesJapaneseTypography,
           (
               语言来源已知
               || requiresJapaneseFont(文本)
               || spacedHanNameSuggestsJapanese
           ) {
            let resolvedJapaneseFontName = 辅助功能粗体
                ? japaneseFontName(
                    for: 日文字体名称,
                    boldText: true
                )
                : 日文字体名称
            let japaneseFont = 精确字号
                ? Font.custom(resolvedJapaneseFontName, fixedSize: 基础大小)
                : makeFont(japaneseWeight(for: 日文字体名称))
            applyTypography(
                languageIdentifier: "ja",
                font: japaneseFont,
                using: 日文混排正则,
                in: 文本,
                attributed: &attributed
            )
            字体与富文本缓存.shared.storeRichText(attributed, for: cacheKey)
            return attributed
        }

        guard let chineseLanguageIdentifier = chineseLanguageIdentifier(
                  languageCode: normalizedLanguageCode,
                  isJapanese: effectiveIsJapanese,
                  text: 文本
              ) else {
            字体与富文本缓存.shared.storeRichText(attributed, for: cacheKey)
            return attributed
        }

        let chineseFont = 精确字号
            ? chineseFontName(
                languageCode: normalizedLanguageCode,
                isJapanese: effectiveIsJapanese,
                text: 文本,
                weight: 辅助功能粗体
                    ? boldTextWeight(for: defaultWeight)
                    : defaultWeight
            ).map { Font.custom($0, fixedSize: 基础大小) }
            : nil

        applyTypography(
            languageIdentifier: chineseLanguageIdentifier,
            font: chineseFont,
            using: 汉字正则,
            in: 文本,
            attributed: &attributed
        )
        字体与富文本缓存.shared.storeRichText(attributed, for: cacheKey)
        return attributed
    }

    static func 生成格式化标题富文本(
        格式: String,
        标题: 标题结果,
        基础大小: CGFloat,
        是粗体: Bool = false
    ) -> AttributedString {
        let surroundingFont = Font.system(
            textStyle(for: 基础大小),
            weight: 是粗体 ? .semibold : .regular
        )

        guard let placeholderRange = 格式.range(of: "%@") else {
            var fallback = AttributedString(格式)
            fallback.font = surroundingFont
            return fallback
        }

        var result = AttributedString(格式[..<placeholderRange.lowerBound])
        result.font = surroundingFont
        result += 生成富文本(
            文本: 标题.text,
            isJapanese: 标题.isJapanese,
            基础大小: 基础大小,
            是粗体: 是粗体,
            语言代码: 标题.languageCode
        )

        var suffix = AttributedString(格式[placeholderRange.upperBound...])
        suffix.font = surroundingFont
        result += suffix
        return result
    }

    private static var isJapaneseInterfaceLanguage: Bool {
        let identifiers = [
            Bundle.main.preferredLocalizations.first,
            Locale.preferredLanguages.first,
            Locale.current.language.languageCode?.identifier
        ]
        return identifiers.compactMap { $0 }.contains { identifier in
            let normalized = identifier
                .replacingOccurrences(of: "_", with: "-")
                .lowercased()
            return normalized == "ja" || normalized.hasPrefix("ja-")
        }
    }

    private static func normalizedLanguageCode(_ code: String?) -> String? {
        guard let code else { return nil }
        return code
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }

    private static func chineseLanguageIdentifier(
        languageCode: String?,
        isJapanese: Bool,
        text: String
    ) -> String? {
        if let languageCode {
            guard languageCode == "zh" || languageCode.hasPrefix("zh-") else {
                return nil
            }
            return languageCode.contains("hant") ? "zh-Hant" : "zh-Hans"
        }

        guard isJapaneseInterfaceLanguage,
              !isJapanese,
              containsHan(text),
              !requiresJapaneseFont(text) else {
            return nil
        }
        return "zh-Hans"
    }

    private static func chineseFontName(
        languageCode: String?,
        isJapanese: Bool,
        text: String,
        weight: Font.Weight
    ) -> String? {
        let family: String
        if let languageCode {
            guard languageCode == "zh" || languageCode.hasPrefix("zh-") else {
                return nil
            }
            family = languageCode.contains("hant")
                ? "PingFangTC"
                : "PingFangSC"
        } else {
            guard !isJapanese,
                  containsHan(text),
                  !requiresJapaneseFont(text) else {
                return nil
            }
            family = "PingFangSC"
        }

        let weightName = pingFangWeightName(
            weight,
            isSimplifiedChinese: family == "PingFangSC"
        )
        return "\(family)-\(weightName)"
    }

    private static func pingFangWeightName(
        _ weight: Font.Weight,
        isSimplifiedChinese: Bool
    ) -> String {
        if isSimplifiedChinese {
            switch weight {
            case .ultraLight: return "Ultralight"
            case .thin: return "Thin"
            case .light: return "Light"
            case .medium: return "Medium"
            case .semibold, .bold, .heavy, .black: return "Semibold"
            default: return "Regular"
            }
        }

        switch weight {
        case .ultraLight: return "Ultralight"
        case .thin: return "Thin"
        case .light: return "Light"
        case .medium: return "Regular"
        case .semibold, .bold: return "Medium"
        case .heavy, .black: return "Semibold"
        default: return "Regular"
        }
    }

    private static func boldTextWeight(for weight: Font.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight, .thin, .light, .regular: .semibold
        case .medium: .bold
        case .semibold, .bold: .heavy
        case .heavy, .black: .black
        default: .semibold
        }
    }

    private static func textStyle(for baseSize: CGFloat) -> Font.TextStyle {
        switch baseSize {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<13.5: .footnote
        case ..<15.5: .subheadline
        case ..<16.5: .callout
        case ..<18.5: .body
        case ..<21: .title3
        case ..<25.5: .title2
        case ..<31: .title
        default: .largeTitle
        }
    }

    private static func japaneseWeight(
        for fontName: String
    ) -> Font.Weight {
        switch fontName.split(separator: "-").last {
        case "W1", "W2": .light
        case "W3", "W4": .regular
        case "W5": .medium
        case "W6": .semibold
        case "W7": .bold
        case "W8": .heavy
        case "W9": .black
        default: .regular
        }
    }

    private static func japaneseFontName(
        for fontName: String,
        boldText: Bool
    ) -> String {
        guard boldText else { return fontName }

        var components = fontName.split(separator: "-")
        guard let weightComponent = components.popLast(),
              weightComponent.first == "W",
              let weight = Int(weightComponent.dropFirst()) else {
            return fontName
        }

        components.append(Substring("W\(min(weight + 1, 9))"))
        return components.joined(separator: "-")
    }

    private static func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            isHanScalar(scalar)
        }
    }

    private static func isSharedHanName(_ text: String) -> Bool {
        guard isHanOnlyNameText(text),
              !requiresJapaneseFont(text) else {
            return false
        }

        return true
    }

    private static func isHanOnlyNameText(_ text: String) -> Bool {
        let scalars = text.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0)
        }
        return !scalars.isEmpty
            && scalars.contains(where: isHanScalar)
            && scalars.allSatisfy(isHanScalar)
    }

    private static func isHanOnlyNameTextWithInternalWhitespace(
        _ text: String
    ) -> Bool {
        containsInternalWhitespace(text) && isHanOnlyNameText(text)
    }

    private static func spacedHanNameShouldUseChineseTypography(
        _ text: String
    ) -> Bool {
        guard containsInternalWhitespace(text) else {
            return false
        }

        let components = text.split(whereSeparator: \.isWhitespace)
        guard components.count == 2,
              components.allSatisfy({ component in
                  !component.isEmpty
                      && component.unicodeScalars.allSatisfy(isHanScalar)
              }) else {
            return false
        }

        let lengths = components.map { $0.unicodeScalars.count }
        return lengths == [1, 2] || lengths == [2, 2]
    }

    private static func isHanScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3400...0x4DBF,
             0x4E00...0x9FFF,
             0xF900...0xFAFF,
             0x20000...0x2FA1F:
            true
        default:
            false
        }
    }

    private final class 字体与富文本缓存: @unchecked Sendable {
        static let shared = 字体与富文本缓存()
        private let lock = NSLock()
        private var ctFonts: [String: CTFont] = [:]
        private var richTexts: [富文本缓存键: AttributedString] = [:]
        private var richTextOrder: [富文本缓存键] = []
        private var richTextHead = 0
        private let richTextLimit = 600

        func ctFont(named name: String) -> CTFont {
            lock.lock()
            if let existing = ctFonts[name] {
                lock.unlock()
                return existing
            }
            lock.unlock()

            let created = CTFontCreateWithName(name as CFString, 17, nil)
            lock.lock()
            ctFonts[name] = created
            lock.unlock()
            return created
        }

        func richText(for key: 富文本缓存键) -> AttributedString? {
            lock.lock()
            defer { lock.unlock() }
            return richTexts[key]
        }

        func storeRichText(_ value: AttributedString, for key: 富文本缓存键) {
            lock.lock()
            defer { lock.unlock() }
            if richTexts[key] == nil {
                richTextOrder.append(key)
            }
            richTexts[key] = value
            while richTexts.count > richTextLimit, richTextHead < richTextOrder.count {
                let oldest = richTextOrder[richTextHead]
                richTextHead += 1
                richTexts.removeValue(forKey: oldest)
            }
            if richTextHead > 128 && richTextHead * 2 >= richTextOrder.count {
                richTextOrder.removeFirst(richTextHead)
                richTextHead = 0
            }
        }
    }

    private struct 富文本缓存键: Hashable {
        let 文本: String
        let isJapanese: Bool
        let 基础大小Tenths: Int
        let 是粗体: Bool
        let 日文字体名称: String
        let 系统字体粗细标识: Int8
        let 语言来源已知: Bool
        let 空格视为日语: Bool
        let 语言代码: String?
        let 精确字号: Bool
        let 辅助功能粗体: Bool
        let 界面是日语: Bool
    }

    private static func weightTag(_ weight: Font.Weight?) -> Int8 {
        guard let weight else { return -1 }
        switch weight {
        case .ultraLight: return 0
        case .thin: return 1
        case .light: return 2
        case .regular: return 3
        case .medium: return 4
        case .semibold: return 5
        case .bold: return 6
        case .heavy: return 7
        case .black: return 8
        default: return 9
        }
    }

    private static let 日文混排正则 = try! NSRegularExpression(
        pattern: "[\\p{Han}\\p{Hiragana}\\p{Katakana}]+"
    )
    private static let 汉字正则 = try! NSRegularExpression(
        pattern: "[\\p{Han}]+"
    )

    static func 日文句子需要中文字体(
        _ 句子: Substring,
        日文字体名称: String
    ) -> Bool {
        let 字体 = 字体与富文本缓存.shared.ctFont(named: 日文字体名称)
        var 字符: [UniChar] = []
        字符.reserveCapacity(句子.utf16.count)
        var 汉字索引: [Int] = []
        var UTF16位置 = 0

        for 标量 in 句子.unicodeScalars {
            let isHan = isHanScalar(标量)
            for unit in 标量.utf16 {
                if isHan {
                    汉字索引.append(UTF16位置)
                }
                字符.append(unit)
                UTF16位置 += 1
            }
        }

        guard !字符.isEmpty, !汉字索引.isEmpty else { return false }
        var 字形 = [CGGlyph](repeating: 0, count: 字符.count)
        _ = 字符.withUnsafeBufferPointer { 字符指针 in
            字形.withUnsafeMutableBufferPointer { 字形指针 in
                guard let 字符地址 = 字符指针.baseAddress,
                      let 字形地址 = 字形指针.baseAddress else {
                    return false
                }
                return CTFontGetGlyphsForCharacters(
                    字体,
                    字符地址,
                    字形地址,
                    字符.count
                )
            }
        }
        return 汉字索引.contains { 字形[$0] == 0 }
    }

    private static func applyTypography(
        languageIdentifier: String,
        font: Font?,
        using regex: NSRegularExpression,
        in text: String,
        attributed: inout AttributedString
    ) {
        let matches = regex.matches(
            in: text,
            range: NSRange(location: 0, length: text.utf16.count)
        )
        guard !matches.isEmpty else { return }

        let utf16 = text.utf16
        var strPos = text.startIndex
        var attrPos = attributed.startIndex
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
            let nextStr = String.Index(nextUTF16, within: text) else {
                return nil
            }
            let charDelta = text.distance(from: strPos, to: nextStr)
            let nextAttr = attributed.index(attrPos, offsetByCharacters: charDelta)
            strPos = nextStr
            attrPos = nextAttr
            utf16Offset = targetUTF16
            return attrPos
        }

        for match in matches {
            let nsRange = match.range
            guard nsRange.location != NSNotFound, nsRange.length > 0,
                  let lower = advance(to: nsRange.location),
                  let upper = advance(to: nsRange.location + nsRange.length),
                  lower < upper else {
                continue
            }
            attributed[lower..<upper].languageIdentifier = languageIdentifier
            if let font {
                attributed[lower..<upper].font = font
            }
        }
    }

    /// 只建一次：每个标题都要判断，每次重新建集合在作品多的列表里很耗时。
    private static let japaneseSpecificKanji = Set(
        "働凪凧匂峠榊辻畑腺枠栃塀込麿躾雫颪凩俣杢杣籾粁粂糎糀膤錺鋲鞆鰯"
    )

    private static func requiresJapaneseFont(_ text: String) -> Bool {
        if text.contains(where: { japaneseSpecificKanji.contains($0) }) {
            return true
        }

        return text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x30FF,
                0x31F0...0x31FF,
                0xFF66...0xFF9D,
                0x1AFF0...0x1AFFF,
                0x1B100...0x1B16F:
                return true
            default:
                return false
            }
        }
    }

    private static func containsInternalWhitespace(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .contains(where: \.isWhitespace)
    }
}

/// 列表里多语言文字的层级。字体规则：
/// - 拉丁字母、数字用系统字体，粗细按层级：标题 semibold，副标题 regular；
/// - 日文用冬青黑体（Hiragino Sans）W5（标题、副标题相同；详情页大标题另用 W6 配 bold，人名用 W4 配 regular）；
/// - 中文用苹方并设中文字形，粗细同系统字体；标题是中文时（来源标明或按名字判断）整段用 medium（苹方 Semibold 比冬青黑体 W5 重得多），在 标题工具.生成富文本 里统一处理；
/// - 作品名、人名不论放在哪里都按标题的层级显示，不能借用副标题的层级（副标题是 regular，标题放进去拉丁字母、中文会偏细）；
/// - 字号用 @ScaledMetric 跟随系统的文字大小（含辅助功能的更大字体），开启“粗体文本”时冬青黑体和苹方也加粗一档。
enum 多语言列表文字层级: Equatable {
    case 主标题
    /// 卡片、分组里较小的一行作品名、人名（例如搜索结果里叠在下面的系列作品、角色）：字号同副标题，粗细同主标题。
    case 下属标题
    case 副标题
    /// 整页只介绍一部作品时的大字作品名（例如 Replay 的“本月最常玩”）。
    case 大标题

    var 基础大小: CGFloat {
        switch self {
        case .主标题: 16
        case .下属标题, .副标题: 14
        case .大标题: 30
        }
    }

    var 相对文字样式: Font.TextStyle {
        switch self {
        case .主标题: .callout
        case .下属标题, .副标题: .subheadline
        case .大标题: .title
        }
    }

    var 是粗体: Bool {
        self != .副标题
    }

    var 日文字体名称: String { self == .大标题 ? "HiraginoSans-W6" : "HiraginoSans-W5" }
}

struct 多语言列表文本: View {
    let 文本: String
    let isJapanese: Bool
    let 语言代码: String?
    let 层级: 多语言列表文字层级
    let 日文字体名称: String
    let 系统字体粗细: Font.Weight?
    let 语言来源已知: Bool
    let 空格视为日语: Bool

    @Environment(\.legibilityWeight) private var legibilityWeight
    @ScaledMetric private var 字体大小: CGFloat

    init(
        _ title: 标题工具.标题结果,
        层级: 多语言列表文字层级,
        日文字体名称: String? = nil,
        系统字体粗细: Font.Weight? = nil,
        语言来源已知: Bool = true
    ) {
        self.init(
            文本: title.text,
            isJapanese: title.isJapanese,
            语言代码: title.languageCode,
            层级: 层级,
            日文字体名称: 日文字体名称,
            系统字体粗细: 系统字体粗细,
            语言来源已知: 语言来源已知
        )
    }

    init(
        文本: String,
        isJapanese: Bool,
        语言代码: String? = nil,
        层级: 多语言列表文字层级,
        日文字体名称: String? = nil,
        系统字体粗细: Font.Weight? = nil,
        语言来源已知: Bool = true,
        空格视为日语: Bool = false
    ) {
        self.文本 = 文本
        self.isJapanese = isJapanese
        self.语言代码 = 语言代码
        self.层级 = 层级
        self.日文字体名称 = 日文字体名称 ?? 层级.日文字体名称
        // 中文标题用 medium 的规则在 标题工具.生成富文本 里统一处理（包括没有标明语言、按名字判断为中文的）
        self.系统字体粗细 = 系统字体粗细
        self.语言来源已知 = 语言来源已知
        self.空格视为日语 = 空格视为日语
        _字体大小 = ScaledMetric(
            wrappedValue: 层级.基础大小,
            relativeTo: 层级.相对文字样式
        )
    }

    var body: some View {
        Text(
            标题工具.生成富文本(
                文本: 文本,
                isJapanese: isJapanese,
                基础大小: 字体大小,
                是粗体: 层级.是粗体,
                日文字体名称: 日文字体名称,
                系统字体粗细: 系统字体粗细,
                语言来源已知: 语言来源已知,
                空格视为日语: 空格视为日语,
                语言代码: 语言代码,
                精确字号: true,
                辅助功能粗体: legibilityWeight == .bold
            )
        )
    }
}
