import SwiftUI

/// 可以自定义列表信息的地方。每处各自记住显示哪些信息、按什么顺序排列。
/// 制作人员与会社详情里的作品列表跟随搜索结果（`.search`）。
enum 作品列表场景: String, CaseIterable, Identifiable {
    case library
    case search

    var id: Self { self }

    var localizedTitle: String {
        switch self {
        case .library: String(localized: "资料库")
        case .search: String(localized: "搜索结果")
        }
    }

    var symbolName: String {
        switch self {
        case .library: "books.vertical"
        case .search: "magnifyingglass"
        }
    }

    var 设置键: String { "listInfo.\(rawValue)" }
    var 样式设置键: String { "listStyle.\(rawValue)" }

    /// 这里可以显示的信息，按默认顺序排列，以及默认是否显示。默认与加入自定义之前的显示一致。
    var 默认项: [作品列表配置.条目] {
        switch self {
        case .library:
            [
                .init(.status), .init(.released),
                .init(.myRating), .init(.rating),
                .init(.added, 显示: false), .init(.started, 显示: false),
                .init(.finished, 显示: false),
            ]
        case .search:
            [
                .init(.developers), .init(.type), .init(.released),
                .init(.rating), .init(.length, 显示: false),
                .init(.languages), .init(.platforms),
            ]
        }
    }

    var 默认配置: 作品列表配置 { 作品列表配置(项: 默认项) }

    /// 资料库的行没有副标题时，标题下面多留一点距离。
    var 无副标题时标题下边距: CGFloat { self == .library ? 6 : 0 }
    var 元数据间距: CGFloat { self == .library ? 列表行布局.元数据间距 : 8 }
}

/// 列表行里可以显示的一项信息。副标题不在其中：是否显示、显示哪种语言由“语言与地区”的副标题语言决定。
enum 作品列表信息: String, CaseIterable, Identifiable, Hashable {
    case status
    case developers
    case type
    case released
    case myRating
    case rating
    case length
    case added
    case started
    case finished
    case languages
    case platforms

    var id: Self { self }

    /// 元数据排在同一行里，放不下时换行；其他信息各占一行。
    var 是元数据: Bool {
        switch self {
        case .status, .developers, .languages, .platforms: false
        default: true
        }
    }

    var localizedTitle: String {
        switch self {
        case .status: String(localized: "状态")
        case .developers: String(localized: "开发商")
        case .type: String(localized: "类型")
        case .released: String(localized: "发行日期")
        case .myRating: String(localized: "评分")
        case .rating: String(localized: "平均评分")
        case .length: String(localized: "篇幅")
        case .added: String(localized: "添加日期")
        case .started: String(localized: "开始日期")
        case .finished: String(localized: "结束日期")
        case .languages: String(localized: "语言")
        case .platforms: String(localized: "平台")
        }
    }

    var symbolName: String {
        switch self {
        case .status: "bookmark"
        case .developers: "building.2"
        case .type: "square.stack"
        case .released: "calendar"
        case .myRating: "star"
        case .rating: "chart.bar.xaxis"
        case .length: "clock"
        case .added: "plus.circle"
        case .started: "flag"
        case .finished: "flag.checkered"
        case .languages: "globe"
        case .platforms: "desktopcomputer"
        }
    }
}

/// 元数据（日期、评分等）的排版样式，每处列表各自选择。
/// 列表风格：封面大小、状态的显示方式、其他信息的排版都不同。
enum 作品列表样式: String, CaseIterable, Identifiable {
    /// 标准封面；状态是胶囊；信息为图标加数值，一项接一项排列。
    case standard
    /// 小封面，标题和信息各只占一行，状态只用图标放在行尾，一屏能看更多作品。
    case compact
    /// 大封面，状态贴在封面底部；信息上面写名称、下面写数值，排成几栏。
    case poster
    /// 状态和其他信息都放在胶囊里。
    case capsule
    /// 名称在左、数值靠右，一项一行，中间用细线隔开，像设置里的“关于本机”；状态也是其中一行。
    case detailed

    var id: Self { self }

    var localizedTitle: String {
        switch self {
        case .standard: String(localized: "标准")
        case .compact: String(localized: "紧凑")
        case .poster: String(localized: "海报")
        case .capsule: String(localized: "胶囊")
        case .detailed: String(localized: "详细")
        }
    }

    /// 日期、评分这类信息最多显示几项，按设置里的顺序取前面的；信息太多时行会很乱。
    var 最多信息数: Int {
        switch self {
        case .compact: 3
        case .detailed: 5
        default: 4
        }
    }

    /// 相对标准封面（72×100）的大小。
    var 封面比例: CGFloat {
        switch self {
        case .compact: 0.62
        case .poster: 1.3
        default: 1
        }
    }
}

/// 一处列表显示的信息与顺序。存储为“status,released,-added”：按顺序列出，不显示的前面加“-”。
struct 作品列表配置: RawRepresentable, Equatable {
    struct 条目: Hashable, Identifiable {
        var 信息: 作品列表信息
        var 显示: Bool

        var id: 作品列表信息 { 信息 }

        init(_ 信息: 作品列表信息, 显示: Bool = true) {
            self.信息 = 信息
            self.显示 = 显示
        }
    }

    var 项: [条目]

    init(项: [条目]) {
        self.项 = 项
    }

    init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        项 = rawValue.split(separator: ",").compactMap { part in
            let 隐藏 = part.hasPrefix("-")
            return 作品列表信息(rawValue: String(隐藏 ? part.dropFirst() : part))
                .map { 条目($0, 显示: !隐藏) }
        }
    }

    var rawValue: String {
        项.map { ($0.显示 ? "" : "-") + $0.信息.rawValue }.joined(separator: ",")
    }

    /// 按场景整理：去掉这里没有的信息和重复项；以后新增的信息按默认是否显示加在最后。
    func 整理(for 场景: 作品列表场景) -> 作品列表配置 {
        let 默认 = 场景.默认项
        let 可选 = Set(默认.map(\.信息))
        var 已有 = Set<作品列表信息>()
        var 结果 = 项.filter { 可选.contains($0.信息) && 已有.insert($0.信息).inserted }
        结果 += 默认.filter { !已有.contains($0.信息) }
        return 作品列表配置(项: 结果)
    }

    func 显示的信息(for 场景: 作品列表场景) -> [作品列表信息] {
        整理(for: 场景).项.filter(\.显示).map(\.信息)
    }
}

/// 各处列表的信息与样式。列表行直接观察它：设置页在 `withAnimation` 里修改，
/// 背后的真实列表就跟着同一个动画变化（用 `@AppStorage` 时，UserDefaults 的变化通知不带动画）。
@MainActor
@Observable
final class 作品列表设置 {
    static let shared = 作品列表设置()

    private var 配置们: [作品列表场景: 作品列表配置] = [:]
    private var 样式们: [作品列表场景: 作品列表样式] = [:]

    private init() {
        let defaults = UserDefaults.standard
        for 场景 in 作品列表场景.allCases {
            配置们[场景] = defaults.string(forKey: 场景.设置键)
                .flatMap(作品列表配置.init(rawValue:))?
                .整理(for: 场景) ?? 场景.默认配置
            样式们[场景] = defaults.string(forKey: 场景.样式设置键)
                .flatMap(作品列表样式.init(rawValue:)) ?? .standard
        }
    }

    func 配置(for 场景: 作品列表场景) -> 作品列表配置 {
        配置们[场景] ?? 场景.默认配置
    }

    func 样式(for 场景: 作品列表场景) -> 作品列表样式 {
        样式们[场景] ?? .standard
    }

    func 设置配置(_ 配置: 作品列表配置, for 场景: 作品列表场景) {
        配置们[场景] = 配置
        UserDefaults.standard.set(配置.rawValue, forKey: 场景.设置键)
    }

    func 设置样式(_ 样式: 作品列表样式, for 场景: 作品列表场景) {
        样式们[场景] = 样式
        UserDefaults.standard.set(样式.rawValue, forKey: 场景.样式设置键)
    }
}

/// 一行作品显示的全部信息。各处的数据模型各自转成它，没有的信息留空，显示时跳过。
struct 作品列表行内容 {
    enum 平均评分值 {
        /// 按评分设置合成的视觉小说评分（`视觉小说统一评分标签`）。
        case 视觉小说(vndbID: String, rating: Double?, voteCount: Int?)
        /// 10–100。
        case 数值(Double)
    }

    struct 人名: Hashable {
        let name: String
        let original: String?
    }

    var 主标题: 标题工具.标题结果
    var 副标题: 标题工具.标题结果?
    var 状态: (symbolName: String, title: String)?
    var 开发商: [人名] = []
    var 类型: 作品类型?
    var 发行日期: String?
    /// 动画看到第几话、漫画与轻小说读到第几话。不单独显示，跟在状态后面。
    var 进度: (symbolName: String, text: String)?
    /// 赛博仓鼠模式：已有的资源，和进度一样跟在状态后面。空字符串只显示图标；没有资源或没打开此模式时为 nil。
    var 已有资源: String?
    /// 特别篇与正篇合并显示：收在这部作品里的特别篇，“看完了几部/一共几部”，也跟在状态后面。
    var 特别篇: 特别篇合并显示.进度?
    /// 10–100。
    var 我的评分: Int?
    var 平均评分: 平均评分值?
    /// 平均评分是否暂时模糊（没有自己的评分时可以设置为先不看平均评分）。
    var 平均评分已模糊 = false
    var 显示平均评分: (() -> Void)?
    var 篇幅: String?
    var 添加日期: String?
    var 开始日期: String?
    var 结束日期: String?
    /// VNDB 语言代码。
    var 语言: [String] = []
    /// VNDB 平台代码。
    var 平台: [String] = []

    init(主标题: 标题工具.标题结果, 副标题: 标题工具.标题结果?) {
        self.主标题 = 主标题
        self.副标题 = 副标题
    }

    /// 列表里的篇幅：有时长时显示时长，否则显示篇幅类别。
    static func 篇幅文本(minutes: Int?, length: Int?) -> String? {
        if let minutes, minutes > 0 {
            let hours = minutes / 60
            return hours > 0
                ? String(localized: "\(hours)小时")
                : String(localized: "\(minutes)分钟")
        }
        switch length {
        case 1: return String(localized: "超短篇")
        case 2: return String(localized: "短篇")
        case 3: return String(localized: "中篇")
        case 4: return String(localized: "长篇")
        case 5: return String(localized: "超长篇")
        default: return nil
        }
    }

    static func 日期文本(_ date: Date?) -> String? {
        date?.formatted(.iso8601.year().month().day())
    }

    func 有内容(_ 信息: 作品列表信息) -> Bool {
        switch 信息 {
        case .status: 状态 != nil
        case .developers: !开发商.isEmpty
        case .type: 类型 != nil
        case .released: 发行日期 != nil
        case .myRating: 我的评分 != nil
        case .rating: 平均评分 != nil
        case .length: 篇幅 != nil
        case .added: 添加日期 != nil
        case .started: 开始日期 != nil
        case .finished: 结束日期 != nil
        case .languages: !语言.isEmpty
        case .platforms: !平台.isEmpty
        }
    }
}

extension 作品列表行内容 {
    struct 标题偏好 {
        let 偏好: 标题语言
        let 回退: 标题语言
        let 副标题: 副标题语言
        let 允许非官方: Bool

        func 主标题(_ titles: [用户多语言标题]?, 默认: String) -> 标题工具.标题结果 {
            标题工具.获取主标题(titles: titles, defaultTitle: 默认, 偏好: 偏好, 回退: 回退, 允许非官方: 允许非官方)
        }

        func 副标题(_ titles: [用户多语言标题]?, 默认: String) -> 标题工具.标题结果? {
            标题工具.获取副标题(
                titles: titles, defaultTitle: 默认, 偏好: 偏好, 回退: 回退,
                副标题设置: 副标题, 允许非官方: 允许非官方
            )
        }
    }

    /// 资料库里的视觉小说（VNDB 列表）。
    init(_ item: 用户列表项目, 标题: 标题偏好) {
        self.init(
            主标题: 标题.主标题(item.显示用多语言标题, 默认: item.vn.title),
            副标题: 标题.副标题(item.显示用多语言标题, 默认: item.vn.title)
        )
        状态 = item.primaryStatus.map { ($0.symbolName, $0.localizedTitle) }
        发行日期 = item.vn.released
        我的评分 = item.vote
        平均评分 = .视觉小说(vndbID: item.id, rating: item.vn.rating, voteCount: item.vn.votecount)
        添加日期 = Self.日期文本(item.added.map { Date(timeIntervalSince1970: TimeInterval($0)) })
        开始日期 = item.started
        结束日期 = item.finished
    }

    /// 资料库里的动画、漫画与轻小说。
    init(_ entry: 本地资料库条目, 标题: 标题偏好) {
        self.init(
            主标题: entry.显示标题(偏好: 标题.偏好, 回退: 标题.回退, 允许非官方: 标题.允许非官方),
            副标题: 标题.副标题(entry.显示用多语言标题, 默认: entry.标题)
        )
        状态 = entry.状态.map { ($0.用户列表筛选.symbolName, $0.localizedTitle(for: entry.类型)) }
        发行日期 = entry.发行日期
        进度 = entry.进度.map { 进度 in
            (entry.类型 == .anime ? "play.rectangle" : "book", entry.总数.map { "\(进度)/\($0)" } ?? "\(进度)")
        }
        我的评分 = entry.评分
        平均评分 = entry.平均评分.map { .数值($0) }
        添加日期 = Self.日期文本(entry.加入时间)
        开始日期 = entry.开始日期
        结束日期 = entry.完成日期
    }

    /// 搜索到的视觉小说。
    init(_ item: 视觉小说搜索结果, 主标题: 标题工具.标题结果, 标题: 标题偏好) {
        let titles = 作品标题覆盖.shared.应用(item.titles, 作品键: 本地资料库条目.视觉小说ID(item.id), 类型: .visualNovel)
        self.init(主标题: 主标题, 副标题: 标题.副标题(titles, 默认: item.title))
        开发商 = (item.developers ?? []).map { 人名(name: $0.name, original: $0.original) }
        发行日期 = item.released
        平均评分 = .视觉小说(vndbID: item.id, rating: item.rating, voteCount: item.votecount)
        篇幅 = Self.篇幅文本(minutes: item.length_minutes, length: item.length)
        语言 = item.languages ?? []
        平台 = item.platforms ?? []
    }

    /// 搜索到的动画、漫画与轻小说。
    init(_ item: 作品搜索结果, 标题: 标题偏好) {
        let titles = 作品标题覆盖.shared.应用(item.多语言标题, 作品键: item.作品键, 类型: item.类型)
        self.init(
            主标题: 标题.主标题(titles, 默认: item.标题),
            副标题: 标题.副标题(titles, 默认: item.标题)
        )
        类型 = item.类型
        发行日期 = item.年份.map(String.init)
    }

    /// 制作人员与会社的作品一览。
    init(_ item: 探索视觉小说, 标题: 标题偏好) {
        let titles = 作品标题覆盖.shared.应用(item.详情多语言标题, 作品键: 本地资料库条目.视觉小说ID(item.id), 类型: .visualNovel)
        self.init(
            主标题: 标题.主标题(titles, 默认: item.title),
            副标题: 标题.副标题(titles, 默认: item.title)
        )
        开发商 = (item.developers ?? []).map { 人名(name: $0.name, original: $0.original) }
        发行日期 = item.released
        平均评分 = .视觉小说(vndbID: item.id, rating: item.rating, voteCount: item.voteCount)
        篇幅 = Self.篇幅文本(minutes: item.lengthMinutes, length: item.length)
        语言 = item.languages ?? []
        平台 = item.platforms ?? []
    }
}

/// 读取标题语言设置，供各处把数据转成行内容。
@propertyWrapper
struct 作品列表标题偏好读取: DynamicProperty {
    @AppStorage(App设置键.preferredTitleLang) private var preferredTitleLang: 标题语言 = .original
    @AppStorage(App设置键.fallbackTitleLang) private var fallbackTitleLang: 标题语言 = .original
    @AppStorage(App设置键.subTitleLang) private var subTitleLang: 副标题语言 = .none
    @AppStorage(App设置键.allowUnofficialTitles) private var allowUnofficialTitles = false

    var wrappedValue: 作品列表行内容.标题偏好 {
        .init(偏好: preferredTitleLang, 回退: fallbackTitleLang, 副标题: subTitleLang, 允许非官方: allowUnofficialTitles)
    }
}

enum 列表行布局 {
    static let 主副标题间距: CGFloat = 4
    static let 图标文字间距: CGFloat = 2
    static let 元数据间距: CGFloat = 12
}
