import Foundation

public nonisolated enum 智能搜索条目类型: Sendable, Hashable {
    case 视觉小说
    case 角色
    case 会社
    case 制作人员
    case 动画
    case 漫画
    case 轻小说
}

public nonisolated struct 智能搜索命中: Sendable, Hashable {
    public let 类型: 智能搜索条目类型
    /// VNDB 编号，如 "v2002"、"c6487"、"p98"、"s216"；动画、漫画、轻小说是“a”“m”“n”加 MAL ID，如 "a10495"。
    public let 编号: String
    public let 概率: Float
    /// 查询和这个条目的某个名字（标题、别名、梗、角色名）明显对得上。
    public let 名称匹配: Bool
    /// 作品所属系列：同系列作品的这个值相同（取组里编号最小的作品），不属于任何系列时为空。
    public let 系列: String?
    /// 角色的主要出场作品。
    public let 所属作品: String?
    /// 名称库里的详情（搜索结果卡片显示的内容，JSON；格式 5 才有）。
    public var 详情: Data?

    public init(类型: 智能搜索条目类型, 编号: String, 概率: Float, 名称匹配: Bool, 系列: String?, 所属作品: String?, 详情: Data? = nil) {
        self.类型 = 类型
        self.编号 = 编号
        self.概率 = 概率
        self.名称匹配 = 名称匹配
        self.系列 = 系列
        self.所属作品 = 所属作品
        self.详情 = 详情
    }
}

public nonisolated struct 智能搜索结果集: Sendable {
    /// 按可能性从高到低。
    public let 命中: [智能搜索命中]
    /// “输入不像任何一个名字”的概率。
    public let 空概率: Float

    public init(命中: [智能搜索命中], 空概率: Float) {
        self.命中 = 命中
        self.空概率 = 空概率
    }

    public static let 空 = 智能搜索结果集(命中: [], 空概率: 1)
}

/// 在设备上完成名称模糊匹配：名称片段索引召回候选 → 排序器综合名称匹配和热度打分。
/// 查询文本不会离开设备。
public actor 智能搜索引擎 {
    /// 模型文件的位置。
    public let 模型URL: URL
    /// 模型文件还读不出来时（例如还没构建）调用，完成后再读一次；nil 时直接报错。
    private let 准备: (@Sendable () async throws -> Void)?

    public init(模型URL: URL, 准备: (@Sendable () async throws -> Void)? = nil) {
        self.模型URL = 模型URL
        self.准备 = 准备
    }

    private final class 已加载模型: @unchecked Sendable {
        let 文件: 智能搜索模型文件
        let 名称索引: 智能搜索名称索引
        let 排序器: 智能搜索排序器
        let 编号: UnsafeBufferPointer<UInt32>
        let 先验: UnsafeBufferPointer<Float>
        let 系列: UnsafeBufferPointer<UInt32>
        let 所属作品: UnsafeBufferPointer<UInt32>
        /// 每个条目固定的特征（头里 staticFeatures 列出的），按条目连续存放。
        let 静态: UnsafeBufferPointer<Float>
        let 静态位置: [Int]
        let 详情: UnsafeRawBufferPointer
        let 详情偏移: UnsafeBufferPointer<UInt32>
        let 标题文档: UnsafeBufferPointer<UInt32>
        let 标题: UnsafeRawBufferPointer
        let 标题偏移: UnsafeBufferPointer<UInt32>
        /// 每种类型的第一个条目（按 "vcpsamn"），最后一项是条目总数
        let 类型起点: [Int]

        var 作品数: Int { 文件.头.visualNovelCount }
        var 角色数: Int { 文件.头.characterCount }
        var 会社数: Int { 文件.头.producerCount }
        var 制作人员数: Int { 文件.头.staffCount }
        var 动画数: Int { 文件.头.animeCount ?? 0 }
        var 漫画数: Int { 文件.头.mangaCount ?? 0 }

        init(文件: 智能搜索模型文件) throws {
            self.文件 = 文件
            文件.预读(智能搜索引擎.常用段)
            名称索引 = try 智能搜索名称索引(文件: 文件)
            排序器 = try 智能搜索排序器(数据: 文件.数据段("ranker"))
            编号 = try 文件.数组段("docs/ids", 类型: UInt32.self)
            先验 = try 文件.数组段("docs/priors", 类型: Float.self)
            系列 = try 文件.数组段("docs/series", 类型: UInt32.self)
            所属作品 = try 文件.数组段("docs/parents", 类型: UInt32.self)
            静态 = try 文件.数组段("docs/static", 类型: Float.self)
            // 格式 4 的文件没有详情和手动标题
            let 有详情 = 文件.头.sections["docs/info"] != nil
            详情 = 有详情 ? try 文件.原始段("docs/info") : UnsafeRawBufferPointer(start: nil, count: 0)
            详情偏移 = 有详情 ? try 文件.数组段("docs/infoOffsets", 类型: UInt32.self) : UnsafeBufferPointer(start: nil, count: 0)
            let 有标题 = 文件.头.sections["titles/docs"] != nil
            标题文档 = 有标题 ? try 文件.数组段("titles/docs", 类型: UInt32.self) : UnsafeBufferPointer(start: nil, count: 0)
            标题 = 有标题 ? try 文件.原始段("titles/info") : UnsafeRawBufferPointer(start: nil, count: 0)
            标题偏移 = 有标题 ? try 文件.数组段("titles/offsets", 类型: UInt32.self) : UnsafeBufferPointer(start: nil, count: 0)
            let 头 = 文件.头
            类型起点 = [头.visualNovelCount, 头.characterCount, 头.producerCount, 头.staffCount,
                     头.animeCount ?? 0, 头.mangaCount ?? 0, 头.lightNovelCount ?? 0]
                .reduce(into: [0]) { $0.append($0.last! + $1) }
            静态位置 = ["group_top", "group_size"].compactMap { 头.staticFeatures.firstIndex(of: $0) }
            let 数量 = 头.visualNovelCount + 头.characterCount + 头.producerCount + 头.staffCount
                + (头.animeCount ?? 0) + (头.mangaCount ?? 0) + (头.lightNovelCount ?? 0)
            guard 编号.count == 数量,
                  先验.count == 数量,
                  静态位置.count == 2,
                  静态.count == 数量 * 头.staticFeatures.count,
                  系列.count == 头.visualNovelCount,
                  所属作品.count == 头.characterCount,
                  详情偏移.isEmpty || (详情偏移.count == 数量 + 1 && Int(详情偏移[数量]) == 详情.count),
                  标题偏移.isEmpty || (标题偏移.count == 标题文档.count + 1 && Int(标题偏移[标题文档.count]) == 标题.count) else {
                throw 智能搜索模型错误.缺少数据("docs")
            }
        }

        func 详情数据(_ 文档: Int) -> Data? {
            guard !详情偏移.isEmpty else { return nil }
            let 起点 = Int(详情偏移[文档])
            return Data(UnsafeRawBufferPointer(rebasing: 详情[起点..<Int(详情偏移[文档 + 1])]))
        }

        /// 键（"v17"、"a5114"）→ 条目下标。同一类型的条目按编号升序存放，二分查找。
        func 文档(_ 键: String) -> Int? {
            guard let 首字 = 键.first,
                  let 类型 = 智能搜索索引构建.类型顺序.firstIndex(of: 首字),
                  let 数字 = UInt32(键.dropFirst()) else { return nil }
            var 低 = 类型起点[类型]
            var 高 = 类型起点[类型 + 1]
            while 低 < 高 {
                let 中 = (低 + 高) / 2
                if 编号[中] < 数字 { 低 = 中 + 1 } else { 高 = 中 }
            }
            return 低 < 类型起点[类型 + 1] && 编号[低] == 数字 ? 低 : nil
        }

        func 键(_ 文档: Int) -> String {
            let 类型 = 类型起点.lastIndex { $0 <= 文档 }!
            return "\(智能搜索索引构建.类型顺序[min(类型, 6)])\(编号[文档])"
        }

        func 静态特征(_ 文档: Int, _ 序号: Int) -> Float {
            静态[文档 * 文件.头.staticFeatures.count + 静态位置[序号]]
        }

        func 类型(_ 文档: Int) -> 智能搜索条目类型 {
            if 文档 < 作品数 { return .视觉小说 }
            if 文档 < 作品数 + 角色数 { return .角色 }
            if 文档 < 作品数 + 角色数 + 会社数 { return .会社 }
            var 起点 = 作品数 + 角色数 + 会社数 + 制作人员数
            if 文档 < 起点 { return .制作人员 }
            起点 += 动画数
            if 文档 < 起点 { return .动画 }
            起点 += 漫画数
            if 文档 < 起点 { return .漫画 }
            return .轻小说
        }
    }

    private var 当前: 已加载模型?

    /// 模型文件被替换或删除后调用，下次搜索时重新加载。
    public func 卸载() {
        当前 = nil
    }

    /// 提前加载索引。每次打开文件时只发出一次预读提示。
    public func 预热() async {
        _ = try? await 加载()
    }

    /// 查询时会访问的名称和文档元数据。倒排表与详情按命中读取。
    static let 常用段 = [
        "ranker", "latinFold", "phonetic",
        "docs/ids", "docs/priors", "docs/series", "docs/parents", "docs/static", "docs/infoOffsets",
        "names/strings", "names/offsets", "names/docs", "names/weights", "names/docStarts", "names/flags", "names/phoneticWeights",
        "grams/keys", "grams/starts", "grams/idf",
        "phoneticGrams/keys", "phoneticGrams/starts", "phoneticGrams/idf",
    ]

    /// 模型文件由名称库构建（第一次启动时从内置的名称库构建，要几秒），构建完成前搜索等它。
    /// 已经有构建好的模型时直接用（名称库更新后的重新构建在后台进行，完成后 `卸载()`，下次搜索换成新的）；
    /// 只有还没有能用的模型（第一次启动）时才等构建完成。
    private func 加载() async throws -> 已加载模型 {
        if let 当前 { return 当前 }
        if let 模型 = try? 已加载模型(文件: try 智能搜索模型文件(url: 模型URL)) {
            当前 = 模型
            return 模型
        }
        guard let 准备 else { throw 智能搜索模型错误.文件无效 }
        try await 准备()
        if let 当前 { return 当前 }
        let 模型 = try 已加载模型(文件: try 智能搜索模型文件(url: 模型URL))
        当前 = 模型
        return 模型
    }

    /// 名称库里这些条目的详情（键 → JSON），没有的不返回。
    public func 详情(_ 键: [String]) async -> [String: Data] {
        guard let 模型 = try? await 加载() else { return [:] }
        var 结果: [String: Data] = [:]
        for 项 in 键 {
            if let 文档 = 模型.文档(项), let 数据 = 模型.详情数据(文档) { 结果[项] = 数据 }
        }
        return 结果
    }

    /// 后台“作品标题”指定的各语言显示名：条目键 → JSON（{"zh-Hans": "…", …}）。
    public func 手动标题() async -> [String: Data] {
        guard let 模型 = try? await 加载() else { return [:] }
        var 结果: [String: Data] = [:]
        for i in 0..<模型.标题文档.count {
            let 起点 = Int(模型.标题偏移[i])
            let 数据 = Data(UnsafeRawBufferPointer(rebasing: 模型.标题[起点..<Int(模型.标题偏移[i + 1])]))
            结果[模型.键(Int(模型.标题文档[i]))] = 数据
        }
        return 结果
    }

    /// 正在使用的名称库版本。
    /// 正在使用的模型（格式 5 是名称库）的版本。
    public func 头信息() async throws -> 智能搜索模型文件.头信息 {
        try await 加载().文件.头
    }

    public func 版本() async -> String? {
        (try? await 加载())?.文件.头.modelIdentifier
    }

    /// 查询作品所属的系列（作品编号 → 系列编号），只返回属于某个系列的作品。
    /// 用于把 VNDB 返回、智能搜索没找到的作品也叠进同系列。作品按编号升序存放，二分查找。
    public func 作品系列(_ 作品编号: [String]) async -> [String: String] {
        guard let 模型 = try? await 加载() else { return [:] }
        var 结果: [String: String] = [:]
        for 编号 in 作品编号 {
            guard 编号.hasPrefix("v"), let 数字 = UInt32(编号.dropFirst()) else { continue }
            var 低 = 0
            var 高 = 模型.作品数
            while 低 < 高 {
                let 中 = (低 + 高) / 2
                if 模型.编号[中] < 数字 { 低 = 中 + 1 } else { 高 = 中 }
            }
            guard 低 < 模型.作品数, 模型.编号[低] == 数字 else { continue }
            let 系列 = 模型.系列[低]
            if 系列 != 0 { 结果[编号] = "v\(系列)" }
        }
        return 结果
    }

    public func 搜索(_ 文本: String, 数量: Int = 60) async throws -> 智能搜索结果集 {
        let 模型 = try await 加载()
        // 每次键入都搜索：排队等引擎时已经被新输入取消的搜索不再计算
        try Task.checkCancellation()
        let 查询 = 模型.名称索引.准备查询(文本)
        try Task.checkCancellation()
        let 头 = 模型.文件.头
        let 候选 = 模型.名称索引.候选文档(
            查询,
            名称数量: 头.nameCandidateCount,
            覆盖数量: 头.coverageCandidateCount,
            读音数量: 头.phoneticCandidateCount,
            先验: 模型.先验
        )
        guard !候选.isEmpty else { return .空 }
        try Task.checkCancellation()

        let 名称特征 = 候选.map { 模型.名称索引.特征(查询, 文档: $0) }
        let 最高名称分 = 名称特征.map(\.f).max() ?? 0
        let 最高读音分 = 名称特征.map(\.读音f).max() ?? 0
        let 最高先验 = 候选.map { 模型.先验[$0] }.max() ?? 0
        let 查询长度 = Float(min(查询.规范文本.count, 32)) / 32
        let 查询中日文 = 文本.unicodeScalars.contains(where: 智能搜索名称索引.是中日文)
        let 中日文: Float = 查询中日文 ? 1 : 0
        let 查询有数字: Float = 查询.数字.isEmpty ? 0 : 1

        // 顺序与 `智能搜索排序器.特征名` 一致
        let 特征 = 候选.indices.map { i -> [Float] in
            let 名称 = 名称特征[i]
            let 文档 = 候选[i]
            let 类型 = 模型.类型(文档)
            return [
                名称.f,
                名称.查询覆盖,
                名称.名称覆盖,
                名称.完全一致 ? 1 : 0,
                名称.前缀 ? 1 : 0,
                名称.包含 ? 1 : 0,
                名称.f - 最高名称分,
                模型.先验[文档],
                模型.先验[文档] - 最高先验,
                类型 == .角色 ? 1 : 0,
                类型 == .会社 ? 1 : 0,
                类型 == .制作人员 ? 1 : 0,
                类型 == .动画 ? 1 : 0,
                类型 == .漫画 ? 1 : 0,
                类型 == .轻小说 ? 1 : 0,
                名称.长度比,
                查询长度,
                中日文,
                名称.读音f,
                名称.读音f - 最高读音分,
                名称.读音f >= 0.999 ? 1 : 0,
                名称.编辑相似,
                名称.开头编辑相似,
                名称.名字标记 & 1 != 0 ? 1 : 0,
                名称.名字标记 & 2 != 0 ? 1 : 0,
                查询中日文 == 名称.名字中日文 ? 1 : 0,
                查询有数字,
                名称.数字对上 ? 1 : 0,
                名称.数字冲突 ? 1 : 0,
                名称.名字有数字 ? 1 : 0,
                模型.静态特征(文档, 0),
                模型.静态特征(文档, 1),
            ]
        }
        let 空特征: [Float] = [
            最高名称分,
            名称特征.contains(where: \.完全一致) ? 1 : 0,
            名称特征.contains(where: \.前缀) ? 1 : 0,
            查询长度,
            中日文,
            最高读音分,
            名称特征.map(\.编辑相似).max() ?? 0,
        ]
        let (排序结果, 空概率) = 模型.排序器.排序(候选特征: 特征, 空特征: 空特征)
        // 用户多半是在找作品或角色：会社和制作人员只有明显更像时才排到它们前面
        let 排序后 = 排序结果.enumerated().sorted { a, b in
            let 分a = a.element.概率 * Self.类型权重(模型.类型(候选[a.element.下标]))
            let 分b = b.element.概率 * Self.类型权重(模型.类型(候选[b.element.下标]))
            return 分a != 分b ? 分a > 分b : a.offset < b.offset
        }.map(\.element)
        let 命中 = 排序后.prefix(数量).map { 结果 in
            let 文档 = 候选[结果.下标]
            let 类型 = 模型.类型(文档)
            let 名称 = 名称特征[结果.下标]
            let 前缀: String
            var 系列: String?
            var 所属作品: String?
            switch 类型 {
            case .视觉小说:
                前缀 = "v"
                let 值 = 模型.系列[文档]
                系列 = 值 == 0 ? nil : "v\(值)"
            case .角色:
                前缀 = "c"
                let 值 = 模型.所属作品[文档 - 模型.作品数]
                所属作品 = 值 == 0 ? nil : "v\(值)"
            case .会社:
                前缀 = "p"
            case .制作人员:
                前缀 = "s"
            case .动画:
                前缀 = "a"
            case .漫画:
                前缀 = "m"
            case .轻小说:
                前缀 = "n"
            }
            return 智能搜索命中(
                类型: 类型,
                编号: 前缀 + String(模型.编号[文档]),
                概率: 结果.概率,
                名称匹配: 名称.完全一致 || 名称.f >= 0.5,
                系列: 系列,
                所属作品: 所属作品,
                详情: 模型.详情数据(文档)
            )
        }
        return 智能搜索结果集(命中: Array(命中), 空概率: 空概率)
    }

    public nonisolated static func 类型权重(_ 类型: 智能搜索条目类型) -> Float {
        switch 类型 {
        case .视觉小说, .角色, .动画, .漫画, .轻小说: return 1
        case .会社, .制作人员: return 0.3
        }
    }
}
