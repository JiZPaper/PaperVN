import Foundation

/// 全 App 共用的 `UserDefaults` / `@AppStorage` 键名。
/// 底层字符串值与历史版本逐字节一致，切勿随意修改，以免升级后丢失用户设置。
nonisolated enum App设置键 {
    // MARK: - 标题与语言
    static let preferredTitleLang = "preferredTitleLang"
    static let fallbackTitleLang = "fallbackTitleLang"
    static let subTitleLang = "subTitleLang"
    static let allowUnofficialTitles = "allowUnofficialTitles"
    static let staffNameLang = "staffNameLang"
    static let descriptionTranslationLanguage = "descriptionTranslationLanguage"

    // MARK: - 内容安全与模糊
    static let contentFilterEnabled = "contentFilterEnabled"
    static let filterMode = "filterMode"
    static let contentRestrictionMethod = "contentRestrictionMethod"
    static let sexualThreshold = "sexualThreshold"
    static let violenceThreshold = "violenceThreshold"
    static let spoilerTagBlurLevel = "spoilerTagBlurLevel"
    static let blurAverageRating = "blurAverageRating"
    static let blurDescription = "blurDescription"

    // MARK: - 资料库
    static let autoFillStartDate = "autoFillStartDate"
    static let autoFillFinishDate = "autoFillFinishDate"
    static let librarySeparatesUnreleased = "librarySeparatesUnreleased"
    static let libraryWorkType = "libraryWorkType"

    // MARK: - Today
    static let todayPreviewDateOverride = "todayPreviewDateOverride"
    static let todayBriefingLastDate = "todayBriefingLastDate"
    static let todayRecommendationType = "todayRecommendationType"

    // MARK: - macOS 界面布局
    static let macSearchLayout = "Mac.search.layout"
    static let macLibraryLayout = "Mac.library.layout"
    static let macLibrarySort = "Mac.library.sort"
    static let macLibraryDescending = "Mac.library.descending"
}
