import Foundation
import Testing
@testable import PaperVN

/// 月度 Replay：窗口期（每月 1–7 日显示上个月，12 月并入年度，2027 年以前没有）与本地统计。
@Suite @MainActor
struct Replay统计Tests {
    private var 日历: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private func 时间(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        日历.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func 每月前七天显示上个月() {
        #expect(Replay月份.窗口月份(现在: 时间(2027, 2, 1), 日历: 日历) == .init(年: 2027, 月: 1))
        #expect(Replay月份.窗口月份(现在: 时间(2027, 2, 7, 23), 日历: 日历) == .init(年: 2027, 月: 1))
        #expect(Replay月份.窗口月份(现在: 时间(2027, 2, 8, 0), 日历: 日历) == nil)
    }

    @Test func 十二月和2027年以前没有月度Replay() {
        #expect(Replay月份.窗口月份(现在: 时间(2028, 1, 3), 日历: 日历) == nil)
        #expect(Replay月份.窗口月份(现在: 时间(2026, 12, 3), 日历: 日历) == nil)
        #expect(Replay月份.窗口月份(现在: 时间(2027, 1, 3), 日历: 日历) == nil)
        #expect(Replay月份.窗口月份(现在: 时间(2028, 2, 3), 日历: 日历) == .init(年: 2028, 月: 1))
    }

    private func 条目(_ id: String, 类型: 作品类型, 加入: Date?, 完成: String? = nil) -> 本地资料库条目 {
        var entry = 本地资料库条目(id: id, 类型: 类型, 平台ID: [:], 标题: id, 加入时间: 加入)
        if let 完成 {
            entry.状态 = .completed
            entry.完成日期 = 完成
        }
        return entry
    }

    private func 段(_ start: Date, _ end: Date, vn: String) -> 游玩时间段 {
        .init(id: UUID().uuidString, vn: vn, startedAt: start, endedAt: end, client: .init(id: "a", name: "A"))
    }

    @Test func 没有Senkou时只统计视觉小说() {
        let month = Replay月份(年: 2027, 月: 3)
        let entries = [
            条目("vn:v17", 类型: .visualNovel, 加入: 时间(2027, 3, 2), 完成: "2027-03-20"),
            条目("mal-anime:1", 类型: .anime, 加入: 时间(2027, 3, 5), 完成: "2027-03"),
            条目("vn:v11", 类型: .visualNovel, 加入: 时间(2027, 2, 28)),
        ]
        let free = Replay月度报告.计算(月份: month, 条目: entries, 时间段: [], 按天: [], 包含全部类型: false, 日历: 日历)
        #expect(free.添加.map(\.id) == ["vn:v17"])
        #expect(free.完成.map(\.id) == ["vn:v17"])

        let paid = Replay月度报告.计算(月份: month, 条目: entries, 时间段: [], 按天: [], 包含全部类型: true, 日历: 日历)
        #expect(paid.添加总数 == 2)
        #expect(paid.完成总数 == 2)
        #expect(paid.计数.map(\.类型) == [.anime, .visualNovel])
    }

    @Test func 时长与上个月比较() {
        let month = Replay月份(年: 2027, 月: 3)
        let sessions = [
            段(时间(2027, 2, 10, 20), 时间(2027, 2, 10, 22), vn: "v17"),
            段(时间(2027, 3, 1, 20), 时间(2027, 3, 1, 23), vn: "v17"),
            段(时间(2027, 3, 9, 20), 时间(2027, 3, 9, 21), vn: "v11"),
        ]
        let report = Replay月度报告.计算(月份: month, 条目: [], 时间段: sessions, 按天: [], 包含全部类型: false, 日历: 日历)
        #expect(report.游玩秒数 == 4 * 3600)
        #expect(report.上月游玩秒数 == 2 * 3600)
        #expect(report.时长变化 == 1)
        #expect(report.游玩天数 == 2)
        #expect(report.最常玩.map(\.vn) == ["v17", "v11"])
        #expect(report.有内容)
    }

    @Test func 什么都没有时不显示() {
        let report = Replay月度报告.计算(
            月份: .init(年: 2027, 月: 3), 条目: [], 时间段: [], 按天: [], 包含全部类型: true, 日历: 日历
        )
        #expect(!report.有内容)
    }

    private func 事件(_ work: String, _ type: 作品类型, _ when: Date, from: Int?, to: Int?, volumes: (Int, Int)? = nil,
                    score: (Int?, Int?) = (nil, nil), bulk: Bool = false, added: Bool = false) -> 资料库历史事件 {
        .init(
            id: UUID(), time: when, work: work, type: type, title: work, reason: nil, bulk: bulk ? true : nil,
            before: added ? nil : .init(status: .inProgress, progress: from, volumes: volumes?.0, score: score.0),
            after: .init(status: .inProgress, progress: to, volumes: volumes?.1, score: score.1)
        )
    }

    @Test func 进度按前后差值相加_回退抵消_批量与新加入不算() {
        let month = Replay月份(年: 2027, 月: 4)
        let events = [
            事件("mal-anime:1", .anime, 时间(2027, 4, 2), from: 0, to: 5),
            事件("mal-anime:1", .anime, 时间(2027, 4, 9), from: 5, to: 12),
            // 回退：12 → 10
            事件("mal-anime:1", .anime, 时间(2027, 4, 10), from: 12, to: 10),
            事件("mal-anime:2", .anime, 时间(2027, 4, 11), from: 1, to: 4),
            // 合并资料库带来的进度不算
            事件("mal-anime:3", .anime, 时间(2027, 4, 12), from: 0, to: 50, bulk: true),
            // 新加入时就是第 8 话，也不算这个月看的
            事件("mal-anime:4", .anime, 时间(2027, 4, 13), from: nil, to: 8, added: true),
            事件("mal-manga:9", .manga, 时间(2027, 4, 14), from: 10, to: 30, volumes: (1, 3)),
            // 上个月的不算
            事件("mal-anime:2", .anime, 时间(2027, 3, 31, 10), from: 0, to: 1),
        ]
        let report = Replay月度报告.计算(月份: month, 条目: [], 时间段: [], 按天: [], 事件: events, 包含全部类型: true, 日历: 日历)
        #expect(report.进度(.anime)?.话 == 13)
        #expect(report.最常看.map(\.作品) == ["mal-anime:1", "mal-anime:2"])
        #expect(report.最常读.first?.话 == 20)
        #expect(report.最常读.first?.卷 == 2)
        #expect(report.活跃天数 == 6)

        let free = Replay月度报告.计算(月份: month, 条目: [], 时间段: [], 按天: [], 事件: events, 包含全部类型: false, 日历: 日历)
        #expect(free.进度.isEmpty)
        #expect(!free.有内容)
    }

    @Test func 评分取每部作品本月最后一次() {
        let month = Replay月份(年: 2027, 月: 5)
        let events = [
            事件("vn:v17", .visualNovel, 时间(2027, 5, 1), from: nil, to: nil, score: (nil, 70)),
            事件("vn:v17", .visualNovel, 时间(2027, 5, 3), from: nil, to: nil, score: (70, 90)),
            事件("vn:v11", .visualNovel, 时间(2027, 5, 4), from: nil, to: nil, score: (nil, 80)),
            // 评分没变
            事件("vn:v2", .visualNovel, 时间(2027, 5, 5), from: nil, to: nil, score: (60, 60)),
        ]
        let report = Replay月度报告.计算(月份: month, 条目: [], 时间段: [], 按天: [], 事件: events, 包含全部类型: false, 日历: 日历)
        #expect(report.评分?.数量 == 2)
        #expect(report.评分?.平均 == 85)
        #expect(report.评分?.最高作品 == "vn:v17")
    }

    @Test func 更改历史按事件ID合并_本地多出的事件仍需上传() {
        let history = 资料库更改历史.shared
        let owner = "test-\(UUID().uuidString.prefix(8))"
        defer { try? FileManager.default.removeItem(at: 资料库更改记录.目录(owner)) }
        let when = 资料库更改历史.UTC日历.date(from: DateComponents(year: 2027, month: 6, day: 3, hour: 12))!
        let local = 事件("mal-anime:1", .anime, when, from: 0, to: 3)
        let remote = 事件("mal-anime:1", .anime, when.addingTimeInterval(60), from: 3, to: 6)
        let month = 资料库更改历史.月份标识(when)
        #expect(month == "2027-06")

        let entry = 本地资料库条目(id: "mal-anime:1", 类型: .anime, 平台ID: [:], 标题: "A", 加入时间: nil)
        var before = entry
        before.进度 = 0
        var after = entry
        after.进度 = 3
        history.记录([资料库差异项(id: entry.id, 之前: before, 之后: after)], 原因: .手动编辑, owner: owner, 时间: when)
        #expect(history.待上传月份(owner: owner, 密钥ID: nil) == ["2027-06"])

        history.合并云端(资料库历史月份(owner: owner, month: month, events: [remote]), 版本: 4, 密钥ID: nil, owner: owner)
        let merged = history.读取(month: month, owner: owner).events
        #expect(merged.count == 2)
        #expect(merged.last?.id == remote.id)
        // 本地那条云端还没有：仍需上传，版本记为云端的 4
        #expect(history.待上传月份(owner: owner, 密钥ID: nil) == ["2027-06"])
        #expect(history.月份状态(month, owner: owner)?.version == 4)

        history.标记已上传(month, 版本: 5, 密钥ID: nil, 已上传事件: Set(merged.map(\.id)), owner: owner)
        #expect(history.待上传月份(owner: owner, 密钥ID: nil).isEmpty)
        // 开启高级数据保护后整月重新上传
        #expect(history.待上传月份(owner: owner, 密钥ID: "0011223344556677") == ["2027-06"])
        _ = local
    }
}
