import Combine
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI

private extension CodingUserInfoKey {
    nonisolated static let todayLocaleIdentifier = CodingUserInfoKey(
        rawValue: "com.jizpaper.PaperVN.Today.localeIdentifier"
    )!

    nonisolated static let todayContentBaseURL = CodingUserInfoKey(
        rawValue: "com.jizpaper.PaperVN.Today.contentBaseURL"
    )!
}

nonisolated struct Today清单: Decodable, Sendable {
    let schemaVersion: Int
    let currentFeed: String
}

nonisolated struct Today数据响应: Sendable {
    let data: Data
    let serverDate: Date?
}

nonisolated struct Today缓存记录: Codable, Sendable {
    let sourceBaseURL: URL
    let feedPath: String
    let feedData: Data?
}

nonisolated struct Today内容: Decodable, Sendable {
    let schemaVersion: Int
    let date: String
    /// 视觉小说的故事在 `stories` 里；动画、漫画与轻小说的故事在 `workStories` 里，排在后面。
    /// 分开放是因为旧版 App 要求每个故事都有视觉小说 ID，读到别的故事会整份放弃。
    let stories: [Today故事]
    /// 每天第一次打开Today时第一页的“过去一天的摘要”。旧版App不认识这个字段，会直接忽略。
    let digest: [Today摘要]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, date, stories, workStories, digest
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        date = try container.decode(String.self, forKey: .date)
        stories = try container.decode([Today故事].self, forKey: .stories)
            + (try container.decodeIfPresent([Today故事].self, forKey: .workStories) ?? [])
        // 一条摘要写错不影响其他摘要和当天的卡片
        digest = (try? container.decodeIfPresent([容错<Today摘要>].self, forKey: .digest))?
            .compactMap(\.value) ?? []
    }

    var contentFingerprint: String {
        stories.map { story in
            let related = story.related.map { item in
                [
                    item.type.rawValue,
                    item.id,
                    item.title,
                    item.original ?? ""
                ].joined(separator: "\u{1F}")
            }.joined(separator: "\u{1E}")

            return [
                story.id,
                story.groupID ?? "",
                story.visualNovelID,
                story.workID ?? "",
                story.accessibilityTitle,
                story.eyebrow,
                story.description,
                story.releaseDate ?? "",
                story.image?.path ?? "",
                story.image?.contentBaseURL.absoluteString ?? "",
                String(story.image?.width ?? 0),
                String(story.image?.height ?? 0),
                story.video?.source ?? "",
                story.video?.contentBaseURL.absoluteString ?? "",
                story.introduction?.contentFingerprint ?? "",
                related
            ].joined(separator: "\u{1F}")
        }.joined(separator: "\u{1D}")
            // 没有摘要时和旧版的指纹一样
            + (digest.isEmpty ? "" : "\u{1C}")
            + digest.map { item in
                [
                    item.id,
                    item.text,
                    item.detail ?? "",
                    item.subject.map { "\($0.type.rawValue):\($0.id):\($0.title)" } ?? "",
                    item.image?.path ?? "",
                    item.introduction?.contentFingerprint ?? ""
                ].joined(separator: "\u{1F}")
            }.joined(separator: "\u{1D}")
    }
}

nonisolated struct Today本地化文本: Decodable, Sendable {
    let fallback: String
    let translations: [String: String]
    let preferredLanguageIdentifier: String?

    init(from decoder: Decoder) throws {
        preferredLanguageIdentifier = decoder.userInfo[
            .todayLocaleIdentifier
        ] as? String

        if let value = try? decoder.singleValueContainer().decode(String.self) {
            guard !value.isEmpty else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Today文本不能为空。")
                )
            }
            fallback = value
            translations = [:]
            return
        }

        let container = try decoder.container(keyedBy: 动态键.self)
        var values: [String: String] = [:]
        for key in container.allKeys where key.stringValue != "translations" {
            if let value = try container.decodeIfPresent(String.self, forKey: key),
               Self.isUsable(value) {
                values[key.stringValue] = value
            }
        }
        if let nested = try container.decodeIfPresent(
            [String: String].self,
            forKey: 动态键(stringValue: "translations")!
        ) {
            values.merge(nested.filter { Self.isUsable($0.value) }) { _, new in new }
        }

        let defaultValue = values.removeValue(forKey: "default")
            ?? values["zh-Hans"]
            ?? values["zh_Hans"]
            ?? values.values.first
        guard let defaultValue, !defaultValue.isEmpty else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Today文本缺少可用内容。")
            )
        }
        fallback = defaultValue
        translations = values
    }

    var resolved: String {
        let normalizedTranslations = translations.reduce(into: [String: String]()) {
            result,
            entry in
            result[Self.normalize(entry.key)] = entry.value
        }

        for identifier in preferredLanguageIdentifiers {
            let normalizedIdentifier = Self.normalize(identifier)
            if let exact = normalizedTranslations[normalizedIdentifier] {
                return exact
            }

            let language = normalizedIdentifier.split(separator: "-").first.map(String.init)
            if language == "zh" {
                let preferredChinese = normalizedIdentifier.contains("hant")
                    || normalizedIdentifier.contains("tw")
                    || normalizedIdentifier.contains("hk")
                    ? "zh-hant"
                    : "zh-hans"
                if let chinese = normalizedTranslations[preferredChinese] {
                    return chinese
                }

                if let genericChinese = normalizedTranslations["zh"] {
                    return genericChinese
                }
                return fallback
            }

            if let language,
               let matching = normalizedTranslations.first(where: {
                   $0.key == language || $0.key.hasPrefix(language + "-")
               })?.value {
                return matching
            }
        }

        return fallback
    }

    private var preferredLanguageIdentifiers: [String] {
        [
            preferredLanguageIdentifier,
            Locale.preferredLanguages.first,
            Locale.current.identifier,
            Bundle.main.preferredLocalizations.first
        ]
        .compactMap { $0 }
    }

    private static func normalize(_ identifier: String) -> String {
        identifier
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }

    private static func isUsable(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private struct 动态键: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            return nil
        }
    }
}

nonisolated enum Today内容解码器 {
    static func decode(
        _ data: Data,
        localeIdentifier: String,
        contentBaseURL: URL = Today内容源.mirror.baseURL
    ) throws -> Today内容 {
        let decoder = JSONDecoder()
        decoder.userInfo[.todayLocaleIdentifier] = localeIdentifier
        decoder.userInfo[.todayContentBaseURL] = contentBaseURL
        return try decoder.decode(Today内容.self, from: data)
    }
}

nonisolated struct Today故事: Decodable, Identifiable, Sendable {
    let id: String
    let groupID: String?
    /// 动画、漫画与轻小说的故事为空，作品在 `workID` 里。
    let visualNovelID: String
    /// 动画、漫画或轻小说，编号与智能搜索模型一致（例如“a5114”）。
    let workID: String?
    let accessibilityTitle: String
    let eyebrow: String
    let description: String
    let releaseDate: String?
    let image: Today图片?
    let video: Today视频?
    let introduction: Today介绍内容?
    let related: [Today关联内容]

    private enum CodingKeys: String, CodingKey {
        case id
        case groupID
        case visualNovelID
        case workID
        case accessibilityTitle
        case eyebrow
        case description
        case releaseDate
        case image
        case video
        case introduction
        case related
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        groupID = try container.decodeIfPresent(String.self, forKey: .groupID)
        workID = try container.decodeIfPresent(String.self, forKey: .workID)
            .flatMap { 作品搜索结果.解析($0) == nil ? nil : $0 }
        visualNovelID = try container.decodeIfPresent(String.self, forKey: .visualNovelID) ?? ""
        accessibilityTitle = try container
            .decode(Today本地化文本.self, forKey: .accessibilityTitle)
            .resolved
        eyebrow = try container.decode(Today本地化文本.self, forKey: .eyebrow).resolved
        description = try container.decode(Today本地化文本.self, forKey: .description).resolved
        releaseDate = try container.decodeIfPresent(
            Today本地化文本.self,
            forKey: .releaseDate
        )?.resolved
        image = try container.decodeIfPresent(Today图片.self, forKey: .image)
        video = try container.decodeIfPresent(Today视频.self, forKey: .video)
        introduction = try container.decodeIfPresent(
            Today介绍内容.self,
            forKey: .introduction
        )
        related = try container.decodeIfPresent(
            [Today关联内容].self,
            forKey: .related
        ) ?? []
    }

    var 作品类型: 作品类型 {
        workID.flatMap(作品搜索结果.解析)?.类型 ?? .visualNovel
    }

    /// 卡片下方第一条关联内容：故事介绍的作品本身。
    var 主关联类型: Today关联类型 {
        Today关联类型(作品类型)
    }

    var 主作品ID: String {
        workID ?? visualNovelID
    }

    var displayedRelatedItemCount: Int {
        related.count + (
            related.contains {
                $0.type == 主关联类型 && $0.id == 主作品ID
            } ? 0 : 1
        )
    }
}

/// 过去一天的一件事：一段文字，可以搭配一部作品或一个角色，也可以配图。
nonisolated struct Today摘要: Decodable, Identifiable, Sendable {
    let id: String
    /// 主要文字，支持Markdown行内语法。
    let text: String
    /// 灰色的补充说明。
    let detail: String?
    /// 搭配的作品或角色，点按打开详情页。
    let subject: Today关联内容?
    /// 自己配的图；省略时使用作品封面或角色图片。
    let image: Today图片?
    /// 点按后打开的介绍页，格式与Today卡片的介绍页相同。
    let introduction: Today介绍内容?

    private enum CodingKeys: String, CodingKey {
        case id, text, detail, subject, image, introduction
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        text = try container.decode(Today本地化文本.self, forKey: .text).resolved
        detail = try container.decodeIfPresent(Today本地化文本.self, forKey: .detail)?.resolved
        subject = try? container.decodeIfPresent(Today关联内容.self, forKey: .subject)
        image = try? container.decodeIfPresent(Today图片.self, forKey: .image)
        introduction = try? container.decodeIfPresent(Today介绍内容.self, forKey: .introduction)
    }

    init(
        id: String,
        text: String,
        detail: String? = nil,
        subject: Today关联内容? = nil,
        image: Today图片? = nil,
        introduction: Today介绍内容? = nil
    ) {
        self.id = id
        self.text = text
        self.detail = detail
        self.subject = subject
        self.image = image
        self.introduction = introduction
    }

    /// 写了介绍时，点按卡片打开介绍页。
    var 可以打开: Bool {
        introduction != nil
    }
}

/// 解码失败时为 nil，用于让数组里写错的一项不影响其他项。
nonisolated struct 容错<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

nonisolated struct Today介绍内容: Decodable, Sendable {
    static let supportedSchemaVersion = 1

    let schemaVersion: Int
    let blocks: [Today介绍段落]
    let related: [Today关联内容]
    let author: String?

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case blocks
        case related
        case author
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        author = try container.decodeIfPresent(String.self, forKey: .author)

        guard schemaVersion == Self.supportedSchemaVersion else {
            blocks = []
            related = []
            return
        }

        blocks = try container.decodeIfPresent(
            [Today介绍段落].self,
            forKey: .blocks
        ) ?? []
        related = try container.decodeIfPresent(
            [Today关联内容].self,
            forKey: .related
        ) ?? []
    }

    init(blocks: [Today介绍段落], author: String? = nil) {
        schemaVersion = Self.supportedSchemaVersion
        self.blocks = blocks
        related = []
        self.author = author
    }

    var isSupported: Bool {
        schemaVersion == Self.supportedSchemaVersion && !blocks.isEmpty
    }

    var contentFingerprint: String {
        let blockContent = blocks.map { block in
            block.style.rawValue + "\u{1F}" + block.markdown
        }.joined(separator: "\u{1E}")
        let relatedContent = related.map { item in
            [
                item.type.rawValue,
                item.id,
                item.title,
                item.original ?? ""
            ].joined(separator: "\u{1F}")
        }.joined(separator: "\u{1E}")
        return [
            String(schemaVersion),
            author ?? "",
            blockContent,
            relatedContent
        ].joined(separator: "\u{1D}")
    }
}

nonisolated enum Today介绍段落样式: String, Decodable, Sendable {
    case primary
    case secondary
}

nonisolated struct Today介绍段落: Decodable, Sendable {
    let style: Today介绍段落样式
    let markdown: String

    init(style: Today介绍段落样式 = .primary, markdown: String) {
        self.style = style
        self.markdown = markdown
    }

    private enum CodingKeys: String, CodingKey {
        case style
        case markdown
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        style = try container.decodeIfPresent(
            Today介绍段落样式.self,
            forKey: .style
        ) ?? .primary
        markdown = try container.decode(
            Today本地化文本.self,
            forKey: .markdown
        ).resolved
    }
}

nonisolated struct Today图片: Decodable, Sendable {
    let path: String
    let width: Int
    let height: Int
    let contentBaseURL: URL

    var aspectRatio: CGFloat {
        CGFloat(width) / CGFloat(height)
    }

    var url: URL? {
        Today内容源.resolvedURL(for: path, relativeTo: contentBaseURL)
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case width
        case height
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        width = try container.decode(Int.self, forKey: .width)
        height = try container.decode(Int.self, forKey: .height)
        contentBaseURL = decoder.userInfo[.todayContentBaseURL] as? URL
            ?? Today内容源.mirror.baseURL
    }

    init(path: String, width: Int, height: Int, contentBaseURL: URL = Today内容源.mirror.baseURL) {
        self.path = path
        self.width = width
        self.height = height
        self.contentBaseURL = contentBaseURL
    }
}

nonisolated struct Today视频: Decodable, Sendable {
    let source: String
    let contentBaseURL: URL

    private enum CodingKeys: String, CodingKey {
        case url
        case path
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        source = try container.decodeIfPresent(String.self, forKey: .url)
            ?? container.decode(String.self, forKey: .path)
        contentBaseURL = decoder.userInfo[.todayContentBaseURL] as? URL
            ?? Today内容源.mirror.baseURL
    }

    var url: URL? {
        Today内容源.resolvedURL(for: source, relativeTo: contentBaseURL)
    }
}

nonisolated enum Today关联类型: String, Decodable, Sendable {
    case visualNovel
    case character
    /// 动画、漫画与轻小说只出现在 `workStories` 里（旧版 App 不认识）。编号与智能搜索模型一致。
    case anime
    case manga
    case lightNovel

    init(_ type: 作品类型) {
        switch type {
        case .anime: self = .anime
        case .manga: self = .manga
        case .lightNovel: self = .lightNovel
        case .visualNovel: self = .visualNovel
        }
    }

    var 作品类型: 作品类型? {
        switch self {
        case .anime: .anime
        case .manga: .manga
        case .lightNovel: .lightNovel
        case .visualNovel: .visualNovel
        case .character: nil
        }
    }
}

nonisolated struct Today关联内容: Decodable, Identifiable, Sendable {
    let type: Today关联类型
    let id: String
    let title: String
    let original: String?

    init(
        type: Today关联类型,
        id: String,
        title: String,
        original: String?
    ) {
        self.type = type
        self.id = id
        self.title = title
        self.original = original
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case id
        case title
        case original
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(Today关联类型.self, forKey: .type)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(Today本地化文本.self, forKey: .title).resolved
        original = try container.decodeIfPresent(String.self, forKey: .original)
    }
}

nonisolated enum Today内容源 {
    static let connect = Today内容来源(
        string: "https://papervn.jizpaper.com/connect/today/"
    )
    static let mirror = Today内容来源(
        string: "https://papervn.jizpaper.com/today/"
    )
    static let manifestURL = mirror.manifestURL

    static func feedPath(for date: String) -> String {
        "feeds/\(date).json"
    }

    static func resolvedURL(for path: String, relativeTo baseURL: URL) -> URL? {
        guard !path.isEmpty else { return nil }
        return URL(string: path, relativeTo: baseURL)?.absoluteURL
    }

    static func preferredSources(
        connectEnabled: Bool = PaperVNConnect自动策略.自动转发已启用
    ) -> [Today内容来源] {
        connectEnabled ? [connect] : [mirror]
    }
}

nonisolated struct Today内容来源: Sendable, Equatable {
    let baseURL: URL
    let manifestURL: URL
    let cachePrefix: String

    init(string: String) {
        baseURL = URL(string: string)!
        manifestURL = baseURL.appending(path: "manifest.json")
        cachePrefix = Self.cachePrefix(for: baseURL)
    }

    private static func cachePrefix(for baseURL: URL) -> String {
        let host = baseURL.host ?? "today"
        let path = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedPath = path.isEmpty ? "root" : path.replacingOccurrences(of: "/", with: "-")
        return host + "-" + normalizedPath
    }
}

nonisolated enum Today日期工具 {
    static let timeZone = TimeZone(identifier: "Asia/Shanghai")!

    static func isValidFeedDate(_ value: String) -> Bool {
        value.range(
            of: #"^\d{4}-\d{2}-\d{2}$"#,
            options: .regularExpression
        ) != nil
    }

    static func string(from date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents(
            [.year, .month, .day],
            from: date
        )
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    static func date(from value: String) -> Date? {
        guard isValidFeedDate(value) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(
            calendar: calendar,
            year: Int(value.prefix(4)),
            month: Int(value.dropFirst(5).prefix(2)),
            day: Int(value.suffix(2))
        )
        return calendar.date(from: components)
    }
}

enum Today服务错误: LocalizedError, Sendable {
    case invalidResponse
    case unsupportedSchema
    case invalidContent
    case noContentForDate

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            String(localized: "Today服务返回了无效响应。")
        case .unsupportedSchema:
            String(localized: "更新到最新版本以查看此页面。")
        case .invalidContent:
            String(localized: "Today内容暂时不可用。")
        case .noContentForDate:
            String(localized: "今天还没有准备Today内容。")
        }
    }
}

actor Today名称服务 {
    static let shared = Today名称服务()

    private let endpoint = URL(string: "https://api.vndb.org/kana")!
    private let session = URLSession.shared
    private let decoder = JSONDecoder()

    private struct 作品响应: Decodable {
        let results: [作品名称]
    }

    private struct 作品名称: Decodable {
        let title: String
        let titles: [用户多语言标题]?
        let image: 作品图片?
    }

    private struct 作品图片: Decodable {
        let url: String?
        let dims: [Int]?
    }

    private struct 角色响应: Decodable {
        let results: [角色名称]
    }

    private struct 角色名称: Decodable {
        let name: String
        let original: String?
    }

    func fetchVisualNovelName(id: String) async throws -> Today视觉小说名称 {
        let response: 作品响应 = try await fetch(
            endpoint: "vn",
            id: id,
            fields: "title,titles{lang,title,latin,official,main},image{url,dims}"
        )
        guard let result = response.results.first else {
            throw Today服务错误.invalidContent
        }
        return Today视觉小说名称(
            id: id,
            title: result.title,
            titles: result.titles,
            imageURL: result.image?.url.flatMap(URL.init(string:)),
            imageDimensions: result.image?.dims
        )
    }

    func fetchCharacterName(id: String) async throws -> Today角色名称 {
        let response: 角色响应 = try await fetch(
            endpoint: "character",
            id: id,
            fields: "name,original"
        )
        guard let result = response.results.first else {
            throw Today服务错误.invalidContent
        }
        return Today角色名称(
            id: id,
            name: result.name,
            original: result.original
        )
    }

    private func fetch<Response: Decodable>(
        endpoint: String,
        id: String,
        fields: String
    ) async throws -> Response {
        let url = self.endpoint.appendingPathComponent(endpoint)
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(
            withJSONObject: [
                "filters": ["id", "=", id],
                "fields": fields,
                "results": 1
            ]
        )

        let (data, response) = try await PaperVNConnect网络设置.发送请求(
            request,
            session: session
        )
        guard (200...299).contains(response.statusCode),
              !data.isEmpty else {
            throw Today服务错误.invalidResponse
        }
        return try decoder.decode(Response.self, from: data)
    }
}

actor Today服务 {
    static let shared = Today服务()
    private static let inMemoryCacheLifetime: TimeInterval = 60

    private let session: URLSession
    private let cacheDirectory: URL
    private let decoder = JSONDecoder()
    private var cachedFeeds: [String: (feed: Today内容, loadedAt: Date)] = [:]

    init(
        session: URLSession = .shared,
        cacheDirectory: URL? = nil
    ) {
        self.session = session

        let cachesRoot = cacheDirectory ?? FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first!
        self.cacheDirectory = cacheDirectory == nil
            ? cachesRoot.appendingPathComponent(
                "PaperVNToday",
                isDirectory: true
            )
            : cachesRoot

        try? FileManager.default.createDirectory(
            at: self.cacheDirectory,
            withIntermediateDirectories: true
        )
    }

    func cachedFeed(
        localeIdentifier: String,
        previewDate: String? = nil,
        now: Date = Date()
    ) -> Today内容? {
        let effectivePreviewDate = validPreviewDate(previewDate)
        let cacheKey = requestCacheKey(
            localeIdentifier: localeIdentifier,
            previewDate: effectivePreviewDate,
            now: now
        )
        if let cached = cachedFeeds[cacheKey] {
            removeExpiredFeedCaches(
                currentDate: cached.feed.date
            )
            return cached.feed
        }

        if let record = loadSuccessfulCacheRecord(
            previewDate: effectivePreviewDate
        ),
           let source = Today内容源.preferredSources().first(where: { $0.baseURL == record.sourceBaseURL }),
           let cached = loadCachedFeed(
               at: record.feedPath,
               data: record.feedData,
               expectedDate: effectivePreviewDate,
               localeIdentifier: localeIdentifier,
               source: source
           ) {
            cachedFeeds[cacheKey] = (cached.feed, now)
            removeExpiredFeedCaches(currentDate: cached.feed.date)
            return cached.feed
        }

        for source in Today内容源.preferredSources() {
            guard let manifestData = cachedData(
                cacheName: cacheName(for: "manifest.json", in: source)
            ),
                let manifest = try? decoder.decode(
                    Today清单.self,
                    from: manifestData
                ),
                manifest.schemaVersion == 1
            else { continue }

            let feedPath = effectivePreviewDate.map(Today内容源.feedPath(for:))
                ?? manifest.currentFeed
            guard let cached = loadCachedFeed(
                at: feedPath,
                expectedDate: effectivePreviewDate,
                localeIdentifier: localeIdentifier,
                source: source
            ) else { continue }

            saveSuccessfulCacheRecord(
                source: source,
                feedPath: feedPath,
                feedData: cached.data,
                previewDate: effectivePreviewDate
            )
            cachedFeeds[cacheKey] = (cached.feed, now)
            removeExpiredFeedCaches(currentDate: cached.feed.date)
            return cached.feed
        }

        return nil
    }

    func load(
        localeIdentifier: String,
        previewDate: String? = nil,
        forceRefresh: Bool = false
    ) async throws -> Today内容 {
        let effectivePreviewDate = validPreviewDate(previewDate)
        let cacheKey = requestCacheKey(
            localeIdentifier: localeIdentifier,
            previewDate: effectivePreviewDate,
            now: Date()
        )
        if !forceRefresh,
           let cached = cachedFeeds[cacheKey],
           Date().timeIntervalSince(cached.loadedAt)
                < Self.inMemoryCacheLifetime {
            return cached.feed
        }
        let sources = Today内容源.preferredSources()
        var lastError: Error?

        for (index, source) in sources.enumerated() {
            do {
                let feed = try await load(
                    from: source,
                    localeIdentifier: localeIdentifier,
                    previewDate: effectivePreviewDate,
                    forceRefresh: forceRefresh,
                    allowCachedFallback: index == sources.count - 1
                )
                cachedFeeds[cacheKey] = (feed, Date())
                removeExpiredFeedCaches(
                    currentDate: feed.date
                )
                return feed
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }

        throw lastError ?? Today服务错误.invalidResponse
    }

    private func load(
        from source: Today内容来源,
        localeIdentifier: String,
        previewDate: String?,
        forceRefresh: Bool,
        allowCachedFallback: Bool
    ) async throws -> Today内容 {
        let manifestResponse = try await data(
            from: source.manifestURL,
            cacheName: cacheName(for: "manifest.json", in: source),
            forceRefresh: true,
            allowCachedFallback: allowCachedFallback
        )
        let manifest = try decoder.decode(
            Today清单.self,
            from: manifestResponse.data
        )
        guard manifest.schemaVersion == 1 else {
            throw Today服务错误.unsupportedSchema
        }

        if let previewDate,
           Today日期工具.isValidFeedDate(previewDate) {
            return try await loadFeed(
                at: Today内容源.feedPath(for: previewDate),
                expectedDate: previewDate,
                localeIdentifier: localeIdentifier,
                forceRefresh: forceRefresh,
                contentBaseURL: source.baseURL,
                allowCachedFallback: allowCachedFallback,
                source: source,
                previewDate: previewDate
            )
        }

        if let serverDate = manifestResponse.serverDate {
            let date = Today日期工具.string(from: serverDate)
            let feedPath = Today内容源.feedPath(for: date)
            return try await loadFeed(
                at: feedPath,
                expectedDate: date,
                localeIdentifier: localeIdentifier,
                forceRefresh: forceRefresh,
                contentBaseURL: source.baseURL,
                allowCachedFallback: allowCachedFallback,
                source: source,
                previewDate: nil
            )
        }

        return try await loadFeed(
            at: manifest.currentFeed,
            expectedDate: nil,
            localeIdentifier: localeIdentifier,
            forceRefresh: forceRefresh,
            contentBaseURL: source.baseURL,
            allowCachedFallback: allowCachedFallback,
            source: source,
            previewDate: nil
        )
    }

    private func loadFeed(
        at path: String,
        expectedDate: String?,
        localeIdentifier: String,
        forceRefresh: Bool,
        contentBaseURL: URL,
        allowCachedFallback: Bool,
        source: Today内容来源,
        previewDate: String?
    ) async throws -> Today内容 {
        let feedURL = try repositoryURL(for: path, baseURL: contentBaseURL)
        let feedResponse = try await data(
            from: feedURL,
            cacheName: cacheName(for: path, in: source),
            forceRefresh: forceRefresh,
            allowCachedFallback: allowCachedFallback
        )
        let feed = try Today内容解码器.decode(
            feedResponse.data,
            localeIdentifier: localeIdentifier,
            contentBaseURL: contentBaseURL
        )
        try validate(feed, expectedDate: expectedDate)
        saveSuccessfulCacheRecord(
            source: source,
            feedPath: path,
            feedData: feedResponse.data,
            previewDate: previewDate
        )
        return feed
    }

    private func data(
        from url: URL,
        cacheName: String,
        forceRefresh: Bool,
        allowCachedFallback: Bool
    ) async throws -> Today数据响应 {
        let cachedURL = cacheDirectory.appendingPathComponent(cacheName)
        let requestURL: URL
        if forceRefresh,
           var components = URLComponents(
               url: url,
               resolvingAgainstBaseURL: false
           ) {
            var queryItems = components.queryItems ?? []
            queryItems.append(
                URLQueryItem(
                    name: "_papervn_refresh",
                    value: UUID().uuidString
                )
            )
            components.queryItems = queryItems
            requestURL = components.url ?? url
        } else {
            requestURL = url
        }
        var request = URLRequest(
            url: requestURL,
            cachePolicy: forceRefresh
                ? .reloadIgnoringLocalAndRemoteCacheData
                : .useProtocolCachePolicy,
            timeoutInterval: 20
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if forceRefresh {
            request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
            request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        }

        do {
            let (data, response) = try await PaperVNConnect网络设置.发送请求(
                request,
                session: session
            )
            if response.statusCode == 404 {
                throw Today服务错误.noContentForDate
            }
            guard (200...299).contains(response.statusCode), !data.isEmpty else {
                throw Today服务错误.invalidResponse
            }
            try? data.write(to: cachedURL, options: .atomic)
            return Today数据响应(
                data: data,
                serverDate: serverDate(from: response)
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch Today服务错误.noContentForDate {
            throw Today服务错误.noContentForDate
        } catch {
            if allowCachedFallback,
               let cachedData = try? Data(contentsOf: cachedURL),
               !cachedData.isEmpty {
                return Today数据响应(data: cachedData, serverDate: nil)
            }
            throw error
        }
    }

    private func serverDate(from response: HTTPURLResponse) -> Date? {
        guard let value = response.value(forHTTPHeaderField: "Date") else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value)
    }

    private func repositoryURL(for path: String, baseURL: URL) throws -> URL {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains(".."),
              let url = URL(
                string: path,
                relativeTo: baseURL
              )?.absoluteURL,
              url.host == baseURL.host else {
            throw Today服务错误.invalidContent
        }
        return url
    }

    private func cacheName(for path: String, in source: Today内容来源) -> String {
        source.cachePrefix + "-" + path.replacingOccurrences(of: "/", with: "-")
    }

    private func requestCacheKey(
        localeIdentifier: String,
        previewDate: String?,
        now: Date
    ) -> String {
        localeIdentifier + "|"
            + (previewDate ?? Today日期工具.string(from: now))
    }

    private func validPreviewDate(_ previewDate: String?) -> String? {
        guard let previewDate,
              Today日期工具.isValidFeedDate(previewDate) else { return nil }
        return previewDate
    }

    private func loadCachedFeed(
        at path: String,
        data preferredData: Data? = nil,
        expectedDate: String?,
        localeIdentifier: String,
        source: Today内容来源
    ) -> (feed: Today内容, data: Data)? {
        guard (try? repositoryURL(for: path, baseURL: source.baseURL)) != nil,
              let data = preferredData ?? cachedData(
                  cacheName: cacheName(for: path, in: source)
              ),
              !data.isEmpty,
              let feed = try? Today内容解码器.decode(
                  data,
                  localeIdentifier: localeIdentifier,
                  contentBaseURL: source.baseURL
              ),
              (try? validate(feed, expectedDate: expectedDate)) != nil else {
            return nil
        }
        return (feed, data)
    }

    private func removeExpiredFeedCaches(currentDate: String) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        let calendar = Calendar(identifier: .gregorian)
        guard let current = calendar.date(
            from: DateComponents(
                calendar: calendar,
                year: Int(currentDate.prefix(4)),
                month: Int(currentDate.dropFirst(5).prefix(2)),
                day: Int(currentDate.suffix(2))
            )
        ) else {
            return
        }
        let daysToKeep = 缓存策略.当前 == .more ? 2 : 1
        let cutoff = calendar.date(
            byAdding: .day,
            value: -(daysToKeep - 1),
            to: current
        ) ?? current
        for file in files {
            let name = file.lastPathComponent
            guard let dateString = name.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression),
                  let date = Today日期工具.date(from: String(name[dateString])) else {
                continue
            }
            if date < cutoff {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func cachedData(cacheName: String) -> Data? {
        let url = cacheDirectory.appendingPathComponent(cacheName)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return nil
        }
        return data
    }

    private func loadSuccessfulCacheRecord(
        previewDate: String?
    ) -> Today缓存记录? {
        guard let data = cachedData(
            cacheName: successfulCacheRecordName(previewDate: previewDate)
        ) else { return nil }
        return try? decoder.decode(Today缓存记录.self, from: data)
    }

    private func saveSuccessfulCacheRecord(
        source: Today内容来源,
        feedPath: String,
        feedData: Data,
        previewDate: String?
    ) {
        let record = Today缓存记录(
            sourceBaseURL: source.baseURL,
            feedPath: feedPath,
            feedData: feedData
        )
        guard let data = try? JSONEncoder().encode(record) else { return }
        let url = cacheDirectory.appendingPathComponent(
            successfulCacheRecordName(previewDate: previewDate)
        )
        try? data.write(to: url, options: .atomic)
    }

    private func successfulCacheRecordName(previewDate: String?) -> String {
        guard let previewDate else { return "last-successful-feed.json" }
        return "last-successful-feed-\(previewDate).json"
    }

    private func validate(
        _ feed: Today内容,
        expectedDate: String?
    ) throws {
        guard (1...2).contains(feed.schemaVersion) else {
            throw Today服务错误.unsupportedSchema
        }
        guard !feed.date.isEmpty,
              expectedDate == nil || feed.date == expectedDate else {
            throw Today服务错误.noContentForDate
        }
        // 只有摘要、没有卡片的一天也算有内容：简报照常显示摘要
        guard !feed.stories.isEmpty || !feed.digest.isEmpty,
              feed.stories.allSatisfy({ story in
                  !story.id.isEmpty
                      && (!story.visualNovelID.isEmpty || story.workID != nil)
                      && !story.accessibilityTitle.isEmpty
                      && (story.image == nil || (
                          !story.image!.path.isEmpty
                              && story.image!.width > 0
                              && story.image!.height > 0
                      ))
                      && (story.video == nil || story.video!.url != nil)
              }) else {
            throw Today服务错误.noContentForDate
        }
    }
}

@MainActor
final class Today视图模型: ObservableObject {
    private static let unavailableRetryInterval: TimeInterval = 15 * 60

    @Published private(set) var feed: Today内容?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isTodayUnavailable = false
    @Published private(set) var isUnsupportedContent = false

    private let service: Today服务
    private var prefetchTask: Task<Void, Never>?
    private var unavailableIdentity: String?
    private var unavailableRetryAfter: Date?
    private var loadedIdentity: String?

    init(service: Today服务 = .shared) {
        self.service = service
    }

    func load(
        localeIdentifier: String,
        previewDate: String? = nil,
        connectEnabled: Bool = PaperVNConnect自动策略.自动转发已启用,
        forceRefresh: Bool = false,
        now: Date = Date()
    ) async {
        guard !isLoading else { return }
        let identity = Self.requestIdentity(
            localeIdentifier: localeIdentifier,
            previewDate: previewDate,
            connectEnabled: connectEnabled,
            now: now
        )
        if !forceRefresh,
           unavailableIdentity == identity,
           let unavailableRetryAfter,
           now < unavailableRetryAfter {
            return
        }

        if let loadedIdentity, loadedIdentity != identity {
            feed = nil
            errorMessage = nil
            isTodayUnavailable = false
            isUnsupportedContent = false
        }
        isLoading = true
        errorMessage = nil
        isTodayUnavailable = false
        isUnsupportedContent = false
        defer { isLoading = false }

        if feed == nil,
           let cachedFeed = await service.cachedFeed(
               localeIdentifier: localeIdentifier,
               previewDate: previewDate,
               now: now
           ) {
            apply(cachedFeed, identity: identity)
        }

        do {
            let loadedFeed = try await service.load(
                localeIdentifier: localeIdentifier,
                previewDate: previewDate,
                forceRefresh: true
            )
            apply(loadedFeed, identity: identity)
        } catch is CancellationError {
            return
        } catch Today服务错误.noContentForDate {
            guard feed == nil else { return }
            feed = nil
            loadedIdentity = identity
            isTodayUnavailable = true
            isUnsupportedContent = false
            errorMessage = nil
            unavailableIdentity = identity
            unavailableRetryAfter = now.addingTimeInterval(
                Self.unavailableRetryInterval
            )
        } catch Today服务错误.unsupportedSchema {
            guard feed == nil else { return }
            feed = nil
            loadedIdentity = identity
            isTodayUnavailable = false
            isUnsupportedContent = true
            errorMessage = nil
        } catch {
            if feed == nil {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func apply(_ loadedFeed: Today内容, identity: String) {
        let feedChanged = feed?.date != loadedFeed.date
            || feed?.contentFingerprint != loadedFeed.contentFingerprint
        if feedChanged || feed == nil {
            feed = loadedFeed
        }
        loadedIdentity = identity
        isTodayUnavailable = false
        isUnsupportedContent = false
        unavailableIdentity = nil
        unavailableRetryAfter = nil

        guard feedChanged else { return }
        prefetchTask?.cancel()
        prefetchTask = Task.detached(priority: .utility) { [loadedFeed] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await Today图片加载器.shared.prefetch(
                stories: Array(loadedFeed.stories.dropFirst(2))
            )
        }
    }

    func cancelPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
    }

    private static func requestIdentity(
        localeIdentifier: String,
        previewDate: String?,
        connectEnabled: Bool,
        now: Date
    ) -> String {
        localeIdentifier + "|"
            + String(connectEnabled) + "|"
            + (previewDate ?? Today日期工具.string(from: now))
    }
}

struct Today视觉小说名称: Sendable {
    let id: String
    let title: String
    let titles: [用户多语言标题]?
    let imageURL: URL?
    let imageDimensions: [Int]?
}

struct Today角色名称: Sendable {
    let id: String
    let name: String
    let original: String?
}

nonisolated final class Today故事图片资源: @unchecked Sendable {
    let full: CGImage

    init(full: CGImage) {
        self.full = full
    }

    var memoryCost: Int {
        full.bytesPerRow * full.height
    }
}

actor Today图片加载器 {
    static let shared = Today图片加载器()

    private static let sharedCIContext = CIContext(options: [.cacheIntermediates: false])
    private let cache = NSCache<NSString, CGImage>()
    private let storyCache = NSCache<NSString, Today故事图片资源>()
    private let diskCacheDirectory: URL
    private let maximumConcurrentLoads = 3
    private let maximumConcurrentStoryRenders = 2
    private var activeLoadCount = 0
    private var activeStoryRenderCount = 0
    private var loadWaiters: [(id: UUID, continuation: CheckedContinuation<Void, Error>)] = []
    private var storyRenderWaiters: [(id: UUID, continuation: CheckedContinuation<Void, Error>)] = []
    private var imageTasks: [String: Task<CGImage, Error>] = [:]
    private var dataTasks: [URL: Task<Data, Error>] = [:]
    private var storyTasks: [String: Task<Today故事图片资源, Error>] = [:]
    private var lastDiskCleanupDay: String?

    init() {
        let cachesRoot = FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first!
        diskCacheDirectory = cachesRoot.appendingPathComponent(
            "PaperVNTodayImages-v1",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(
            at: diskCacheDirectory,
            withIntermediateDirectories: true
        )
        cache.countLimit = 48
        cache.totalCostLimit = 64 * 1_024 * 1_024
        storyCache.countLimit = 6
        storyCache.totalCostLimit = 96 * 1_024 * 1_024
    }

    func prefetch(stories: [Today故事]) async {
        // 只预取原始图片数据进磁盘/内存缓存，避免用估算的 relatedHeightRatio 预先做整张模糊合成（展示时实际比例不同会导致 100% 重复模糊）
        for story in stories {
            guard !Task.isCancelled else { return }
            guard let url = story.image?.url else { continue }
            do {
                _ = try await imageData(from: url)
            } catch is CancellationError {
                return
            } catch {
                continue
            }
        }
    }

    func storyImages(
        from url: URL,
        relatedItemCount: Int,
        cardAspectRatio: CGFloat = Today布局.cardAspectRatio,
        relatedHeightRatio: CGFloat? = nil
    ) async throws -> Today故事图片资源 {
        let itemCount = max(1, relatedItemCount)
        let rawRelatedRatio = max(
            relatedHeightRatio
                ?? Today布局.relatedRowHeightRatio * CGFloat(itemCount),
            0
        )
        let quantizedCard = (cardAspectRatio * 100).rounded() / 100
        let quantizedRelated = (rawRelatedRatio * 50).rounded() / 50
        let key = "\(url.absoluteString)#cardRatio=\(quantizedCard)#relatedRatio=\(quantizedRelated)"
        let cacheKey = key as NSString
        if let cached = storyCache.object(forKey: cacheKey) {
            return cached
        }
        if let task = storyTasks[key] {
            return try await task.value
        }

        let task = Task<Today故事图片资源, Error>(priority: .utility) { [self] in
            try await renderStoryImages(
                from: url,
                cardAspectRatio: quantizedCard,
                relatedHeightRatio: quantizedRelated
            )
        }
        storyTasks[key] = task
        defer { storyTasks[key] = nil }

        let images = try await task.value
        storyCache.setObject(
            images,
            forKey: cacheKey,
            cost: images.memoryCost
        )
        return images
    }

    func image(from url: URL, maximumPixelSize: Int) async throws -> CGImage {
        let key = "\(url.absoluteString)#\(maximumPixelSize)"
        let cacheKey = key as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        if let task = imageTasks[key] {
            return try await task.value
        }

        let task = Task<CGImage, Error>(priority: .utility) { [self] in
            try await loadImage(from: url, maximumPixelSize: maximumPixelSize)
        }
        imageTasks[key] = task
        defer { imageTasks[key] = nil }

        let image = try await task.value
        cache.setObject(
            image,
            forKey: cacheKey,
            cost: image.bytesPerRow * image.height
        )
        return image
    }

    private func loadImage(
        from url: URL,
        maximumPixelSize: Int
    ) async throws -> CGImage {
        let data = try await imageData(from: url)

        let image = try await Task.detached(priority: .utility) {
            let sourceOptions = [
                kCGImageSourceShouldCache: false
            ] as CFDictionary
            guard let source = CGImageSourceCreateWithData(
                data as CFData,
                sourceOptions
            ) else {
                throw Today服务错误.invalidContent
            }
            let thumbnailOptions = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize
            ] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                thumbnailOptions
            ) else {
                throw Today服务错误.invalidContent
            }
            return image
        }.value
        return image
    }

    private func renderStoryImages(
        from url: URL,
        cardAspectRatio: CGFloat,
        relatedHeightRatio: CGFloat
    ) async throws -> Today故事图片资源 {
        let data = try await imageData(from: url)
        try await acquireStoryRenderSlot()
        defer { releaseStoryRenderSlot() }

        let maximumPixelSize = Today布局.storyImageMaximumPixelSize
        let blurRadius = Today布局.storyImageBlurRadius

        return try await Task.detached(priority: .utility) {
            let sourceOptions = [
                kCGImageSourceShouldCache: false
            ] as CFDictionary
            guard let source = CGImageSourceCreateWithData(
                data as CFData,
                sourceOptions
            ) else {
                throw Today服务错误.invalidContent
            }
            let thumbnailOptions = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize
            ] as CFDictionary
            guard let decodedImage = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                thumbnailOptions
            ) else {
                throw Today服务错误.invalidContent
            }

            let sourceImage = CIImage(cgImage: decodedImage)
            let outputWidth = CGFloat(decodedImage.width)
            let cardHeight = floor(outputWidth / cardAspectRatio)
            let relatedHeight = max(
                1,
                floor(
                    outputWidth * relatedHeightRatio
                )
            )
            let extent = CGRect(
                x: 0,
                y: 0,
                width: outputWidth,
                height: cardHeight + relatedHeight
            )
            let scale = max(
                extent.width / sourceImage.extent.width,
                extent.height / sourceImage.extent.height
            )
            let scaledImage = sourceImage.transformed(
                by: CGAffineTransform(scaleX: scale, y: scale)
            )
            let baseImage = scaledImage
                .transformed(
                    by: CGAffineTransform(
                        translationX: extent.midX - scaledImage.extent.midX,
                        y: extent.midY - scaledImage.extent.midY
                    )
                )
                .cropped(to: extent)
            let blurDownscale: CGFloat = 0.5
            let blurredImage = baseImage
                .clampedToExtent()
                .transformed(by: CGAffineTransform(scaleX: blurDownscale, y: blurDownscale))
                .applyingFilter(
                    "CIGaussianBlur",
                    parameters: [kCIInputRadiusKey: blurRadius * blurDownscale]
                )
                .transformed(by: CGAffineTransform(scaleX: 1 / blurDownscale, y: 1 / blurDownscale))
                .cropped(to: extent)
            let context = Self.sharedCIContext
            guard let gradientMask = CIFilter(
                name: "CISmoothLinearGradient",
                parameters: [
                    "inputPoint0": CIVector(
                        x: extent.midX,
                        y: extent.minY
                    ),
                    "inputColor0": CIColor(
                        red: 1,
                        green: 1,
                        blue: 1,
                        alpha: 1
                    ),
                    "inputPoint1": CIVector(
                        x: extent.midX,
                        y: relatedHeight + cardHeight * 0.58
                    ),
                    "inputColor1": CIColor(
                        red: 0,
                        green: 0,
                        blue: 0,
                        alpha: 0
                    )
                ]
            )?.outputImage?.cropped(to: extent) else {
                throw Today服务错误.invalidContent
            }
            let fullImage = blurredImage.applyingFilter(
                "CIBlendWithMask",
                parameters: [
                    kCIInputBackgroundImageKey: baseImage,
                    kCIInputMaskImageKey: gradientMask
                ]
            )
            guard let renderedFullImage = context.createCGImage(
                fullImage,
                from: extent
            ) else {
                throw Today服务错误.invalidContent
            }

            return Today故事图片资源(
                full: renderedFullImage
            )
        }.value
    }

    private func imageData(from url: URL) async throws -> Data {
        if let task = dataTasks[url] {
            return try await task.value
        }

        let task = Task<Data, Error>(priority: .utility) { [self] in
            try await loadData(from: url)
        }
        dataTasks[url] = task
        defer { dataTasks[url] = nil }
        return try await task.value
    }

    private func loadData(from url: URL) async throws -> Data {
        cleanupExpiredDiskImages()
        let cachedURL = diskURL(for: url)
        if let cachedData = try? Data(contentsOf: cachedURL),
           !cachedData.isEmpty {
            return cachedData
        }

        try await acquireLoadSlot()
        defer { releaseLoadSlot() }

        var request = URLRequest(
            url: url,
            cachePolicy: .useProtocolCachePolicy,
            timeoutInterval: 30
        )
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let (downloadedData, response) = try await PaperVNConnect网络设置
            .发送图片请求(
                request,
                session: .shared
            )
        guard (200...299).contains(response.statusCode),
              !downloadedData.isEmpty else {
            throw Today服务错误.invalidResponse
        }
        persistData(downloadedData, to: cachedURL)
        return downloadedData
    }

    private func cleanupExpiredDiskImages() {
        let currentDay = Today日期工具.string(from: Date())
        guard lastDiskCleanupDay != currentDay else { return }
        lastDiskCleanupDay = currentDay
        let daysToKeep = 缓存策略.当前 == .more ? 2 : 1
        let cutoff = Date().addingTimeInterval(
            -TimeInterval(daysToKeep) * 24 * 60 * 60
        )
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: diskCacheDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for file in files {
            let modified = (try? file.resourceValues(
                forKeys: [.contentModificationDateKey]
            ).contentModificationDate) ?? nil
            if let modified, modified < cutoff {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func acquireLoadSlot() async throws {
        try Task.checkCancellation()
        if activeLoadCount < maximumConcurrentLoads {
            activeLoadCount += 1
            return
        }
        let waiterID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                loadWaiters.append((waiterID, continuation))
            }
        } onCancel: {
            Task { await self.cancelLoadWaiter(id: waiterID) }
        }
    }

    private func cancelLoadWaiter(id: UUID) {
        if let index = loadWaiters.firstIndex(where: { $0.id == id }) {
            let waiter = loadWaiters.remove(at: index)
            waiter.continuation.resume(throwing: CancellationError())
        }
    }

    private func releaseLoadSlot() {
        if !loadWaiters.isEmpty {
            let next = loadWaiters.removeFirst()
            next.continuation.resume()
        } else {
            activeLoadCount = max(0, activeLoadCount - 1)
        }
    }

    private func acquireStoryRenderSlot() async throws {
        try Task.checkCancellation()
        if activeStoryRenderCount < maximumConcurrentStoryRenders {
            activeStoryRenderCount += 1
            return
        }
        let waiterID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                storyRenderWaiters.append((waiterID, continuation))
            }
        } onCancel: {
            Task { await self.cancelStoryRenderWaiter(id: waiterID) }
        }
    }

    private func cancelStoryRenderWaiter(id: UUID) {
        if let index = storyRenderWaiters.firstIndex(where: { $0.id == id }) {
            let waiter = storyRenderWaiters.remove(at: index)
            waiter.continuation.resume(throwing: CancellationError())
        }
    }

    private func releaseStoryRenderSlot() {
        if !storyRenderWaiters.isEmpty {
            let next = storyRenderWaiters.removeFirst()
            next.continuation.resume()
        } else {
            activeStoryRenderCount = max(0, activeStoryRenderCount - 1)
        }
    }

    private func diskURL(for url: URL) -> URL {
        var safeKey = ""
        safeKey.reserveCapacity(url.absoluteString.count)
        for scalar in url.absoluteString.unicodeScalars {
            let v = scalar.value
            if (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || v == 46 || v == 95 || v == 45 {
                safeKey.unicodeScalars.append(scalar)
            } else {
                safeKey.append("_")
            }
        }
        return diskCacheDirectory
            .appendingPathComponent(safeKey)
            .appendingPathExtension("image")
    }

    private func persistData(_ data: Data, to url: URL) {
        Task.detached(priority: .utility) {
            try? data.write(to: url, options: .atomic)
        }
    }

}

nonisolated enum Today布局 {
    static let cardAspectRatio: CGFloat = 1.00
    static let iPadCardAspectRatio: CGFloat = 4.0 / 3.0
    static let videoCardAspectRatio: CGFloat = 16.0 / 9.0
    static let introductionCoverHeight: CGFloat = 440
    static let storyCornerRadius: CGFloat = 26
    static let iPadStoryCornerRadius: CGFloat = 28
    static let groupedContainerCornerRadius: CGFloat = 32
    static let iPadGroupedContainerCornerRadius: CGFloat = 24
    static let groupedContainerPadding: CGFloat = 16
    static let iPadGroupedContainerPadding: CGFloat = 12
    static let groupedCardCornerRadius: CGFloat = 16
    static let iPadGroupedCardCornerRadius: CGFloat = 12
    static let relatedRowHeight: CGFloat = 66
    static let storyImageMaximumPixelSize = 1_600
    static let storyImageBlurRadius = 48.0
    static let relatedRowHeightRatio: CGFloat = 0.12
    static let relatedGlassInset: CGFloat = 8
    static let relatedDividerHeight: CGFloat = 0.5

    static func relatedContentHeight(itemCount: Int) -> CGFloat {
        let dividerCount = max(itemCount - 1, 0)
        return relatedRowHeight * CGFloat(itemCount)
            + relatedDividerHeight * CGFloat(dividerCount)
    }

    static func relatedGlassRowHeight(itemCount: Int) -> CGFloat {
        let count = max(itemCount, 1)
        let dividerHeight = relatedDividerHeight * CGFloat(count - 1)
        return max(
            (
                relatedContentHeight(itemCount: count)
                    - dividerHeight
            ) / CGFloat(count),
            44
        )
    }

}
