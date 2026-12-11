import Foundation
import Testing
@testable import PaperVN

@Suite
@MainActor
struct 特别篇合并Tests {
    private func 条目(_ key: String, _ status: 资料库状态?) -> 本地资料库条目 {
        var entry = 本地资料库条目(id: key, 类型: .anime, 平台ID: [:], 标题: key, 加入时间: nil)
        entry.状态 = status
        return entry
    }

    private func MAL记录(_ id: String, _ status: 资料库状态) -> 平台资料库记录 {
        平台资料库记录(
            平台: .myAnimeList, 平台ID: id, 类型: .anime, malID: Int(id), 标题: id, 日文标题: nil, 封面地址: nil,
            快照: 同步快照(状态: status, 评分: nil, 进度: nil), 总数: nil, 平均评分: nil, 发行日期: nil,
            开始日期: nil, 完成日期: nil, 修改时间: nil
        )
    }

    @Test func 正篇在资料库里时特别篇收进正篇() {
        let snapshot = 作品映射.测试用加入(特别篇: [("mal-anime:900001", "mal-anime:900000"), ("mal-anime:900002", "mal-anime:900000"), ("mal-anime:900011", "mal-anime:900010")])
        defer { 作品映射.测试用还原(snapshot) }
        let entries = [
            条目("mal-anime:900000", .completed),
            条目("mal-anime:900001", .completed),
            条目("mal-anime:900002", .planning),
            // 正篇不在资料库里：照常单独显示
            条目("mal-anime:900011", .completed),
        ]
        let groups = 特别篇合并显示.分组(entries)
        #expect(groups.keys.sorted() == ["mal-anime:900000"])
        #expect(groups["mal-anime:900000"]?.map(\.id) == ["mal-anime:900001", "mal-anime:900002"])
        #expect(特别篇合并显示.标记进度(groups["mal-anime:900000"] ?? []) == .init(已看完: 1, 总数: 2))
        #expect(特别篇合并显示.标记进度([]) == nil)
    }

    @Test func 特别篇下载进度按是否收齐每部全部话数统计() {
        var one = 条目("mal-anime:900001", .planning)
        one.总数 = 1
        one.持有 = 资源持有记录(话: 编号集合(1...1))

        var multiIncomplete = 条目("mal-anime:900002", .planning)
        multiIncomplete.总数 = 3
        multiIncomplete.持有 = 资源持有记录(话: 编号集合(1...2))

        var unknownTotal = 条目("mal-anime:900003", .completed)
        unknownTotal.持有 = 资源持有记录(话: 编号集合(1...1))

        let progress = 特别篇合并显示.标记进度([one, multiIncomplete, unknownTotal], 包含下载: true)
        #expect(progress == .init(已看完: 1, 总数: 3, 已下载: 2))
    }

    @Test func 拆出的特别篇第一次同步时直接加入资料库_只做一次() {
        let snapshot = 作品映射.测试用加入(
            特别篇: [("mal-anime:900001", "mal-anime:900000"), ("mal-anime:900021", "mal-anime:900020")],
            Annict并入: ["mal-anime:900001", "mal-anime:900021"]
        )
        defer { 作品映射.测试用还原(snapshot) }
        var record = MAL记录("900001", .completed)
        record.指定键 = "mal-anime:900001"
        var other = MAL记录("900021", .completed)
        other.指定键 = "mal-anime:900021"
        let libraries: [资料库平台: 平台资料库] = [
            .myAnimeList: 平台资料库(平台: .myAnimeList, 账户ID: "1", 账户名称: "user", 记录: [record, other]),
        ]
        var bases: [资料库平台: 平台基线] = [
            .myAnimeList: 平台基线(账户ID: "1", 账户名称: "user", 快照: ["mal-anime:900000": 同步快照(状态: .completed, 评分: nil, 进度: nil)]),
        ]
        // 资料库里有第一部的正篇，没有第二部的正篇
        var local = ["mal-anime:900000": 条目("mal-anime:900000", .completed)]
        let done = 同步合并.加入拆出的特别篇(本地: &local, 平台: libraries, 基线: &bases, 已删除: [], 已完成: [])
        #expect(done == ["myAnimeList|1"])
        #expect(local["mal-anime:900001"]?.状态 == .completed)
        #expect(local["mal-anime:900001"]?.平台ID[.myAnimeList] == "900001")
        #expect(bases[.myAnimeList]?.快照["mal-anime:900001"] == record.快照)
        // 正篇不在资料库里的不加入，按平台上新增处理
        #expect(local["mal-anime:900021"] == nil)
        // 做过一次就不再做：之后在平台上新增的照常让用户确认
        var again = ["mal-anime:900000": 条目("mal-anime:900000", .completed)]
        var freshBases = bases
        freshBases[.myAnimeList]?.快照["mal-anime:900001"] = nil
        #expect(同步合并.加入拆出的特别篇(本地: &again, 平台: libraries, 基线: &freshBases, 已删除: [], 已完成: done).isEmpty)
        #expect(again["mal-anime:900001"] == nil)
    }

    @Test func 新账户和在PaperVN中删除的特别篇不加入() {
        let snapshot = 作品映射.测试用加入(特别篇: [("mal-anime:900001", "mal-anime:900000")], Annict并入: ["mal-anime:900001"])
        defer { 作品映射.测试用还原(snapshot) }
        var record = MAL记录("900001", .completed)
        record.指定键 = "mal-anime:900001"
        let libraries: [资料库平台: 平台资料库] = [
            .myAnimeList: 平台资料库(平台: .myAnimeList, 账户ID: "2", 账户名称: "user", 记录: [record]),
        ]
        var local = ["mal-anime:900000": 条目("mal-anime:900000", .completed)]
        // 换了账户（基线是另一个账户的）：按导入方式处理
        var bases: [资料库平台: 平台基线] = [.myAnimeList: 平台基线(账户ID: "1", 账户名称: "user", 快照: [:])]
        #expect(同步合并.加入拆出的特别篇(本地: &local, 平台: libraries, 基线: &bases, 已删除: [], 已完成: []).isEmpty)
        #expect(local["mal-anime:900001"] == nil)
        bases = [.myAnimeList: 平台基线(账户ID: "2", 账户名称: "user", 快照: [:])]
        _ = 同步合并.加入拆出的特别篇(本地: &local, 平台: libraries, 基线: &bases, 已删除: ["mal-anime:900001"], 已完成: [])
        #expect(local["mal-anime:900001"] == nil)
    }
}
