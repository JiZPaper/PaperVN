import Combine
import SwiftUI
@preconcurrency import Translation

/// 从资料库或相关作品打开动画、漫画、轻小说详情页时传的参数。
nonisolated struct 作品详情目标: Hashable {
    let kind: MyAnimeList列表项.种类
    /// 没有 MAL ID 时为 0，用 AniList 或 Bangumi 的 ID 打开。
    let malID: Int
    let 标题: String
    let 封面: String?
    var aniListID: Int? = nil
    var bangumiID: Int? = nil
    /// 列表里已经有的各语言标题：进入详情页时直接按标题语言设置显示，不先闪一下英文或罗马字标题。
    var 多语言标题: [用户多语言标题]? = nil
    /// 资料库里的编号和按 ID 推出的不同时（和别的作品共用 MAL 条目、用 AniList 打开的作品）。
    var 资料库键: String? = nil
    /// 打开前已经知道的作品类型（漫画还是轻小说）。详情还没载入时加入资料库要靠它，否则轻小说会被当成漫画。
    var 类型: 作品类型? = nil

    /// 作品在资料库里的编号，和同步时的编号规则一致（有 MAL ID 用 MAL，否则用 AniList、Bangumi）。
    var 作品键: String {
        if let 资料库键 { return 资料库键 }
        let 分组 = kind == .anime ? "anime" : "manga"
        if malID > 0 { return "mal-\(分组):\(malID)" }
        if let aniListID { return "aniList-\(分组):\(aniListID)" }
        return "bangumi-\(分组):\(bangumiID ?? 0)"
    }

    var 平台ID: [资料库平台: String] {
        if malID > 0 { return [.myAnimeList: String(malID)] }
        if let aniListID { return [.aniList: String(aniListID)] }
        return bangumiID.map { [.bangumi: String($0)] } ?? [:]
    }
}

extension 本地资料库条目 {
    /// 打开详情页用的参数：有 MAL ID 用 MAL，否则用 AniList、Bangumi 的 ID（编号本身也带着平台 ID）。
    /// 和别的作品共用一个 MAL 条目的作品（MAL 把几部记成一个分集条目）不按 MAL 打开：MAL 的标题、集数属于合在一起的条目。
    func 详情目标(标题: String) -> 作品详情目标? {
        let kind: MyAnimeList列表项.种类 = 类型 == .anime ? .anime : .manga
        let sharesMAL = 平台ID[.myAnimeList]?.contains("#") == true
            || (malID.flatMap { 作品映射.MAL拆分($0, 类型: 类型) } != nil)
        if let malID, !sharesMAL { return 作品详情目标(kind: kind, malID: malID, 标题: 标题, 封面: 封面地址) }
        func 编号(_ platform: 资料库平台) -> Int? {
            if let value = 平台ID[platform] ?? 作品映射.平台ID(id, 平台: platform, 类型: 类型), let id = Int(value) { return id }
            guard id.hasPrefix("\(platform.rawValue)-"), let value = id.split(separator: ":").last else { return nil }
            return Int(value)
        }
        let aniList = 编号(.aniList), bangumi = 编号(.bangumi)
        guard aniList != nil || bangumi != nil else {
            return malID.map { 作品详情目标(kind: kind, malID: $0, 标题: 标题, 封面: 封面地址) }
        }
        return 作品详情目标(
            kind: kind, malID: 0, 标题: 标题, 封面: 封面地址, aniListID: aniList, bangumiID: bangumi,
            资料库键: sharesMAL ? id : nil
        )
    }
}
