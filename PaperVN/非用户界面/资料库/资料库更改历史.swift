import Combine
import Foundation

/// 更改历史中的一条：一部作品在一次更改前后的状态、进度、卷数、评分与日期。
/// “最近更改”只留最近10次、存完整的作品记录，用来回退；更改历史只存这几个值，永久保存，Replay 用它统计每月看了多少话。
/// 字段名与服务器（PaperVN服务/deploy/vps/papervn-account.mjs 的 validateHistoryMonth）一致。
nonisolated struct 资料库历史事件: Codable, Hashable, Sendable, Identifiable {
    nonisolated struct 状态值: Codable, Hashable, Sendable {
        var status: 资料库状态?
        var progress: Int?
        var volumes: Int?
        var score: Int?
        var started: String?
        var finished: String?
    }

    let id: UUID
    let time: Date
    /// PaperVN ID（本地资料库条目的 id）。
    let work: String
    let type: 作品类型
    var title: String?
    /// 资料库更改原因的标题，只用来排查问题。
    var reason: String?
    /// 合并、覆盖、导入整个资料库这类批量更改：不是这段时间真的看了、读了，统计时不算。
    var bulk: Bool?
    /// nil 表示这次加入资料库。
    var before: 状态值?
    /// nil 表示这次从资料库删除。
    var after: 状态值?
}

/// 一个月（UTC）的更改历史，上传到 Paper账户时整月替换。
nonisolated struct 资料库历史月份: Codable, Sendable {
    var formatVersion = 1
    var owner: String
    /// “2027-01”，按 UTC 划分。
    var month: String
    var events: [资料库历史事件]
}

/// 永久保存的资料库更改历史。按 UTC 月份分文件，存在“资料库更改记录/<所有者>/history/”里（随资料库搬移），
/// 登录 Paper账户时与服务器双向合并（按事件 ID 取并集），开启高级数据保护时上传密文。
@MainActor
final class 资料库更改历史: ObservableObject {
    static let shared = 资料库更改历史()

    /// 每次本地或云端的历史变化后加一，页面按它重新统计。
    @Published private(set) var 修订号 = 0

    nonisolated struct 月份状态: Codable, Sendable {
        /// 服务器上的版本；还没上传过时为 nil。
        var version: Int?
        /// 上传时用的高级数据保护密钥；普通上传为 nil。
        var keyID: String?
        /// 本地有还没上传的事件。
        var dirty: Bool
    }

    private nonisolated struct 状态文件: Codable, Sendable {
        var months: [String: 月份状态] = [:]
        var seeded = false
    }

    private init() {}

    // MARK: 时间

    nonisolated static let UTC日历: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    nonisolated static func 月份标识(_ date: Date) -> String {
        let parts = UTC日历.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 1970, parts.month ?? 1)
    }

    /// 覆盖一段时间的所有 UTC 月份。
    nonisolated static func 月份标识(覆盖 range: DateInterval) -> [String] {
        var result: [String] = []
        var cursor = UTC日历.date(from: UTC日历.dateComponents([.year, .month], from: range.start)) ?? range.start
        while cursor < range.end {
            result.append(月份标识(cursor))
            guard let next = UTC日历.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }

    // MARK: 记录

    /// 资料库更改记录写入一次更改时调用（合并其他设备的更改除外：那些由对方的设备记下）。
    func 记录(_ differences: [资料库差异项], 原因 reason: 资料库更改原因, owner: String, 时间 time: Date = .now) {
        guard !differences.isEmpty else { return }
        let bulk = Self.是批量(reason) || differences.count > 100
        let events = differences.map { item in
            资料库历史事件(
                id: UUID(), time: time, work: item.id, type: item.类型, title: item.标题,
                reason: reason.标题, bulk: bulk ? true : nil,
                before: item.之前.map(Self.状态值), after: item.之后.map(Self.状态值)
            )
        }
        追加(events, owner: owner)
    }

    private static func 是批量(_ reason: 资料库更改原因) -> Bool {
        switch reason {
        case .合并资料库, .覆盖资料库, .分别保留, .导入文件, .从云端恢复: true
        default: false
        }
    }

    static func 状态值(_ entry: 本地资料库条目) -> 资料库历史事件.状态值 {
        .init(
            status: entry.状态, progress: entry.进度, volumes: entry.卷数, score: entry.评分,
            started: entry.开始日期, finished: entry.完成日期
        )
    }

    /// 第一次使用时把“最近更改”里已有的记录转进来，之前的10次更改不会丢。
    func 首次导入(owner: String, 更改 changes: [资料库更改]) {
        var state = 读取状态(owner)
        guard !state.seeded else { return }
        state.seeded = true
        保存状态(state, owner: owner)
        for change in changes where change.原因 != .云端同步 {
            let bulk = Self.是批量(change.原因) || change.差异.count > 100
            let events = change.差异.map { item in
                资料库历史事件(
                    id: UUID(), time: change.时间, work: item.id, type: item.类型, title: item.标题,
                    reason: change.原因.标题, bulk: bulk ? true : nil,
                    before: item.之前.map(Self.状态值), after: item.之后.map(Self.状态值)
                )
            }
            追加(events, owner: owner)
        }
    }

    private func 追加(_ events: [资料库历史事件], owner: String) {
        guard !events.isEmpty else { return }
        var state = 读取状态(owner)
        for (month, items) in Dictionary(grouping: events, by: { Self.月份标识($0.time) }) {
            var file = 读取(month: month, owner: owner)
            file.events.append(contentsOf: items)
            file.events.sort { $0.time < $1.time }
            保存(file, owner: owner)
            state.months[month, default: .init(version: nil, keyID: nil, dirty: true)].dirty = true
        }
        保存状态(state, owner: owner)
        修订号 &+= 1
    }

    // MARK: 读取

    /// 一段时间内的事件，早的在前。
    func 事件(owner: String, 范围 range: DateInterval) -> [资料库历史事件] {
        Self.月份标识(覆盖: range)
            .flatMap { 读取(month: $0, owner: owner).events }
            .filter { $0.time >= range.start && $0.time < range.end }
            .sorted { $0.time < $1.time }
    }

    func 读取(month: String, owner: String) -> 资料库历史月份 {
        guard let value = try? 本地数据加密.读取(资料库历史月份.self, 从: Self.文件(month: month, owner: owner), 解码器: 资料库快照.解码器()) else {
            return 资料库历史月份(owner: owner, month: month, events: [])
        }
        return value
    }

    // MARK: 云端

    func 月份状态(_ month: String, owner: String) -> 月份状态? {
        读取状态(owner).months[month]
    }

    /// 需要上传的月份：有新事件的，或者上次上传用的不是现在的加密方式（开启、关闭高级数据保护后整月重新上传）。
    func 待上传月份(owner: String, 密钥ID keyID: String?) -> [String] {
        读取状态(owner).months
            .filter { $0.value.dirty || ($0.value.version != nil && $0.value.keyID != keyID) }
            .map(\.key)
            .sorted()
    }

    /// 取回的云端事件与本地合并（按 ID 取并集）。本地有云端没有的事件时仍需上传。
    func 合并云端(_ remote: 资料库历史月份, 版本 version: Int, 密钥ID keyID: String?, owner: String) {
        let month = remote.month
        var local = 读取(month: month, owner: owner)
        let remoteIDs = Set(remote.events.map(\.id))
        let localOnly = local.events.filter { !remoteIDs.contains($0.id) }
        let added = remote.events.count { item in !local.events.contains { $0.id == item.id } }
        local.events = (remote.events + localOnly).sorted { $0.time < $1.time }
        保存(local, owner: owner)
        var state = 读取状态(owner)
        let wasDirty = state.months[month]?.dirty ?? false
        state.months[month] = .init(version: version, keyID: keyID, dirty: wasDirty || !localOnly.isEmpty)
        保存状态(state, owner: owner)
        if added > 0 { 修订号 &+= 1 }
    }

    func 标记已上传(_ month: String, 版本 version: Int, 密钥ID keyID: String?, 已上传事件 uploaded: Set<UUID>, owner: String) {
        var state = 读取状态(owner)
        // 上传期间又记下的新事件留到下一次
        let pending = 读取(month: month, owner: owner).events.contains { !uploaded.contains($0.id) }
        state.months[month] = .init(version: version, keyID: keyID, dirty: pending)
        保存状态(state, owner: owner)
    }

    // MARK: 存储

    private static func 目录(_ owner: String) -> URL {
        资料库更改记录.目录(owner).appending(path: "history", directoryHint: .isDirectory)
    }

    private static func 文件(month: String, owner: String) -> URL {
        目录(owner).appending(path: "\(month).json")
    }

    private func 保存(_ file: 资料库历史月份, owner: String) {
        let directory = Self.目录(owner)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? 资料库快照.编码器().encode(file) else { return }
        try? 本地数据加密.写入(data, 到: Self.文件(month: file.month, owner: owner))
    }

    private func 读取状态(_ owner: String) -> 状态文件 {
        guard let value = try? 本地数据加密.读取(状态文件.self, 从: Self.目录(owner).appending(path: "state.json")) else { return 状态文件() }
        return value
    }

    private func 保存状态(_ state: 状态文件, owner: String) {
        let directory = Self.目录(owner)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? 本地数据加密.写入(data, 到: directory.appending(path: "state.json"))
    }
}
