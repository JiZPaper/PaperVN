import Combine
import Foundation
import SwiftUI

func 探索自动重试<T>(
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

enum 探索首次加载状态: Equatable {
    case idle
    case loading
    case finished
}

struct 探索特征目录分组: Identifiable {
    let id: String
    let title: String
    let traits: [探索特征]
}

func 生成探索特征目录分组(
    _ traits: [探索特征],
    localizedText: (String) -> String
) -> [探索特征目录分组] {
    Dictionary(grouping: traits) {
        $0.groupID ?? $0.groupName ?? "other"
    }
    .map { id, traits in
        let sourceName = traits.first?.groupName ?? String(localized: "其他")
        return 探索特征目录分组(
            id: id,
            title: localizedText(sourceName),
            traits: traits
        )
    }
    .sorted { lhs, rhs in
        let titleOrder = lhs.title.localizedStandardCompare(rhs.title)
        if titleOrder != .orderedSame {
            return titleOrder == .orderedAscending
        }
        return lhs.id.localizedStandardCompare(rhs.id) == .orderedAscending
    }
}

extension 探索视觉小说 {
    init(发行作品 work: 探索发行作品) {
        self.init(
            id: work.id,
            title: work.title,
            alttitle: nil,
            titles: work.titles,
            aliases: nil,
            released: nil,
            languages: nil,
            platforms: nil,
            image: work.image,
            length: nil,
            lengthMinutes: nil,
            rating: nil,
            voteCount: nil,
            tags: nil,
            developers: nil,
            relations: nil
        )
    }
}

@MainActor
final class 探索分页视图模型: ObservableObject {
    @Published private(set) var visualNovels: [探索视觉小说] = []
    @Published private(set) var releases: [探索发行版本] = []
    @Published private(set) var characters: [探索角色] = []
    @Published private(set) var staff: [探索制作人员] = []
    @Published private(set) var producers: [探索会社] = []
    @Published private(set) var tags: [探索标签] = []
    @Published private(set) var traits: [探索特征] = []
    @Published private(set) var isInitialLoading = false
    @Published private(set) var initialLoadState: 探索首次加载状态 = .idle
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var nextPageError: String?
    @Published private(set) var paginationGeneration = 0

    let source: 探索源
    private let service: any VNDB探索服务协议
    private let pageSize = 平台列表分页.每页
    private var currentPage = 0
    private var generation = 0
    private var isLoadingFirstPage = false
    private var nextPageRequestID: UUID?

    init(
        source: 探索源,
        service: (any VNDB探索服务协议)? = nil
    ) {
        self.source = source
        self.service = service ?? VNDB探索服务.shared
    }

    var itemsAreEmpty: Bool {
        switch source {
        case .visualNovel: return visualNovels.isEmpty
        case .release: return releases.isEmpty
        case .character: return characters.isEmpty
        case .staff: return staff.isEmpty
        case .producer: return producers.isEmpty
        case .tag: return tags.isEmpty
        case .trait: return traits.isEmpty
        }
    }

    func loadFirstPage(forceRefresh: Bool = false) async {
        guard !isLoadingFirstPage else { return }
        isLoadingFirstPage = true
        generation += 1
        let requestedGeneration = generation
        nextPageRequestID = nil
        isLoadingMore = false
        isInitialLoading = itemsAreEmpty
        initialLoadState = .loading
        errorMessage = nil
        nextPageError = nil
        defer {
            isLoadingFirstPage = false
            if requestedGeneration == generation {
                isInitialLoading = false
                initialLoadState = .finished
            }
        }

        do {
            try await 探索自动重试 {
                try await loadPage(
                    1,
                    append: false,
                    forceRefresh: forceRefresh,
                    generation: requestedGeneration
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard requestedGeneration == generation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func loadNextPage() async {
        guard hasMore, !isLoadingMore, !isLoadingFirstPage else { return }
        let requestID = UUID()
        nextPageRequestID = requestID
        paginationGeneration += 1
        isLoadingMore = true
        nextPageError = nil
        let requestedGeneration = generation
        defer {
            if nextPageRequestID == requestID {
                nextPageRequestID = nil
                isLoadingMore = false
            }
        }

        do {
            try await 探索自动重试 {
                try await loadPage(
                    currentPage + 1,
                    append: true,
                    forceRefresh: false,
                    generation: requestedGeneration
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard requestedGeneration == generation else { return }
            nextPageError = error.localizedDescription
        }
    }

    func loadMoreIfNeeded(currentID: String) {
        guard hasMore, currentID == lastItemID else { return }
        Task { await loadNextPage() }
    }

    func loadMoreIfNeeded(currentIndex: Int, totalCount: Int) {
        guard hasMore,
              currentIndex >= max(totalCount - 平台列表分页.预取余量, 0) else {
            return
        }
        Task { await loadNextPage() }
    }

    private var lastItemID: String? {
        switch source {
        case .visualNovel: return visualNovels.last?.id
        case .release: return releases.last?.id
        case .character: return characters.last?.id
        case .staff: return staff.last?.id
        case .producer: return producers.last?.id
        case .tag: return tags.last?.id
        case .trait: return traits.last?.id
        }
    }

    private func loadPage(
        _ page: Int,
        append: Bool,
        forceRefresh: Bool,
        generation requestedGeneration: Int
    ) async throws {
        switch source {
        case let .visualNovel(source):
            let response = try await service.视觉小说(
                来源: source,
                页码: page,
                每页: pageSize,
                强制刷新: forceRefresh
            )
            guard requestedGeneration == generation else { return }
            visualNovels = append
                ? merge(visualNovels, response.results)
                : response.results
            hasMore = response.more

        case let .release(source):
            let response = try await service.发行版本(
                来源: source,
                页码: page,
                每页: pageSize,
                强制刷新: forceRefresh
            )
            guard requestedGeneration == generation else { return }
            releases = append ? merge(releases, response.results) : response.results
            hasMore = response.more

        case let .character(source):
            let response = try await service.角色(
                来源: source,
                页码: page,
                每页: pageSize,
                强制刷新: forceRefresh
            )
            guard requestedGeneration == generation else { return }
            characters = append ? merge(characters, response.results) : response.results
            hasMore = response.more

        case let .staff(source):
            let response = try await service.制作人员(
                来源: source,
                页码: page,
                每页: pageSize,
                强制刷新: forceRefresh
            )
            guard requestedGeneration == generation else { return }
            staff = append ? merge(staff, response.results) : response.results
            hasMore = response.more

        case let .producer(source):
            let response = try await service.会社(
                来源: source,
                页码: page,
                每页: pageSize,
                强制刷新: forceRefresh
            )
            guard requestedGeneration == generation else { return }
            producers = append ? merge(producers, response.results) : response.results
            hasMore = response.more

        case let .tag(source):
            let response = try await service.标签(
                来源: source,
                页码: page,
                每页: pageSize,
                强制刷新: forceRefresh
            )
            guard requestedGeneration == generation else { return }
            tags = append ? merge(tags, response.results) : response.results
            hasMore = response.more

        case let .trait(source):
            let response = try await service.特征(
                来源: source,
                页码: page,
                每页: pageSize,
                强制刷新: forceRefresh
            )
            guard requestedGeneration == generation else { return }
            traits = append ? merge(traits, response.results) : response.results
            hasMore = response.more
        }

        currentPage = page
        errorMessage = nil
        nextPageError = nil
    }

    private func merge<Item: Identifiable>(
        _ existing: [Item],
        _ incoming: [Item]
    ) -> [Item] where Item.ID: Hashable {
        var seen = Set(existing.map(\.id))
        return existing + incoming.filter { seen.insert($0.id).inserted }
    }
}

@MainActor
final class 模糊解除确认器: ObservableObject {
    @Published private(set) var pendingID: String?

    private var expirationTask: Task<Void, Never>?

    var isPromptVisible: Bool {
        pendingID != nil
    }

    func request(id: String, reveal: () -> Void) {
        guard 家长控制中心.shared.canRevealRestrictedContent else {
            cancel()
            return
        }

        if pendingID == id {
            expirationTask?.cancel()
            expirationTask = nil
            withAnimation(.easeInOut(duration: 0.18)) {
                pendingID = nil
            }
            reveal()
            return
        }

        expirationTask?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            pendingID = id
        }

        expirationTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(1.8))
            } catch {
                return
            }

            guard let self, self.pendingID == id else { return }
            withAnimation(.easeInOut(duration: 0.18)) {
                self.pendingID = nil
            }
            self.expirationTask = nil
        }
    }

    func cancel() {
        expirationTask?.cancel()
        expirationTask = nil
        pendingID = nil
    }
}
