import Combine
import Foundation
import WidgetKit

/// 把小组件要显示的内容写进 App Group：今天起一周里，资料库角色的生日（与 Today 的今日生日相同）和动画的放送（与 Today 的放送表相同）。
///
/// 小组件不读资料库和设置，标题、名字按这里的语言设置选好再写入。
/// 小组件上没有逐张点按解除模糊的机会：受限制的图片不写入；紧急回避与家长控制生效时什么都不写，小组件只显示 App 的名字。
/// 一周之内不打开 App，小组件也能每天换成当天的内容；再久就提示打开 App。
@MainActor
final class 小组件数据同步 {
    static let shared = 小组件数据同步()

    private var 已启动 = false
    private var 观察者: Set<AnyCancellable> = []
    private var 同步任务: Task<Void, Never>?

    private static let 玩过的状态: Set<资料库状态> = [.completed, .inProgress, .onHold, .dropped]
    private static let 每次最多编号 = 100
    /// 下一周那部分放送的有效期。
    private static let 延伸有效期: TimeInterval = 6 * 60 * 60

    private init() {}

    /// 资料库的所有者确定之后调用。
    func 资料库所有者已确定() {
        guard !已启动 else { return }
        已启动 = true
        let library = 本地资料库.shared
        let settings = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification, object: UserDefaults.standard)
            .receive(on: RunLoop.main)
            .map { _ in Self.设置快照() }
            .removeDuplicates()
            .dropFirst()
            .map { _ in () }
        library.$修订号.map { _ in () }
            .merge(with: library.$已载入.map { _ in () })
            .merge(with: 家长控制中心.shared.$hasActiveParentalControls.map { _ in () })
            .merge(with: PaperVNSenkou中心.shared.$已解锁.map { _ in () })
            .merge(with: Today放送表模型.shared.$放送.map { _ in () })
            .merge(with: settings)
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak self] in self?.安排同步() }
            .store(in: &观察者)
    }

    /// 回到前台时也调用：过了一天要往后补一天，后台设置的作品标题也在这时生效。
    func 安排同步() {
        guard 已启动 else { return }
        let previous = 同步任务
        previous?.cancel()
        同步任务 = Task { [weak self] in
            await previous?.value
            await self?.同步()
        }
    }

    /// 影响写入内容的设置。
    private static func 设置快照() -> [String] {
        let defaults = UserDefaults.standard
        return [
            紧急回避设置.会话进行中键, "preferredTitleLang", "fallbackTitleLang", "allowUnofficialTitles", "staffNameLang",
            "contentFilterEnabled", "sexualThreshold", "violenceThreshold", "filterMode",
        ].map { String(describing: defaults.object(forKey: $0)) }
    }

    // MARK: - 同步

    private func 同步() async {
        guard 小组件存储.目录 != nil else { return }
        let calendar = 小组件日历.日历
        let today = calendar.startOfDay(for: Date())

        if 紧急回避设置.会话正在进行() || 家长控制中心.shared.hasActiveParentalControls {
            小组件图片.清空()
            写入(小组件快照(已隐藏: true, 开始日: today))
            return
        }

        let library = 本地资料库.shared
        guard library.已载入, !library.载入失败 else { return }
        let entries = library.条目
        // 隐藏延迟免费功能时只有视觉小说，和 Today 相同
        let showsOthers = !PaperVNSenkou中心.shared.隐藏延迟免费功能

        var snapshot = 小组件快照(开始日: today, 显示放送: showsOthers)
        snapshot.生日 = await 生日(entries, 开始: today, 含其他类型: showsOthers)
        guard !Task.isCancelled else { return }
        if showsOthers {
            (snapshot.放送, snapshot.放送已载入) = await 放送(entries, 开始: today)
        }
        guard !Task.isCancelled else { return }

        // 今明两天的图片先存好，其余的由小组件到那一天再下载
        let tomorrow = 小组件日历.明天(today)
        let soon = (snapshot.生日(在: today) + snapshot.生日(在: tomorrow)).compactMap(\.图片)
            + (snapshot.放送(在: today) + snapshot.放送(在: tomorrow)).compactMap(\.封面)
        await 小组件图片.补齐(soon, 时限: 60)
        guard !Task.isCancelled else { return }
        小组件图片.清理(保留: snapshot.图片地址)
        写入(snapshot)
    }

    /// 内容没变时不让系统重新生成时间线（系统对小组件的刷新次数有限额）。
    private func 写入(_ snapshot: 小组件快照) {
        if let old = 小组件存储.读取(), old.内容相同(snapshot) { return }
        guard 小组件存储.写入(snapshot) else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - 生日

    private func 生日(_ entries: [本地资料库条目], 开始 today: Date, 含其他类型: Bool) async -> [小组件生日] {
        let calendar = 小组件日历.日历
        let dates: [(month: Int, day: Int)] = (0..<小组件快照.天数).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: today).map {
                (calendar.component(.month, from: $0), calendar.component(.day, from: $0))
            }
        }
        let played = entries.filter { $0.状态.map(Self.玩过的状态.contains) == true }
        let vnIDs = played.filter { $0.类型 == .visualNovel }.compactMap { $0.vndb?.id ?? $0.平台ID[.vndb] }
        let works = 含其他类型 ? played.filter { $0.类型 != .visualNovel } : []

        let defaults = UserDefaults.standard
        let nameLanguage = defaults.string(forKey: App设置键.staffNameLang).flatMap(制作人员语言.init) ?? .romaji
        func item(_ character: Today生日角色, 月 month: Int, 日 day: Int) -> 小组件生日 {
            let restricted = 内容安全限制判定.图片需要限制(
                sexual: character.图片色情,
                violence: character.图片暴力,
                enabled: defaults.bool(forKey: App设置键.contentFilterEnabled),
                sexualThreshold: defaults.object(forKey: App设置键.sexualThreshold) as? Double ?? 0.8,
                violenceThreshold: defaults.object(forKey: App设置键.violenceThreshold) as? Double ?? 1,
                mode: defaults.string(forKey: App设置键.filterMode).flatMap(内容过滤模式.init) ?? .both
            )
            return 小组件生日(
                id: character.id,
                名字: 人物名称工具.显示名称(name: character.名字, original: character.原名, 偏好: nameLanguage),
                名字是日语: nameLanguage == .original,
                作品: Self.作品标题(character),
                图片: restricted ? nil : character.图片,
                月: month,
                日: day,
                链接: Self.链接(character)
            )
        }

        var result: [小组件生日] = []
        var seen: Set<String> = []
        for start in stride(from: 0, to: vnIDs.count, by: Self.每次最多编号) {
            let chunk = Array(vnIDs[start..<min(vnIDs.count, start + Self.每次最多编号)])
            let characters = (try? await VNDB探索服务.shared.生日角色(日期: dates, 视觉小说: chunk)) ?? []
            for character in characters where seen.insert(character.id).inserted {
                guard let month = character.birthday?.first, let day = character.birthday?.dropFirst().first else { continue }
                result.append(item(.vndb(character), 月: month, 日: day))
            }
        }
        for (character, month, day) in await Today作品角色生日表.shared.生日(works, 日期: dates) {
            result.append(item(character, 月: month, 日: day))
        }
        return result
    }

    private static func 标题设置() -> (偏好: 标题语言, 回退: 标题语言, 允许非官方: Bool) {
        let defaults = UserDefaults.standard
        return (
            defaults.string(forKey: App设置键.preferredTitleLang).flatMap(标题语言.init) ?? .original,
            defaults.string(forKey: App设置键.fallbackTitleLang).flatMap(标题语言.init) ?? .original,
            defaults.bool(forKey: App设置键.allowUnofficialTitles)
        )
    }

    private static func 作品标题(_ character: Today生日角色) -> String? {
        let settings = 标题设置()
        switch character.来源 {
        case let .视觉小说(item):
            guard let vn = item.visualNovels?.first(where: { ($0.spoiler ?? 0) == 0 }) ?? item.visualNovels?.first else {
                return nil
            }
            let titles = vn.titles?.map {
                用户多语言标题(lang: $0.lang, title: $0.title, latin: $0.latin, official: $0.official ?? false, main: $0.main ?? false)
            }
            return 标题工具.获取主标题(
                titles: 作品标题覆盖.shared.应用(titles, 作品键: 本地资料库条目.视觉小说ID(vn.id), 类型: .visualNovel),
                defaultTitle: vn.title,
                偏好: settings.偏好,
                回退: settings.回退,
                允许非官方: settings.允许非官方
            ).text
        case let .作品(work):
            return 标题(work, 作品键: work.作品键).text
        }
    }

    private static func 标题(_ work: 作品搜索结果, 作品键 key: String) -> 标题工具.标题结果 {
        let settings = 标题设置()
        return 标题工具.获取主标题(
            titles: 作品标题覆盖.shared.应用(work.多语言标题, 作品键: key, 类型: work.类型),
            defaultTitle: work.标题,
            偏好: settings.偏好,
            回退: settings.回退,
            允许非官方: settings.允许非官方
        )
    }

    private static func 链接(_ character: Today生日角色) -> String? {
        switch character.来源 {
        case let .视觉小说(item): "\(PaperVNURLRoute.scheme)://character/\(item.id)"
        case let .作品(work): PaperVNURLRoute.作品地址(work, 标题: 标题(work, 作品键: work.作品键).text)
        }
    }

    // MARK: - 放送

    /// 今天起一周的放送。这一周的部分用 Today 的放送表，跨到下一周的部分另外读取。
    private func 放送(_ entries: [本地资料库条目], 开始 today: Date) async -> (放送: [小组件放送], 已载入: Bool) {
        let calendar = 小组件日历.日历
        guard let end = calendar.date(byAdding: .day, value: 小组件快照.天数, to: today) else { return ([], false) }
        let schedule = Today放送表模型.shared
        await schedule.载入()
        guard schedule.已载入, schedule.错误信息 == nil || !schedule.放送.isEmpty else { return ([], false) }

        var items = schedule.放送
        let weekEnd = Today放送表模型.本周().end
        if end > weekEnd {
            items += await 延伸放送(DateInterval(start: weekEnd, end: end))
        }

        let index = Today资料库动画索引(entries)
        var seen: Set<Int> = []
        let result = items
            .filter { $0.放送时间 >= today && $0.放送时间 < end && seen.insert($0.id).inserted }
            .sorted { $0.放送时间 < $1.放送时间 }
            .compactMap { item -> 小组件放送? in
                let entry = index.查找(item)
                // 和放送表一样：只列出有一定人气的作品，资料库里的不受限制
                guard item.默认显示 || entry != nil else { return nil }
                let title = Self.标题(item.作品, 作品键: item.作品键)
                return 小组件放送(
                    id: item.id,
                    标题: title.text,
                    标题是日语: title.isJapanese,
                    封面: item.作品.封面,
                    话数: item.话数,
                    放送时间: item.放送时间,
                    在资料库: entry != nil,
                    状态: entry?.状态?.localizedTitle(for: .anime),
                    链接: PaperVNURLRoute.作品地址(item.作品, 标题: title.text)
                )
            }
        return (result, true)
    }

    private struct 延伸缓存: Codable {
        let 区间: DateInterval
        let 保存时间: Date
        let 放送: [Today放送]
    }

    private static var 延伸缓存地址: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("小组件延伸放送.json")
    }

    /// 读取失败时用上次的（哪怕过了有效期），没有就先只写这一周的。
    private func 延伸放送(_ interval: DateInterval) async -> [Today放送] {
        let cached = (try? Data(contentsOf: Self.延伸缓存地址))
            .flatMap { try? JSONDecoder().decode(延伸缓存.self, from: $0) }
        if let cached, cached.区间 == interval, Date().timeIntervalSince(cached.保存时间) < Self.延伸有效期 {
            return cached.放送
        }
        guard let items = try? await Today放送表模型.读取放送(interval) else {
            return cached?.放送 ?? []
        }
        if let data = try? JSONEncoder().encode(延伸缓存(区间: interval, 保存时间: Date(), 放送: items)) {
            try? data.write(to: Self.延伸缓存地址, options: .atomic)
        }
        return items
    }
}
