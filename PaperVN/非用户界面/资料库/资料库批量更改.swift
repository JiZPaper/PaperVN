import Foundation

/// 资料库批量编辑：每一项默认不更改，只把用户选过的项目写进所选的每一部作品。
/// 规则和单部作品的编辑页一致：状态改为观看中、已观看时按设置自动填写还没有的日期，改为已观看时进度补满。
struct 资料库批量更改: Equatable {
    enum 日期更改: Hashable {
        case 不更改
        case 设为(Date)
        case 清除
    }

    /// 进度、已下载话数的批量操作：先按 `基准` 全部清空、全部看完（下载），再给每部作品各加减 `偏移` 话。
    struct 数量更改: Hashable {
        enum 基准值: Hashable { case 原值, 清空, 全部 }
        var 基准 = 基准值.原值
        var 偏移 = 0

        var 有更改: Bool { 基准 != .原值 || 偏移 != 0 }
    }

    var 状态: 资料库状态?
    /// nil 不更改，0 清除评分，1–10。
    var 评分: Int?
    var 开始日期 = 日期更改.不更改
    var 完成日期 = 日期更改.不更改
    /// 看（读）到第几话。视觉小说没有。
    var 进度: 数量更改?
    /// 赛博仓鼠模式（只用于动画）：已下载的话。
    var 已下载: 数量更改?

    var 有更改: Bool {
        状态 != nil || 评分 != nil || 开始日期 != .不更改 || 完成日期 != .不更改
            || 进度?.有更改 == true || 已下载?.有更改 == true
    }

    func 应用(到 entry: 本地资料库条目, 自动填写开始日期: Bool, 自动填写结束日期: Bool, 今天: Date = .now) -> 本地资料库条目 {
        var entry = entry
        let today = Self.日期文本(Calendar.current.startOfDay(for: 今天))
        if let status = 状态, status != entry.状态 {
            entry.状态 = status
            if 自动填写开始日期, 开始日期 == .不更改, status == .inProgress || status == .completed, entry.开始日期 == nil {
                entry.开始日期 = today
            }
            if 自动填写结束日期, 完成日期 == .不更改, status == .completed, entry.完成日期 == nil {
                entry.完成日期 = today
            }
            // 看完时进度补满
            if status == .completed, entry.类型 != .visualNovel {
                if let total = entry.总数, (entry.进度 ?? 0) < total { entry.进度 = total }
                if entry.类型 != .anime, let total = entry.总卷数, (entry.卷数 ?? 0) < total { entry.卷数 = total }
            }
        }
        if let 进度, 进度.有更改, entry.类型 != .visualNovel {
            var value = entry.进度 ?? 0
            switch 进度.基准 {
            case .原值: break
            case .清空: value = 0
            // 不知道总话数时没法看完，保持原样
            case .全部: value = entry.总数 ?? value
            }
            entry.进度 = min(max(value + 进度.偏移, 0), entry.总数 ?? Int.max)
        }
        if let 评分 { entry.评分 = 评分 == 0 ? nil : 评分 * 10 }
        switch 开始日期 {
        case .不更改: break
        case let .设为(date): entry.开始日期 = Self.日期文本(date)
        case .清除: entry.开始日期 = nil
        }
        switch 完成日期 {
        case .不更改: break
        case let .设为(date): entry.完成日期 = Self.日期文本(date)
        case .清除: entry.完成日期 = nil
        }
        if let 已下载, 已下载.有更改, entry.类型 == .anime {
            var numbers = entry.持有?.话 ?? 编号集合()
            // 不知道总话数时按看到第几话
            let total = entry.总数 ?? entry.进度 ?? 0
            switch 已下载.基准 {
            case .原值: break
            case .清空: numbers = 编号集合()
            case .全部: if total > 0 { numbers = 编号集合(1...total) }
            }
            if 已下载.偏移 > 0 {
                // 依次补上最前面还没下载的话
                var next = 1
                for _ in 0..<已下载.偏移 {
                    while numbers.包含(next) { next += 1 }
                    guard next <= (entry.总数 ?? 编号集合.上限) else { break }
                    numbers.切换(next)
                }
            } else {
                // 去掉最后面的几话
                for _ in 0..<(-已下载.偏移) {
                    guard let last = numbers.最大 else { break }
                    numbers.切换(last)
                }
            }
            entry.持有 = 资源持有记录(话: numbers).整理后
        }
        if entry.类型 == .visualNovel { entry.更新VNDB记录() }
        return entry
    }

    /// 与编辑页面相同的格式（yyyy-MM-dd，公历）。
    static func 日期文本(_ date: Date) -> String {
        日期格式.string(from: date)
    }

    private static let 日期格式: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

extension 本地资料库条目 {
    /// 视觉小说：把状态、评分、日期写回 `vndb`（资料库列表按它显示）。状态以外的标签保留，标签名称沿用原来的。
    mutating func 更新VNDB记录() {
        guard let item = vndb else { return }
        var ids = Set((item.labels ?? []).map(\.id).filter { !(1...5).contains($0) && $0 != 7 })
        if let id = 状态?.用户列表筛选.labelID { ids.insert(id) }
        if 评分 != nil { ids.insert(7) }
        let names = Dictionary((item.labels ?? []).map { ($0.id, $0.label) }, uniquingKeysWith: { first, _ in first })
        vndb = 用户列表项目(
            id: item.id,
            added: item.added,
            lastmod: Int(Date.now.timeIntervalSince1970),
            vote: 评分,
            started: 开始日期,
            finished: 完成日期,
            notes: 备注,
            labels: ids.sorted().map { 用户列表项目.用户列表标签(id: $0, label: names[$0] ?? 本地资料库.默认标签名称[$0] ?? "") },
            releases: item.releases,
            vn: item.vn
        )
    }
}
