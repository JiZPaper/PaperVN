import Combine
import Foundation
import SwiftUI

/// Replay：每月和每年的回顾。服务器只下发“剧本”（配色和文案），统计全部在设备上用资料库和游玩路径计算，
/// 服务器读不到个人数据，开了高级数据保护也能用。Replay 免费，但没有 PaperVN Senkou 时只包含视觉小说。
///
/// 每月 1–7 日在 Today 显示上个月的报告，过了就收起；12 月不单独出月度，并入年度 Replay（尚未制作）。
/// 2027 年 1 月起才有（2026 年游玩路径 11 月才上线，数据太少）。
/// 剧本在 `/today/replay/monthly/<yyyy-MM>.json`（PaperVN服务/deploy/vps/replay，`deploy-replay.sh` 部署），读不到时用内置的配色和文案。

// MARK: - 月份

nonisolated struct Replay月份: Hashable, Comparable, Sendable, Identifiable {
    let 年: Int
    let 月: Int

    var id: String { 标识 }

    /// “2027-01”，剧本文件名与缓存都用它。
    var 标识: String { String(format: "%04d-%02d", 年, 月) }

    static let 首个月份 = Replay月份(年: 2027, 月: 1)
    /// 每月前几天显示上个月的报告。
    static let 窗口天数 = 7

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.年, lhs.月) < (rhs.年, rhs.月)
    }

    var 上个月: Replay月份 {
        月 == 1 ? .init(年: 年 - 1, 月: 12) : .init(年: 年, 月: 月 - 1)
    }

    init(年: Int, 月: Int) {
        self.年 = 年
        self.月 = 月
    }

    init?(标识 value: String) {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return nil }
        self.init(年: parts[0], 月: parts[1])
    }

    func 开始(_ calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: 年, month: 月, day: 1))
    }

    func 范围(_ calendar: Calendar) -> DateInterval? {
        guard let start = 开始(calendar),
              let end = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// 窗口期内返回要显示的月份（上个月），否则为 nil。12 月和 2027 年以前没有月度 Replay。
    static func 窗口月份(现在 now: Date, 日历 calendar: Calendar) -> Replay月份? {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day,
              day <= 窗口天数 else { return nil }
        let previous = Replay月份(年: year, 月: month).上个月
        guard previous.月 != 12, previous >= 首个月份 else { return nil }
        return previous
    }

    /// 本地化的“2027年1月”。
    func 标题(_ calendar: Calendar) -> String {
        guard let start = 开始(calendar) else { return 标识 }
        return 中西文间距.去除空格(start.formatted(.dateTime.year().month(.wide)))
    }

    /// 本地化的“1月”。
    func 月名(_ calendar: Calendar) -> String {
        guard let start = 开始(calendar) else { return 标识 }
        return 中西文间距.去除空格(start.formatted(.dateTime.month(.wide)))
    }
}

// MARK: - 剧本

/// 服务器每月下发的剧本：只有配色和文案，页面结构固定在 App 里。字段名与 PaperVN服务/deploy/vps/replay 里的文件一致。
nonisolated struct Replay剧本: Codable, Sendable, Equatable {
    nonisolated struct 配色: Codable, Sendable, Equatable {
        /// 背景渐变，从上到下，“#RRGGBB”。
        var background: [String]
        /// 数字、强调文字。
        var accent: String
        /// 正文。背景是深色时用白色，不随系统深浅模式翻转。
        var text: String
    }

    nonisolated struct 文案: Codable, Sendable, Equatable {
        /// 封面的一句话。
        var cover: String?
        /// 最后一页的一句话。
        var closing: String?
    }

    var formatVersion: Int
    var month: String
    var palette: 配色
    /// 键是语言代码（zh-Hans、zh-Hant、en、ja、ko、de、pl）。
    var copy: [String: 文案]?
    /// “cover”（默认）：背景改用本月最常玩、最常看作品封面的主色，每个人都不一样；“script”：固定用剧本的配色。
    var paletteSource: String?
    /// 画面风格：“streak”（默认，封面拖影+封面带+跑马数字）、“mesh”（流动渐变）。不认识的值按默认处理，
    /// 新风格要随 App 更新加入，服务器每期从已有的风格里选。
    var style: String?

    var 使用封面主色: Bool { paletteSource != "script" }

    static let 支持的格式版本 = 1

    /// 按 App 当前语言选文案，没有时用英文，再没有时为 nil（用内置文案）。
    func 当前文案(_ locale: Locale = .current) -> 文案? {
        guard let copy else { return nil }
        for key in Self.语言键(locale) {
            if let value = copy[key] { return value }
        }
        return copy["en"]
    }

    private static func 语言键(_ locale: Locale) -> [String] {
        let language = locale.language
        guard let code = language.languageCode?.identifier else { return [] }
        if code == "zh" {
            let script = language.script?.identifier
            let region = locale.region?.identifier
            return script == "Hant" || region == "TW" || region == "HK" || region == "MO" ? ["zh-Hant"] : ["zh-Hans"]
        }
        return [code]
    }

    /// 剧本读不到时按月份轮换的内置配色。
    static func 内置(_ month: Replay月份) -> Replay剧本 {
        let palettes = Replay图片中心.精选配色
        return .init(
            formatVersion: 支持的格式版本,
            month: month.标识,
            palette: palettes[(month.月 - 1) % palettes.count],
            copy: nil,
            paletteSource: nil
        )
    }
}

extension Replay剧本.配色 {
    var 背景颜色: [Color] {
        let colors = background.compactMap(Color.init(Replay十六进制:))
        return colors.isEmpty ? [.black] : colors
    }

    var 强调颜色: Color { Color(Replay十六进制: accent) ?? .yellow }
    var 文字颜色: Color { Color(Replay十六进制: text) ?? .white }
}

extension Color {
    nonisolated init?(Replay十六进制 value: String) {
        var text = value.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let number = UInt32(text, radix: 16) else { return nil }
        self.init(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }
}

// MARK: - 报告

/// 一个月的统计，全部在设备上计算。
nonisolated struct Replay月度报告: Sendable {
    nonisolated struct 类型计数: Identifiable, Hashable, Sendable {
        let 类型: 作品类型
        let 添加: Int
        let 完成: Int
        var id: 作品类型 { 类型 }
    }

    nonisolated struct 游玩排行项: Identifiable, Hashable, Sendable {
        /// VNDB ID，例如 v17。
        let vn: String
        let 秒数: TimeInterval
        var id: String { vn }
    }

    /// 动画看了几话、漫画与轻小说读了几话几卷（按更改历史里进度的前后差值，回退会抵消）。
    nonisolated struct 进度项: Identifiable, Hashable, Sendable {
        let 作品: String
        let 类型: 作品类型
        let 标题: String
        let 话: Int
        let 卷: Int
        var id: String { 作品 }
    }

    nonisolated struct 类型进度: Identifiable, Hashable, Sendable {
        let 类型: 作品类型
        let 话: Int
        let 卷: Int
        let 作品数: Int
        var id: 作品类型 { 类型 }
    }

    /// 日历里的一天：游玩时长和资料库更新次数。
    nonisolated struct 每日活动: Identifiable, Hashable, Sendable {
        let 日: Int
        let 秒数: TimeInterval
        let 更新: Int
        var id: Int { 日 }
        var 有活动: Bool { 秒数 >= 60 || 更新 > 0 }
        /// 0–1，颜色深浅：一小时游玩约等于两次更新。
        var 强度: Double { min(1, 秒数 / 7200 + Double(更新) * 0.25) }
    }

    nonisolated struct 评分统计: Hashable, Sendable {
        /// 10–100。
        let 平均: Double
        let 数量: Int
        let 最高作品: String
        let 最高标题: String
        let 最高分: Int
    }

    let 月份: Replay月份
    /// 有 PaperVN Senkou：包含动画、漫画、轻小说；否则只有视觉小说。
    let 包含全部类型: Bool
    let 计数: [类型计数]
    /// 本月加入资料库的作品，早的在前。
    let 添加: [本地资料库条目]
    /// 本月完成的作品，早的在前。
    let 完成: [本地资料库条目]
    let 游玩秒数: TimeInterval
    let 上月游玩秒数: TimeInterval
    /// 玩得最久的视觉小说，最多三部。
    let 最常玩: [游玩排行项]
    var 进度: [类型进度] = []
    /// 看得最多的动画，最多三部。
    var 最常看: [进度项] = []
    /// 读得最多的漫画与轻小说，最多三部。
    var 最常读: [进度项] = []
    var 每日: [每日活动] = []
    var 评分: 评分统计?
    /// 各类型这个月投入的作品数（玩过、看过、读过、完成或更新过），用于类型分布。
    var 类型分布: [类型计数] = []

    var 添加总数: Int { 添加.count }
    var 完成总数: Int { 完成.count }
    var 活跃天数: Int { 每日.count(where: \.有活动) }
    var 游玩天数: Int { 每日.count { $0.秒数 >= 60 } }

    func 进度(_ type: 作品类型) -> 类型进度? { 进度.first { $0.类型 == type } }

    /// 这个月什么都没有时不显示 Replay。
    var 有内容: Bool { !添加.isEmpty || !完成.isEmpty || 游玩秒数 > 0 || !进度.isEmpty }

    /// 和上个月相比的变化（0.25 = 多了 25%）；上个月没有玩时为 nil。
    var 时长变化: Double? {
        guard 上月游玩秒数 > 0 else { return nil }
        return 游玩秒数 / 上月游玩秒数 - 1
    }

    static func 计算(
        月份 month: Replay月份,
        条目 entries: [本地资料库条目],
        时间段 sessions: [游玩时间段],
        按天 days: [按天游玩记录],
        事件 events: [资料库历史事件] = [],
        包含全部类型 allTypes: Bool,
        日历 calendar: Calendar
    ) -> Replay月度报告 {
        let visible = entries.filter { allTypes || $0.类型 == .visualNovel }
        let range = month.范围(calendar)
        let added = visible
            .filter { entry in
                guard let range, let date = entry.加入时间 else { return false }
                return date >= range.start && date < range.end
            }
            .sorted { ($0.加入时间 ?? .distantPast) < ($1.加入时间 ?? .distantPast) }
        // 完成日期是“2027-01-15”，只写了年月的（“2027-01”）也算
        let finished = visible
            .filter { $0.状态 == .completed && $0.完成日期?.hasPrefix(month.标识) == true }
            .sorted { ($0.完成日期 ?? "") < ($1.完成日期 ?? "") }

        let counts = 作品类型.allCases.compactMap { type -> 类型计数? in
            let a = added.count { $0.类型 == type }
            let f = finished.count { $0.类型 == type }
            return a + f > 0 ? .init(类型: type, 添加: a, 完成: f) : nil
        }

        var seconds: TimeInterval = 0
        var previousSeconds: TimeInterval = 0
        var top: [游玩排行项] = []
        var daily: [每日活动] = []
        let usable = events.filter { event in
            (allTypes || event.type == .visualNovel) && event.bulk != true
                && range.map { event.time >= $0.start && event.time < $0.end } ?? false
        }
        if let range {
            seconds = 游玩路径统计.总秒数(sessions, 按天: days, 范围: range, 日历: calendar)
            if let previous = month.上个月.范围(calendar) {
                previousSeconds = 游玩路径统计.总秒数(sessions, 按天: days, 范围: previous, 日历: calendar)
            }
            top = 游玩路径统计.作品排行(sessions, 按天: days, 范围: range, 日历: calendar)
                .prefix(3)
                .map { .init(vn: $0.vn, 秒数: $0.秒数) }
            let buckets = 游玩路径统计.分桶(sessions, 按天: days, 范围: range, 单位: .day, 日历: calendar)
            let updates = Dictionary(grouping: usable.filter { $0.time >= range.start && $0.time < range.end }) {
                calendar.component(.day, from: $0.time)
            }
            daily = buckets.enumerated().map { index, bucket in
                .init(日: index + 1, 秒数: bucket.秒数, 更新: updates[index + 1]?.count ?? 0)
            }
        }

        // 进度：每部作品本月各次更改的差值相加，回退抵消；新加入的作品不算（加入时的进度不是这个月看的）
        let titles = Dictionary(entries.map { ($0.id, $0.标题) }, uniquingKeysWith: { first, _ in first })
        var perWork: [String: (类型: 作品类型, 标题: String, 话: Int, 卷: Int)] = [:]
        for event in usable where event.type != .visualNovel {
            guard let before = event.before, let after = event.after else { continue }
            let chapters = (after.progress ?? before.progress ?? 0) - (before.progress ?? 0)
            let volumes = (after.volumes ?? before.volumes ?? 0) - (before.volumes ?? 0)
            guard chapters != 0 || volumes != 0 else { continue }
            var item = perWork[event.work] ?? (event.type, titles[event.work] ?? event.title ?? "", 0, 0)
            item.话 += chapters
            item.卷 += volumes
            perWork[event.work] = item
        }
        let progressItems = perWork
            .map { 进度项(作品: $0.key, 类型: $0.value.类型, 标题: $0.value.标题, 话: max(0, $0.value.话), 卷: max(0, $0.value.卷)) }
            .filter { $0.话 > 0 || $0.卷 > 0 }
        let progress = 作品类型.allCases.compactMap { type -> 类型进度? in
            let items = progressItems.filter { $0.类型 == type }
            guard !items.isEmpty else { return nil }
            return .init(类型: type, 话: items.reduce(0) { $0 + $1.话 }, 卷: items.reduce(0) { $0 + $1.卷 }, 作品数: items.count)
        }
        let ranked = progressItems.sorted { ($0.话, $0.卷, $1.标题) > ($1.话, $1.卷, $0.标题) }

        // 评分：本月给出或改过的评分，每部作品取最后一次
        var scores: [String: (分: Int, 标题: String)] = [:]
        for event in usable {
            guard let score = event.after?.score, event.before?.score != score else { continue }
            scores[event.work] = (score, titles[event.work] ?? event.title ?? "")
        }
        let rating = scores.max { ($0.value.分, $1.key) < ($1.value.分, $0.key) }.map { best in
            评分统计(
                平均: Double(scores.values.reduce(0) { $0 + $1.分 }) / Double(scores.count),
                数量: scores.count, 最高作品: best.key, 最高标题: best.value.标题, 最高分: best.value.分
            )
        }

        var active: [作品类型: Set<String>] = [:]
        if let range {
            for item in 游玩路径统计.作品排行(sessions, 按天: days, 范围: range, 日历: calendar) {
                active[.visualNovel, default: []].insert("vn:\(item.vn)")
            }
        }
        for event in usable { active[event.type, default: []].insert(event.work) }
        for entry in finished { active[entry.类型, default: []].insert(entry.id) }
        let distribution = 作品类型.allCases.compactMap { type -> 类型计数? in
            guard let count = active[type]?.count, count > 0 else { return nil }
            return .init(类型: type, 添加: count, 完成: 0)
        }

        return .init(
            月份: month,
            包含全部类型: allTypes,
            计数: counts,
            添加: added,
            完成: finished,
            游玩秒数: seconds,
            上月游玩秒数: previousSeconds,
            最常玩: top,
            进度: progress,
            最常看: Array(ranked.filter { $0.类型 == .anime }.prefix(3)),
            最常读: Array(ranked.filter { $0.类型 == .manga || $0.类型 == .lightNovel }.prefix(3)),
            每日: daily,
            评分: rating,
            类型分布: distribution
        )
    }
}

// MARK: - 中心

/// 管理 Today 上的月度 Replay：判断窗口期、读取剧本、计算报告。
@MainActor
final class Replay中心: ObservableObject {
    static let shared = Replay中心()

    @Published private(set) var 剧本: Replay剧本?
    @Published private(set) var 剧本月份: Replay月份?

    private static let 剧本基础地址 = URL(string: "https://papervn.jizpaper.com/today/replay/monthly/")!
    private static let 已看过键 = "replayMonthlySeen"

    private init() {}

    /// 现在要在 Today 上显示的月份。Debug 版本默认显示首个月份（示例数据）；带 `-ReplayRealData` 时不在窗口期也显示本月。
    func 窗口月份(现在 now: Date = .now, 日历 calendar: Calendar = .current) -> Replay月份? {
        #if DEBUG
        if Self.使用示例 { return .首个月份 }
        if let value = UserDefaults.standard.string(forKey: "ReplayMonth"), let month = Replay月份(标识: value) {
            return month
        }
        // 正式推出（2027 年）前先在 Debug 版本里放出入口：不在窗口期时显示本月到目前为止的报告，用自己的真实数据试看。
        if let month = Replay月份.窗口月份(现在: now, 日历: calendar) { return month }
        let parts = calendar.dateComponents([.year, .month], from: now)
        if let year = parts.year, let month = parts.month { return Replay月份(年: year, 月: month) }
        #endif
        return Replay月份.窗口月份(现在: now, 日历: calendar)
    }

    /// 这个月的 Replay 看过了：Today 上的卡片换成较小的样式（仍在窗口期内显示，可以再看）。
    func 已看过(_ month: Replay月份) -> Bool {
        (UserDefaults.standard.stringArray(forKey: Self.已看过键) ?? []).contains(month.标识)
    }

    func 记下已看过(_ month: Replay月份) {
        var values = UserDefaults.standard.stringArray(forKey: Self.已看过键) ?? []
        guard !values.contains(month.标识) else { return }
        values.append(month.标识)
        UserDefaults.standard.set(Array(values.suffix(24)), forKey: Self.已看过键)
        objectWillChange.send()
    }

    func 当前剧本(_ month: Replay月份) -> Replay剧本 {
        if 剧本月份 == month, let 剧本 { return 剧本 }
        return Self.缓存剧本(month) ?? .内置(month)
    }

    /// 读取剧本：先用缓存，再从服务器更新。失败时保留缓存或内置配色。
    func 载入剧本(_ month: Replay月份) async {
        if 剧本月份 != month {
            剧本 = Self.缓存剧本(month)
            剧本月份 = month
        }
        let url = Self.剧本基础地址.appending(path: "\(month.标识).json")
        var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let value = try? JSONDecoder().decode(Replay剧本.self, from: data),
              value.formatVersion <= Replay剧本.支持的格式版本,
              value.month == month.标识 else { return }
        guard 剧本月份 == month else { return }
        剧本 = value
        try? FileManager.default.createDirectory(at: Self.缓存目录, withIntermediateDirectories: true)
        try? data.write(to: Self.缓存地址(month), options: .atomic)
    }

    func 报告(_ month: Replay月份, 包含全部类型: Bool, 日历 calendar: Calendar = .current) -> Replay月度报告 {
        #if DEBUG
        if Self.使用示例 { return Self.示例报告(month, 包含全部类型: 包含全部类型, 日历: calendar) }
        #endif
        let history = 游玩路径中心.shared
        var events: [资料库历史事件] = []
        if let owner = 本地资料库.shared.所有者, let range = month.范围(calendar) {
            events = 资料库更改历史.shared.事件(owner: owner, 范围: range)
        }
        return Replay月度报告.计算(
            月份: month,
            条目: 本地资料库.shared.条目,
            时间段: history.时间段,
            按天: history.按天,
            事件: events,
            包含全部类型: 包含全部类型,
            日历: calendar
        )
    }

    private static var 缓存目录: URL {
        URL.cachesDirectory.appending(path: "Replay", directoryHint: .isDirectory)
    }

    private static func 缓存地址(_ month: Replay月份) -> URL {
        缓存目录.appending(path: "monthly-\(month.标识).json")
    }

    private static func 缓存剧本(_ month: Replay月份) -> Replay剧本? {
        guard let data = try? Data(contentsOf: 缓存地址(month)),
              let value = try? JSONDecoder().decode(Replay剧本.self, from: data),
              value.month == month.标识 else { return nil }
        return value
    }

    /// Replay 的入口总开关。关着时所有版本（包括 Debug）都不显示任何 Replay 入口；代码与服务器剧本保留。
    /// 2026-11-12 起暂时隐藏，重新设计后再打开。
    static let 入口开放 = false

    #if DEBUG
    /// 正式推出前，Debug 版本默认用固定的示例数据预览（真实数据太少）；带 `-ReplayRealData` 启动参数时改用自己的数据。
    static var 使用示例: Bool { !ProcessInfo.processInfo.arguments.contains("-ReplayRealData") }
    #else
    static let 使用示例 = false
    #endif

    #if DEBUG

    /// 示例报告：几部视觉小说、动画和漫画，配上游玩时间与更改历史（只在 Debug 版本使用）。
    private static func 示例报告(_ month: Replay月份, 包含全部类型 allTypes: Bool, 日历 calendar: Calendar) -> Replay月度报告 {
        let start = month.开始(calendar) ?? .now
        func day(_ value: Int, _ hour: Int = 20) -> Date {
            calendar.date(byAdding: .hour, value: (value - 1) * 24 + hour, to: start) ?? start
        }
        func entry(_ id: String, _ type: 作品类型, _ title: String, vndb: String? = nil, mal: String? = nil,
                   cover: String? = nil, added: Int?, finished: Int? = nil, score: Int? = nil) -> 本地资料库条目 {
            var ids: [资料库平台: String] = [:]
            if let vndb { ids[.vndb] = vndb }
            if let mal { ids[.myAnimeList] = mal }
            var value = 本地资料库条目(id: id, 类型: type, 平台ID: ids, 标题: title, 加入时间: added.map { day($0) })
            if let finished {
                value.状态 = .completed
                value.完成日期 = String(format: "%@-%02d", month.标识, finished)
            }
            value.评分 = score
            value.封面地址 = cover
            return value
        }
        let entries = [
            entry("vn:v17", .visualNovel, "Ever17 -the out of infinity-", vndb: "v17", added: 2, finished: 18, score: 90),
            entry("vn:v2002", .visualNovel, "STEINS;GATE", vndb: "v2002", added: 5, finished: 27, score: 95),
            entry("vn:v11", .visualNovel, "Fate/stay night", vndb: "v11", added: 9),
            entry("vn:v4", .visualNovel, "CLANNAD", vndb: "v4", added: 13, finished: 30, score: 88),
            entry("vn:v7", .visualNovel, "月姫", vndb: "v7", added: 24),
            entry("mal-anime:9253", .anime, "Steins;Gate", mal: "9253",
                  cover: "https://cdn.myanimelist.net/images/anime/1935/127974.jpg", added: 3, finished: 21, score: 92),
            entry("mal-anime:5114", .anime, "Fullmetal Alchemist: Brotherhood", mal: "5114",
                  cover: "https://cdn.myanimelist.net/images/anime/1208/94745.jpg", added: 1),
            entry("mal-manga:2", .manga, "Berserk", mal: "2",
                  cover: "https://cdn.myanimelist.net/images/manga/1/157897.jpg", added: 12),
        ]
        func event(_ work: String, _ type: 作品类型, _ title: String, _ when: Int, from: Int, to: Int, score: Int? = nil) -> 资料库历史事件 {
            .init(id: UUID(), time: day(when), work: work, type: type, title: title, reason: nil, bulk: nil,
                  before: .init(status: .inProgress, progress: from),
                  after: .init(status: .inProgress, progress: to, score: score))
        }
        let events = [
            event("mal-anime:9253", .anime, "Steins;Gate", 4, from: 0, to: 8),
            event("mal-anime:9253", .anime, "Steins;Gate", 11, from: 8, to: 18),
            event("mal-anime:9253", .anime, "Steins;Gate", 21, from: 18, to: 24, score: 92),
            event("mal-anime:5114", .anime, "Fullmetal Alchemist: Brotherhood", 14, from: 20, to: 31),
            event("mal-manga:2", .manga, "Berserk", 16, from: 0, to: 42),
            event("vn:v17", .visualNovel, "Ever17 -the out of infinity-", 18, from: 0, to: 0, score: 90),
            event("vn:v2002", .visualNovel, "STEINS;GATE", 27, from: 0, to: 0, score: 95),
        ]
        let client = 游玩时间段.来源(id: "sample", name: "Sample")
        var sessions: [游玩时间段] = []
        for value in 1...28 where value % 3 != 0 {
            let vn = value < 12 ? "v17" : value < 20 ? (value % 2 == 0 ? "v4" : "v17") : ["v2002", "v11", "v7", "v2002"][value % 4]
            let begin = day(value, 20)
            sessions.append(.init(id: UUID().uuidString, vn: vn, startedAt: begin,
                                  endedAt: begin.addingTimeInterval(TimeInterval(1800 + value * 397 % 7200)), client: client))
        }
        let previous = day(-10)
        sessions.append(.init(id: UUID().uuidString, vn: "v17", startedAt: previous, endedAt: previous.addingTimeInterval(20 * 3600), client: client))
        return Replay月度报告.计算(
            月份: month, 条目: entries, 时间段: sessions, 按天: [], 事件: events,
            包含全部类型: allTypes, 日历: calendar
        )
    }
    #endif
}
