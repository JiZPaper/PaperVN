import Foundation
import Testing
@testable import PaperVN

/// 资料库批量编辑：只改选过的项目，规则和单部作品的编辑页一致。
@Suite
@MainActor
struct 资料库批量更改Tests {
    private func 动画(状态: 资料库状态 = .inProgress) -> 本地资料库条目 {
        var entry = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
        entry.状态 = 状态
        entry.进度 = 3
        entry.总数 = 12
        entry.评分 = 70
        entry.开始日期 = "2026-01-01"
        return entry
    }

    private let 今天 = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 12))!

    @Test func 没有选过的项目不变() {
        let entry = 动画()
        #expect(!资料库批量更改().有更改)
        #expect(资料库批量更改().应用(到: entry, 自动填写开始日期: true, 自动填写结束日期: true, 今天: 今天) == entry)
    }

    @Test func 改为已观看时补满进度并自动填写结束日期() {
        let result = 资料库批量更改(状态: .completed).应用(到: 动画(), 自动填写开始日期: true, 自动填写结束日期: true, 今天: 今天)
        #expect(result.状态 == .completed)
        #expect(result.进度 == 12)
        // 原来有的开始日期不动，没有的结束日期按设置填上今天
        #expect(result.开始日期 == "2026-01-01")
        #expect(result.完成日期 == "2026-11-11")
        #expect(result.评分 == 70)
    }

    @Test func 指定了日期时不自动填写() {
        var change = 资料库批量更改(状态: .completed)
        change.完成日期 = .清除
        let result = change.应用(到: 动画(), 自动填写开始日期: true, 自动填写结束日期: true, 今天: 今天)
        #expect(result.完成日期 == nil)
        let off = 资料库批量更改(状态: .completed).应用(到: 动画(), 自动填写开始日期: false, 自动填写结束日期: false, 今天: 今天)
        #expect(off.完成日期 == nil)
    }

    @Test func 评分清除与设置() {
        #expect(资料库批量更改(评分: 0).应用(到: 动画(), 自动填写开始日期: true, 自动填写结束日期: true).评分 == nil)
        #expect(资料库批量更改(评分: 9).应用(到: 动画(), 自动填写开始日期: true, 自动填写结束日期: true).评分 == 90)
    }

    @Test func 进度加减清空与看完() {
        func apply(_ change: 资料库批量更改.数量更改) -> Int? {
            资料库批量更改(进度: change).应用(到: 动画(), 自动填写开始日期: true, 自动填写结束日期: true).进度
        }
        #expect(apply(.init(偏移: 2)) == 5)
        #expect(apply(.init(偏移: -5)) == 0)
        #expect(apply(.init(偏移: 20)) == 12)
        #expect(apply(.init(基准: .清空)) == 0)
        #expect(apply(.init(基准: .全部)) == 12)
        #expect(!资料库批量更改(进度: .init()).有更改)
        // 不知道总话数时“全部看完”不改
        var airing = 动画()
        airing.总数 = nil
        #expect(资料库批量更改(进度: .init(基准: .全部)).应用(到: airing, 自动填写开始日期: true, 自动填写结束日期: true).进度 == 3)
    }

    @Test func 下载加减清空与全部() {
        var entry = 动画()
        entry.持有 = 资源持有记录(话: 编号集合(文本: "1-2,4"))
        func apply(_ change: 资料库批量更改.数量更改, _ value: 本地资料库条目) -> String? {
            资料库批量更改(已下载: change).应用(到: value, 自动填写开始日期: true, 自动填写结束日期: true).持有?.话?.文本
        }
        #expect(apply(.init(偏移: 2), entry) == "1-5")
        #expect(apply(.init(偏移: -1), entry) == "1-2")
        #expect(apply(.init(基准: .清空), entry) == nil)
        #expect(apply(.init(基准: .全部), entry) == "1-12")
        // 全部清空后再加一话
        #expect(apply(.init(基准: .清空, 偏移: 1), entry) == "1")
        // 漫画不记下载
        var manga = 动画()
        manga.类型 = .manga
        #expect(apply(.init(基准: .全部), manga) == nil)
    }

    @Test func 视觉小说同时更新VNDB记录() {
        let item = 用户列表项目(
            id: "v1", added: nil, vote: nil, started: nil, finished: nil, notes: "n",
            labels: [.init(id: 1, label: "Playing"), .init(id: 10, label: "我的标签")], releases: nil,
            vn: 用户列表项目.用户列表详细信息(title: "v", titles: nil, image: nil, rating: nil, votecount: nil, released: nil)
        )
        let entry = 本地资料库条目(vndb: item)
        let result = 资料库批量更改(状态: .completed, 评分: 8).应用(到: entry, 自动填写开始日期: false, 自动填写结束日期: false)
        #expect(result.vndb?.vote == 80)
        // 状态标签换成“已游玩”（2），自己的标签保留，有评分时带“已投票”（7）
        #expect(result.vndb?.labels?.map(\.id) == [2, 7, 10])
        #expect(result.vndb?.labels?.first { $0.id == 10 }?.label == "我的标签")
        #expect(result.vndb?.notes == "n")
    }
}
