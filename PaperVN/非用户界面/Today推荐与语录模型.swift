import Combine
import Foundation
import SwiftUI

/// Today“为你推荐”里的一条：视觉小说来自 VNDB 公开评分训练的协同模型，动画、漫画与轻小说来自作品推荐模型。
enum 为你推荐条目: Identifiable, Hashable {
    case 视觉小说(探索推荐)
    case 作品(作品推荐项)

    var id: String {
        switch self {
        case let .视觉小说(item): item.visualNovel.id
        case let .作品(item): item.id
        }
    }

    var 类型: 作品类型 {
        switch self {
        case .视觉小说: .visualNovel
        case let .作品(item): item.作品.类型
        }
    }

    /// 几种类型混在一起显示：按平滑加权轮询交替，资料库里某类作品越多、这一类出现得越多
    /// （权重取数量的平方根，少的类型也不会被挤掉）。每一类内部保持原来的顺序。
    static func 交替(
        _ lists: [作品类型: [为你推荐条目]],
        资料库数量 counts: [作品类型: Int]
    ) -> [为你推荐条目] {
        let order = 作品类型.allCases.filter { !(lists[$0] ?? []).isEmpty }
        guard order.count > 1 else { return order.first.flatMap { lists[$0] } ?? [] }
        let weights = Dictionary(uniqueKeysWithValues: order.map {
            ($0, max(1, Double(counts[$0] ?? 0)).squareRoot())
        })
        let total = weights.values.reduce(0, +)
        var credits = Dictionary(uniqueKeysWithValues: order.map { ($0, 0.0) })
        var positions = Dictionary(uniqueKeysWithValues: order.map { ($0, 0) })
        var result: [为你推荐条目] = []
        while true {
            let remaining = order.filter { positions[$0]! < lists[$0]!.count }
            guard !remaining.isEmpty else { break }
            for type in remaining { credits[type]! += weights[type]! }
            let pick = remaining.max { credits[$0]! < credits[$1]! }!
            credits[pick]! -= total
            result.append(lists[pick]![positions[pick]!])
            positions[pick]! += 1
        }
        return result
    }
}

@MainActor
final class Today推荐视图模型: ObservableObject {
    @Published private(set) var recommendations: [为你推荐条目] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var errorMessage: String?

    private let feedback: 推荐反馈中心
    private var visualNovels: [探索推荐] = []
    private var works: [作品推荐项] = []
    private var enabledTypes = Set(作品类型.allCases)
    private var latestLoad = 0

    init(feedback: 推荐反馈中心? = nil) {
        self.feedback = feedback ?? .shared
    }

    func 记录展示(_ items: [为你推荐条目]) {
        guard let owner = 本地资料库.shared.所有者 else { return }
        feedback.记录展示(items.map(\.id), userID: 推荐反馈中心.作品曝光用户(owner))
    }

    func 记录打开(_ item: 为你推荐条目) {
        guard let owner = 本地资料库.shared.所有者 else { return }
        feedback.记录打开(item.id, userID: 推荐反馈中心.作品曝光用户(owner))
    }

    /// 所有类型都在设备上直接计算；先显示上一次的结果，算完再替换。
    func loadRecommendations(
        类型 types: Set<作品类型>,
        包含成人内容: Bool
    ) async {
        enabledTypes = types
        latestLoad &+= 1
        let load = latestLoad
        isLoading = true
        errorMessage = nil
        let exposureUser = 推荐反馈中心.作品曝光用户(本地资料库.shared.所有者 ?? "")
        func 应用(_ result: 为你推荐结果) {
            works = feedback.展示排序(result.作品, owner: 本地资料库.shared.所有者 ?? "")
            visualNovels = feedback.展示排序(result.视觉小说, userID: exposureUser)
            组合()
        }
        if works.isEmpty && visualNovels.isEmpty {
            应用(作品推荐中心.shared.已缓存推荐())
        }
        if types.isEmpty {
            应用(为你推荐结果())
        } else {
            do {
                let result = try await 作品推荐中心.shared.推荐(类型: types, 包含成人内容: 包含成人内容)
                // 同时可能有几次加载，只采用最后发起的一次
                guard load == latestLoad else { return }
                应用(result)
            } catch is CancellationError {
                // 保留正在显示的内容；还没有内容时继续显示加载中，等下一次加载
                if load == latestLoad { isLoading = false }
                return
            } catch {
                guard load == latestLoad else { return }
                // 已经有内容时继续显示，下次打开 Today 再更新
                if works.isEmpty && visualNovels.isEmpty {
                    errorMessage = error.localizedDescription
                }
            }
        }
        hasLoaded = true
        isLoading = false
    }

    /// 关闭的作品类型不显示。
    func 更新显示类型(_ types: Set<作品类型>) {
        enabledTypes = types
        组合()
    }

    private func 组合() {
        var lists: [作品类型: [为你推荐条目]] = [:]
        if enabledTypes.contains(.visualNovel) {
            lists[.visualNovel] = visualNovels.map(为你推荐条目.视觉小说)
        }
        for item in works where enabledTypes.contains(item.作品.类型) {
            lists[item.作品.类型, default: []].append(.作品(item))
        }
        var counts: [作品类型: Int] = [:]
        for entry in 本地资料库.shared.条目 { counts[entry.类型, default: 0] += 1 }
        recommendations = 为你推荐条目.交替(lists, 资料库数量: counts)
    }
}

@MainActor
final class Today语录视图模型: ObservableObject {
    @Published private(set) var quote: 探索语录?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let service: any VNDB探索服务协议
    private var pendingForcedReload = false

    init(service: (any VNDB探索服务协议)? = nil) {
        self.service = service ?? VNDB探索服务.shared
    }

    func load(forceRefresh: Bool = false) async {
        if isLoading {
            pendingForcedReload = pendingForcedReload || forceRefresh
            return
        }

        var shouldForceRefresh = forceRefresh
        while true {
            pendingForcedReload = false
            isLoading = true
            errorMessage = nil

            do {
                quote = try await 探索自动重试 {
                    try await service.随机语录(
                        强制刷新: shouldForceRefresh
                    )
                }
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }

            isLoading = false
            guard pendingForcedReload else { return }
            shouldForceRefresh = true
        }
    }
}
