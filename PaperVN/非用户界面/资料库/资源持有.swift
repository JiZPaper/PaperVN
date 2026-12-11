import Foundation

/// 一组编号（第几话、第几卷），从 1 开始。存成“1-12,14”这样的区间文本，上千话的漫画也只占几十个字符。
nonisolated struct 编号集合: Hashable, Sendable, Codable {
    static let 上限 = 99_999

    private(set) var 值: IndexSet

    init(_ 值: IndexSet = IndexSet()) {
        self.值 = 值.filteredIndexSet { $0 >= 1 && $0 <= Self.上限 }
    }

    init(_ range: ClosedRange<Int>) {
        self.init(IndexSet(integersIn: range))
    }

    /// 读不懂的片段直接跳过，不让一处写错丢掉整条记录。
    init(文本: String) {
        var result = IndexSet()
        for part in 文本.split(separator: ",") {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false)
                .map { Int($0.trimmingCharacters(in: .whitespaces)) }
            switch bounds.count {
            case 1:
                if let value = bounds[0], (1...Self.上限).contains(value) { result.insert(value) }
            case 2:
                if let lower = bounds[0], let upper = bounds[1], lower >= 1, lower <= upper {
                    result.insert(integersIn: lower...min(upper, Self.上限))
                }
            default:
                break
            }
        }
        值 = result
    }

    var 文本: String {
        值.rangeView.map { range in
            range.count == 1 ? "\(range.lowerBound)" : "\(range.lowerBound)-\(range.upperBound - 1)"
        }.joined(separator: ",")
    }

    /// 给人看的写法：“1–12、14”。
    var 显示文本: String {
        值.rangeView.map { range in
            range.count == 1 ? "\(range.lowerBound)" : "\(range.lowerBound)–\(range.upperBound - 1)"
        }.joined(separator: String(localized: "编号分隔符", defaultValue: "、"))
    }

    var 数量: Int { 值.count }
    var isEmpty: Bool { 值.isEmpty }
    var 最大: Int? { 值.last }

    func 包含(_ number: Int) -> Bool { 值.contains(number) }

    /// 1 到 `total` 之间有多少个。
    func 数量(不超过 total: Int) -> Int {
        guard total >= 1 else { return 0 }
        return 值.count(in: 1...total)
    }

    mutating func 切换(_ number: Int) {
        guard (1...Self.上限).contains(number) else { return }
        if 值.contains(number) { 值.remove(number) } else { 值.insert(number) }
    }

    mutating func 设置(_ range: ClosedRange<Int>, 已有 owned: Bool) {
        let range = max(range.lowerBound, 1)...min(range.upperBound, Self.上限)
        if owned { 值.insert(integersIn: range) } else { 值.remove(integersIn: range) }
    }

    init(from decoder: Decoder) throws {
        self.init(文本: try decoder.singleValueContainer().decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(文本)
    }
}

/// 赛博仓鼠模式的记录：一部动画用户已经收集了哪些话。是资料库条目的一部分，随 Paper Cloud 同步，不推送到其他平台。
/// 只有动画记录收集进度；旧版本还记录过漫画、轻小说的卷与话和视觉小说的发行版本，这些字段读入时直接忽略（见 `清理`）。
nonisolated struct 资源持有记录: Codable, Hashable, Sendable {
    /// 第几话（集）。
    var 话: 编号集合?

    init(话: 编号集合? = nil) {
        self.话 = 话
    }

    /// 去掉空的项目，写法统一后才能直接比较；什么都没有记录时为 nil。
    var 整理后: 资源持有记录? {
        话?.isEmpty == false ? 资源持有记录(话: 话) : nil
    }

    /// 资料库列表里跟在状态后面的文字：“已有/总话数”。什么都没有时为 nil，不显示。
    func 列表文本(总话数: Int?) -> String? {
        guard let 话, !话.isEmpty else { return nil }
        return 总话数.map { "\(话.数量(不超过: $0))/\($0)" } ?? "\(话.数量)"
    }

    /// 资料库的“未下载”筛选：已下载的话数少于总话数。不知道总话数时按看到第几话算，两者都没有时不算。
    static func 未下载完(_ entry: 本地资料库条目) -> Bool {
        let target = entry.总数 ?? entry.进度 ?? 0
        guard target > 0 else { return false }
        return (entry.持有?.话?.数量(不超过: target) ?? 0) < target
    }

    /// 只有动画保留收集记录；其他类型的记录（旧版本留下的）删掉。返回是否有改动。
    @discardableResult
    static func 清理(_ entries: inout [本地资料库条目]) -> Bool {
        var changed = false
        for index in entries.indices where entries[index].持有 != nil {
            let value = entries[index].类型 == .anime ? entries[index].持有?.整理后 : nil
            if value != entries[index].持有 {
                entries[index].持有 = value
                changed = true
            }
        }
        return changed
    }
}

/// 设置里“资料库”→“赛博仓鼠模式”：打开后可以在动画的资料库编辑页记录已下载哪些话。只支持动画。
/// 记录保存在 Paper账户中，所以没有登录 Paper账户时不能打开，退出登录后也不再显示。
nonisolated enum 赛博仓鼠模式 {
    static let 启用键 = "cyberHamsterMode.enabled"

    /// 收集进度只记录动画。
    static func 记录收集(_ type: 作品类型, 已登录Paper账户 loggedIn: Bool, defaults: UserDefaults = .standard) -> Bool {
        type == .anime && 已打开(已登录Paper账户: loggedIn, defaults: defaults)
    }

    static func 已打开(已登录Paper账户 loggedIn: Bool, defaults: UserDefaults = .standard) -> Bool {
        loggedIn && defaults.bool(forKey: 启用键)
    }
}
