import Combine
import SwiftUI

/// 最近搜索过的关键词（只存在此设备上，不同步），最新的在前，最多 10 个。iOS 与 Mac 的搜索首页共用。
@MainActor
final class 最近搜索记录: ObservableObject {
    static let shared = 最近搜索记录()
    private static let 键 = "search.recentQueries"
    private static let 上限 = 10

    @Published private(set) var 关键词: [String]

    private init() {
        关键词 = UserDefaults.standard.stringArray(forKey: Self.键) ?? []
    }

    func 记录(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        var list = 关键词.filter { $0.compare(value, options: [.caseInsensitive, .widthInsensitive]) != .orderedSame }
        list.insert(value, at: 0)
        关键词 = Array(list.prefix(Self.上限))
        UserDefaults.standard.set(关键词, forKey: Self.键)
    }

    func 删除(_ text: String) {
        关键词.removeAll { $0 == text }
        UserDefaults.standard.set(关键词, forKey: Self.键)
    }

    func 清除() {
        关键词 = []
        UserDefaults.standard.removeObject(forKey: Self.键)
    }
}

/// 搜索首页的“热门标签”：从最近发行的视觉小说里统计，随新作变化（VNDB 按作品数排的热门标签几乎不变）。
/// 每部作品里的评分相加，排除剧透与错误标签，以及调用方要排除的（内容限制为“隐藏”时的色情标签）；有标签目录缓存时再按全站作品数降权，让“恋爱”“ADV”这类到处都有的标签不总排在前面。
@MainActor
enum 最近发行热门标签 {
    static func 统计(_ items: [探索视觉小说], 数量: Int = 24, 排除: (探索标签关联) -> Bool = { _ in false }) -> [探索标签] {
        struct 累计 { var tag: 探索标签关联; var 作品数 = 0; var 分数 = 0.0 }
        var table: [String: 累计] = [:]
        for item in items {
            for tag in item.tags ?? [] where tag.spoiler == 0 && tag.lie != true && tag.rating > 0 && !排除(tag) {
                table[tag.id, default: 累计(tag: tag)].作品数 += 1
                table[tag.id, default: 累计(tag: tag)].分数 += tag.rating
            }
        }
        // 全站作品数（只读缓存，不为此联网）
        let 全站 = Dictionary(
            (VNDB探索服务.shared.已缓存标签目录() ?? []).compactMap { tag in tag.visualNovelCount.map { (tag.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        let 最多 = Double(全站.values.max() ?? 0)
        func 权重(_ id: String) -> Double {
            guard 最多 > 0, let count = 全站[id] else { return 1 }
            // 四次方根：最常见的标签约 1，只有几百部作品的约 3；太强会让小众标签全挤到前面
            return pow((最多 + 1) / Double(count + 1), 0.25)
        }
        return table.values
            .filter { $0.作品数 >= 2 }
            .map { ($0, $0.分数 * 权重($0.tag.id)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.tag.id < $1.0.tag.id }
            .prefix(数量)
            .map { entry in
                let tag = entry.0.tag
                return 探索标签(
                    id: tag.id, name: tag.name, aliases: nil, description: nil, category: tag.category,
                    searchable: true, applicable: true, visualNovelCount: nil
                )
            }
    }
}

/// 搜索首页的“浏览类别”（iOS 与 Mac 共用）：视觉小说、动画、漫画、轻小说，以及跨类型的角色、制作人员、会社与标签
/// （在筛选里选作品类型：视觉小说来自 VNDB，其他来自 AniList）。
/// 特征（VNDB 角色的特征）和发行版本只有视觉小说有，不在首页单独列出：特征在角色的筛选菜单里，发行版本在搜索筛选的“筛选对象”里。
/// 类别页都没有标题菜单。
enum 搜索浏览类别: String, Hashable, CaseIterable, Identifiable {
    case visualNovel, anime, manga, lightNovel, character, trait, release, staff, producer, tag

    var id: Self { self }

    var 标题: String {
        switch self {
        case .visualNovel: 作品类型.visualNovel.localizedTitle
        case .anime: 作品类型.anime.localizedTitle
        case .manga: 作品类型.manga.localizedTitle
        case .lightNovel: 作品类型.lightNovel.localizedTitle
        case .character: String(localized: "角色")
        case .trait: String(localized: "特征")
        case .release: String(localized: "发行版本")
        case .staff: String(localized: "制作人员")
        case .producer: String(localized: "会社")
        case .tag: String(localized: "标签")
        }
    }

    var symbolName: String {
        switch self {
        case .visualNovel: 作品类型.visualNovel.symbolName
        case .anime: 作品类型.anime.symbolName
        case .manga: 作品类型.manga.symbolName
        case .lightNovel: 作品类型.lightNovel.symbolName
        case .character: "person.crop.square"
        case .trait: "person.crop.circle.badge.questionmark"
        case .release: "shippingbox"
        case .staff: "person.2"
        case .producer: "building.2"
        case .tag: "tag"
        }
    }

    var 颜色: Color {
        switch self {
        case .visualNovel: .pink
        case .anime: .indigo
        case .manga: .orange
        case .lightNovel: .teal
        case .character: .purple
        case .trait: .cyan
        case .release: .mint
        case .staff: .blue
        case .producer: .green
        case .tag: .brown
        }
    }

    var 作品类型值: 作品类型? {
        switch self {
        case .visualNovel: .visualNovel
        case .anime: .anime
        case .manga: .manga
        case .lightNovel: .lightNovel
        default: nil
        }
    }

    /// 首页列出的类别（按设置里打开的作品类型）
    static func 首页类别(已启用 types: Set<作品类型>) -> [搜索浏览类别] {
        let works: [搜索浏览类别] = [.visualNovel, .anime, .manga, .lightNovel].filter { types.contains($0.作品类型值!) }
        let shared: [搜索浏览类别] = [.character, .staff, .producer, .tag].filter { !$0.可选作品类型(已启用: types).isEmpty }
        return works + shared
    }

    /// 跨类型的类别：在筛选里选作品类型
    var 跨类型: Bool { !所有作品类型.isEmpty }

    /// 跨类型的类别支持的作品类型（AniList 的会社只有动画公司）
    var 所有作品类型: [作品类型] {
        switch self {
        case .character, .staff, .tag: [.visualNovel, .anime, .manga, .lightNovel]
        case .producer: [.visualNovel, .anime]
        default: []
        }
    }

    func 可选作品类型(已启用 types: Set<作品类型>) -> [作品类型] {
        所有作品类型.filter(types.contains)
    }

    /// 动画、漫画、轻小说下对应的对象
    var 作品范围值: 作品浏览范围? {
        switch self {
        case .character: .角色
        case .staff: .制作人员
        case .producer: .会社
        default: nil
        }
    }

    /// VNDB 的分类对应的搜索范围（标签和动画、漫画、轻小说没有）
    var 搜索范围值: 搜索范围? {
        switch self {
        case .visualNovel: .visualNovel
        case .character: .character
        case .release: .release
        case .staff: .staff
        case .producer: .producer
        default: nil
        }
    }
}

extension 作品浏览筛选 {
    /// 现在所在的季度（AniList 的季度：1、4、7、10 月开始）的动画，用于搜索首页的“本季新番”
    static func 本季(_ date: Date = .now) -> 作品浏览筛选 {
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        let month = components.month ?? 1
        let season = ["WINTER", "SPRING", "SUMMER", "FALL"][(month - 1) / 3]
        let year = components.year ?? 2026
        var filter = 作品浏览筛选()
        filter.rules = [作品筛选规则组(conditions: [
            作品筛选条件(field: .季度, values: [season]),
            作品筛选条件(field: .时间, minimum: year, maximum: year),
        ])]
        return filter
    }
}

/// 浏览类别的卡片：和“音乐”App 的类别卡片一样是一块有颜色的圆角矩形，左下角是名称。
struct 搜索类别卡片: View {
    let 类别: 搜索浏览类别

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [类别.颜色.opacity(0.95), 类别.颜色.mix(with: .black, by: 0.25)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Image(systemName: 类别.symbolName)
                .font(.system(size: 54, weight: .regular))
                .foregroundStyle(.white.opacity(0.28))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 10)
                .padding(.trailing, 14)
            Text(verbatim: 类别.标题)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .padding(14)
        }
        .frame(height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

extension 探索特征 {
    /// 界面上的名称：人工翻译过的用译名
    var 显示名称: String { VNDB特征人工翻译.界面译文(name) ?? name }
    /// 所属的组（发色、瞳色等），人工翻译过的用译名
    var 分组显示名称: String? { groupName.map { VNDB特征人工翻译.界面译文($0) ?? $0 } }
}
