import Combine
import Foundation

/// 搜索里发行版本、制作人员与会社的列表（VNDB），iOS 与 Mac 共用：有关键词时搜索，没有关键词时按排序浏览。
@MainActor
final class 扩展搜索视图模型: ObservableObject {
    typealias 状态 = 搜索视图模型.页面状态

    @Published private(set) var 发行版本结果: [探索发行版本] = []
    @Published private(set) var 制作人员结果: [探索制作人员] = []
    @Published private(set) var 会社结果: [探索会社] = []
    @Published private(set) var 当前状态: 状态 = .idle
    @Published private(set) var 正在加载下一页 = false
    @Published private(set) var 下一页错误: String?
    @Published private(set) var 还有更多 = false
    @Published private(set) var 分页加载代次 = 0

    private let service: any VNDB搜索服务协议
    private let resultCommitGate: 搜索结果提交门
    private let debounceNanoseconds: UInt64
    private let pageSize: Int
    private var searchTask: Task<Void, Never>?
    private var delayedLoadingTask: Task<Void, Never>?
    private var pageTask: Task<Void, Never>?
    private var requestGeneration = 0
    private var currentPage = 0
    private var currentQuery = ""
    private var currentScope: 搜索范围 = .visualNovel
    private var currentFilters = 搜索扩展筛选()
    private var currentSort: 搜索扩展排序 = .added
    private var currentSortDescending = true
    private var searchWaitingToStart = false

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
        searchTask?.cancel()
        delayedLoadingTask?.cancel()
        pageTask?.cancel()
    }

    var 结果数量: Int {
        switch currentScope {
        case .release: return 发行版本结果.count
        case .staff: return 制作人员结果.count
        case .producer: return 会社结果.count
        default: return 0
        }
    }

    func 更新搜索(
        关键词: String,
        范围: 搜索范围,
        筛选: 搜索扩展筛选 = .init(),
        排序: 搜索扩展排序 = .added,
        降序: Bool? = nil,
        立即: Bool = false
    ) {
        guard 范围.is扩展搜索范围 else {
            if currentScope.is扩展搜索范围 {
                重置()
            }
            currentQuery = ""
            currentScope = 范围
            return
        }

        let query = 关键词.trimmingCharacters(in: .whitespacesAndNewlines)
        let descending = 降序 ?? 排序.defaultIsDescending
        let changed = query != currentQuery
            || 范围 != currentScope
            || 筛选 != currentFilters
            || 排序 != currentSort
            || descending != currentSortDescending
        currentQuery = query
        currentScope = 范围
        currentFilters = 筛选
        currentSort = 排序
        currentSortDescending = descending
        guard changed else {
            if 立即, searchWaitingToStart {
                安排首页(立即: true)
            }
            return
        }

        安排首页(立即: 立即)
    }

    func 重试() {
        安排首页(立即: true)
    }

    func 加载下一页() {
        guard 当前状态 == .loaded,
              还有更多,
              !正在加载下一页 else { return }

        正在加载下一页 = true
        下一页错误 = nil
        分页加载代次 += 1
        let generation = requestGeneration
        let page = currentPage + 1
        let query = currentQuery
        let scope = currentScope
        let filters = currentFilters
        let sort = currentSort
        let descending = currentSortDescending

        pageTask?.cancel()
        pageTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await 搜索自动重试 {
                    try await self.请求(
                        关键词: query,
                        范围: scope,
                        筛选: filters,
                        排序: sort,
                        降序: descending,
                        页码: page
                    )
                }
                try Task.checkCancellation()
                guard generation == requestGeneration, scope == currentScope else { return }
                合并(response.results, 范围: scope)
                currentPage = page
                还有更多 = response.more
                正在加载下一页 = false
            } catch is CancellationError {
                return
            } catch {
                guard generation == requestGeneration else { return }
                下一页错误 = error.localizedDescription
                正在加载下一页 = false
            }
        }
    }

    private func 安排首页(立即: Bool) {
        searchTask?.cancel()
        delayedLoadingTask?.cancel()
        pageTask?.cancel()
        requestGeneration += 1
        let generation = requestGeneration
        let query = currentQuery
        let scope = currentScope
        let filters = currentFilters
        let sort = currentSort
        let descending = currentSortDescending

        searchWaitingToStart = true
        if resultCommitGate.正在阻止提交 {
            安排延迟加载(generation: generation, scope: scope)
        } else if 立即 || (结果数量 == 0 && 当前状态 != .loading) {
            当前状态 = .loading
        }

        searchTask = Task { [weak self] in
            guard let self else { return }
            do {
                if !立即, debounceNanoseconds > 0 {
                    try await Task.sleep(nanoseconds: debounceNanoseconds)
                }
                try Task.checkCancellation()
                guard generation == requestGeneration, scope == currentScope else { return }

                searchWaitingToStart = false
                if resultCommitGate.正在阻止提交 {
                    安排延迟加载(generation: generation, scope: scope)
                } else {
                    准备首页加载()
                }

                let response = try await 搜索自动重试 {
                    try await self.请求(
                        关键词: query,
                        范围: scope,
                        筛选: filters,
                        排序: sort,
                        降序: descending,
                        页码: 1
                    )
                }
                try await resultCommitGate.等待允许提交()
                try Task.checkCancellation()
                guard generation == requestGeneration, scope == currentScope else { return }
                delayedLoadingTask?.cancel()
                设置结果(response.results, 范围: scope)
                currentPage = 1
                还有更多 = response.more
                当前状态 = 结果数量 == 0 ? .empty : .loaded
            } catch is CancellationError {
                return
            } catch {
                let message = error.localizedDescription
                do {
                    try await resultCommitGate.等待允许提交()
                } catch {
                    return
                }
                guard generation == requestGeneration else { return }
                delayedLoadingTask?.cancel()
                当前状态 = .failed(message)
            }
        }
    }

    private func 安排延迟加载(generation: Int, scope: 搜索范围) {
        delayedLoadingTask?.cancel()
        delayedLoadingTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await resultCommitGate.等待允许提交()
                try Task.checkCancellation()
                guard generation == requestGeneration,
                      scope == currentScope else { return }
                准备首页加载()
            } catch {
                return
            }
        }
    }

    private func 准备首页加载() {
        发行版本结果 = []
        制作人员结果 = []
        会社结果 = []
        当前状态 = .loading
        正在加载下一页 = false
        下一页错误 = nil
        还有更多 = false
        currentPage = 0
    }

    private func 请求(
        关键词: String,
        范围: 搜索范围,
        筛选: 搜索扩展筛选,
        排序: 搜索扩展排序,
        降序: Bool,
        页码: Int
    ) async throws -> 扩展搜索响应 {
        switch 范围 {
        case .release:
            let response = try await service.搜索发行版本(
                关键词: 关键词, 筛选: 筛选, 排序: 排序, 降序: 降序,
                页码: 页码, 每页: pageSize
            )
            return .init(results: response.results.map(扩展搜索结果.release), more: response.more)
        case .staff:
            let response = try await service.搜索制作人员(
                关键词: 关键词, 筛选: 筛选, 排序: 排序, 降序: 降序,
                页码: 页码, 每页: pageSize
            )
            return .init(results: response.results.map(扩展搜索结果.staff), more: response.more)
        case .producer:
            let response = try await service.搜索会社(
                关键词: 关键词, 筛选: 筛选, 排序: 排序, 降序: 降序,
                页码: 页码, 每页: pageSize
            )
            return .init(results: response.results.map(扩展搜索结果.producer), more: response.more)
        default:
            throw VNDB服务错误.无效搜索关键词
        }
    }

    private func 设置结果(_ results: [扩展搜索结果], 范围: 搜索范围) {
        switch 范围 {
        case .release: 发行版本结果 = results.compactMap { if case let .release(item) = $0 { return item }; return nil }
        case .staff: 制作人员结果 = results.compactMap { if case let .staff(item) = $0 { return item }; return nil }
        case .producer: 会社结果 = results.compactMap { if case let .producer(item) = $0 { return item }; return nil }
        default: break
        }
    }

    private func 合并(_ results: [扩展搜索结果], 范围: 搜索范围) {
        switch 范围 {
        case .release:
            let incoming = results.compactMap { if case let .release(item) = $0 { return item }; return nil }
            发行版本结果 = 合并去重(发行版本结果, incoming)
        case .staff:
            let incoming = results.compactMap { if case let .staff(item) = $0 { return item }; return nil }
            制作人员结果 = 合并去重(制作人员结果, incoming)
        case .producer:
            let incoming = results.compactMap { if case let .producer(item) = $0 { return item }; return nil }
            会社结果 = 合并去重(会社结果, incoming)
        default: break
        }
    }

    private func 合并去重<Item: Identifiable>(
        _ existing: [Item],
        _ incoming: [Item]
    ) -> [Item] where Item.ID: Hashable {
        var seen = Set(existing.map(\.id))
        return existing + incoming.filter { seen.insert($0.id).inserted }
    }

    /// 有搜索词时搜索完全在设备上进行：清空这里的结果，之后再浏览时会重新载入。
    func 清空() {
        重置()
        currentQuery = "\u{0}"
    }

    private func 重置() {
        searchTask?.cancel()
        delayedLoadingTask?.cancel()
        pageTask?.cancel()
        requestGeneration += 1
        searchWaitingToStart = false
        发行版本结果 = []
        制作人员结果 = []
        会社结果 = []
        当前状态 = .idle
        正在加载下一页 = false
        下一页错误 = nil
        还有更多 = false
        currentPage = 0
    }
}

enum 扩展搜索结果 {
    case release(探索发行版本)
    case staff(探索制作人员)
    case producer(探索会社)
}

struct 扩展搜索响应 {
    let results: [扩展搜索结果]
    let more: Bool
}

extension 搜索范围 {
    var is扩展搜索范围: Bool {
        switch self {
        case .release, .staff, .producer: return true
        default: return false
        }
    }
}

struct 视觉小说搜索排序选择: Equatable {
    var sort: 视觉小说搜索排序
    var isDescending: Bool

    init(
        sort: 视觉小说搜索排序 = .released,
        isDescending: Bool? = nil
    ) {
        self.sort = sort
        self.isDescending = isDescending ?? sort.defaultIsDescending
    }
}

struct 搜索扩展排序选择: Equatable {
    var sort: 搜索扩展排序
    var isDescending: Bool

    init(
        sort: 搜索扩展排序 = .added,
        isDescending: Bool? = nil
    ) {
        self.sort = sort
        self.isDescending = isDescending ?? sort.defaultIsDescending
    }
}

