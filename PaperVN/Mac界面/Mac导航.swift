import SwiftUI

/// 打开视觉小说详情时带上已经知道的标题和封面，详情载入前先显示。
struct Mac视觉小说入口: Hashable {
    let id: String
    var 标题: String?
    var 多语言标题: [用户多语言标题]?
    var 封面: String?
    var 封面色情: Double?
    var 封面暴力: Double?

    init(id: String, 标题: String? = nil, 多语言标题: [用户多语言标题]? = nil, 封面: String? = nil, 封面色情: Double? = nil, 封面暴力: Double? = nil) {
        self.id = id
        self.标题 = 标题
        self.多语言标题 = 多语言标题
        self.封面 = 封面
        self.封面色情 = 封面色情
        self.封面暴力 = 封面暴力
    }

    init(_ item: 视觉小说搜索结果) {
        self.init(id: item.id, 标题: item.title, 多语言标题: item.titles, 封面: item.image?.url, 封面色情: item.image?.sexual, 封面暴力: item.image?.violence)
    }
}

struct Mac角色入口: Hashable {
    let id: String
    var 名字: String?
    var 原名: String?
    var 图片: 角色图片?
    /// 从视觉小说的角色列表打开时带上声优（与 iOS 相同：角色详情的“声优”和“活动”来自这里）
    var 声优: [视觉小说声优关系] = []
}

/// 详情页之间的导航。每个 Sidebar 项各有一条导航路径。
enum Mac路由: Hashable {
    case 视觉小说(Mac视觉小说入口)
    case 角色(Mac角色入口)
    /// 动画、漫画与轻小说
    case 作品(作品详情目标)
    /// 某个标签、制作人员、会社的视觉小说一览
    case 视觉小说一览(探索视觉小说来源, 标题: String)
    /// 搜索首页“浏览类别”里的一类
    case 浏览(搜索浏览类别)
    /// 带有某个特征的角色
    case 特征角色(id: String, 名称: String)
    /// 带有某个 AniList 类型或标签的动画、漫画、轻小说（标签页）
    case 作品标签(作品类型, 标签: String, 名称: String)
    /// 动画、漫画与轻小说的角色、制作人员与动画公司（AniList）
    case AniList人物(AniList人物)

    init(_ route: PaperVNURLRoute) {
        switch route {
        case let .visualNovel(id): self = .视觉小说(.init(id: id))
        case let .character(id): self = .角色(.init(id: id))
        case let .work(target): self = .作品(target)
        case .today: self = .视觉小说(.init(id: ""))
        }
    }
}

extension Mac路由 {
    @MainActor @ViewBuilder
    var 目标页面: some View {
        switch self {
        case let .视觉小说(entry):
            Mac视觉小说详情(入口: entry)
        case let .角色(entry):
            Mac角色详情(入口: entry)
        case let .作品(target):
            Mac作品详情门控(target: target)
        case let .视觉小说一览(source, title):
            Mac视觉小说一览(来源: source, 标题: title)
        case let .浏览(category):
            Mac类别浏览页面(类别: category)
        case let .特征角色(id, name):
            Mac特征角色页面(特征: id, 名称: name)
        case let .作品标签(type, tag, name):
            Mac作品类别浏览(类型: type, 标签: (tag, name))
        case let .AniList人物(person):
            MacAniList人物详情门控(人物: person)
        }
    }
}

extension 作品搜索结果 {
    var Mac路由值: Mac路由 {
        .作品(详情目标)
    }
}

extension 本地资料库条目 {
    /// 资料库条目打开哪个详情页。
    func Mac路由值(标题 title: String) -> Mac路由? {
        if 类型 == .visualNovel {
            guard let vndbID = 平台ID[.vndb] ?? (id.hasPrefix("vn:") ? String(id.dropFirst(3)) : nil) else { return nil }
            return .视觉小说(.init(
                id: vndbID, 标题: vndb?.vn.title ?? 标题, 多语言标题: vndb?.显示用多语言标题 ?? 多语言标题, 封面: Mac封面地址,
                封面色情: vndb?.vn.image?.sexual, 封面暴力: vndb?.vn.image?.violence
            ))
        }
        var target = 详情目标(标题: title)
        target?.多语言标题 = 多语言标题
        target?.类型 = 类型
        return target.map(Mac路由.作品)
    }
}

extension 本地资料库条目 {
    /// 显示用的封面：视觉小说用 VNDB 记录里的封面（与 iOS 资料库相同），其他类型用条目里的封面
    var Mac封面地址: String? {
        vndb?.vn.image?.url ?? vndb?.vn.image?.thumbnail ?? 封面地址
    }
}
