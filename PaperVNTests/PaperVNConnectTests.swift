import Foundation
import Testing
@testable import PaperVN

struct PaperVNConnect自动策略Tests {
    @Test
    func 时区语言或地区任一符合即识别为中国大陆() {
        #expect(PaperVNConnect自动策略.具有中国大陆特征(
            timeZoneIdentifier: "Asia/Shanghai",
            preferredLanguageIdentifiers: ["en-US"],
            regionIdentifiers: ["US"]
        ))
        #expect(PaperVNConnect自动策略.具有中国大陆特征(
            timeZoneIdentifier: "Europe/London",
            preferredLanguageIdentifiers: ["zh-Hans"],
            regionIdentifiers: ["GB"]
        ))
        #expect(PaperVNConnect自动策略.具有中国大陆特征(
            timeZoneIdentifier: "Asia/Tokyo",
            preferredLanguageIdentifiers: ["ja-JP"],
            regionIdentifiers: ["CN"]
        ))
    }

    @Test
    func 繁体中文不会单独触发中国大陆特征() {
        #expect(!PaperVNConnect自动策略.具有中国大陆特征(
            timeZoneIdentifier: "Asia/Taipei",
            preferredLanguageIdentifiers: ["zh-Hant-TW"],
            regionIdentifiers: ["TW"]
        ))
    }

    @Test
    func 首次默认仅应用一次之后保留用户选择() {
        let suiteName = "PaperVNConnect首次默认Tests"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        PaperVNConnect自动策略.准备初始状态(defaults: defaults)
        let initialValue = defaults.bool(
            forKey: PaperVNConnect自动策略.自动转发状态键
        )
        defaults.set(!initialValue, forKey: PaperVNConnect自动策略.自动转发状态键)

        PaperVNConnect自动策略.准备初始状态(defaults: defaults)

        #expect(defaults.bool(
            forKey: PaperVNConnect自动策略.自动转发状态键
        ) == !initialValue)
    }
}

struct PaperVNConnect网络设置Tests {
    @Test
    func Bangumi换取令牌始终直连() throws {
        let request = URLRequest(url: URL(string: "https://bgm.tv/oauth/access_token")!)

        let candidates = try PaperVNConnect网络设置.请求候选(
            for: request,
            自动转发已启用: true
        )

        #expect(candidates.map(\.url) == [request.url])
    }

    @Test
    func BangumiAPI依次经过两个节点并保留直连回退() throws {
        let request = URLRequest(url: URL(string: "https://api.bgm.tv/v0/me")!)

        let candidates = try PaperVNConnect网络设置.请求候选(
            for: request,
            自动转发已启用: true,
            可用节点: PaperVNConnect网络设置.节点列表
        )

        #expect(candidates.map(\.url?.absoluteString) == [
            "https://jp-vps.jizpaper.com/connect/bangumi/v0/me",
            "https://papervn.jizpaper.com/connect/bangumi/v0/me",
            "https://api.bgm.tv/v0/me"
        ])
        #expect(candidates.dropLast().allSatisfy { $0.timeoutInterval == 8 })
    }

    @Test
    func 美国节点更快时排在前面() throws {
        let request = URLRequest(url: URL(string: "https://api.vndb.org/kana/vn")!)
        let nodes = Array(PaperVNConnect网络设置.节点列表.reversed())

        let candidates = try PaperVNConnect网络设置.请求候选(
            for: request,
            自动转发已启用: true,
            可用节点: nodes
        )

        #expect(candidates.map(\.url?.host) == [
            "papervn.jizpaper.com", "jp-vps.jizpaper.com", "api.vndb.org"
        ])
    }

    @Test
    func 两个节点都暂停时直连() throws {
        let request = URLRequest(url: URL(string: "https://api.vndb.org/kana/vn")!)

        let candidates = try PaperVNConnect网络设置.请求候选(
            for: request,
            自动转发已启用: true,
            可用节点: []
        )

        #expect(candidates.map(\.url) == [request.url])
    }

    @Test
    func Today地址换成首选节点且原节点暂停时仍留作最后选择() throws {
        var request = URLRequest(
            url: URL(string: "https://papervn.jizpaper.com/connect/today/manifest.json")!
        )
        request.timeoutInterval = 30
        let japan = PaperVNConnect网络设置.节点列表[0]

        let both = try PaperVNConnect网络设置.请求候选(
            for: request,
            自动转发已启用: true,
            可用节点: PaperVNConnect网络设置.节点列表
        )
        #expect(both.map(\.url?.absoluteString) == [
            "https://jp-vps.jizpaper.com/connect/today/manifest.json",
            "https://papervn.jizpaper.com/connect/today/manifest.json"
        ])
        #expect(both.map(\.timeoutInterval) == [8, 30])

        let japanOnly = try PaperVNConnect网络设置.请求候选(
            for: request,
            自动转发已启用: true,
            可用节点: [japan]
        )
        #expect(japanOnly.map(\.url?.host) == ["jp-vps.jizpaper.com", "papervn.jizpaper.com"])
    }

    @Test
    func VNDB图片经两个节点后直连() {
        let original = URL(string: "https://t.vndb.org/cv/57/52357.jpg")!
        let forwardedByOldVersion = URL(
            string: "https://papervn.jizpaper.com/connect/image?url=https://t.vndb.org/cv/57/52357.jpg"
        )!

        for url in [original, forwardedByOldVersion] {
            let candidates = PaperVNConnect网络设置.图片请求候选(
                for: URLRequest(url: url),
                自动转发已启用: true,
                可用节点: PaperVNConnect网络设置.节点列表
            )
            #expect(candidates.map(\.url?.host) == [
                "jp-vps.jizpaper.com", "papervn.jizpaper.com", "t.vndb.org"
            ])
            #expect(candidates.last?.url == original)
        }
    }

    @Test
    func 节点连续失败两次后暂停五分钟() {
        PaperVNConnect网络设置.节点状态.重置()
        defer { PaperVNConnect网络设置.节点状态.重置() }
        let now = Date()

        PaperVNConnect网络设置.节点状态.记录失败("jp", now: now)
        #expect(PaperVNConnect网络设置.节点状态.可用节点(now: now).map(\.标识) == ["jp", "us"])
        PaperVNConnect网络设置.节点状态.记录失败("jp", now: now)
        #expect(PaperVNConnect网络设置.节点状态.可用节点(now: now).map(\.标识) == ["us"])
        #expect(PaperVNConnect网络设置.节点状态.可用节点(
            now: now.addingTimeInterval(5 * 60 + 1)
        ).map(\.标识) == ["jp", "us"])

        PaperVNConnect网络设置.节点状态.设为首选("us")
        #expect(PaperVNConnect网络设置.节点状态.可用节点().map(\.标识) == ["us", "jp"])
    }

    @Test
    func AniList封面无论是否开启Connect均优先读VPS后直连() {
        let original = URL(string: "https://s4.anilist.co/file/anilistcdn/media/anime/cover/large/bx154587-qQTzQnEJJ3oB.jpg")!
        for enabled in [false, true] {
            let candidates = PaperVNConnect网络设置.图片请求候选(
                for: URLRequest(url: original),
                自动转发已启用: enabled,
                可用节点: PaperVNConnect网络设置.节点列表
            )
            #expect(candidates.map(\.url?.host) == [
                "jp-vps.jizpaper.com", "papervn.jizpaper.com", "s4.anilist.co"
            ])
            #expect(candidates[0].url?.path == "/connect/anilist-cover")
            #expect(candidates.last?.url == original)
        }
    }

    @Test
    func AniList封面VPS命中时不请求AniList() async throws {
        PaperVNConnect网络设置.节点状态.重置()
        defer { PaperVNConnect网络设置.节点状态.重置() }

        let jpeg = Data([0xff, 0xd8, 0xff, 0xe0]) + Data(repeating: 0x22, count: 32)
        var requestedHosts: [String] = []
        var uploaded: [(URL, Data)] = []

        let session = AniList封面测试协议.创建会话 { request in
            let url = request.url!
            requestedHosts.append(url.host ?? "")
            if url.path == "/connect/anilist-cover" {
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/jpeg"])!
                return (response, jpeg)
            }
            Issue.record("VPS 命中时不应再请求 AniList: \(url)")
            let response = HTTPURLResponse(url: url, statusCode: 500, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (response, Data())
        }

        let original = URL(string: "https://s4.anilist.co/file/anilistcdn/media/anime/cover/large/bx154587-hit.jpg")!
        let (data, response) = try await PaperVNConnect网络设置.发送图片请求(
            URLRequest(url: original),
            session: session,
            自动静默上传: false,
            上传回调: { url, bytes in uploaded.append((url, bytes)) }
        )

        #expect(response.statusCode == 200)
        #expect(data == jpeg)
        #expect(requestedHosts == ["jp-vps.jizpaper.com"])
        #expect(uploaded.isEmpty)
    }

    @Test
    func AniList封面VPS未命中时回退直连并触发静默上传() async throws {
        PaperVNConnect网络设置.节点状态.重置()
        defer { PaperVNConnect网络设置.节点状态.重置() }

        let png = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) + Data(repeating: 0x33, count: 32)
        var requestedHosts: [String] = []
        var uploaded: [(URL, Data)] = []

        let session = AniList封面测试协议.创建会话 { request in
            let url = request.url!
            requestedHosts.append(url.host ?? "")
            if url.path == "/connect/anilist-cover" {
                let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (response, Data())
            }
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/png"])!
            return (response, png)
        }

        let original = URL(string: "https://s4.anilist.co/file/anilistcdn/media/anime/cover/large/bx154587-miss.png")!
        let (data, response) = try await PaperVNConnect网络设置.发送图片请求(
            URLRequest(url: original),
            session: session,
            自动静默上传: false,
            上传回调: { url, bytes in uploaded.append((url, bytes)) }
        )

        #expect(response.statusCode == 200)
        #expect(data == png)
        // 首个节点返回 404 后跳过第二个同源节点，直接请求 AniList
        #expect(requestedHosts == ["jp-vps.jizpaper.com", "s4.anilist.co"])
        #expect(uploaded.count == 1)
        #expect(uploaded.first?.0 == original)
        #expect(uploaded.first?.1 == png)
    }

    @Test
    func 图片魔数校验仅接受合法图片格式() {
        #expect(AniList封面上传中心.是有效图片数据(Data([0xff, 0xd8, 0xff, 0xe0]) + Data(repeating: 1, count: 20)))
        #expect(AniList封面上传中心.是有效图片数据(Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) + Data(repeating: 1, count: 20)))
        #expect(!AniList封面上传中心.是有效图片数据(Data("<html>not image</html>".utf8)))
        #expect(!AniList封面上传中心.是有效图片数据(Data([0xff, 0xd8, 0xff])))
    }
}

private final class AniList封面测试协议: URLProtocol, @unchecked Sendable {
    private static let 锁 = NSLock()
    nonisolated(unsafe) private static var 处理表: [String: (URLRequest) throws -> (HTTPURLResponse, Data)] = [:]

    static func 创建会话(处理: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) -> URLSession {
        let id = UUID().uuidString
        锁.lock()
        处理表[id] = 处理
        锁.unlock()
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["X-Test-Handler-ID": id]
        config.protocolClasses = [Self.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: "X-Test-Handler-ID") ?? ""
        Self.锁.lock()
        let handler = Self.处理表[id]
        Self.锁.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
