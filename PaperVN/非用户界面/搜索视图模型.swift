import Combine
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class 搜索视图模型: ObservableObject {
    enum 页面状态: Equatable {
        case idle
        case loading
        case loaded
        case empty
        case failed(String)
    }

    @Published private(set) var 视觉小说结果: [视觉小说搜索结果] = []
    @Published private(set) var 角色结果: [角色搜索结果] = []
    private(set) var 当前范围: 搜索范围 = .visualNovel
    @Published private(set) var 视觉小说状态: 页面状态 = .idle
    @Published private(set) var 角色状态: 页面状态 = .idle

    var 状态: 页面状态 {
        当前页面状态(for: 当前范围)
    }

    var 正在加载下一页: Bool {
        是否正在加载下一页(for: 当前范围)
    }

    var 下一页错误: String? {
        加载下一页错误(for: 当前范围)
    }

    var 还有更多: Bool {
        是否还有更多(for: 当前范围)
    }

    private let service: any VNDB搜索服务协议
    private let resultCommitGate: 搜索结果提交门
    private let debounceNanoseconds: UInt64
    private let pageSize: Int
    private var 视觉小说搜索任务: Task<Void, Never>?
    private var 角色搜索任务: Task<Void, Never>?
    private var 视觉小说延迟加载任务: Task<Void, Never>?
    private var 角色延迟加载任务: Task<Void, Never>?
    private var 视觉小说分页任务: Task<Void, Never>?
    private var 角色分页任务: Task<Void, Never>?
    private var 视觉小说请求代次 = 0
    private var 角色请求代次 = 0
    private var 视觉小说当前页 = 0
    private var 角色当前页 = 0
    @Published private var 视觉小说还有更多 = false
    @Published private var 角色还有更多 = false
    @Published private var 视觉小说正在加载下一页 = false
    @Published private var 角色正在加载下一页 = false
    @Published private var 视觉小说下一页错误: String?
    @Published private var 角色下一页错误: String?
    @Published private(set) var 分页加载代次 = 0
    private var 视觉小说等待开始 = false
    private var 角色等待开始 = false
    private var currentVisualNovelQuery = ""
    private var currentVisualNovelFilters = 视觉小说搜索筛选()
    private var currentVisualNovelSort: 视觉小说搜索排序 = .released
    private var currentVisualNovelSortDescending = true
    private var allowsEmptyVisualNovelSearch = false
    private var currentCharacterQuery = ""
    private var currentCharacterFilters = 搜索扩展筛选()
    private var currentCharacterSort: 搜索扩展排序 = .added
    private var currentCharacterSortDescending = true
    private var allowsEmptyCharacterSearch = false

    init(
        service: (any VNDB搜索服务协议)? = nil,
        resultCommitGate: 搜索结果提交门? = nil,
        debounceNanoseconds: UInt64 = 0, // 每次键入都立即搜索，新的输入会取消上一次请求
        pageSize: Int = 平台列表分页.每页
    ) {
        self.service = service ?? VNDB服务.shared
        self.resultCommitGate = resultCommitGate ?? 搜索结果提交门()
        self.debounceNanoseconds = debounceNanoseconds
        self.pageSize = min(max(pageSize, 1), 100)
    }

    deinit {
        视觉小说搜索任务?.cancel()
        角色搜索任务?.cancel()
        视觉小说延迟加载任务?.cancel()
        角色延迟加载任务?.cancel()
        视觉小说分页任务?.cancel()
        角色分页任务?.cancel()
    }

    func 更新搜索(
        关键词: String,
        范围: 搜索范围,
        筛选: 视觉小说搜索筛选,
        排序: 视觉小说搜索排序 = .released,
        扩展筛选: 搜索扩展筛选 = .init(),
        扩展排序: 搜索扩展排序 = .added,
        扩展降序: Bool? = nil,
        降序: Bool? = nil,
        允许空搜索: Bool = false,
        立即: Bool = false
    ) {
        let query = 关键词.trimmingCharacters(in: .whitespacesAndNewlines)
        let descending = 降序 ?? 排序.defaultIsDescending
        let characterDescending = 扩展降序 ?? 扩展排序.defaultIsDescending
        if 当前范围 != 范围 {
            当前范围 = 范围
        }

        switch 范围 {
        case .visualNovel:
            let changed = query != currentVisualNovelQuery
                || 筛选 != currentVisualNovelFilters
                || 排序 != currentVisualNovelSort
                || descending != currentVisualNovelSortDescending
                || 允许空搜索 != allowsEmptyVisualNovelSearch
            currentVisualNovelQuery = query
            currentVisualNovelFilters = 筛选
            currentVisualNovelSort = 排序
            currentVisualNovelSortDescending = descending
            allowsEmptyVisualNovelSearch = 允许空搜索
            let canSearch = 允许空搜索 || !query.isEmpty || !筛选.isEmpty
            guard canSearch else {
                重置视觉小说搜索()
                return
            }
            if changed || (立即 && (视觉小说等待开始 || 视觉小说状态 == .idle)) {
                安排视觉小说首页(立即: 立即)
            }
        case .character:
            let changed = query != currentCharacterQuery
                || 扩展筛选 != currentCharacterFilters
                || 扩展排序 != currentCharacterSort
                || characterDescending != currentCharacterSortDescending
                || 允许空搜索 != allowsEmptyCharacterSearch
            currentCharacterQuery = query
            currentCharacterFilters = 扩展筛选
            currentCharacterSort = 扩展排序
            currentCharacterSortDescending = characterDescending
            allowsEmptyCharacterSearch = 允许空搜索
            let canSearch = 允许空搜索 || !query.isEmpty
            guard canSearch else {
                重置角色搜索()
                return
            }
            if changed || (立即 && (角色等待开始 || 角色状态 == .idle)) {
                安排角色首页(立即: 立即)
            }
        default:
            return
        }
    }

    func 切换范围(_ 范围: 搜索范围) {
        guard 当前范围 != 范围 else { return }
        当前范围 = 范围
    }

    func 当前页面状态(for 范围: 搜索范围) -> 页面状态 {
        switch 范围 {
        case .visualNovel: return 视觉小说状态
        case .character: return 角色状态
        default: return .idle
        }
    }

    func 是否正在加载下一页(for 范围: 搜索范围) -> Bool {
        switch 范围 {
        case .visualNovel: return 视觉小说正在加载下一页
        case .character: return 角色正在加载下一页
        default: return false
        }
    }

    func 加载下一页错误(for 范围: 搜索范围) -> String? {
        switch 范围 {
        case .visualNovel: return 视觉小说下一页错误
        case .character: return 角色下一页错误
        default: return nil
        }
    }

    func 是否还有更多(for 范围: 搜索范围) -> Bool {
        switch 范围 {
        case .visualNovel: return 视觉小说还有更多
        case .character: return 角色还有更多
        default: return false
        }
    }

    func 重试() {
        重试(范围: 当前范围)
    }

    func 重试(范围: 搜索范围) {
        当前范围 = 范围
        switch 范围 {
        case .visualNovel:
            guard allowsEmptyVisualNovelSearch
                || !currentVisualNovelQuery.isEmpty
                || !currentVisualNovelFilters.isEmpty else { return }
            安排视觉小说首页(立即: true)
        case .character:
            guard allowsEmptyCharacterSearch || !currentCharacterQuery.isEmpty else { return }
            安排角色首页(立即: true)
        default:
            return
        }
    }

    func 加载下一页() {
        加载下一页(范围: 当前范围)
    }

    func 加载下一页(范围: 搜索范围) {
        switch 范围 {
        case .visualNovel:
            加载视觉小说下一页()
        case .character:
            加载角色下一页()
        default:
            return
        }
    }

    private func 安排视觉小说首页(立即: Bool) {
        视觉小说搜索任务?.cancel()
        视觉小说分页任务?.cancel()
        视觉小说延迟加载任务?.cancel()
        视觉小说请求代次 += 1
        let generation = 视觉小说请求代次
        let query = currentVisualNovelQuery
        let filters = currentVisualNovelFilters
        let sort = currentVisualNovelSort
        let descending = currentVisualNovelSortDescending

        视觉小说等待开始 = true
        if resultCommitGate.正在阻止提交 {
            安排视觉小说延迟加载(generation: generation)
        } else if 立即 || (视觉小说结果.isEmpty && 视觉小说状态 != .loading) {
            视觉小说状态 = .loading
        }

        视觉小说搜索任务 = Task { [weak self] in
            guard let self else { return }
            do {
                try await 等待防抖(立即: 立即)
                try Task.checkCancellation()
                guard generation == 视觉小说请求代次 else { return }

                视觉小说等待开始 = false
                if resultCommitGate.正在阻止提交 {
                    安排视觉小说延迟加载(generation: generation)
                } else {
                    准备视觉小说首页加载()
                }

                let response = try await 搜索自动重试 {
                    try await service.搜索视觉小说(
                        关键词: query,
                        筛选: filters,
                        排序: sort,
                        降序: descending,
                        页码: 1,
                        每页: pageSize
                    )
                }
                try await resultCommitGate.等待允许提交()
                try Task.checkCancellation()
                guard generation == 视觉小说请求代次 else { return }

                视觉小说延迟加载任务?.cancel()
                视觉小说结果 = response.results
                视觉小说当前页 = 1
                视觉小说还有更多 = response.more
                视觉小说状态 = response.results.isEmpty ? .empty : .loaded
            } catch is CancellationError {
                return
            } catch {
                let message = error.localizedDescription
                do {
                    try await resultCommitGate.等待允许提交()
                } catch {
                    return
                }
                guard generation == 视觉小说请求代次 else { return }
                视觉小说延迟加载任务?.cancel()
                视觉小说状态 = .failed(message)
            }
        }
    }

    private func 安排角色首页(立即: Bool) {
        角色搜索任务?.cancel()
        角色分页任务?.cancel()
        角色延迟加载任务?.cancel()
        角色请求代次 += 1
        let generation = 角色请求代次
        let query = currentCharacterQuery
        let filters = currentCharacterFilters
        let sort = currentCharacterSort
        let descending = currentCharacterSortDescending

        角色等待开始 = true
        if resultCommitGate.正在阻止提交 {
            安排角色延迟加载(generation: generation)
        } else if 立即 || (角色结果.isEmpty && 角色状态 != .loading) {
            角色状态 = .loading
        }

        角色搜索任务 = Task { [weak self] in
            guard let self else { return }
            do {
                try await 等待防抖(立即: 立即)
                try Task.checkCancellation()
                guard generation == 角色请求代次 else { return }

                角色等待开始 = false
                if resultCommitGate.正在阻止提交 {
                    安排角色延迟加载(generation: generation)
                } else {
                    准备角色首页加载()
                }

                let response = try await 搜索自动重试 {
                    try await service.搜索角色(
                        关键词: query,
                        筛选: filters,
                        排序: sort,
                        降序: descending,
                        页码: 1,
                        每页: pageSize
                    )
                }
                try await resultCommitGate.等待允许提交()
                try Task.checkCancellation()
                guard generation == 角色请求代次 else { return }

                角色延迟加载任务?.cancel()
                角色结果 = response.results
                角色当前页 = 1
                角色还有更多 = response.more
                角色状态 = 角色结果.isEmpty ? .empty : .loaded
            } catch is CancellationError {
                return
            } catch {
                let message = error.localizedDescription
                do {
                    try await resultCommitGate.等待允许提交()
                } catch {
                    return
                }
                guard generation == 角色请求代次 else { return }
                角色延迟加载任务?.cancel()
                角色状态 = .failed(message)
            }
        }
    }

    private func 安排视觉小说延迟加载(generation: Int) {
        视觉小说延迟加载任务?.cancel()
        视觉小说延迟加载任务 = Task { [weak self] in
            guard let self else { return }
            do {
                try await resultCommitGate.等待允许提交()
                try Task.checkCancellation()
                guard generation == 视觉小说请求代次 else { return }
                准备视觉小说首页加载()
            } catch {
                return
            }
        }
    }

    private func 安排角色延迟加载(generation: Int) {
        角色延迟加载任务?.cancel()
        角色延迟加载任务 = Task { [weak self] in
            guard let self else { return }
            do {
                try await resultCommitGate.等待允许提交()
                try Task.checkCancellation()
                guard generation == 角色请求代次 else { return }
                准备角色首页加载()
            } catch {
                return
            }
        }
    }

    private func 准备视觉小说首页加载() {
        视觉小说结果 = []
        视觉小说当前页 = 0
        视觉小说还有更多 = false
        视觉小说正在加载下一页 = false
        视觉小说下一页错误 = nil
        视觉小说状态 = .loading
    }

    private func 准备角色首页加载() {
        角色结果 = []
        角色当前页 = 0
        角色还有更多 = false
        角色正在加载下一页 = false
        角色下一页错误 = nil
        角色状态 = .loading
    }

    private func 等待防抖(立即: Bool) async throws {
        if !立即, debounceNanoseconds > 0 {
            try await Task.sleep(nanoseconds: debounceNanoseconds)
        }
    }

    /// 有搜索词时搜索完全在设备上进行，不向 VNDB 搜索：清空这里的结果。之后再浏览时会重新载入。
    func 清空关键词搜索() {
        重置视觉小说搜索()
        重置角色搜索()
        allowsEmptyVisualNovelSearch = false
        allowsEmptyCharacterSearch = false
        currentVisualNovelQuery = ""
        currentCharacterQuery = ""
    }

    private func 重置视觉小说搜索() {
        视觉小说搜索任务?.cancel()
        视觉小说分页任务?.cancel()
        视觉小说延迟加载任务?.cancel()
        视觉小说请求代次 += 1
        视觉小说结果 = []
        视觉小说当前页 = 0
        视觉小说还有更多 = false
        视觉小说正在加载下一页 = false
        视觉小说下一页错误 = nil
        视觉小说等待开始 = false
        视觉小说状态 = .idle
    }

    private func 重置角色搜索() {
        角色搜索任务?.cancel()
        角色分页任务?.cancel()
        角色延迟加载任务?.cancel()
        角色请求代次 += 1
        角色结果 = []
        角色当前页 = 0
        角色还有更多 = false
        角色正在加载下一页 = false
        角色下一页错误 = nil
        角色等待开始 = false
        角色状态 = .idle
    }

    private func 加载视觉小说下一页() {
        guard 视觉小说状态 == .loaded,
              视觉小说还有更多,
              !视觉小说正在加载下一页,
              allowsEmptyVisualNovelSearch
                || !currentVisualNovelQuery.isEmpty
                || !currentVisualNovelFilters.isEmpty
        else { return }

        视觉小说正在加载下一页 = true
        视觉小说下一页错误 = nil
        分页加载代次 += 1
        let generation = 视觉小说请求代次
        let page = 视觉小说当前页 + 1
        let query = currentVisualNovelQuery
        let filters = currentVisualNovelFilters
        let sort = currentVisualNovelSort
        let descending = currentVisualNovelSortDescending

        视觉小说分页任务 = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await 搜索自动重试 {
                    try await service.搜索视觉小说(
                        关键词: query,
                        筛选: filters,
                        排序: sort,
                        降序: descending,
                        页码: page,
                        每页: pageSize
                    )
                }
                try Task.checkCancellation()
                guard generation == 视觉小说请求代次 else { return }

                视觉小说结果 = 合并去重(视觉小说结果, response.results)
                视觉小说当前页 = page
                视觉小说还有更多 = response.more
                视觉小说正在加载下一页 = false
                视觉小说下一页错误 = nil
            } catch is CancellationError {
                return
            } catch {
                guard generation == 视觉小说请求代次 else { return }
                视觉小说下一页错误 = error.localizedDescription
                视觉小说正在加载下一页 = false
            }
        }
    }

    private func 加载角色下一页() {
        guard 角色状态 == .loaded,
              角色还有更多,
              !角色正在加载下一页,
              allowsEmptyCharacterSearch || !currentCharacterQuery.isEmpty
        else { return }

        角色正在加载下一页 = true
        角色下一页错误 = nil
        分页加载代次 += 1
        let generation = 角色请求代次
        let page = 角色当前页 + 1
        let query = currentCharacterQuery
        let filters = currentCharacterFilters
        let sort = currentCharacterSort
        let descending = currentCharacterSortDescending

        角色分页任务 = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await 搜索自动重试 {
                    try await service.搜索角色(
                        关键词: query,
                        筛选: filters,
                        排序: sort,
                        降序: descending,
                        页码: page,
                        每页: pageSize
                    )
                }
                try Task.checkCancellation()
                guard generation == 角色请求代次 else { return }

                角色结果 = 合并去重(角色结果, response.results)
                角色当前页 = page
                角色还有更多 = response.more
                角色正在加载下一页 = false
                角色下一页错误 = nil
            } catch is CancellationError {
                return
            } catch {
                guard generation == 角色请求代次 else { return }
                角色下一页错误 = error.localizedDescription
                角色正在加载下一页 = false
            }
        }
    }

    private func 合并去重<Item: Identifiable>(
        _ existing: [Item],
        _ incoming: [Item]
    ) -> [Item] where Item.ID: Hashable {
        var seen = Set(existing.map(\.id))
        return existing + incoming.filter { seen.insert($0.id).inserted }
    }
}

func 搜索自动重试<T>(
    operation: () async throws -> T
) async throws -> T {
    let maximumRetries = 3
    var lastError: Error = URLError(.unknown)

    for retryCount in 0...maximumRetries {
        do {
            return try await operation()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            lastError = error
            guard retryCount < maximumRetries else { break }
            try await Task.sleep(
                nanoseconds: UInt64(retryCount + 1) * 300_000_000
            )
        }
    }
    throw lastError
}

@MainActor
final class 搜索结果提交门: ObservableObject {
    private var earliestCommitUptimeNanoseconds: UInt64 = 0

    var 正在阻止提交: Bool {
        DispatchTime.now().uptimeNanoseconds
            < earliestCommitUptimeNanoseconds
    }

    func 延迟提交(纳秒: UInt64) {
        let now = DispatchTime.now().uptimeNanoseconds
        earliestCommitUptimeNanoseconds = max(
            earliestCommitUptimeNanoseconds,
            now &+ 纳秒
        )
    }

    func 等待允许提交() async throws {
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < earliestCommitUptimeNanoseconds else { return }
            try await Task.sleep(
                nanoseconds: earliestCommitUptimeNanoseconds - now
            )
        }
    }
}
