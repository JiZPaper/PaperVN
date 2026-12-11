import Foundation

/// 评分可以采用的平台。各平台的评分口径和评分人数都不一样，视觉小说、动画、漫画、轻小说分别选择。
nonisolated enum 评分平台: String, CaseIterable, Identifiable, Sendable {
    case vndb
    case myAnimeList
    case aniList
    case bangumi
    case tmdb

    var id: Self { self }

    var title: String {
        switch self {
        case .vndb: "VNDB"
        case .myAnimeList: "MyAnimeList"
        case .aniList: "AniList"
        case .bangumi: String(localized: "Bangumi番组计划")
        case .tmdb: "TMDB"
        }
    }

    /// 这类作品能取到评分的平台。TMDB 只有动画。
    static func 可选(_ type: 作品类型) -> [评分平台] {
        switch type {
        case .visualNovel: [.vndb, .bangumi]
        case .anime: [.myAnimeList, .aniList, .bangumi, .tmdb]
        case .manga, .lightNovel: [.myAnimeList, .aniList, .bangumi]
        }
    }
}

nonisolated enum 评分计算方式: String, CaseIterable, Identifiable, Sendable {
    /// 按各平台评分人数的对数加权，人数多的平台占比更大。
    case weighted
    /// 各平台的评分直接取平均。
    case mean

    var id: Self { self }

    var title: String {
        switch self {
        case .weighted: String(localized: "加权平均")
        case .mean: String(localized: "平均数")
        }
    }
}

nonisolated enum 评分设置 {
    static func 来源键(_ type: 作品类型) -> String { "ratingSources.\(type.rawValue)" }
    static func 方式键(_ type: 作品类型) -> String { "ratingMethod.\(type.rawValue)" }

    /// 存储为逗号分隔的平台名，方便 `@AppStorage` 直接读写。
    static func 已选平台(_ type: 作品类型, defaults: UserDefaults = .standard) -> Set<评分平台> {
        let available = 评分平台.可选(type)
        if let raw = defaults.string(forKey: 来源键(type)) {
            let selected = 解析(raw).intersection(available)
            if !selected.isEmpty { return selected }
        }
        // 旧版视觉小说只能选“综合”“VNDB”“Bangumi番组计划”之一
        // 键与取值同 `评分数据来源`
        if type == .visualNovel, let legacy = defaults.string(forKey: "visualNovelRatingSource") {
            switch legacy {
            case "vndb": return [.vndb]
            case "bangumi": return [.bangumi]
            default: break
            }
        }
        return Set(available)
    }

    static func 解析(_ raw: String) -> Set<评分平台> {
        Set(raw.split(separator: ",").compactMap { 评分平台(rawValue: String($0)) })
    }

    static func 编码(_ platforms: Set<评分平台>) -> String {
        评分平台.allCases.filter(platforms.contains).map(\.rawValue).joined(separator: ",")
    }

    static func 计算方式(_ type: 作品类型, defaults: UserDefaults = .standard) -> 评分计算方式 {
        defaults.string(forKey: 方式键(type)).flatMap(评分计算方式.init(rawValue:)) ?? .weighted
    }

    /// 只用设置里选中的平台，评分都已换算到 10 分制。没有人数的平台按 100 人算。
    static func 合成(
        _ ratings: [(平台: 评分平台, 分数: Double, 人数: Int?)],
        type: 作品类型,
        defaults: UserDefaults = .standard
    ) -> (分数: Double, 人数: Int?)? {
        let selected = 已选平台(type, defaults: defaults)
        let used = ratings.filter { selected.contains($0.平台) && $0.分数 > 0 }
        guard !used.isEmpty else { return nil }
        let method = 计算方式(type, defaults: defaults)
        var weighted = 0.0, weights = 0.0
        for rating in used {
            let weight = method == .weighted ? log10(Double(max(rating.人数 ?? 100, 10))) : 1
            weighted += rating.分数 * weight
            weights += weight
        }
        let counts = used.compactMap(\.人数)
        return (weighted / weights, counts.isEmpty ? nil : counts.reduce(0, +))
    }
}

/// 动画、漫画与轻小说封面的来源（见 `作品封面`）。选中的平台没有封面时换用其他平台；MAL 的封面只在都没有时用。
nonisolated enum 封面来源: String, CaseIterable, Identifiable, Sendable {
    case aniList
    case bangumi

    var id: Self { self }

    var title: String {
        switch self {
        case .aniList: "AniList"
        case .bangumi: String(localized: "Bangumi番组计划")
        }
    }

    static let 可选类型: [作品类型] = [.anime, .manga, .lightNovel]

    static func 设置键(_ type: 作品类型) -> String { "coverSource.\(type.rawValue)" }

    /// 默认用 AniList：放送表、为你推荐也是 AniList 的封面。
    static func 当前(_ type: 作品类型, defaults: UserDefaults = .standard) -> 封面来源 {
        guard type != .visualNovel else { return .aniList }
        return defaults.string(forKey: 设置键(type)).flatMap(封面来源.init(rawValue:)) ?? .aniList
    }
}

/// 动画、漫画与轻小说简介的来源（按作品类型与“语言与地区”的简介语言设置自动选择，不在设置里提供切换）。
nonisolated enum 简介来源: String, Codable, CaseIterable, Identifiable, Sendable {
    case annict
    case myAnimeList
    case aniList
    case tmdb
    /// 只在 Bangumi 上有的作品才会用到。
    case bangumi

    var id: Self { self }

    /// “语言与地区”里的简介偏好语言设置键（与 `@AppStorage(App设置键.descriptionTranslationLanguage)` 一致）。
    static let 简介语言设置键 = "descriptionTranslationLanguage"

    /// 当前“语言与地区”里选中的简介偏好语言代码（例如 `ja`、`zh-Hans`、`zh-Hant`、`ko`、`en`）。
    static func 目标语言(defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: 简介语言设置键) ?? "zh-Hans"
    }

    /// TMDB API 请求简介时使用的语言代码，跟随简介偏好语言。
    static func TMDB语言(defaults: UserDefaults = .standard) -> String {
        switch 目标语言(defaults: defaults).replacingOccurrences(of: "_", with: "-").lowercased() {
        case "zh-hant", "zh-tw", "zh-hk": "zh-TW"
        case "zh-hans", "zh-cn", "zh": "zh-CN"
        case "ja": "ja-JP"
        case "ko": "ko-KR"
        case "en": "en-US"
        default: TMDB配置.语言
        }
    }

    /// 当前 App 的界面语言代码（例如 `ja`、`en`、`zh-Hans`）。
    static var 界面语言: String {
        Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
    }

    static func 是日语(_ language: String = 目标语言()) -> Bool {
        let code = language.replacingOccurrences(of: "_", with: "-").lowercased()
        return code == "ja" || code.hasPrefix("ja-")
    }

    static func 是英语(_ language: String = 界面语言) -> Bool {
        let code = language.replacingOccurrences(of: "_", with: "-").lowercased()
        return code == "en" || code.hasPrefix("en-")
    }

    /// 按作品类型、简介偏好语言与界面语言决定的简介优先顺序：
    /// - 偏好语言设为日语时，动画优先 Annict，没有简介时回退到 MAL、AniList、TMDB、Bangumi。
    /// - 偏好语言设为英语，或英语界面且未设为日语时，保持 MAL、AniList 优先。
    /// - 其他情况动画保持默认 TMDB，漫画与轻小说用 MAL。
    static func 优先顺序(
        _ type: 作品类型,
        目标语言 targetLanguage: String = 目标语言(),
        界面语言 interfaceLanguage: String = 界面语言
    ) -> [简介来源] {
        switch type {
        case .anime:
            if 是日语(targetLanguage) {
                return [.annict, .myAnimeList, .aniList, .tmdb, .bangumi]
            }
            if 是英语(targetLanguage) || 是英语(interfaceLanguage) {
                return [.myAnimeList, .aniList, .tmdb, .bangumi]
            }
            return [.tmdb, .myAnimeList, .aniList, .bangumi]
        case .manga, .lightNovel, .visualNovel:
            return [.myAnimeList, .aniList, .tmdb, .bangumi]
        }
    }
}
