import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// App 与小组件扩展共用：App 把今后几天的生日与播出写成一份快照放进 App Group，小组件只读这份快照。
// 小组件不读资料库、作品映射和设置（内存只有约 30 MB），标题、名字、图片是否受限都由 App 事先决定好。

/// 一个过生日的角色。名字与作品名已经按 App 的语言设置选好。
nonisolated struct 小组件生日: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let 名字: String
    /// 名字是日文（用冬青黑体）。
    let 名字是日语: Bool
    let 作品: String?
    /// 受限制的图片不写入（小组件上没有逐张点按解除模糊的机会）。
    let 图片: String?
    let 月: Int
    let 日: Int
    /// 点按后打开的 papervn:// 地址。
    let 链接: String?
}

/// 一部动画的一次放送。
nonisolated struct 小组件放送: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let 标题: String
    let 标题是日语: Bool
    let 封面: String?
    let 话数: Int
    let 放送时间: Date
    /// 在资料库里。
    let 在资料库: Bool
    /// 资料库里的状态（已按 App 的语言写好），不在资料库里时为 nil。
    let 状态: String?
    let 链接: String?
}

nonisolated struct 小组件快照: Codable, Equatable, Sendable {
    static let 当前版本 = 1
    /// 生日与播出都写今天起的这么多天，这段时间不打开 App 小组件也能每天更新。
    static let 天数 = 7

    var 版本 = 小组件快照.当前版本
    var 更新时间 = Date()
    /// 紧急回避或家长控制生效：小组件不显示任何作品与角色。
    var 已隐藏 = false
    /// 写入时的那一天（本地时区的零点）。
    var 开始日: Date
    var 天数 = 小组件快照.天数
    var 生日: [小组件生日] = []
    /// 隐藏了延迟免费功能时不显示动画。
    var 显示放送 = true
    /// 放送表读取失败时为 false，小组件提示打开 App。
    var 放送已载入 = false
    var 放送: [小组件放送] = []

    /// 除更新时间外内容相同。
    func 内容相同(_ other: 小组件快照) -> Bool {
        var a = self
        a.更新时间 = other.更新时间
        return a == other
    }

    /// 快照里有没有这一天的数据。
    func 包含(_ day: Date) -> Bool {
        let calendar = 小组件日历.日历
        guard let end = calendar.date(byAdding: .day, value: 天数, to: 开始日) else { return false }
        return day >= 开始日 && day < end
    }

    func 生日(在 day: Date) -> [小组件生日] {
        let calendar = 小组件日历.日历
        let month = calendar.component(.month, from: day)
        let dayOfMonth = calendar.component(.day, from: day)
        return 生日.filter { $0.月 == month && $0.日 == dayOfMonth }
    }

    func 放送(在 day: Date) -> [小组件放送] {
        let calendar = 小组件日历.日历
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return 放送
            .filter { $0.放送时间 >= start && $0.放送时间 < end }
            .sorted { $0.放送时间 < $1.放送时间 }
    }

    /// 快照用到的全部图片。
    var 图片地址: [String] {
        生日.compactMap(\.图片) + 放送.compactMap(\.封面)
    }
}

nonisolated enum 小组件日历 {
    /// 与 Today 的放送表相同：公历、本地时区。
    static var 日历: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }

    static func 明天(_ day: Date) -> Date {
        日历.date(byAdding: .day, value: 1, to: 日历.startOfDay(for: day)) ?? day.addingTimeInterval(86_400)
    }
}

nonisolated enum 小组件存储 {
    static let 群组 = "group.com.jizpaper.PaperVN"
    static let 生日种类 = "PaperVNBirthdayWidget"
    static let 放送种类 = "PaperVNAiringWidget"

    /// 没有 App Group 权限（例如描述文件还没更新）时为 nil，这时不写也不读。
    static var 目录: URL? {
        #if os(macOS)
        // Mac 版还没有小组件扩展，不写快照（也避免在没有 App Group 描述文件时触发系统的访问授权）
        return nil
        #else
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: 群组) else {
            return nil
        }
        let directory = container.appendingPathComponent("Widgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
        #endif
    }

    private static var 快照地址: URL? { 目录?.appendingPathComponent("快照.json") }

    static func 读取() -> 小组件快照? {
        guard let url = 快照地址, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(小组件快照.self, from: data),
              snapshot.版本 == 小组件快照.当前版本 else { return nil }
        return snapshot
    }

    @discardableResult
    static func 写入(_ snapshot: 小组件快照) -> Bool {
        guard let url = 快照地址, let data = try? JSONEncoder().encode(snapshot) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }
}

/// 小组件用的图片：缩小后存进 App Group，小组件显示时直接从文件读。
/// App 写快照时先存好近两天的，其余的由小组件在生成时间线时补上。
nonisolated enum 小组件图片 {
    /// 长边的像素数。小号小组件铺满时约 170pt 宽。
    private static let 最大像素 = 480

    private static var 目录: URL? {
        guard let directory = 小组件存储.目录?.appendingPathComponent("Images", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func 文件名(_ address: String) -> String {
        SHA256.hash(data: Data(address.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    static func 文件(_ address: String?) -> URL? {
        guard let address, !address.isEmpty else { return nil }
        return 目录?.appendingPathComponent(文件名(address))
    }

    static func 已存在(_ address: String) -> Bool {
        文件(address).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    /// 下载还没有的图片。`时限` 之后还没下完的留到下次。
    static func 补齐(_ addresses: [String], 同时: Int = 4, 时限: TimeInterval = 20) async {
        var seen: Set<String> = []
        let missing = addresses.filter { !$0.isEmpty && seen.insert($0).inserted && !已存在($0) }
        guard !missing.isEmpty, 目录 != nil else { return }
        let deadline = Date().addingTimeInterval(时限)
        await withTaskGroup(of: Void.self) { group in
            var iterator = missing.makeIterator()
            var running = 0
            while true {
                while running < 同时, Date() < deadline, let next = iterator.next() {
                    running += 1
                    group.addTask { await 下载(next) }
                }
                guard running > 0 else { break }
                await group.next()
                running -= 1
            }
        }
    }

    private static let vps节点们 = [
        "https://jp-vps.jizpaper.com/connect/anilist-cover",
        "https://papervn.jizpaper.com/connect/anilist-cover",
    ]

    private static func 规范化AniList图片(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "https",
              url.port == nil,
              let host = url.host?.lowercased(),
              host.hasSuffix(".anilist.co") else { return nil }
        let prefix = host.dropLast(".anilist.co".count)
        guard prefix.first == "s", prefix.count >= 2,
              prefix.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let path = url.path(percentEncoded: true)
        guard path.hasPrefix("/file/anilistcdn/"),
              path.count > "/file/anilistcdn/".count,
              !path.contains("..") else { return nil }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.host = host
        components?.query = nil
        components?.fragment = nil
        return components?.url
    }

    private static func vps缓存地址(_ anilistURL: URL, endpoint: String) -> URL? {
        var components = URLComponents(string: endpoint)
        components?.queryItems = [URLQueryItem(name: "url", value: anilistURL.absoluteString)]
        return components?.url
    }

    private static func 获取图片数据(_ url: URL) async -> Data? {
        if let anilistURL = 规范化AniList图片(url) {
            // 先从 VPS 缓存获取（命中直接返回，不再请求 AniList）
            for endpoint in vps节点们 {
                guard let cacheURL = vps缓存地址(anilistURL, endpoint: endpoint) else { continue }
                var request = URLRequest(url: cacheURL, timeoutInterval: 6)
                request.cachePolicy = .returnCacheDataElseLoad
                if let (data, response) = try? await URLSession.shared.data(for: request),
                   let http = response as? HTTPURLResponse {
                    if http.statusCode == 200, !data.isEmpty { return data }
                    if http.statusCode == 404 { break }
                }
            }
            // VPS 没有或已过 30 天：直连 AniList 获取后静默上传给 VPS
            var direct = URLRequest(url: anilistURL, timeoutInterval: 10)
            direct.cachePolicy = .returnCacheDataElseLoad
            guard let (data, response) = try? await URLSession.shared.data(for: direct),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  !data.isEmpty else { return nil }
            Task.detached(priority: .utility) {
                for endpoint in vps节点们 {
                    guard let uploadURL = vps缓存地址(anilistURL, endpoint: endpoint) else { continue }
                    var upload = URLRequest(url: uploadURL, timeoutInterval: 10)
                    upload.httpMethod = "PUT"
                    upload.cachePolicy = .reloadIgnoringLocalCacheData
                    upload.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                    if let (_, res) = try? await URLSession.shared.upload(for: upload, from: data),
                       let code = (res as? HTTPURLResponse)?.statusCode,
                       (200...299).contains(code) || (400...499).contains(code) {
                        break
                    }
                }
            }
            return data
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.cachePolicy = .returnCacheDataElseLoad
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              !data.isEmpty else { return nil }
        return data
    }

    private static func 下载(_ address: String) async {
        guard let url = URL(string: address), let file = 文件(address),
              let data = await 获取图片数据(url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 最大像素,
              ] as CFDictionary),
              let destination = CGImageDestinationCreateWithURL(
                file as CFURL, UTType.jpeg.identifier as CFString, 1, nil
              ) else { return }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        CGImageDestinationFinalize(destination)
    }

    /// 删掉快照里已经没有的图片。
    static func 清理(保留 addresses: [String]) {
        guard let directory = 目录,
              let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        let keep = Set(addresses.map(文件名))
        for file in files where !keep.contains(file) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
        }
    }

    static func 清空() {
        清理(保留: [])
    }
}
