import Foundation
import Testing
@testable import PaperVN

/// 赛博仓鼠模式的记录：编号区间的读写、空记录的整理，以及随 Paper Cloud 合并。
@Suite
@MainActor
struct 资源持有Tests {
    @Test func 编号存成区间文本() {
        var numbers = 编号集合(1...12)
        numbers.切换(14)
        numbers.切换(5)
        #expect(numbers.文本 == "1-4,6-12,14")
        #expect(numbers.数量 == 12)
        #expect(numbers.数量(不超过: 12) == 11)
        #expect(编号集合(文本: numbers.文本) == numbers)
    }

    @Test func 读不懂的片段跳过() {
        let numbers = 编号集合(文本: "3, x, 7-5, 0, 9-10, -2, 1-2-3")
        #expect(numbers.文本 == "3,9-10")
    }

    @Test func 全选与取消全选() {
        var numbers = 编号集合(文本: "2,30")
        numbers.设置(1...24, 已有: true)
        #expect(numbers.文本 == "1-24,30")
        numbers.设置(1...30, 已有: false)
        #expect(numbers.isEmpty)
    }

    @Test func 编码为一个字符串() throws {
        let record = 资源持有记录(话: 编号集合(1...3))
        let data = try JSONEncoder().encode(record)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["话"] as? String == "1-3")
        #expect(try JSONDecoder().decode(资源持有记录.self, from: data) == record)
    }

    @Test func 空记录整理为nil() {
        #expect(资源持有记录(话: 编号集合()).整理后 == nil)
        #expect(资源持有记录().整理后 == nil)
    }

    @Test func 旧版的卷与发行版本读入时忽略() throws {
        let data = Data(#"{"话":"1-2","卷":"1,3","整部":true,"发行版本":["r1"]}"#.utf8)
        #expect(try JSONDecoder().decode(资源持有记录.self, from: data) == 资源持有记录(话: 编号集合(1...2)))
        let volumesOnly = Data(#"{"卷":"1,3"}"#.utf8)
        #expect(try JSONDecoder().decode(资源持有记录.self, from: volumesOnly).整理后 == nil)
    }

    @Test func 只保留动画的收集记录() {
        var anime = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
        anime.持有 = 资源持有记录(话: 编号集合(1...3))
        var manga = 本地资料库条目(id: "m", 类型: .manga, 平台ID: [:], 标题: "m", 加入时间: nil)
        manga.持有 = 资源持有记录(话: 编号集合(1...3))
        var vn = 本地资料库条目(id: "vn:v1", 类型: .visualNovel, 平台ID: [:], 标题: "v", 加入时间: nil)
        vn.持有 = 资源持有记录()
        var entries = [anime, manga, vn]
        #expect(资源持有记录.清理(&entries))
        #expect(entries.map(\.持有) == [anime.持有, nil, nil])
        #expect(!资源持有记录.清理(&entries))
    }

    @Test func 还原收集造成的修改时间() {
        func entry(_ status: 资料库状态, _ time: TimeInterval) -> 本地资料库条目 {
            var value = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
            value.状态 = status
            value.修改时间 = Date(timeIntervalSince1970: time)
            return value
        }
        let current = entry(.inProgress, 300)
        // 最新的在前：200 与 300 只改了收集，100 时改成了观看中，更早是计划中
        let versions = [[entry(.inProgress, 300)], [entry(.inProgress, 200)], [entry(.inProgress, 100)], [entry(.planning, 50)]]
        let dates = PaperAccount账户.还原修改时间(本机: [current], 云端版本: versions, 最近更改: [])
        #expect(dates["a"] == Date(timeIntervalSince1970: 100))
        // 用户记录变了的不改，只会改早
        #expect(PaperAccount账户.还原修改时间(本机: [entry(.completed, 300)], 云端版本: versions, 最近更改: []).isEmpty)
        #expect(PaperAccount账户.还原修改时间(本机: [entry(.inProgress, 50)], 云端版本: versions, 最近更改: []).isEmpty)
        // 没有云端版本时按最近更改
        let change = 资料库更改(id: UUID(), 时间: Date(timeIntervalSince1970: 120), 原因: .手动编辑,
                            差异: [资料库差异项(id: "a", 之前: entry(.planning, 50), 之后: entry(.inProgress, 120))])
        #expect(PaperAccount账户.还原修改时间(本机: [current], 云端版本: [], 最近更改: [change])["a"] == Date(timeIntervalSince1970: 120))
    }

    @Test func 旧版资料库没有这一项也能读出() throws {
        var entry = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
        let old = try JSONEncoder().encode(entry)
        #expect(try JSONDecoder().decode(本地资料库条目.self, from: old).持有 == nil)
        entry.持有 = 资源持有记录(话: 编号集合(1...12))
        let new = try JSONEncoder().encode(entry)
        #expect(try JSONDecoder().decode(本地资料库条目.self, from: new).持有?.话?.文本 == "1-12")
    }

    @Test func 只改了收集记录也会随PaperCloud合并() {
        var base = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
        base.状态 = .inProgress
        var remote = base
        remote.持有 = 资源持有记录(话: 编号集合(1...6))
        let merged = PaperAccount账户.合并(基准: [base], 本机: [base], 云端: [remote])
        #expect(merged.first?.持有?.话?.文本 == "1-6")
    }

    @Test func 一边改状态一边改收集时两边都保留() {
        var base = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
        base.状态 = .inProgress
        base.修改时间 = Date(timeIntervalSince1970: 0)
        // 本机只改了收集记录，修改时间不变；云端改了状态
        var local = base
        local.持有 = 资源持有记录(话: 编号集合(1...6))
        var remote = base
        remote.状态 = .completed
        remote.修改时间 = Date(timeIntervalSince1970: 100)
        let merged = PaperAccount账户.合并(基准: [base], 本机: [local], 云端: [remote])
        #expect(merged.first?.状态 == .completed)
        #expect(merged.first?.持有?.话?.文本 == "1-6")
    }

    @Test func 收集记录不算更改() {
        var a = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
        a.状态 = .inProgress
        var b = a
        b.持有 = 资源持有记录(话: 编号集合(1...6))
        #expect(资料库差异项.用户记录相同(a, b))
        #expect(资料库差异项.比较(之前: [a], 之后: [b]).isEmpty)
    }

    @Test func 资料库列表里的文字() {
        #expect(资源持有记录(话: 编号集合(1...8)).列表文本(总话数: 12) == "8/12")
        #expect(资源持有记录(话: 编号集合(1...8)).列表文本(总话数: nil) == "8")
        #expect(资源持有记录().列表文本(总话数: 12) == nil)
    }

    @Test func 未下载完的动画() {
        var entry = 本地资料库条目(id: "a", 类型: .anime, 平台ID: [:], 标题: "a", 加入时间: nil)
        entry.总数 = 12
        #expect(资源持有记录.未下载完(entry))
        entry.持有 = 资源持有记录(话: 编号集合(1...12))
        #expect(!资源持有记录.未下载完(entry))
        entry.持有 = 资源持有记录(话: 编号集合(文本: "1-11,13"))
        #expect(资源持有记录.未下载完(entry))
        // 不知道总话数时按看到第几话
        entry.总数 = nil
        entry.进度 = 11
        #expect(!资源持有记录.未下载完(entry))
        entry.进度 = nil
        #expect(!资源持有记录.未下载完(entry))
    }

    @Test func 没有登录Paper账户时不启用() throws {
        let defaults = try #require(UserDefaults(suiteName: "资源持有Tests"))
        defaults.removePersistentDomain(forName: "资源持有Tests")
        defaults.set(true, forKey: 赛博仓鼠模式.启用键)
        #expect(赛博仓鼠模式.记录收集(.anime, 已登录Paper账户: true, defaults: defaults))
        #expect(!赛博仓鼠模式.记录收集(.anime, 已登录Paper账户: false, defaults: defaults))
        // 收集进度只记录动画
        #expect(!赛博仓鼠模式.记录收集(.manga, 已登录Paper账户: true, defaults: defaults))
        #expect(!赛博仓鼠模式.记录收集(.visualNovel, 已登录Paper账户: true, defaults: defaults))
    }
}
