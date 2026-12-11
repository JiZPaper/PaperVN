import Foundation

/// 动画、漫画与轻小说的封面来自哪里。
///
/// MAL 的图片分辨率很低（large 也只有约 425×600）而且压得很厉害，任何地方都不用，除非实在没有别的：
/// 1. 平台给的其他封面优先（AniList extraLarge、Bangumi large、Annict、TMDB）。
/// 2. 只有 MAL 的封面时，按作品映射找到 Bangumi 主条目，用 Bangumi 的封面接口（跳转到原图，不用先请求条目）。
///    Bangumi 的成人条目没有登录读不到，所以地址后面带上 MAL 的封面作为备用（片段，不会发给服务器），
///    读不到时下载器换用备用地址，见 `请求地址`。
/// 3. 还是只有 MAL 时才用 MAL 的封面，下载后在设备上做超分辨率，见 `封面超分辨率`。
///
/// AniList 的封面同一个文件名有三种尺寸（cover/small 100 宽、cover/medium 230 宽、cover/large 约 460 宽，
/// 对应接口里的 medium、large、extraLarge），以前存下的多是 cover/medium，一律换成 cover/large，见 `最大尺寸`。
nonisolated enum 作品封面 {
    private static let 备用片段前缀 = "papervn-fallback="

    static func 是MAL图片(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "myanimelist.net" || host.hasSuffix(".myanimelist.net")
    }

    static func 是MAL图片(_ address: String?) -> Bool {
        guard let address, let url = URL(string: address) else { return false }
        return 是MAL图片(url)
    }

    /// AniList 封面换成同一张图的最大尺寸；不是 AniList 封面的原样返回。
    static func 最大尺寸(_ url: URL) -> URL {
        guard url.host?.lowercased().hasSuffix("anilist.co") == true else { return url }
        let path = url.path(percentEncoded: true)
        for size in ["/cover/small/", "/cover/medium/"] where path.contains(size) {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.percentEncodedPath = path.replacingOccurrences(of: size, with: "/cover/large/")
            return components?.url ?? url
        }
        return url
    }

    static func 最大尺寸(_ address: String) -> String {
        guard address.contains("anilist.co"), let url = URL(string: address) else { return address }
        return 最大尺寸(url).absoluteString
    }

    /// Bangumi 条目的大图。接口会跳转到 lain.bgm.tv 上的原图。
    static func Bangumi封面(_ subjectID: String, 备用 fallback: String? = nil) -> String {
        let address = "https://api.bgm.tv/v0/subjects/\(subjectID)/image?type=large"
        guard let fallback, !fallback.isEmpty,
              let encoded = fallback.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return address }
        return address + "#" + 备用片段前缀 + encoded
    }

    /// MAL 条目所属作品在 Bangumi 上的主条目。
    static func Bangumi条目(malID: Int, 类型 type: 作品类型) -> String? {
        guard malID > 0, type != .visualNovel else { return nil }
        let key = 作品映射.查找(.myAnimeList, 平台ID: String(malID), 类型: type)?.键
            ?? "mal-\(type == .anime ? "anime" : "manga"):\(malID)"
        return 作品映射.平台ID(key, 平台: .bangumi, 类型: type)
    }

    /// 从候选里选封面：第一个不是 MAL 的；全都是 MAL 时换成 Bangumi 的封面（读不到再用 MAL 的），没有 Bangumi 条目才用 MAL 的。
    /// `bangumiID` 已知时直接用，否则按 `malID` 查作品映射。
    static func 选择(_ candidates: [String?], malID: Int? = nil, bangumiID: String? = nil, 类型 type: 作品类型? = nil) -> String? {
        let values = candidates.compactMap { $0?.isEmpty == false ? $0 : nil }.map { 最大尺寸($0) }
        if let better = values.first(where: { !是MAL图片($0) }) { return better }
        let mal = values.first
        let subject = bangumiID ?? type.flatMap { type in malID.flatMap { Bangumi条目(malID: $0, 类型: type) } }
        if let subject { return Bangumi封面(subject, 备用: mal) }
        return mal
    }

    static func 是Bangumi图片(_ address: String?) -> Bool {
        guard let host = address.flatMap(URL.init(string:))?.host?.lowercased() else { return false }
        return host == "bgm.tv" || host.hasSuffix(".bgm.tv") || host == "bangumi.tv" || host.hasSuffix(".bangumi.tv")
    }

    /// Bangumi 封面接口地址里带的备用地址（见 `Bangumi封面`）。
    static func 备用地址(_ address: String) -> String? {
        guard let url = URL(string: address), 是Bangumi图片(address), 请求地址(url).count > 1 else { return nil }
        return 请求地址(url).last?.absoluteString
    }

    /// 按“封面”设置调整：选了 Bangumi番组计划且知道 Bangumi 条目时用 Bangumi 的封面（读不到再用原来的）；
    /// 选了 AniList 时，以前按 Bangumi 设置换上的封面还原成原来的（原来的是 MAL 的就不还原）。
    static func 按设置(_ cover: String?, malID: Int? = nil, bangumiID: String? = nil, 类型 type: 作品类型) -> String? {
        let chosen = 选择([cover], malID: malID, bangumiID: bangumiID, 类型: type)
        guard type != .visualNovel else { return chosen }
        switch 封面来源.当前(type) {
        case .bangumi:
            if 是Bangumi图片(chosen) { return chosen }
            guard let subject = bangumiID ?? malID.flatMap({ Bangumi条目(malID: $0, 类型: type) }) else { return chosen }
            return Bangumi封面(subject, 备用: chosen)
        case .aniList:
            if let chosen, let fallback = 备用地址(chosen), !是MAL图片(fallback) { return fallback }
            return chosen
        }
    }

    /// 资料库里的作品：AniList 的封面换成最大尺寸，MAL 的封面换成 Bangumi 的，再按“封面”设置调整。
    /// 只改内存里的，下次保存时一起写进去。返回有没有改动。
    @discardableResult
    static func 替换MAL封面(_ entries: inout [本地资料库条目]) -> Bool {
        var changed = false
        for index in entries.indices where entries[index].类型 != .visualNovel {
            let entry = entries[index]
            let subject = entry.平台ID[.bangumi]
                ?? 作品映射.平台ID(entry.id, 平台: .bangumi, 类型: entry.类型)
                ?? entry.平台ID[.myAnimeList].flatMap { Int($0) }.flatMap { Bangumi条目(malID: $0, 类型: entry.类型) }
            let cover = 按设置(entry.封面地址, bangumiID: subject, 类型: entry.类型)
            if cover != entry.封面地址 {
                entries[index].封面地址 = cover
                changed = true
            }
        }
        return changed
    }

    /// 下载时依次尝试的地址：去掉备用片段的地址，读不到时再用备用地址。AniList 的封面换成最大尺寸。
    static func 请求地址(_ url: URL) -> [URL] {
        guard let fragment = url.fragment(percentEncoded: true), fragment.hasPrefix(备用片段前缀) else {
            // 最大尺寸万一没有，再用原来的地址
            let largest = 最大尺寸(url)
            return largest == url ? [url] : [largest, url]
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        let primary = components?.url ?? url
        let fallback = String(fragment.dropFirst(备用片段前缀.count)).removingPercentEncoding.flatMap(URL.init(string:))
        return [primary] + (fallback.map { [$0] } ?? [])
    }

    /// Mac、Spotlight、Replay 等不经过 CachedAsyncImage 的下载：按 `请求地址` 依次尝试，返回原图和实际读到的地址。
    /// 通过 `PaperVNConnect网络设置.发送图片请求` 发送：AniList 封面优先读 VPS 缓存，未命中再直连并静默上传。
    /// 不做超分辨率：只有详情页铺满顶部的封面才需要，由那里自己调用 `封面超分辨率`。
    static func 下载原图(_ url: URL, cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy) async throws -> (Data, URL) {
        var lastError: Error = URLError(.badServerResponse)
        for candidate in 请求地址(url) {
            do {
                let request = URLRequest(url: candidate, cachePolicy: cachePolicy, timeoutInterval: 30)
                let (data, http) = try await PaperVNConnect网络设置.发送图片请求(request, session: .shared)
                if !(200..<300).contains(http.statusCode) {
                    throw 下载错误.状态码(http.statusCode)
                }
                guard !data.isEmpty else { throw URLError(.zeroByteResource) }
                return (data, candidate)
            } catch is CancellationError {
                throw CancellationError()
            } catch 下载错误.状态码(429) {
                // 遇到限流时不再紧接着请求同源的备用尺寸（例如 cover/large -> cover/medium），避免请求翻倍
                throw 下载错误.状态码(429)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    static func 下载(_ url: URL, cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy) async throws -> Data {
        try await 下载原图(url, cachePolicy: cachePolicy).0
    }

    enum 下载错误: Error {
        case 状态码(Int)
    }
}
