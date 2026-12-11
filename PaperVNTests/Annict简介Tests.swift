import Testing
@testable import PaperVN

@Suite
struct Annict简介Tests {
    @Test
    func 解析Annict网页あらすじ与换行和实体() {
        let html = """
        <div class="container mt-5">
          <h2 class="fw-bold h3 mb-3">
            あらすじ
          </h2>
        </div>
        <div class="container u-container-flat">
          <div class="card u-card-flat">
            <div class="card-body">
              <div class="c-body " data-controller="body">
                <div class="c-body__content" data-body-target="content"><p>一行目 &amp; テスト。
        <br />二行目&#39;引用&#x21;</p>

        <p>二段目。</p></div>
              </div>
              <div class="text-end text-muted u-very-small">
                引用元: https://example.com/
              </div>
            </div>
          </div>
        </div>
        <h2 class="fw-bold h3 mb-3">エピソード</h2>
        """

        let parsed = 作品详情服务.解析Annict简介(html)
        #expect(parsed == "一行目 & テスト。\n二行目'引用!\n\n二段目。")
    }

    @Test
    func 没有あらすじ时不误取评论区正文() {
        let html = """
        <h2 class="fw-bold h3 mb-3">エピソード</h2>
        <h2 class="fw-bold h3 mb-3">感想</h2>
        <div class="c-body__content" data-body-target="content"><p>これはユーザーの感想です。</p></div>
        """

        #expect(作品详情服务.解析Annict简介(html) == nil)
    }

    @Test
    func 还原Annict节点编号() {
        let node = 作品映射.Annict节点ID("17053")
        #expect(作品映射.Annict数字ID(节点: node) == 17053)
        #expect(作品映射.Annict数字ID(节点: "17053") == 17053)
        #expect(作品映射.Annict数字ID(节点: "invalid") == nil)
    }

    @Test
    @MainActor
    func 动画简介跟随语言与地区设置并在缺失时回退() {
        var detail = 作品详细信息(kind: .anime, malID: 1, 类型: .anime, 标题: "Test")
        detail.各来源简介[.tmdb] = .init(文本: "TMDB概要", 语言: "zh-CN")
        detail.各来源简介[.myAnimeList] = .init(文本: "MAL synopsis", 语言: "en")
        detail.各来源简介[.annict] = .init(文本: "Annictあらすじ", 语言: "ja")

        // 中文界面但简介偏好语言设为日语时，优先显示 Annict 日语简介
        let ja = detail.简介文本信息(目标语言: "ja", 界面语言: "zh-Hans")
        #expect(ja?.文本 == "Annictあらすじ")
        #expect(ja?.语言 == "ja")

        // 中文界面但简介偏好语言设为英语时，优先显示 MAL 英语原文
        let enTarget = detail.简介文本信息(目标语言: "en", 界面语言: "zh-Hans")
        #expect(enTarget?.文本 == "MAL synopsis")

        // 英语界面且未将简介语言设为日语时，保持 MAL 英文优先
        let en = detail.简介文本信息(目标语言: "zh-Hans", 界面语言: "en")
        #expect(en?.文本 == "MAL synopsis")

        // 中文界面且简介语言为简体中文时，保持 TMDB 优先
        let zh = detail.简介文本信息(目标语言: "zh-Hans", 界面语言: "zh-Hans")
        #expect(zh?.文本 == "TMDB概要")

        // Annict 无简介时回退到 MAL
        detail.各来源简介.removeValue(forKey: .annict)
        let jaFallback = detail.简介文本信息(目标语言: "ja", 界面语言: "zh-Hans")
        #expect(jaFallback?.文本 == "MAL synopsis")
    }
}
