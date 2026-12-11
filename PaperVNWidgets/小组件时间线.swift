import AppIntents
import SwiftUI
import WidgetKit

/// 小组件此刻能显示什么。
enum 小组件状态 {
    case 正常
    /// 紧急回避或家长控制生效，或者隐藏了这类内容：只显示 App 的名字。
    case 已隐藏
    /// 没有快照，或者快照里没有今天的数据：提示打开 App。
    case 需要更新
}

// MARK: - 今日生日

struct 生日条目: TimelineEntry {
    let date: Date
    var 状态 = 小组件状态.正常
    /// 今天过生日的角色；今天没有时是明天的。
    var 角色: [小组件生日] = []
    var 是明天 = false
    /// 小组件一次只放一个角色，不止一个时轮播：从第几个开始。
    var 偏移 = 0

    /// 从偏移处开始取最多 `count` 个。
    func 显示的角色(_ count: Int) -> [小组件生日] {
        guard !角色.isEmpty else { return [] }
        return (0..<min(count, 角色.count)).map { 角色[(偏移 + $0) % 角色.count] }
    }
}

struct 生日时间线: TimelineProvider {
    func placeholder(in context: Context) -> 生日条目 {
        生日条目(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (生日条目) -> Void) {
        Task {
            let timeline = await Self.生成(下载图片: !context.isPreview)
            completion(timeline.entries.first ?? 生日条目(date: Date()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<生日条目>) -> Void) {
        Task {
            completion(await Self.生成(下载图片: true))
        }
    }

    /// 多个角色过生日时，每个角色显示这么久再换下一个。
    private static let 轮播间隔: TimeInterval = 15 * 60

    private static func 生成(下载图片: Bool) async -> Timeline<生日条目> {
        let now = Date()
        let calendar = 小组件日历.日历
        let today = calendar.startOfDay(for: now)
        let tomorrow = 小组件日历.明天(now)
        // 过了零点换成新一天的角色
        let policy = TimelineReloadPolicy.after(tomorrow)

        guard let snapshot = 小组件存储.读取() else {
            return Timeline(entries: [生日条目(date: now, 状态: .需要更新)], policy: policy)
        }
        if snapshot.已隐藏 {
            return Timeline(entries: [生日条目(date: now, 状态: .已隐藏)], policy: policy)
        }
        guard snapshot.包含(today) else {
            return Timeline(entries: [生日条目(date: now, 状态: .需要更新)], policy: policy)
        }

        var characters = snapshot.生日(在: today)
        var isTomorrow = false
        if characters.isEmpty, snapshot.包含(tomorrow) {
            characters = snapshot.生日(在: tomorrow)
            isTomorrow = !characters.isEmpty
        }
        if 下载图片 {
            await 小组件图片.补齐(Array(characters.compactMap(\.图片).prefix(24)), 时限: 12)
        }

        // 不止一个角色时轮播：每隔一段时间换下一个，到零点为止。
        // 第几个按当天过了几段来算，中途重新生成时间线（例如打开过 App）不会跳回第一个。
        // 轻点“下一个”跳过的数量加在上面，之后照常轮播。
        let skipped = 生日手动切换.今天跳过(today)
        let slot = { (date: Date) in Int(date.timeIntervalSince(today) / Self.轮播间隔) + skipped }
        var dates = [now]
        if characters.count > 1 {
            var next = today.addingTimeInterval(Double(slot(now) + 1) * Self.轮播间隔)
            while next < tomorrow {
                dates.append(next)
                next = next.addingTimeInterval(Self.轮播间隔)
            }
        }
        let entries = dates.map { date in
            生日条目(date: date, 角色: characters, 是明天: isTomorrow, 偏移: slot(date))
        }
        return Timeline(entries: entries, policy: policy)
    }
}

/// 轻点小组件上的“下一个”换到下一个角色。跳过的数量按天记在 App Group 里，过了零点自动作废。
nonisolated enum 生日手动切换 {
    private static let 日期键 = "生日小组件跳过日期"
    private static let 数量键 = "生日小组件跳过数量"
    private static var 存储: UserDefaults? { UserDefaults(suiteName: 小组件存储.群组) }

    static func 今天跳过(_ today: Date) -> Int {
        guard let defaults = 存储, defaults.double(forKey: 日期键) == today.timeIntervalSinceReferenceDate else { return 0 }
        return defaults.integer(forKey: 数量键)
    }

    static func 跳过一个() {
        guard let defaults = 存储 else { return }
        let today = 小组件日历.日历.startOfDay(for: Date())
        let count = 今天跳过(today) + 1
        defaults.set(today.timeIntervalSinceReferenceDate, forKey: 日期键)
        defaults.set(count, forKey: 数量键)
    }
}

/// “今日生日”小组件上的“下一个”按钮。在扩展里运行，不打开 App；运行完系统会重新生成时间线。
struct PaperVNNextBirthdayIntent: AppIntent {
    static var title: LocalizedStringResource = "下一个角色"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        生日手动切换.跳过一个()
        return .result()
    }
}

// MARK: - 今日播出

struct PaperVNAiringWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "今日播出"
    static var description = IntentDescription("查看今天播出的动画与播出时间。")

    @Parameter(title: "只显示资料库中的作品", default: false)
    var libraryOnly: Bool
}

struct 放送条目: TimelineEntry {
    let date: Date
    var 状态 = 小组件状态.正常
    /// 今天的放送，按时间排列。
    var 放送: [小组件放送] = []
    var 仅资料库 = false

    /// 下一部要播出的是第几个；今天的都播完了为 nil。
    var 下一部: Int? {
        放送.firstIndex { $0.放送时间 > date }
    }

    /// 从下一部要播出的开始取 `count` 个；剩下的不够时往前补上已经播出的。
    func 显示的放送(_ count: Int) -> [小组件放送] {
        guard 放送.count > count else { return 放送 }
        let start = min(下一部 ?? 放送.count, 放送.count - count)
        return Array(放送[start..<(start + count)])
    }
}

struct 放送时间线: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> 放送条目 {
        放送条目(date: Date())
    }

    func snapshot(for configuration: PaperVNAiringWidgetIntent, in context: Context) async -> 放送条目 {
        await Self.生成(仅资料库: configuration.libraryOnly, 下载图片: !context.isPreview).entries.first
            ?? 放送条目(date: Date())
    }

    func timeline(for configuration: PaperVNAiringWidgetIntent, in context: Context) async -> Timeline<放送条目> {
        await Self.生成(仅资料库: configuration.libraryOnly, 下载图片: true)
    }

    private static func 生成(仅资料库 libraryOnly: Bool, 下载图片: Bool) async -> Timeline<放送条目> {
        let now = Date()
        let today = 小组件日历.日历.startOfDay(for: now)
        let tomorrow = 小组件日历.明天(now)
        let policy = TimelineReloadPolicy.after(tomorrow)
        func single(_ state: 小组件状态) -> Timeline<放送条目> {
            Timeline(entries: [放送条目(date: now, 状态: state, 仅资料库: libraryOnly)], policy: policy)
        }

        guard let snapshot = 小组件存储.读取() else { return single(.需要更新) }
        if snapshot.已隐藏 || !snapshot.显示放送 { return single(.已隐藏) }
        guard snapshot.放送已载入, snapshot.包含(today) else { return single(.需要更新) }

        let items = snapshot.放送(在: today).filter { !libraryOnly || $0.在资料库 }
        if 下载图片 {
            // 先下载还没播出的
            let upcoming = items.filter { $0.放送时间 > now } + items.filter { $0.放送时间 <= now }.reversed()
            await 小组件图片.补齐(upcoming.compactMap(\.封面), 时限: 12)
        }

        // 每到一部作品的放送时间换一次，标出新的“下一部”
        var dates = [now]
        for item in items where item.放送时间 > now && item.放送时间 != dates.last {
            dates.append(item.放送时间)
        }
        let entries = dates.map { 放送条目(date: $0, 放送: items, 仅资料库: libraryOnly) }
        return Timeline(entries: entries, policy: policy)
    }
}
