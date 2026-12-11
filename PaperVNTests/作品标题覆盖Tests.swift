import Foundation
import Testing
@testable import PaperVN

@Suite
@MainActor
struct 作品标题覆盖Tests {
    private let 原有 = 作品多语言标题.生成(
        原名: "ゆるキャン△ スペシャル", 原名语言: "ja", 罗马字: "Yuru Camp△ Special", 英文: "Laid-Back Camp Specials", 中文: "摇曳露营△ 特别篇"
    )

    @Test func 原名只改文字不改语言() {
        let result = 作品标题覆盖.替换(原有, 覆盖: ["original": "ゆるキャン△ OVA"])
        let main = result.first(where: \.main)
        #expect(main?.title == "ゆるキャン△ OVA")
        #expect(main?.lang == "ja")
        #expect(main?.latin == "Yuru Camp△ Special")
        #expect(result.count == 原有.count)
    }

    @Test func 同语言的标题被替换() {
        let result = 作品标题覆盖.替换(原有, 覆盖: ["zh-Hans": "摇曳露营△ OVA", "latin": "Yuru Camp△ OVA"])
        #expect(result.filter { $0.lang == "zh-Hans" }.map(\.title) == ["摇曳露营△ OVA"])
        #expect(result.first { $0.lang == "zh-Hans" }?.official == true)
        #expect(result.first(where: \.main)?.latin == "Yuru Camp△ OVA")
        #expect(result.first { $0.lang == "en" }?.title == "Laid-Back Camp Specials")
    }

    @Test func 原名语言的标题改原名() {
        let result = 作品标题覆盖.替换(原有, 覆盖: ["ja": "ゆるキャン△ OVA"])
        #expect(result.filter { $0.lang == "ja" }.count == 1)
        #expect(result.first(where: \.main)?.title == "ゆるキャン△ OVA")
    }

    @Test func 没有的语言补上() {
        let result = 作品标题覆盖.替换(原有, 覆盖: ["zh-Hant": "搖曳露營△ OVA"])
        #expect(result.last == 用户多语言标题(lang: "zh-Hant", title: "搖曳露營△ OVA", latin: nil, official: true, main: false))
    }

    @Test func 没有原名时补一个() {
        let result = 作品标题覆盖.替换([], 覆盖: ["original": "ゆるキャン△ OVA"])
        #expect(result == [用户多语言标题(lang: "und", title: "ゆるキャン△ OVA", latin: nil, official: true, main: true)])
    }
}

/// 名称库里的手动标题：条目键换成后台指定作品用的平台 ID。
struct 名称库手动标题Tests {
    @Test func 条目键换成平台ID() {
        let 标题 = Data(#"{"zh-Hans":"摇曳露营△ OVA"}"#.utf8)
        let mal = 作品标题覆盖.名称库条目(键: "a38474", 数据: 标题)
        #expect(mal?.type == "anime" && mal?.platform == "myAnimeList" && mal?.platformID == "38474")
        let aniList = 作品标题覆盖.名称库条目(键: "m\(0x8000_0000 + 30013)", 数据: 标题)
        #expect(aniList?.type == "manga" && aniList?.platform == "aniList" && aniList?.platformID == "30013")
        let bangumi = 作品标题覆盖.名称库条目(键: "n\(0x4000_0000 + 1984)", 数据: 标题)
        #expect(bangumi?.type == "lightNovel" && bangumi?.platform == "bangumi" && bangumi?.platformID == "1984")
        let vn = 作品标题覆盖.名称库条目(键: "v17", 数据: 标题)
        #expect(vn?.type == "visualNovel" && vn?.platform == "vndb" && vn?.platformID == "v17")
        #expect(vn?.titles == ["zh-Hans": "摇曳露营△ OVA"])
        #expect(作品标题覆盖.名称库条目(键: "c17", 数据: 标题) == nil)
        #expect(作品标题覆盖.名称库条目(键: "a1", 数据: Data("{}".utf8)) == nil)
    }
}
