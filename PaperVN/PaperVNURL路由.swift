import Foundation
import Combine
import SwiftUI

nonisolated enum PaperVNURLRoute: Hashable, Sendable {
    case visualNovel(String)
    case character(String)
    /// 动画、漫画与轻小说。由 Spotlight 和小组件打开（小组件用 `作品地址` 生成的 URL）。
    case work(作品详情目标)
    /// 只回到 Today，不打开详情（小组件没有内容时点按）。
    case today

    static let scheme = "papervn"

    init?(url: URL) {
        guard url.scheme?.caseInsensitiveCompare(Self.scheme) == .orderedSame
        else {
            return nil
        }

        let host = url.host?
            .removingPercentEncoding?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard host != "oauth" else { return nil }

        if host == "today" {
            self = .today
            return
        }
        if host == "work" {
            guard let target = Self.作品目标(url) else { return nil }
            self = .work(target)
            return
        }

        let pathSegments = url.pathComponents
            .filter { $0 != "/" && !$0.isEmpty }
            .compactMap {
                $0.removingPercentEncoding?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

        if let host,
           let entity = Self.entity(for: host),
           let id = pathSegments.first,
           let route = Self.route(entity: entity, id: id) {
            self = route
            return
        }

        if let host, let route = Self.route(forID: host) {
            self = route
            return
        }

        if let first = pathSegments.first,
           let route = Self.route(forID: first) {
            self = route
            return
        }

        if pathSegments.count >= 2,
           let entity = Self.entity(for: pathSegments[0]),
           let route = Self.route(entity: entity, id: pathSegments[1]) {
            self = route
            return
        }

        guard let components = URLComponents(
            url: url,
            resolvingAgainstBaseURL: false
        ) else {
            return nil
        }
        let queryItems = components.queryItems ?? []
        let type = queryItems.first { item in
            ["type", "kind"].contains(item.name.lowercased())
        }?.value
        let queryID = queryItems.first { item in
            ["id", "vndbid", "vndb_id"].contains(item.name.lowercased())
        }?.value
        if let type,
           let entity = Self.entity(for: type),
           let queryID,
           let route = Self.route(entity: entity, id: queryID) {
            self = route
            return
        }

        return nil
    }

    /// 小组件里一部作品的地址：papervn://work?type=anime&mal=5114&anilist=5114&title=…
    @MainActor
    static func 作品地址(_ work: 作品搜索结果, 标题: String) -> String? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "work"
        var items = [URLQueryItem(name: "type", value: work.类型 == .anime ? "anime" : work.类型 == .lightNovel ? "novel" : "manga")]
        if work.malID > 0 { items.append(URLQueryItem(name: "mal", value: String(work.malID))) }
        if let id = work.aniListID { items.append(URLQueryItem(name: "anilist", value: String(id))) }
        if let id = work.bangumiID { items.append(URLQueryItem(name: "bangumi", value: String(id))) }
        guard items.count > 1 else { return nil }
        items.append(URLQueryItem(name: "title", value: 标题))
        components.queryItems = items
        return components.url?.absoluteString
    }

    private static func 作品目标(_ url: URL) -> 作品详情目标? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        func number(_ name: String) -> Int? { value(name).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil } }
        let type: 作品类型
        switch value("type") {
        case "anime": type = .anime
        case "manga": type = .manga
        case "novel": type = .lightNovel
        default: return nil
        }
        let malID = number("mal")
        let aniListID = number("anilist")
        let bangumiID = number("bangumi")
        guard malID != nil || aniListID != nil || bangumiID != nil else { return nil }
        return 作品详情目标(
            kind: type == .anime ? .anime : .manga,
            malID: malID ?? 0,
            标题: value("title") ?? "",
            封面: nil,
            aniListID: aniListID,
            bangumiID: bangumiID,
            类型: type
        )
    }

    private enum Entity {
        case visualNovel
        case character
    }

    private static func entity(for value: String) -> Entity? {
        switch value.lowercased() {
        case "vn", "visual-novel", "visualnovel", "visual_novel", "visualnovels":
            .visualNovel
        case "c", "character", "characters":
            .character
        default:
            nil
        }
    }

    private static func route(entity: Entity, id: String) -> PaperVNURLRoute? {
        let normalizedID = id
            .removingPercentEncoding?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let normalizedID, isValidID(normalizedID) else { return nil }

        switch entity {
        case .visualNovel where normalizedID.first == "v":
            return .visualNovel(normalizedID)
        case .character where normalizedID.first == "c":
            return .character(normalizedID)
        default:
            return nil
        }
    }

    private static func route(forID id: String) -> PaperVNURLRoute? {
        let normalizedID = id
            .removingPercentEncoding?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let normalizedID, isValidID(normalizedID) else { return nil }

        switch normalizedID.first {
        case "v": return .visualNovel(normalizedID)
        case "c": return .character(normalizedID)
        default: return nil
        }
    }

    private static func isValidID(_ id: String) -> Bool {
        guard id.count > 1 else { return false }
        guard id.first == "v" || id.first == "c" else { return false }
        return id.dropFirst().allSatisfy { $0.isNumber }
    }
}

nonisolated struct PaperVNURLRequest: Equatable, Identifiable, Sendable {
    let id = UUID()
    let route: PaperVNURLRoute
}

@MainActor
final class PaperVNURLRouter: ObservableObject {
    @Published private(set) var pendingRequest: PaperVNURLRequest?

    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard let route = PaperVNURLRoute(url: url) else { return false }
        pendingRequest = PaperVNURLRequest(route: route)
        return true
    }

    func 打开(_ route: PaperVNURLRoute) {
        pendingRequest = PaperVNURLRequest(route: route)
    }

    func consume(_ request: PaperVNURLRequest) {
        guard pendingRequest?.id == request.id else { return }
        pendingRequest = nil
    }
}
