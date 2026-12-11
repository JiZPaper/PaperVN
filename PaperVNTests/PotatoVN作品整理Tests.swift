import Foundation
import Testing
@testable import PaperVN

/// PotatoVN 的游戏：可以添加到资料库的、缺失的，以及不再提示的。
@Suite
struct PotatoVN作品整理Tests {
    private func 游戏(vndb: String? = nil, bgm: String? = nil, 名称: String? = nil, 中文名: String? = nil,
                    状态: Int? = 0, 评分: Int? = 0, 分钟: Int = 0) -> PotatoVN连接.本地缓存.游戏记录 {
        .init(
            vndbId: vndb, bgmId: bgm, 名称: 名称, 中文名: 中文名, 状态: 状态, 评分: 评分,
            playTime: 分钟 > 0 ? [.init(dateTimeStamp: 1_763_000_000, minute: 分钟)] : []
        )
    }

    private let 空反查: (归属: [Int: String], 条目: [Int: [String]]) = ([:], [:])

    @Test func 资料库中没有的作品可以添加() {
        let games: [Int: PotatoVN连接.本地缓存.游戏记录] = [1: 游戏(vndb: "17", 状态: 2, 评分: 9), 2: 游戏(vndb: "v2002")]
        let result = PotatoVN作品整理.分类(games, 已有: ["vn:v2002"], 已删除: [], 不添加: [], 反查: 空反查)
        #expect(result.可添加 == [.init(vnID: "v17", 状态: .completed, 评分: 90, 游戏ID: 1, 标题: nil)])
        #expect(result.缺失.isEmpty)
    }

    @Test func 删除过和选择过不添加的作品不再提示() {
        let games: [Int: PotatoVN连接.本地缓存.游戏记录] = [1: 游戏(vndb: "v17"), 2: 游戏(vndb: "v2002"), 3: 游戏(vndb: "v11")]
        let result = PotatoVN作品整理.分类(games, 已有: [], 已删除: ["vn:v17"], 不添加: ["vn:v2002"], 反查: 空反查)
        #expect(result.可添加.map { $0.vnID } == ["v11"])
    }

    @Test func 对应不到视觉小说的游戏列为缺失() {
        let games: [Int: PotatoVN连接.本地缓存.游戏记录] = [
            5: 游戏(名称: "Some Game", 中文名: "某个游戏"),
            6: 游戏(bgm: "123", 名称: "Other"),
            7: 游戏(bgm: "456", 名称: "Mapped"),
        ]
        let lookup: (归属: [Int: String], 条目: [Int: [String]]) = ([456: "v5"], [:])
        let result = PotatoVN作品整理.分类(games, 已有: [], 已删除: [], 不添加: [], 反查: lookup)
        #expect(result.可添加.map { $0.vnID } == ["v5"])
        let titles: [String] = result.缺失.map { $0.标题 }
        #expect(titles == ["Other", "某个游戏"])
        let other: 未匹配作品? = result.缺失.first { $0.标题 == "Other" }
        #expect(other?.已知ID == [.potatoVN: "6", .bangumi: "123"])
        let named: 未匹配作品? = result.缺失.first { $0.标题 == "某个游戏" }
        #expect(named?.全部标题 == ["Some Game", "某个游戏"])
    }

    @Test func 同一部作品有几个游戏时只提示一次() {
        let games: [Int: PotatoVN连接.本地缓存.游戏记录] = [3: 游戏(vndb: "v17", 状态: 1), 1: 游戏(vndb: "v17", 状态: 2)]
        let result = PotatoVN作品整理.分类(games, 已有: [], 已删除: [], 不添加: [], 反查: 空反查)
        #expect(result.可添加.count == 1)
        #expect(result.可添加.first?.游戏ID == 1)
    }

    @Test func 状态与评分的换算() {
        #expect(PotatoVN作品整理.状态(PlayType: 1, 有游玩记录: false) == .inProgress)
        #expect(PotatoVN作品整理.状态(PlayType: 3, 有游玩记录: false) == .onHold)
        #expect(PotatoVN作品整理.状态(PlayType: 4, 有游玩记录: true) == .dropped)
        #expect(PotatoVN作品整理.状态(PlayType: 5, 有游玩记录: true) == .planning)
        // 没有设状态：玩过就算游玩中
        #expect(PotatoVN作品整理.状态(PlayType: 0, 有游玩记录: true) == .inProgress)
        #expect(PotatoVN作品整理.状态(PlayType: nil, 有游玩记录: false) == .planning)
        #expect(PotatoVN作品整理.评分(0) == nil)
        #expect(PotatoVN作品整理.评分(nil) == nil)
        #expect(PotatoVN作品整理.评分(7) == 70)
        #expect(PotatoVN作品整理.评分(85) == 85)
    }
}
