import CoreGraphics
import Foundation
import Testing

@testable import PaperVN

@MainActor
@Suite
struct 性能优化验证Tests {

    // MARK: - PaperVN Connect 熔断与回退策略

    @Test
    func Connect取消错误识别正确() {
        #expect(PaperVNConnect网络设置.是取消错误(CancellationError()))
        #expect(PaperVNConnect网络设置.是取消错误(URLError(.cancelled)))
        #expect(
            PaperVNConnect网络设置.是取消错误(
                NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
            )
        )
        #expect(!PaperVNConnect网络设置.是取消错误(URLError(.timedOut)))
        #expect(!PaperVNConnect网络设置.是取消错误(URLError(.cannotConnectToHost)))
    }

    @Test
    func Connect回退区分节点未知路由404与上游404() {
        // 真实上游 Bangumi / Steam 404 不应触发 jp -> us -> direct 三跳回退
        let bangumiNotFound = Data(#"{"title":"Not Found","description":"subject not found"}"#.utf8)
        #expect(!PaperVNConnect网络设置.请求应回退(statusCode: 404, data: bangumiNotFound))
        #expect(!PaperVNConnect网络设置.请求应回退(statusCode: 404, data: nil))

        // 旧版 Connect 节点未部署新路由时返回的特定 404 应回退
        let unknownRoute = Data(#"{"error":"unknown PaperVN Connect route"}"#.utf8)
        #expect(PaperVNConnect网络设置.请求应回退(statusCode: 404, data: unknownRoute))

        // 瞬时错误应回退；正常与鉴权错误不应回退
        #expect(PaperVNConnect网络设置.请求应回退(statusCode: 408))
        #expect(PaperVNConnect网络设置.请求应回退(statusCode: 429))
        #expect(PaperVNConnect网络设置.请求应回退(statusCode: 502))
        #expect(PaperVNConnect网络设置.请求应回退(statusCode: 503))
        #expect(!PaperVNConnect网络设置.请求应回退(statusCode: 200))
        #expect(!PaperVNConnect网络设置.请求应回退(statusCode: 401))
    }

    // MARK: - Steam 官方 API 迁移

    @Test
    func Steam评论API使用IUserReviewsService并合并多语言() throws {
        let url = try #require(
            视觉小说外部数据服务.steamReviewAPIURL(
                appID: 324160,
                languages: ["schinese", "japanese", "english"],
                numPerPage: 40
            )
        )
        #expect(url.host == "api.steampowered.com")
        #expect(url.path == "/IUserReviewsService/GetAppReviews/v1")
        #expect(url.absoluteString.contains("/IUserReviewsService/GetAppReviews/v1/?"))

        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let inputJSON = try #require(
            components.queryItems?.first(where: { $0.name == "input_json" })?.value
        )
        let decoded = try #require(
            JSONSerialization.jsonObject(with: Data(inputJSON.utf8)) as? [String: Any]
        )
        #expect(decoded["appid"] as? Int == 324160)
        #expect(decoded["num_per_page"] as? Int == 40)
        #expect(decoded["filter"] as? String == "recent")
        #expect(decoded["purchase_type"] as? String == "all")
        #expect(decoded["languages"] as? [String] == ["schinese", "japanese", "english"])
    }

    @Test
    func Steam作者资料URL与头像规范化正确() throws {
        let profileURL = try #require(
            视觉小说外部数据服务.steamMiniProfileURL(steamID: "76561198728033823")
        )
        #expect(profileURL.absoluteString == "https://steamcommunity.com/miniprofile/767768095/json")
        #expect(视觉小说外部数据服务.steamMiniProfileURL(steamID: "not-a-number") == nil)
        #expect(视觉小说外部数据服务.steamMiniProfileURL(steamID: "12345") == nil)

        #expect(
            视觉小说外部数据服务.normalizeSteamAvatarURL(
                "https://avatars.fastly.steamstatic.com/abc123_full.jpg"
            ) == "https://avatars.fastly.steamstatic.com/abc123_medium.jpg"
        )
        #expect(
            视觉小说外部数据服务.normalizeSteamAvatarURL(
                "https://avatars.fastly.steamstatic.com/abc123.gif"
            ) == "https://avatars.fastly.steamstatic.com/abc123.gif"
        )
        #expect(视觉小说外部数据服务.normalizeSteamAvatarURL("   ") == nil)
    }

    // MARK: - 沉浸封面与模糊底图预渲染

    private func 生成纯色图(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pixels[i] = r
            pixels[i + 1] = g
            pixels[i + 2] = b
            pixels[i + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = try #require(
            CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        return try #require(ctx.makeImage())
    }

    private func 读取像素Alpha(_ image: CGImage, x: Int, y: Int) throws -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = try #require(
            CGContext(
                data: &pixel,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        ctx.draw(
            image,
            in: CGRect(
                x: -CGFloat(x),
                y: -CGFloat(image.height - 1 - y),
                width: CGFloat(image.width),
                height: CGFloat(image.height)
            )
        )
        return pixel[3]
    }

    @Test
    func 沉浸模糊底图预渲染产出低分辨率不透明位图() throws {
        let source = try 生成纯色图(width: 800, height: 1200, r: 90, g: 140, b: 220)
        let backdrop = try #require(
            沉浸封面预渲染.makeBackdropCGImage(
                source: source,
                viewportSize: CGSize(width: 393, height: 852)
            )
        )
        #expect(backdrop.width > 0 && backdrop.height > 0)
        #expect(max(backdrop.width, backdrop.height) <= 240)
        let centerAlpha = try 读取像素Alpha(backdrop, x: backdrop.width / 2, y: backdrop.height / 2)
        #expect(centerAlpha >= 240)
    }

    @Test
    func 沉浸三层合成封面保留顶部清晰不透明与底部渐隐透明() throws {
        let source = try 生成纯色图(width: 900, height: 1200, r: 220, g: 120, b: 80)
        let composite = try #require(
            沉浸封面预渲染.makeCollapsedHeroCGImage(
                source: source,
                width: 393,
                height: 520,
                aspectRatio: 0.75,
                regularWidth: false,
                gradient: .紧凑延伸,
                scale: 2
            )
        )
        #expect(composite.width > 200 && composite.height > 200)
        let topAlpha = try 读取像素Alpha(composite, x: composite.width / 2, y: 12)
        let bottomAlpha = try 读取像素Alpha(composite, x: composite.width / 2, y: composite.height - 2)
        #expect(topAlpha >= 245)
        #expect(bottomAlpha <= 15)
    }

    @Test
    func 沉浸封面预模糊纹理缓存键稳定且渲染有效() async throws {
        let keyA = 沉浸封面预渲染.blurLayerCacheKey(
            imageKey: "cover-1",
            blurRadius: 16,
            referenceWidth: 393,
            referenceHeight: 808
        )
        let keyB = 沉浸封面预渲染.blurLayerCacheKey(
            imageKey: "cover-1",
            blurRadius: 16,
            referenceWidth: 398,
            referenceHeight: 816
        )
        #expect(keyA == keyB)

        let source = try 生成纯色图(width: 900, height: 1200, r: 100, g: 180, b: 230)
        let rendered = try #require(
            await 沉浸封面预渲染.renderBlurLayer(
                source: source,
                imageKey: "cover-test-blur-\(UUID().uuidString)",
                blurRadius: 16,
                referenceWidth: 393,
                referenceHeight: 820
            )
        )
        let cg = try #require(沉浸封面预渲染.cgImage(from: rendered))
        #expect(cg.width > 0 && cg.height > 0)
        #expect(max(cg.width, cg.height) <= 320)
    }

    // MARK: - 推荐模型偏好快照一致性

    private func 构建测试推荐模型() throws -> 作品推荐模型 {
        let keys = ["v1", "v2", "v3", "v4", "v5", "v6"]
        let vectors: [[Int8]] = [
            [127, 0, 10, 0],
            [120, 15, 12, 0],
            [105, 45, 5, 10],
            [10, 127, 0, 20],
            [110, 30, 8, 5],
            [95, 60, 15, 10]
        ]
        let bytes = Data(vectors.flatMap { $0 }.map { UInt8(bitPattern: $0) })
        let keyList = keys.map { "\"\($0)\"" }.joined(separator: ",")
        let scales = Array(repeating: "0.007874", count: keys.count).joined(separator: ",")
        let json = """
        {"formatVersion":3,"generatedAt":"2026-10-22T00:00:00Z",
         "parameters":{"factors":4,"regularization":0.1,"alpha":10,"ratingBoost":1,"wishWeight":0.3,"relatedWeight":0.2},
         "keys":[\(keyList)],
         "series":[0,1,2,3,4,5],
         "adult":[0,0,0,0,0,0],
         "recommendable":[1,1,1,1,1,1],
         "scales":[\(scales)],
         "factors":"\(bytes.base64EncodedString())",
         "related":[[1,1.0],[0,1.0],[],[],[],[]],
         "neighbors":[[],[],[],[],[],[]]}
        """
        let raw = Data(json.utf8)
        let compressed = try (raw as NSData).compressed(using: .zlib) as Data
        var data = Data("PVWR".utf8)
        let id = Data("20261207-perf-test".utf8)
        func append(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(UInt32(id.count))
        data.append(id)
        append(UInt32(raw.count))
        data.append(compressed)
        return try 作品推荐模型(data: data)
    }

    @Test
    func 相关推荐复用资料库偏好快照与全量计算结果完全一致() throws {
        let model = try 构建测试推荐模型()
        let library: [作品推荐反馈] = [
            作品推荐反馈(候选编号: ["v4"], 评分: 90, 状态: .completed),
            作品推荐反馈(候选编号: ["v3"], 评分: 80, 状态: .completed)
        ]
        let direct = model.相关推荐(
            作品: ["v1"],
            资料库: library,
            类型: .visualNovel,
            包含成人内容: false,
            数量: 10
        )
        let snapshot = model.计算资料库偏好快照(资料库: library)
        let cached = model.相关推荐(
            作品: ["v1"],
            资料库: [],
            类型: .visualNovel,
            包含成人内容: false,
            数量: 10,
            已缓存偏好: snapshot
        )
        #expect(!direct.isEmpty)
        #expect(direct.map(\.编号) == cached.map(\.编号))
        for (lhs, rhs) in zip(direct, cached) {
            #expect(abs(lhs.分数 - rhs.分数) < 1e-6)
        }
    }

    // MARK: - 评论 BBCode 线性解析完整性

    @Test
    func 评论标记线性解析正确处理孤立中括号与嵌套标签() throws {
        let text = "普通[未闭合文本与[b]加粗[/b]以及[spoiler]剧透内容[/spoiler]结尾[!"
        let parsed = 评论标记解析.解析(text)
        let firstBlock = try #require(parsed.块列表.first)
        #expect(firstBlock.类型 == .正文)
        #expect(parsed.纯文本 == "普通[未闭合文本与加粗以及剧透内容结尾[!")
        #expect(parsed.含剧透)
        #expect(firstBlock.片段.contains { $0.样式.粗体 && $0.文本 == "加粗" })
        #expect(firstBlock.片段.contains { $0.样式.剧透 && $0.文本 == "剧透内容" })
    }
}
